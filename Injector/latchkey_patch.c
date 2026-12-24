// LatchKey client patch.
//
// Loaded into a re-signed copy of the WoW Forever client with DYLD_INSERT_LIBRARIES. A background thread searches the
// client's own private read/write memory for the store of 12 Ed25519 public keys (one per region group) and replaces the
// key of the server's region group with the server's PUBLIC key. Nothing on disk and no code is changed.
// Same algorithm as the Forever launchers for Windows and Linux (forever-launcher-linux.py).
//
// Configuration (environment, set by LatchKey.app):
//   LATCHKEY_PUBLIC_KEY    64 hex chars (default: stock TrinityCore key)
//   LATCHKEY_REGION_GROUP  2-12 except 9 (default 8)
//   LATCHKEY_LOG           log file path (default: no log)

#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define ENTRY_SIZE 40
#define ENTRY_COUNT 12
#define BLOCK_SIZE (ENTRY_SIZE * ENTRY_COUNT)
#define CHUNK (8u * 1024u * 1024u)

static const char *KNOWN_KEYS_HEX[ENTRY_COUNT] = {
    "9B0671C815DFF513BFD4A2B26AE1F84EC9106841B2FB620DB65F6ADE7C21AD06", // 1  search anchor
    "112451B9843C2799E4750AA3D9B9AFABF536A645B863C4ADB2078B932B354E04",
    "A6B858485748BF38BE193517AB90F8DE169EFF0989EA9360DB346A378B0FFE15",
    "50FFDEB807F8FF73A299A16000AA6575C5945BE875ADFC8795374ED3415249AC",
    "9F842D078755647C008E5FE3E12B839A981DE02A1F520CB2545CC04CD2323E0E",
    "B8CC75864D8EF461D8DD6AA7425E2C63C24D3982066B8D773A1549BFE24E05EE",
    "76BB7BBDD9F34E124A4573C3AA227E3C87CC603506697D054F6FDEC342E56EBF",
    "1FD6DD8FA0EC30D39E3F72E755B8A045BDE0F70449DC71008B767C2EAA89FB9F", // 8  TrinityCore default region group
    "15D618BD7DB577BD9A8D45769C59E4FC631633BF447398A4B489B4C26FBC03AD",
    "B34EC592D2AC4993F5FFC85B15C3DA9078694051CB224345592AF7136D796C99",
    "9E91586DD4B115AB0568B21959E181F6545910BC5E2F30B8975CA09D7BC3EFCE",
    "769C824A1DADD19AEEFA420414D1732DAF44537F98AA229FC5477BCA55F9D59A",
};
// Public half of the Ed25519 key built into stock TrinityCore (EnterEncryptedModePrivateKey).
static const char *TRINITYCORE_PUBLIC_KEY = "02596F0D0C061A8B30745988FD72C59E29EC367FB0F341F28E0F08D037BAFC69";

static uint8_t known_keys[ENTRY_COUNT][32];
static uint8_t new_key[32];
static int target_group = 8;
static FILE *log_file;

static void say(const char *fmt, ...) {
    if (!log_file) return;
    time_t now = time(NULL);
    struct tm tm;
    localtime_r(&now, &tm);
    char stamp[32];
    strftime(stamp, sizeof stamp, "%Y-%m-%d %H:%M:%S", &tm);
    fprintf(log_file, "%s  ", stamp);
    va_list ap;
    va_start(ap, fmt);
    vfprintf(log_file, fmt, ap);
    va_end(ap);
    fputc('\n', log_file);
    fflush(log_file);
}

static bool parse_hex32(const char *hex, uint8_t out[32]) {
    if (!hex || strlen(hex) != 64) return false;
    for (int i = 0; i < 32; i++) {
        unsigned v;
        if (sscanf(hex + 2 * i, "%2x", &v) != 1) return false;
        out[i] = (uint8_t)v;
    }
    return true;
}

// Reads memory of our own process without crashing if another thread unmaps it meanwhile.
static bool safe_read(mach_vm_address_t addr, void *buf, mach_vm_size_t size) {
    mach_vm_size_t got = 0;
    return mach_vm_read_overwrite(mach_task_self(), addr, size, (mach_vm_address_t)buf, &got) == KERN_SUCCESS && got == size;
}

typedef struct { mach_vm_address_t lo, hi; } region_t;

