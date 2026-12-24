// Tests for the LatchKey injector's key-store search and patching.
//
// Builds the injector without its constructor, plants fake key stores in this process's own memory, and
// runs the real search and patch code against them. Run by LatchKeyTests/InjectorTests.swift, or by hand:
//   xcrun clang -o /tmp/latchkey_patch_tests Injector/tests/latchkey_patch_tests.c && /tmp/latchkey_patch_tests

#define LATCHKEY_NO_CONSTRUCTOR
#include "../latchkey_patch.c"

#include <sys/mman.h>

static int failures;

#define CHECK(condition, name)                                      \
    do {                                                            \
        if (condition) {                                            \
            printf("ok   %s\n", name);                              \
        } else {                                                    \
            printf("FAIL %s (line %d)\n", name, __LINE__);          \
            failures++;                                             \
        }                                                           \
    } while (0)

// Writes a valid, unpatched store of 12 entries at `at`.
static void plant_store(uint8_t *at) {
    for (int e = 0; e < ENTRY_COUNT; e++) {
        uint32_t id = (uint32_t)(e + 1);
        memcpy(at + e * ENTRY_SIZE, &id, 4);
        memcpy(at + e * ENTRY_SIZE + 4, known_keys[e], 32);
        memset(at + e * ENTRY_SIZE + 36, 0, 4);
    }
}

// A private read/write mapping with its own VM tag, so the kernel does not merge it with neighbouring
// regions and the test controls exactly where chunk boundaries fall.
static uint8_t *map_region(size_t size) {
    void *p = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, VM_MAKE_TAG(250), 0);
    return p == MAP_FAILED ? NULL : p;
}

static int count_stores(void) {
    mach_vm_address_t stores[MAX_STORES];
    int hits;
    double mb;
    return find_stores(stores, &hits, &mb, false);
}

int main(void) {
    for (int i = 0; i < ENTRY_COUNT; i++) parse_hex32(KNOWN_KEYS_HEX[i], known_keys[i]);
    parse_hex32(TRINITYCORE_PUBLIC_KEY, new_key);
    target_group = 8;

    size_t size = 2 * CHUNK + 4096;
    uint8_t *region = map_region(size);
    CHECK(region != NULL, "test region mapped");
    if (!region) return 1;

    CHECK(count_stores() == 0, "no store is found before one is planted");

    // A store whose first key ends exactly at the first chunk boundary was found by both chunks
    // (32-byte overlap) and reported as two stores, so the injector waited forever.
    uint8_t *at_boundary = region + CHUNK - 32 - 4;
    plant_store(at_boundary);
    CHECK(store_state((mach_vm_address_t)at_boundary, false) == STORE_ORIGINAL, "planted store reads as original");
    CHECK(count_stores() == 1, "a key ending exactly at a chunk boundary is counted once");
    memset(at_boundary, 0, BLOCK_SIZE);

    // A key that straddles the boundary must still be found.
    uint8_t *straddling = region + CHUNK - 20 - 4;
    plant_store(straddling);
    CHECK(count_stores() == 1, "a key straddling a chunk boundary is found");
    memset(straddling, 0, BLOCK_SIZE);

    // A key that starts right after the overlap is found exactly once too.
    uint8_t *after = region + CHUNK - 28 - 4; // key starts at CHUNK - 28, inside the next chunk only
    plant_store(after);
    CHECK(count_stores() == 1, "a key just inside the next chunk is counted once");
    memset(after, 0, BLOCK_SIZE);

    // Corrupt stores are rejected.
    uint8_t *store = region + 4096;
    plant_store(store);
    uint32_t wrong_id = 99;
    memcpy(store + 3 * ENTRY_SIZE, &wrong_id, 4);
    CHECK(store_state((mach_vm_address_t)store, false) == STORE_INVALID, "a store with a wrong entry id is invalid");
    CHECK(count_stores() == 0, "an invalid store is not reported");

    // Patching writes the server key into the target group only.
    plant_store(store);
    CHECK(patch((mach_vm_address_t)store), "patch succeeds");
    CHECK(store_state((mach_vm_address_t)store, false) == STORE_PATCHED, "store reads as patched");
    CHECK(memcmp(store + 7 * ENTRY_SIZE + 4, new_key, 32) == 0, "group 8 holds the server key");
    CHECK(memcmp(store + 6 * ENTRY_SIZE + 4, known_keys[6], 32) == 0, "other groups are untouched");
    CHECK(count_stores() == 1, "a patched store is still found");
    CHECK(write_failures == 0, "a successful write resets the failure count");

    // Failure logging is rate-limited so a failing write cannot grow the log without bound.
    int logged = 0;
    for (write_failures = 1; write_failures <= 600; write_failures++) logged += should_log_failure();
    CHECK(logged == 3 + 10, "600 failures produce 13 log lines");
    write_failures = 0;

    munmap(region, size);
    printf(failures ? "%d FAILED\n" : "all passed\n", failures);
    return failures ? 1 : 0;
}
