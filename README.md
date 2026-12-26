# LatchKey

[![CI](https://github.com/jwestb1/LatchKey/actions/workflows/ci.yml/badge.svg)](https://github.com/jwestb1/LatchKey/actions/workflows/ci.yml)

**A native macOS launcher for playing WoW Forever on private servers.**

LatchKey points the Mac **WoW Forever** client (Classic 1.60.1, Battle.net product `wowf`) at a private
server running [ForeverCore](https://github.com/Karrz1/ForeverCore) (TrinityCore), without touching your
retail installation. Add a server, click **Play**, and LatchKey handles the rest.

> [!NOTE]
> LatchKey is an independent, community project. It is not affiliated with, endorsed by, or supported by
> Blizzard Entertainment. It contains no Blizzard code or assets. You are responsible for how you use it.

## Features

- **One-click play.** Pick a server and launch. Setup happens automatically the first time.
- **Guided setup.** A step-by-step wizard walks you through the server's name, address, certificate, and
  connection settings, with a built-in connection test.
- **Your install stays untouched.** LatchKey runs a separate copy of the client and uses its own config
  file, so your `Config.wtf` and the original app are never modified.
- **Every change is reversible.** Deleting a server removes its hosts entry and certificate trust, and
  the client copy and config file are easy to delete by hand.
- **No system hacks.** No disabling SIP, Gatekeeper, or AMFI, no System keychain changes, and no
  background agents.
- **Port checks.** See at a glance whether the server's login and world ports are reachable.

## Requirements

- A Mac running **macOS 27.2** or later
- The **WoW Forever** client installed (by default in `/Applications/World of Warcraft`)
- A private server running ForeverCore or a compatible TrinityCore build, plus its address and, usually,
  its CA certificate (`ca.pem` or `ca.crt`) from your server admin
- **Xcode** only if you want to build LatchKey yourself

## Getting started

### 1. Install

**Download (easiest):** get `LatchKey.zip` from the
[latest release](https://github.com/jwestb1/LatchKey/releases/latest), unzip it, and move `LatchKey.app`
to your Applications folder.

LatchKey isn't notarized by Apple, so the first time you open it macOS will say it can't verify the app.
To open it anyway:

1. Open `LatchKey.app` and click **Done** in the warning.
2. Go to **System Settings › Privacy & Security**, scroll down, and click **Open Anyway** next to the
   message about LatchKey.
3. Confirm with your password. After this, LatchKey opens normally.

Or, in Terminal: `xattr -dr com.apple.quarantine /Applications/LatchKey.app`

**Build from source:** open `LatchKey.xcodeproj` in Xcode and run the **LatchKey** scheme, or:

```sh
xcodebuild -scheme LatchKey -configuration Release build
```

No Apple Developer account is needed. The project signs to run locally by default. To use your own team,
set it under **Signing & Capabilities**.

### 2. Add a server

1. Open LatchKey. If your game is not in `/Applications/World of Warcraft`, choose its folder in
   **Settings**.
2. Click **Add Server** and follow the wizard:
   - **Name:** any label you like.
   - **Address:** the server's IP address or hostname. Use **Test Connection** to check it's online.
     LatchKey looks a hostname up each time you play, and asks for your password again if its IP changed.
   - **Certificate:** the CA file your admin gave you. Skip this step if you didn't get one.
   - **Connection settings:** the defaults (portal `trinity.actual.battle.net`, the stock TrinityCore
     public key, region group 8) work for most servers. Only change them if your admin tells you to.

### 3. Play

Select the server and click **Play**. The first launch:

- prepares LatchKey's copy of the client,
- asks for your administrator password once, to add the hosts entry, and
- shows macOS's own dialog to trust the server's certificate.

Later launches skip all of this. When the server's key is in place, LatchKey shows
**Key in place — ready to connect**.

## What LatchKey changes on your Mac

| Change | Why | How to undo |
|--------|-----|-------------|
| One `# LatchKey` block in `/etc/hosts` mapping the portal hostname to your server | The client always connects to `trinity.actual.battle.net`, so that name must point to your server | Removed when you delete the server |
| The server's root CA trusted in your **login** keychain | The client needs to trust the server's TLS certificate | Removed when you delete the server |
| A re-signed copy of the client, `LatchKey Client.app`, inside the `_forever_` folder | Lets LatchKey apply the server's key at launch, which the original app doesn't allow | Delete `LatchKey Client.app` |
| A `LatchKey.wtf` config file next to your `Config.wtf` | Points the client at the server without editing your own settings | Delete `_forever_/WTF/LatchKey.wtf` |

The server's CA should be limited (name-constrained) to `actual.battle.net`, so it can't vouch for any
other website. LatchKey checks this when you add a certificate and asks you to confirm before trusting
one that isn't.

Your server list and certificates are stored in `~/Library/Application Support/LatchKey/`.

## How it works

To join a ForeverCore server, the client needs six things:

| # | The client needs… | LatchKey's approach |
|---|-------------------|---------------------|
| 1 | To connect to the `portal` cvar, which TLS forces to be `trinity.actual.battle.net` | Writes `LatchKey.wtf` and launches with `-config LatchKey.wtf` |
| 2 | That hostname to resolve to the server | A marked block in `/etc/hosts` (one admin prompt) |
| 3 | To trust the server's CA | Trusts the root CA in the login keychain through the native trust dialog |
| 4 | To accept the server's Ed25519 key | Replaces the key for the chosen region group in the client's in-memory key store |
| 5 | The server to accept its build | Shown in the UI; configured on the server (`auth.build_info` + `Realm.AlsoAcceptBuilds`) |
| 6 | Open ports (1119 bnet, 8081 login, 8085 world) | Reachability check in the UI |

### The key patch

Blizzard's app uses the hardened runtime, so no library can be loaded into it. LatchKey prepares a copy
that can load one:

1. Copy `World of Warcraft.app` to `LatchKey Client.app` in the `_forever_` folder.
2. Run `xattr -cr` on the copy. The inherited `com.apple.provenance` attribute otherwise blocks
   `DYLD_INSERT_LIBRARIES`.
3. Re-sign it ad-hoc with `codesign --force --deep --sign -`. `--deep` also re-signs the nested
   voice-proxy helper and seals the `icudt78l.dat` data file.
4. Launch the inner executable **directly**, with `libLatchKeyInjector.dylib` inserted. Launching through
   `open` or LaunchServices would strip the `DYLD_*` variables.

The injected library ([`Injector/latchkey_patch.c`](Injector/latchkey_patch.c)) searches the client's
own heap for its 12-entry key store, replaces the chosen region group's key with the server's public key,
verifies the change, and re-applies it if the client restores the original. Nothing on disk and no code
is modified. The Windows and Linux Forever launchers use the same approach.

## Development

### Project layout

| Path | Contents |
|------|----------|
| `Injector/` | The injected key-patch library (its own build target) and its C tests |
| `LatchKey/Models`, `LatchKey/Stores` | `Server`, `ServerStore`, and app state |
| `LatchKey/Services` | Client preparation, launch, config, hosts, keychain, ports, certificates |
| `LatchKey/Views` | SwiftUI server list, detail, editor, wizard, and settings |
| `LatchKeyTests/` | Unit tests for the app logic and the injector |
| `LatchKeyUITests/` | UI tests |

### Running tests

Run the tests in Xcode with **Product › Test** (⌘U), or:

```sh
xcodebuild -scheme LatchKey test
```

The injector's C tests also run on their own:

```sh
xcrun clang -o /tmp/latchkey_patch_tests Injector/tests/latchkey_patch_tests.c && /tmp/latchkey_patch_tests
```

## FAQ

**Are the keys in the source code secret?**
No. The hardcoded Ed25519 values are **public** keys published in the open-source TrinityCore and
ForeverCore projects. LatchKey needs them to find the key store.

**Does LatchKey modify the game or bypass any payment?**
No. It doesn't change Blizzard's client on disk or get around any paid service. It's an interoperability
tool for connecting a client you have to a private server.

## Security

LatchKey asks for administrator access and changes certificate trust, so please report security problems
privately. See [SECURITY.md](SECURITY.md).

## Acknowledgments

The approach was informed by the Windows and Linux Forever launchers and
[`buildthehomelab/wow-project-everlake`](https://github.com/buildthehomelab/wow-project-everlake).

## License

LatchKey is released under the [MIT License](LICENSE).