// Private, readable and writable regions (the client's heap). Skips stacks and GPU/IOKit memory.
static size_t heap_regions(region_t *out, size_t max) {
    size_t n = 0;
    mach_vm_address_t addr = 0;
    natural_t depth = 0;
    while (n < max) {
        mach_vm_size_t size = 0;
        vm_region_submap_info_data_64_t info;
        mach_msg_type_number_t count = VM_REGION_SUBMAP_INFO_COUNT_64;
        if (mach_vm_region_recurse(mach_task_self(), &addr, &size, &depth, (vm_region_recurse_info_t)&info, &count) != KERN_SUCCESS)
            break;
        if (info.is_submap) {
            depth++;
            continue;
        }
        bool rw = (info.protection & (VM_PROT_READ | VM_PROT_WRITE)) == (VM_PROT_READ | VM_PROT_WRITE);
        bool priv = info.share_mode == SM_PRIVATE || info.share_mode == SM_COW || info.share_mode == SM_PRIVATE_ALIASED;
        bool device = info.user_tag == VM_MEMORY_IOKIT || info.user_tag == VM_MEMORY_IOACCELERATOR ||
                      info.user_tag == VM_MEMORY_STACK;
        if (rw && priv && !device)
            out[n++] = (region_t){addr, addr + size};
        addr += size;
    }
    return n;
}

typedef enum { STORE_INVALID, STORE_ORIGINAL, STORE_PATCHED } store_state_t;

static store_state_t store_state(mach_vm_address_t array, bool diagnose) {
    uint8_t raw[BLOCK_SIZE];
    if (!safe_read(array, raw, BLOCK_SIZE)) return STORE_INVALID;
    for (int e = 0; e < ENTRY_COUNT; e++) {
        const uint8_t *p = raw + e * ENTRY_SIZE;
        uint32_t id;
        memcpy(&id, p, 4);
        bool key_ok = memcmp(p + 4, known_keys[e], 32) == 0 || (e == target_group - 1 && memcmp(p + 4, new_key, 32) == 0);
        if (id != (uint32_t)(e + 1) || !key_ok) {
            if (diagnose)
                say("  block 0x%llx rejected at entry %d: id=%u key_ok=%d flag=%u pad=%02x%02x%02x", array, e + 1, id, key_ok,
                    p[36], p[37], p[38], p[39]);
            return STORE_INVALID;
        }
    }
    return memcmp(raw + (target_group - 1) * ENTRY_SIZE + 4, new_key, 32) == 0 ? STORE_PATCHED : STORE_ORIGINAL;
}

#define MAX_REGIONS 65536
#define MAX_STORES 8

// True for copies of key 1 that are LatchKey's own (the table above, the scan buffer).
static bool is_own_copy(mach_vm_address_t hit, const uint8_t *buf) {
    mach_vm_address_t table = (mach_vm_address_t)known_keys, scan = (mach_vm_address_t)buf;
    return (hit >= table && hit < table + sizeof known_keys) || (hit >= scan && hit < scan + CHUNK);
}

// Finds every valid key store. Returns the count; addresses in stores[]. 'diagnose' logs why candidate blocks fail.
static int find_stores(mach_vm_address_t stores[MAX_STORES], int *anchor_hits, double *megabytes, bool diagnose) {
    static region_t regions[MAX_REGIONS];
    static uint8_t *buf;
    if (!buf) buf = malloc(CHUNK);
    if (!buf) {
        *anchor_hits = 0;
        *megabytes = 0;
        return 0;
    }
    size_t nr = heap_regions(regions, MAX_REGIONS);
    int found = 0;
    *anchor_hits = 0;
    uint64_t total = 0;
    for (size_t r = 0; r < nr; r++) {
        for (mach_vm_address_t off = regions[r].lo; off < regions[r].hi;) {
            mach_vm_size_t take = regions[r].hi - off < CHUNK ? regions[r].hi - off : CHUNK;
            if (!safe_read(off, buf, take)) break;
            total += take;
            for (uint8_t *p = buf; (p = memmem(p, take - (p - buf), known_keys[0], 32)) != NULL; p++) {
                mach_vm_address_t hit = off + (p - buf);
                if (hit % 4 || is_own_copy(hit, buf)) continue;
                (*anchor_hits)++;
                if (store_state(hit - 4, diagnose && *anchor_hits <= 3) != STORE_INVALID && found < MAX_STORES)
                    stores[found++] = hit - 4;
            }
            if (take < CHUNK) break;
            // Overlap by 31 bytes: a 32-byte key that straddles the boundary is still found, but one that
            // ends exactly at the boundary is not found a second time (which would look like two stores).
            off += CHUNK - 31;
        }
    }
    *megabytes = total / (1024.0 * 1024.0);
    return found;
}

