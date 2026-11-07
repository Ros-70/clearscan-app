# Handover

Status snapshot for ClearScan, an offline-after-setup document/photo/business-card scanner built
natively in Flutter for Android, from the `clearscan-v1_0.html` UX prototype.

## What's built

- **Project scaffold**: Flutter app, `applicationId com.skeptonic.clearscan`, minSdk 23, Gradle
  8.9 / AGP 8.3.2 / Kotlin 1.9.24 (needed for the JDK 21 build environment — see DECISIONS.md).
- **Data layer** (`lib/data/`, `lib/models/`): `sqflite` for scan-set metadata (`scan_sets`,
  `scan_pages` tables), `path_provider` for the actual page JPEGs on disk. `ScanRepository` is the
  single entry point for save/list/get/delete/erase-all.
- **Document Scanner integration** (HARD REQUIREMENTS §2): a hand-written platform channel
  (`com.skeptonic.clearscan/document_scanner`) — Kotlin in
  `android/app/src/main/kotlin/com/skeptonic/clearscan/MainActivity.kt` launches Google's
  `GmsDocumentScanner` (ML Kit Document Scanner UI, `SCANNER_MODE_FULL`, gallery import allowed,
  page limit 20, JPEG + PDF result formats) and hands the result back to Dart
  (`lib/services/scanner_channel.dart`).
- **OCR**: `google_mlkit_text_recognition`, bundled Latin model (no download), wrapped in
  `lib/services/ocr_service.dart`.
- **Business-card field extraction**: `lib/services/card_extractor.dart`, a direct port of the
  HTML prototype's `extractCardFields()` regex heuristic, unit-tested.
- **Photo-mode capture + filters**: plain `camera` package preview/capture
  (`lib/screens/capture_screen.dart`), four pixel filters ported from the prototype's canvas code
  (`lib/services/image_filters.dart`).
- **Screens**, matching the prototype's flow: Home/Library, Mode picker, Capture (Photo only),
  Pages, Recognized text, Contact details, Export, Scan detail, Settings (theme toggle + Guide +
  erase-all). All under `lib/screens/`.
- **Export**: PDF (reuses the scanner's own combined PDF for Document/Card mode, otherwise built
  from page images), per-page JPEGs, and a Word-openable `.rtf` of the text/fields
  (`lib/services/export_service.dart`), shared via `share_plus` after saving to the Library.
- **App icon**: the real icon (purple gradient + document-scan glyph) is in place — see
  DECISIONS.md. Wired through `flutter_launcher_icons` (legacy + adaptive, Android 8+).
- **Tests** (`test/`): business-card regex extraction, tag parsing, a database round-trip suite
  (save/reload/delete/list/update, including card fields and tags), a schema-migration test
  (v1 → v2, confirms the `tags` column is added without losing existing rows), and widget smoke
  tests for every screen that doesn't need a live camera or the real scanner/OCR.
  `test/test_support.dart` wires `sqflite_common_ffi` + a fake `path_provider` + mocked
  `shared_preferences` so these all run under plain `flutter test`, no device needed.
- **CI** (`.github/workflows/build.yml`): pub get → `flutter analyze --fatal-infos` → `flutter
  test` → `flutter build apk --debug` → upload the APK as a workflow artifact.

## Feature round after first real-device test pass

The person installed the first build on a OnePlus 12 (Android 16 / OxygenOS 16) and reported one
bug plus a list of feature requests, confirmed via in-conversation questions (see DECISIONS.md for
full reasoning on each):

- **Fixed**: screen content was hidden behind the gesture/nav bar (Android 15+ edge-to-edge
  default). One global `SafeArea(top: false, ...)` in `lib/main.dart`'s `MaterialApp.builder`.
