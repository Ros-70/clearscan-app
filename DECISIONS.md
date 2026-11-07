# Decisions

Autonomous implementation decisions made while building ClearScan, with reasoning.
Anything not written here or in BLOCKERS.md followed the brief directly.

## Toolchain / project setup

- **applicationId / package**: `com.skeptonic.clearscan`. Simple, matches the app name, no
  placeholder "com.example" left in.
- **minSdk 23** (Android 6.0). `camera`, `google_mlkit_text_recognition`, and the Play Services
  Document Scanner all support this; it's a reasonable modern floor without excluding many real
  devices, and keeps `flutter_launcher_icons`' adaptive-icon support simple.
- **Gradle 8.9 / AGP 8.3.2 / Kotlin 1.9.24**: the versions `flutter create` scaffolds by default
  (Gradle 8.3, AGP 8.1.0) are not compatible with the JDK 21 available in the build environment.
  Upgraded to a combination that supports JDK 21 and builds cleanly, rather than pinning an older
  JDK.
- **compileOptions / kotlinOptions target: Java 11** (not 1.8): modern AGP/Kotlin default; no
  reason to target the old 1.8 baseline the template leaves in.

## App icon

- `clearscan-icon/` in the repository, which the brief says holds the pre-generated PNGs, was
  **empty** (only a `.gitkeep`) when the build started. Logged in BLOCKERS.md. To avoid shipping
  an app with the Flutter default icon, a placeholder set was generated and wired through
  `flutter_launcher_icons` in the meantime.
