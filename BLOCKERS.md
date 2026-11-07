# Blockers

Things logged per the brief's escalation rules, rather than silently worked around.

## App icon files were missing (worked around, not a true blocker)

The brief says `clearscan-icon/` contains pre-generated app-icon PNGs
(`app_icon_square_1024.png`, `adaptive_foreground_1024.png`, `adaptive_background_1024.png`,
plus `_512`/`_192` previews). In the actual repository, that folder was **empty** — just a
`.gitkeep` file, no PNGs.

This isn't one of the brief's named escalation triggers (no paid service, no secret, no
destructive git op, no Document Scanner dead end), so rather than stall the build I generated a
simple original placeholder icon set myself (`assets/icon/`) and wired `flutter_launcher_icons`
to it — see DECISIONS.md. The app currently ships with that placeholder, not the person's
intended icon.

**Needs the person's input:** if real icon files exist somewhere, drop them into
`clearscan-icon/` (matching the four filenames above) or directly into `assets/icon/`, and either
ask for a follow-up pass or run `dart run flutter_launcher_icons` after `flutter pub get`.

## Everything else

No paid accounts or API keys were needed. No keystore or other secret was generated —
all builds are unsigned debug builds. No destructive git operation was performed. The Document
Scanner integration (HARD REQUIREMENTS §2) was not a dead end — see DECISIONS.md — so the
manual-cropping fallback was not built.