- **Added**: tags (`lib/services/tags.dart`, `ScanRepository.allTags/updateTags`, `TagEditor`
  widget used from both Export and Scan detail), a Library list/grid toggle plus group-by-tag view
  (`HomeScreen`), five new filter presets (sepia/cool/warm/vignette/aged) plus independent
  brightness/contrast adjustment (`ImageFilters`/`ScanAdjustments`) with a new `AdjustScreen`
  reachable by tapping any page thumbnail in Pages or Scan detail, editable OCR text and card
  fields from `ScanDetailScreen` (was read-only), standard camera controls in Photo mode
  (tap-to-focus, exposure slider, flash cycle, max resolution — no OEM-specific API exists for
  third-party apps, confirmed with the person), a folder picker + "also save a copy here on
  export" via a second hand-written platform channel
  (`com.skeptonic.clearscan/folder_storage`, Storage Access Framework), and a live "Test Document
  Scanner" status check in Settings.
- **DB schema bumped to v2** (`kSchemaVersion` in `lib/data/database_helper.dart`) to add the
  `tags` column via a real `onUpgrade` migration — existing installs keep their data.

## Verified in this environment

- `flutter analyze`: clean, no issues.
- `flutter test`: all 27 tests pass.
- `flutter build apk --debug`: builds successfully after every change in this round (see below for
  the one still outstanding at time of writing).
- No device/emulator is available in this build environment beyond what the person tests on their
  own phone, so none of the new interactive features (adjust-screen live preview, camera controls,
  the folder picker's real SAF dialog, the live scanner test button) have been exercised on-device
  from this side — only `flutter analyze`/`flutter test`/a debug build compiling successfully.

## What's left / what to check on a real device

Carried over from the original handover, still outstanding or newly added by this round:

1. **Document Scanner flow**: tap Document scan / Business card and confirm Google's scanner UI
   launches, genuinely detects and crops a real printed page/card, and supports multiple pages in
   one session.
2. **OCR accuracy**: confirm recognized text actually matches a real document/card.
3. **First-use download + airplane mode**: do one scan with network on, then switch to airplane
   mode and do another scan — confirm it still works. The core trade-off the brief is built
   around; not verified in this environment.
4. **Export files**: confirm the PDF/image/.rtf files produced actually open correctly outside the
   app.
5. **New this round** — **Adjust screen**: confirm the live preview is responsive and the saved,
   full-resolution result actually looks like the preview (the preview renders from a downscaled
   copy for speed; the full-res pass uses the same math but hasn't been visually diffed against
   the preview on a real image).
6. **New this round** — **Camera controls**: confirm tap-to-focus, the exposure slider, and flash
   cycling actually do something visible on the OnePlus 12's camera, and that `ResolutionPreset.max`
   doesn't make capture noticeably slow on that hardware.
7. **New this round** — **Folder export**: pick a real folder via the system picker, export a
   scan with "also save a copy" checked, and confirm the file actually lands there (and that
   re-exporting the same scan name overwrites rather than duplicates).
8. **New this round** — **Document Scanner test button**: confirm it actually launches the real
   scanner briefly and reports success after cancelling it.

## How to resume

- Flutter SDK and Android SDK are not committed to the repo (as usual for a Flutter project).
  A contributor needs: Flutter 3.27.1 (stable), Android SDK platform 35 + build-tools 35.0.0,
  a JDK (11–21 all work with the Gradle/AGP versions pinned here).
- `flutter pub get`, then `flutter analyze` / `flutter test` / `flutter build apk --debug` all run
  as normal from the repo root.
- The Document Scanner dependency is pinned to
  `com.google.android.gms:play-services-mlkit-document-scanner:16.0.0-beta1` in
  `android/app/build.gradle` — there is no stable release as of this writing; check pub.dev/Maven
  periodically in case that changes.
- If continuing this build: the natural next increments are (a) real device testing per the list
  above, (b) replacing the placeholder icon once real files exist, (c) deciding whether to drop
  the `pdf`/image-assembly PDF path in `ExportService` entirely in favor of always reusing the
  scanner's PDF for Document/Card mode (currently it's used as a fallback for Photo mode and
  "export again").
