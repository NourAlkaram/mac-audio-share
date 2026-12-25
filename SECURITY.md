# Security

Please report vulnerabilities privately through
[GitHub's private reporting form](https://github.com/Saharshv/mac-audio-share/security/advisories/new), not in a public issue.
Only the latest release receives fixes.

## What to expect from the app

- It listens on port 8730 (or the next free one up to 8739) on all network interfaces while it is open.
- A device receives audio only after presenting the pairing code. **New Code** disconnects everyone.
- Traffic, including the code, is **not encrypted**. Someone able to intercept traffic on your network could listen in.
  Don't use it for private audio on a network you don't trust.
