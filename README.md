# LatchKey

A native macOS launcher that points the Mac **WoW Forever** client (Classic 1.60.1, Battle.net product
`wowf`) at a private server running [ForeverCore](https://github.com/Karrz1/ForeverCore) (TrinityCore),
without touching your retail installation.

LatchKey keeps a separate, re-signed copy of the client, applies the server's encryption key in memory at
launch, and manages the hosts entry and certificate trust a private realm needs — each as a reversible,
scoped change you can undo later.

> **Status:** Verified working end to end against a live ForeverCore server on macOS 27.x
> (Apple Silicon). The client reaches the realm after the key is applied in memory.

## How it works

To join a ForeverCore server, the client needs six things. LatchKey handles each:

| # | Requirement | LatchKey's approach |
|---|-------------|---------------------|
| 1 | Connect to the cvar `portal`, which TLS forces to be `trinity.actual.battle.net` | Writes a separate `LatchKey.wtf` and launches with `-config`, so your own `Config.wtf` is never modified |
| 2 | That hostname must resolve to the server | A marked `# LatchKey` block in `/etc/hosts` (one admin prompt), removed on cleanup |
| 3 | The client must trust the server's CA | Trusts the root CA in your **login** keychain, for TLS only, via the native trust dialog. Warns and asks for confirmation if the CA is not limited to the portal's domain |
| 4 | The client must accept the server's Ed25519 key | Replaces the key of the chosen region group in the client's in-memory key store |
| 5 | The server must accept the client build | Shown in the UI; configured server-side (`auth.build_info` + `Realm.AlsoAcceptBuilds`) |
| 6 | Ports open (1119 bnet, 8081 login, 8085 world) | Reachability check in the UI |

### The key patch (the core mechanism)

Blizzard's client uses the hardened runtime, so nothing can inject into it. LatchKey instead prepares a
copy it *can* inject into, with a recipe that was arrived at empirically on current macOS:

1. Copy `World of Warcraft.app` → `LatchKey Client.app` inside the `_forever_` folder.
2. `xattr -cr` the copy — the inherited `com.apple.provenance` attribute otherwise blocks
   `DYLD_INSERT_LIBRARIES`.
3. `codesign --force --deep --sign -` (ad-hoc) — `--deep` re-signs the nested voice-proxy helper and
   seals the `icudt78l.dat` data file.
4. Launch the inner executable **directly** (not via `open`/LaunchServices, which strips `DYLD_*`) with
   `libLatchKeyInjector.dylib` inserted.

The injected library (`Injector/latchkey_patch.c`) scans the client's own private heap for the 12-entry
key store, overwrites the target region group's key with the server's public key, verifies it, and
re-applies it if the client restores it. Nothing on disk is modified and no code is changed. This is the
same approach the Windows and Linux Forever launchers use.

## Building

Requires Xcode (macOS 15+ SDK) and a Mac. Open `LatchKey.xcodeproj` and build the **LatchKey** scheme, or:

```sh
xcodebuild -scheme LatchKey -configuration Debug build
```

The project signs ad-hoc ("Sign to Run Locally") by default, so no Apple Developer team is required. To
sign with your own team, set it in **Signing & Capabilities**.

## Using it

1. Launch LatchKey.
2. **Add Server**: name, address, portal (default `trinity.actual.battle.net`), public key (default is the
   stock TrinityCore key), region group (default 8), and the server's CA certificate.
3. Select the server and **Check Ports**.
4. **Play**. On first use this prepares the client copy, prompts once for the hosts entry, and shows the
   native dialog to trust the CA. Subsequent launches are silent. Watch the patch log for `READY`.

Deleting a server removes its hosts entry and untrusts its CA.

## What it changes on your Mac (all reversible)

- A single `/etc/hosts` line mapping the portal hostname to your server.
- The server's root CA trusted in your **login** keychain, for TLS (SSL) only. The CA should be
  name-constrained to `actual.battle.net`, so it cannot vouch for any other domain; LatchKey checks this
  when you add the certificate and asks you to confirm before accepting one that is not.
- A separate ad-hoc re-signed client copy in `_forever_`. Your retail install is untouched.

It does **not** disable SIP, Gatekeeper, or AMFI, touch the System keychain, or install any background
agent. Server list and certificates live in `~/Library/Application Support/LatchKey/`.

## Project layout

- `Injector/latchkey_patch.c` — the injected key-patch library (its own build target).
- `LatchKey/Models`, `Stores` — `Server`, `ServerStore`, app state.
- `LatchKey/Services` — client prep, launch, config, hosts, keychain, ports, certificates.
- `LatchKey/Views` — SwiftUI server list, detail, editor, settings.
- `LatchKeyTests` — unit tests for the pure logic (validation, config parsing, hosts, persistence).
- `PLAN.md` — design notes and the verified findings behind the approach.

## Notes

The hardcoded Ed25519 values are **public** keys published in the open-source TrinityCore/ForeverCore
projects and are required by the key-store scan; they are not secrets.

This is an interoperability tool for connecting an authorized client to your own private server. It does
not modify Blizzard's client on disk or circumvent any paid service.

Approach informed by the Windows/Linux Forever launchers and
[`buildthehomelab/wow-project-everlake`](https://github.com/buildthehomelab/wow-project-everlake).
