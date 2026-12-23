# LatchKey plan

A native macOS launcher that points the Mac **WoW Forever** client (Classic 1.60.1, Battle.net product `wowf`,
`/Applications/World of Warcraft/_forever_/World of Warcraft.app`) at private servers running
[ForeverCore](https://github.com/Karrz1/ForeverCore) (TrinityCore).

## What the client needs to join a ForeverCore server

Sources: ForeverCore `doc/ForeverSetup.md`, `doc/NewClientBuild.md`, and the official Linux launcher
`forever-launcher-linux.py` (foreverlauncher-releases v2.5.2).

| # | Requirement | LatchKey's approach |
|---|---|---|
| 1 | The client connects to the cvar `portal`. TLS means it must be `trinity.actual.battle.net` (what the server cert covers) | Write `_forever_/WTF/LatchKey.wtf` (copied from Config.wtf once, then `SET portal "…"`) and launch with `-config LatchKey.wtf` so the user's Config.wtf is never touched |
| 2 | `trinity.actual.battle.net` must resolve to the server | Marked `# LatchKey` block in `/etc/hosts`, rewritten for the selected server (admin prompt via `osascript … with administrator privileges`) |
| 3 | The client must trust the root CA that signed the server cert (name-constrained to `actual.battle.net`) | `security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain ca.pem` (admin prompt); removed when the server is deleted |
| 4 | The client must accept the server's Ed25519 key (`Network.EnterEncryptedModeRegionGroup`, default 8). Stock TC public key: `02596F0D…FC69` | Replace the 32-byte key of that region group in the client's in-memory store of 12 keys (as the Windows/Linux launchers do) |
| 5 | The server must accept the client build (Mac client here: **1.60.1.71346**) | Server side: `auth.build_info` row + `Realm.AlsoAcceptBuilds`. ForeverCore 0.1.44 lists 71346. LatchKey shows the client build |
| 6 | Ports: TCP 1119 (bnet), 8081 (LoginREST), 8085+ (world) | Connection check in the UI |

### Why the Mac needs a different patcher (verified on this machine)
- Blizzard's app is signed with **hardened runtime** and SIP is enabled, so no other process may write its memory
  (not even root).
- The keys are not stored in plain form in the binary, so a disk patch is not possible. The store appears on the heap
  at runtime.
- **Verified:** an ad-hoc re-signed copy (`_forever_/LatchKey Client.app`, no hardened runtime, same entitlements)
  starts and reaches the login screen. `DYLD_INSERT_LIBRARIES` loads `liblatchkey.dylib` into it, and the dylib scans
  about 320 MB of heap per pass from inside the process. No root needed.
- `Injector/latchkey_patch.c` scans for the store (anchor = key 1, 12 entries of 40 bytes: id, key[32], flag, pad),
  writes the server key, verifies it, and re-applies if the client restores it. Configured via `LATCHKEY_PUBLIC_KEY`,
  `LATCHKEY_REGION_GROUP`, `LATCHKEY_LOG`.
- The copy must live inside `_forever_` (the client finds its data relative to itself). It is re-created when
  Blizzard updates the client (compare `CFBundleVersion`).

## App (SwiftUI, macOS 15+, not sandboxed)
- **Server list** (sidebar), persisted as JSON in `~/Library/Application Support/LatchKey/servers.json`.
- **Add/Edit server sheet**: name, server address (IP/host), portal (default `trinity.actual.battle.net`), public key
  (default stock TC), region group (default 8), CA certificate file (copied into Application Support), notes.
- **Detail**: status checklist (client found + build, patched client up to date, hosts entry, CA trusted, ports
  reachable) and a **Play** button.
- **Play**: prepare client copy → write LatchKey.wtf → apply hosts entry for this server (prompt only if it changed) →
  launch with injection → stream the patch log ("READY") into the UI.
- **Settings**: game folder (auto-detected, changeable).

## Files
- `LatchKey/LatchKeyApp.swift`, `Models/Server.swift`, `Stores/ServerStore.swift`
- `Services/GameInstall.swift` (detect `_forever_`, read build), `Services/ClientPatcher.swift` (copy + codesign),
  `Services/PrivilegedTasks.swift` (hosts + CA), `Services/GameLauncher.swift` (config + launch + log tail),
  `Services/PortChecker.swift`
- `Views/ContentView.swift`, `ServerDetailView.swift`, `ServerEditorView.swift`, `SettingsView.swift`
- `Injector/latchkey_patch.c`, built into `LatchKey.app/Contents/Resources/liblatchkey.dylib` by a Run Script phase

## Verified against a real server (2026-12-22)
Full live run against a ForeverCore server at `100.97.37.105` (stock TC key, region group 8, CA
`Forever Home Root CA` name-constrained to `actual.battle.net`). The patch log shows the whole chain:
```
key store found at 0x75c3b58580 (scanned 2614 MB): applying server key
region group 8 key written at 0x75c3b5869c
READY
```
- **Heap store layout matches Windows/Linux** — the anchor was found and all 12 entries validated.
- The store appears only at the connect stage (after login): ~2.6 GB scanned before it showed up.
- **TLS trust must go in the *login* keychain, not the System keychain.** `security add-trusted-cert -d`
  (System) fails under `osascript` with "no user interaction was possible" — the trust-settings change
  needs SecurityAgent's own dialog, which only appears for a directly-launched `security` command.
  `PrivilegedTasks` now trusts the CA in the login keychain by running `security add-trusted-cert`
  directly (native trust dialog), and checks trust with `security verify-cert`. The hosts edit still
  uses one `osascript` admin prompt. Both are skipped when already in place, so repeat launches are silent.
- ~~The Mac client honours `-config <file>`.~~ **Verified:** `config` is in the client's own
  command-line argument table (in the binary, alongside `datadir`/`console`). Writing `LatchKey.wtf`
  and passing `-config LatchKey.wtf` changes only the `portal` line of a 129-line config.

## Injection: solved on macOS 27.2.1 (build 26B131)
Verified working end to end. The copy must be prepared with exactly these steps (see
`Services/ClientPatcher.swift`); getting any of them wrong makes the injected dylib silently not load:
1. `cp -R` `World of Warcraft.app` → `LatchKey Client.app`.
2. **`xattr -cr` the copy.** This is the step that was missing earlier: the copy inherits a
   `com.apple.provenance` extended attribute that stops `DYLD_INSERT_LIBRARIES` from taking effect.
3. `codesign --force --deep --sign -` (ad-hoc). `--deep` re-signs the nested `WowVoiceProxy.app` helper
   and seals `Contents/MacOS/icudt78l.dat` (a data file in the executables folder that a plain bundle
   sign chokes on). No hardened runtime, no entitlements needed.
4. Launch by running the inner executable **directly** (`Process`), not via `open`/LaunchServices —
   launchd sanitizes `DYLD_*`, direct exec propagates it.

With that, the injector loads (`patch loaded into pid …`) and its scan thread runs. A false alarm along
the way: csops once looked like `CS_RESTRICT` was set, but that was a flag-decode mistake — the process
is `VALID | KILL | ALLOWED_MACHO | SIGNED`, not restricted. The key store shows "0 anchor copies" at the
login screen because the client only loads the 12-key store into memory at the connect stage.

## Out of scope for now
- `WFB-` join codes from the Windows launcher (its source isn't public).
- Launcher-token auto-login (`-launcherlogin`).