// Consecutive failed writes. Used to back off and to keep the log from growing without bound.
static unsigned write_failures;

// Log the first few failures, then only every 60th, so a write that keeps failing cannot fill the disk.
static bool should_log_failure(void) {
    return write_failures <= 3 || write_failures % 60 == 0;
}

static bool patch(mach_vm_address_t array) {
    mach_vm_address_t addr = array + (target_group - 1) * ENTRY_SIZE + 4;
    kern_return_t kr = mach_vm_write(mach_task_self(), addr, (vm_offset_t)new_key, 32);
    if (kr != KERN_SUCCESS) {
        write_failures++;
        if (should_log_failure())
            say("write failed at 0x%llx: %s (failure %u)", addr, mach_error_string(kr), write_failures);
        return false;
    }
    write_failures = 0;
    bool ok = store_state(array, false) == STORE_PATCHED;
    say(ok ? "region group %d key written at 0x%llx" : "verification failed after writing at 0x%llx (group %d)",
        target_group, addr);
    return ok;
}

__attribute__((unused)) static void *watch(void *unused) {
    (void)unused;
    mach_vm_address_t store = 0;
    time_t last_report = 0;
    for (;;) {
        if (store) {
            store_state_t st = store_state(store, false);
            if (st == STORE_PATCHED) { usleep(500 * 1000); continue; }
            if (st == STORE_ORIGINAL) {
                if (write_failures == 0) say("client restored the original key: writing it again");
                // Back off after a failed write instead of retrying in a tight loop.
                if (!patch(store)) usleep(1000 * 1000);
                continue;
            }
            say("key store was freed; searching again");
            store = 0;
        }
        mach_vm_address_t stores[MAX_STORES];
        int hits;
        double mb;
        bool report = time(NULL) - last_report >= 10;
        int n = find_stores(stores, &hits, &mb, report);
        if (n == 1) {
            if (store_state(stores[0], false) == STORE_PATCHED) say("key already in place");
            else say("key store found at 0x%llx (scanned %.0f MB): applying server key", stores[0], mb);
            if (patch(stores[0]) || store_state(stores[0], false) == STORE_PATCHED) {
                store = stores[0];
                say("READY");
            } else {
                // Rescanning ~2.6 GB immediately would pin a CPU core; wait before trying again.
                usleep(1000 * 1000);
            }
            continue;
        }
        if (n > 1) say("%d valid key stores at once: waiting until only one is left", n);
        else if (report) {
            say("waiting for the key store (scanned %.0f MB, %d anchor copies)", mb, hits);
            last_report = time(NULL);
        }
        usleep(100 * 1000);
    }
    return NULL;
}

#ifndef LATCHKEY_NO_CONSTRUCTOR
__attribute__((constructor)) static void latchkey_init(void) {
    // Do not leak the injection into processes the client starts (crash reporter, helpers). Done first so
    // it also happens when the configuration below is invalid and the patch is disabled.
    unsetenv("DYLD_INSERT_LIBRARIES");

    const char *log_path = getenv("LATCHKEY_LOG");
    if (log_path && *log_path) log_file = fopen(log_path, "a");

    for (int i = 0; i < ENTRY_COUNT; i++) parse_hex32(KNOWN_KEYS_HEX[i], known_keys[i]);
    const char *key = getenv("LATCHKEY_PUBLIC_KEY");
    if (!parse_hex32(key && *key ? key : TRINITYCORE_PUBLIC_KEY, new_key)) {
        say("LATCHKEY_PUBLIC_KEY is not 64 hex characters: patch disabled");
        return;
    }
    const char *group = getenv("LATCHKEY_REGION_GROUP");
    if (group && *group) target_group = atoi(group);
    if (target_group < 2 || target_group > 12 || target_group == 9) {
        say("LATCHKEY_REGION_GROUP must be 2-12 (not 9): patch disabled");
        return;
    }
    say("----- LatchKey patch loaded into pid %d (region group %d)", getpid(), target_group);
    pthread_t t;
    pthread_create(&t, NULL, watch, NULL);
    pthread_detach(t);
}
#endif
