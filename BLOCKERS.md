# Needs your input

## Add the permanent signing key

The build is ready for it: add two GitHub Actions secrets and the next build uses them.

| Secret | Value |
|---|---|
| `SIGNING_KEY_BASE64` | the `.pfx` / `.p12` key file, base64-encoded |
| `SIGNING_KEY_PASSWORD` | its password |

The owner creates the key on their own computer, so nobody else ever holds it. **Losing the key or
password means future versions can't update the installed app**, so keep two backups. Until the
secrets exist, builds use a temporary key that GitHub deletes after 7 days without a build.

## Resolved

- App icon files: supplied and in use.
- Google document scanner: no longer used. ClearScan has its own.