- The real icon files were supplied afterward (a purple-gradient background, a white
  document-scan glyph foreground, and pre-composited preview PNGs) and copied into both
  `clearscan-icon/` (matching the brief's intended location) and `assets/icon/` (what
  `pubspec.yaml`'s `flutter_launcher_icons` config actually reads), replacing the placeholder.
  `dart run flutter_launcher_icons` was rerun and the app rebuilt to confirm the real icon now
  renders (legacy + adaptive, mipmap-xxxhdpi checked visually).

## Document Scanner integration (HARD REQUIREMENTS §2)

- No maintained Flutter plugin for `GmsDocumentScanner` was found on pub.dev, so it's wired with a
  small hand-written platform channel (`com.skeptonic.clearscan/document_scanner`), exactly as the
  brief anticipated: Kotlin in `MainActivity.kt` calls `GmsDocumentScanning.getClient(...)`,
  launches it with `startIntentSenderForResult`, and returns the result over a `MethodChannel`.
- Used the legacy `startIntentSenderForResult` / `onActivityResult` pair (available directly on
  `ComponentActivity`, which `FlutterActivity` extends) rather than registering an
  `ActivityResultLauncher`. Simpler to get right inside `configureFlutterEngine`/`MainActivity`
  without extra registration-timing bookkeeping, and it's still a fully supported Android API.
- `play-services-mlkit-document-scanner` has **no stable (non-beta) release** as of this build;
  pinned to `16.0.0-beta1`, the only version available. This is a Google-side limitation, not an
  implementation shortcut.
- Requested both `RESULT_FORMAT_JPEG` and `RESULT_FORMAT_PDF` from the scanner, and `ExportScreen`
  reuses the scanner's own combined PDF directly (`reuseExistingPdfPath`) for Document/Card-mode
  scans instead of re-rendering one from the page images — per the brief's suggestion, this avoids
  a second lossy PDF-assembly path for the common case. Photo-mode and "export again" from
  `ScanDetailScreen` (where the original scanner PDF session is gone) fall back to building the
  PDF from the saved page images via the `pdf` package.

## OCR

- `google_mlkit_text_recognition`, configured for the **bundled** (in-APK) Latin-script model —
  not the Play-Services "unbundled" variant — per the brief's explicit guidance that they're
  identical in accuracy and bundled avoids a second download path. No extra configuration is
  needed beyond the normal plugin usage; `TextRecognizer(script: TextRecognitionScript.latin)`
  uses the bundled model by default on Android.
- Business-card field extraction is a direct Dart port of the HTML prototype's
  `extractCardFields()` — same two regexes (email, phone), same "whatever's left becomes
  name/company" heuristic — reapplied to real recognized text. See
  `lib/services/card_extractor.dart`.

## Storage

- `sqflite` for scan-set metadata (one `scan_sets` row + one `scan_pages` row per page); actual
  JPEGs live under the app's documents directory via `path_provider`, as the brief requires — no
  base64 blobs in the database.
- A single `ScanRepository` owns both the DB rows and knows which files they reference, so saving
  and deleting a scan-set is atomic in intent (DB transaction for the metadata; files are written
  before the DB row and never orphaned on the happy path).

## Export

- **Word-compatible export: `.rtf`**, not a full `.docx` writer. RTF is plain text, trivially
  generated, and opens natively in Word — matches the HTML prototype's own approach and needs no
  extra dependency weight. Recorded as the brief invited either choice.
- PDF/image export live in `ExportService`; `ExportScreen` wires the three checkboxes to it and
  shares the resulting file(s) via `share_plus` once saved to the Library.

## Filters (Photo mode)

- `lib/services/image_filters.dart` reimplements the HTML prototype's four canvas filters
  (Original/Enhance/Grayscale/Black & White) pixel-for-pixel in Dart using the `image` package,
  including the exact contrast/threshold constants from the prototype's JS, so the look matches
  what was already approved.

## Screens / navigation

- Plain `Navigator.push`/`MaterialPageRoute`, no named routes or a routing package — the flow is a
  short, mostly-linear wizard (mode → capture/scan → pages → text/fields → export), which doesn't
  need more than that.
- An in-progress capture carries its state in a small `ScanSession` object passed down through the
  screens (mirrors the HTML prototype's `session` global), only turning into a persisted `ScanSet`
  at the Export step when the user actually saves.
- Settings' theme toggle persists via `shared_preferences`, observed app-wide via a small
  `ChangeNotifier` (`AppState`) and `provider` — the smallest amount of state management this
  needs.

## Tests

- `sqflite_common_ffi` + a fake `PathProviderPlatform` + `SharedPreferences.setMockInitialValues`
  let the DB round-trip tests and widget smoke tests run under plain `flutter test` (no device/
  emulator, no real plugin channels) — see `test/test_support.dart`.
- Per the brief, nothing exercises the real camera, the Document Scanner activity result, or real
  OCR output in automated tests; those are called out in HANDOVER.md as needing a real-device
  check.
- The perspective-math unit tests described in the brief were **not written**: the Document
  Scanner integration was not blocked (see above), so the manual-cropping fallback — the only
  place that math would be used — was never implemented. Nothing in the shipped app calls it.

## Permissions

- The `camera` plugin's own Android manifest unconditionally requests `RECORD_AUDIO`,
  `WRITE_EXTERNAL_STORAGE`, and `READ_EXTERNAL_STORAGE` (for its video-recording support), which
  this app never uses — Photo mode only calls `takePicture()`. Stripped these via
  `tools:node="remove"` in `android/app/src/main/AndroidManifest.xml` so the merged manifest only
  carries `CAMERA` and `INTERNET` (plus a harmless, app-scoped
  `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` and `ACCESS_NETWORK_STATE` that AndroidX/plugins add
  automatically and aren't user-facing permissions).

## CI

- `flutter analyze --fatal-infos`: fails the build on *any* analyzer finding, info-level included.
  The codebase is currently clean under that, so this is the strictest reasonable bar rather than
  picking a looser one that might hide real issues later.

## Post-launch feature round (after first real-device testing pass)

The person tested the first build on a OnePlus 12 and asked for a round of additional features,
fixed one real bug, and confirmed the following scope choices via in-conversation questions:

- **Nav-bar overlap bug**: Android 15+ (and OxygenOS) render edge-to-edge by default, so screen
  content without an explicit bottom inset sat behind the gesture bar. Fixed with one global
  `SafeArea(top: false, ...)` wrapped around every route in `MaterialApp.builder` (`lib/main.dart`)
  rather than patching each screen individually — top insets were already handled correctly by
  each `AppBar`, so only the bottom needed adding, and adding it once avoids missing a screen.
- **Tags**: stored as a single comma-separated, lowercased `tags` column on `scan_sets`
  (`lib/services/tags.dart`), not a normalized tag/junction table. This is a personal-scale,
  single-user app — a few hundred scans at most — so the relational overhead of a many-to-many
  schema buys nothing a `LIKE`/substring match and client-side parsing doesn't already give for
  free, and it's a one-line `ALTER TABLE` to add (`kSchemaVersion` 1 → 2, with a real `onUpgrade`
  migration, tested in `test/database_migration_test.dart`).
- **Library view (list/grid + group-by-tag)**: both view modes and the tag grouping live entirely
  in `HomeScreen`'s widget state — no new persistence, since flipping a toggle is cheap enough to
  default back to "list" on next app open rather than add another `SharedPreferences` key for it.
- **Corrections/filters**: brightness and contrast are modeled as a separate `ScanAdjustments`
  value (`lib/services/image_filters.dart`) applied *after* whichever `ScanFilter` preset is
  picked, rather than folding them into the enum — they're continuous, composable with any preset,
  and keeping them orthogonal avoids a combinatorial explosion of filter+brightness+contrast enum
  values. New presets added: sepia, cool, warm, vignette, aged (vignette and "aged" need pixel
  coordinates for radial darkening, which the `image` package's `Pixel.x`/`Pixel.y` provide
  directly during the same per-pixel loop the other presets already use — no second pass needed).
  `AdjustScreen` previews against a downscaled (≤700px wide) copy of the image for interactive
  slider performance, then re-applies to the full-resolution file only once, on Save.
- **OCR/field editing from Scan detail**: the recognized-text field and business-card fields on
  `ScanDetailScreen` were read-only `SelectableText`/`Text`; made them `TextField`s with a
  "dirty" flag that surfaces a Save action (toolbar icon + bottom button) rather than
  auto-saving on every keystroke, so a stray edit can't silently overwrite what was recognized
  without the user choosing to keep it.
- **Camera controls**: confirmed with the person that there is no public Android API for
  OEM-specific camera tuning (e.g. OnePlus/Hasselblad color science) — only the standard
  Camera2/CameraX layer any third-party app gets, which the device's own camera HAL already feeds
  into. Added what that standard layer does expose: tap-to-focus/exposure point, an exposure
  compensation slider (bounds read from `getMinExposureOffset`/`getMaxExposureOffset`, so it's a
  no-op slider rather than hidden on devices/lenses that don't support it), a flash mode cycle
  button, and `ResolutionPreset.max` instead of `.high` for capture.
- **Export-to-folder**: confirmed the person wants a real folder picker (not silent
  auto-organized subfolders). No maintained, actively-updated Flutter plugin cleanly wraps
  Android's Storage Access Framework tree-document write path for this use case, so it's a second
  hand-written platform channel (`com.skeptonic.clearscan/folder_storage`) alongside the existing
  Document Scanner one: `ACTION_OPEN_DOCUMENT_TREE` to pick/create a folder,
  `takePersistableUriPermission` so the choice survives app restarts, and
  `DocumentFile`/`ContentResolver.openOutputStream` to write into it. The chosen folder's URI is
  remembered in `SharedPreferences`; `ExportScreen` offers an opt-in checkbox to also copy each
  generated file there (local app-storage copy always happens regardless, so losing SAF write
  access — e.g. the user deleted that folder outside the app — never loses the scan itself).
- **Document Scanner status indicator**: confirmed the person wants a live check, not static
  text. `SettingsScreen` gained a "Test Document Scanner" button that calls the existing scanner
  channel with `pageLimit: 1` — launching and then cancelling the real scanner UI counts as a
  pass, since the point is confirming the Play Services module is installed and the platform
  channel is wired correctly, not capturing a page. Success/failure and a timestamp are shown
  (in-memory only; not persisted, since it's a point-in-time check a person re-runs on demand).
