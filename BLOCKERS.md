# Blockers

Things logged per the brief's escalation rules, rather than silently worked around.

## App icon files were missing (resolved)

The brief says `clearscan-icon/` contains pre-generated app-icon PNGs
(`app_icon_square_1024.png`, `adaptive_foreground_1024.png`, `adaptive_background_1024.png`,
plus `_512`/`_192` previews). In the actual repository, that folder was initially **empty** —
just a `.gitkeep` file, no PNGs, so a placeholder icon was generated in the meantime (see
DECISIONS.md).

**Resolved**: the real icon files were supplied afterward, copied into `clearscan-icon/` and
`assets/icon/`, and `flutter_launcher_icons` was rerun. The app now builds with the real icon
(verified by rebuilding the debug APK and visually checking the generated mipmap).

## Everything else

No paid accounts or API keys were needed. No keystore or other secret was generated —
all builds are unsigned debug builds. No destructive git operation was performed. The Document
Scanner integration (HARD REQUIREMENTS §2) was not a dead end — see DECISIONS.md — so the
manual-cropping fallback was not built.
