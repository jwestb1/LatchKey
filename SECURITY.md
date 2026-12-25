# Security policy

LatchKey edits `/etc/hosts`, trusts certificates in your keychain, and loads a library into a copy of the
game client. Security problems in any of these areas matter, so please report them privately.

## Reporting a vulnerability

**Please don't open a public issue for security problems.**

Report it privately through GitHub instead: go to the **Security** tab of this repository and click
**Report a vulnerability**. Please include:

- what the problem is and what an attacker could do with it,
- steps to reproduce it, and
- your macOS version and LatchKey version or commit.

You should get a reply within a week. Once the problem is fixed, it will be disclosed in the release
notes, with credit to you unless you'd rather stay anonymous.

## Supported versions

Only the latest version on the `main` branch receives security fixes.
