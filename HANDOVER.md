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
- **App icon**: a placeholder set generated because `clearscan-icon/` was empty in the repo — see
  BLOCKERS.md. Wired through `flutter_launcher_icons` (legacy + adaptive, Android 8+).
- **Tests** (`test/`): business-card regex extraction (several cases), a database round-trip
  suite (save/reload/delete/list, including card fields), and widget smoke tests for every screen
  that doesn't need a live camera or the real scanner/OCR. `test/test_support.dart` wires
  `sqflite_common_ffi` + a fake `path_provider` + mocked `shared_preferences` so these all run
  under plain `flutter test`, no device needed.
- **CI** (`.github/workflows/build.yml`): pub get → `flutter analyze --fatal-infos` → `flutter
  test` → `flutter build apk --debug` → upload the APK as a workflow artifact.

## Verified in this environment

- `flutter analyze`: clean, no issues.
- `flutter test`: all 18 tests pass (business-card extraction, DB round-trip, widget smoke tests).
- `flutter build apk --debug`: succeeds; merged manifest carries only `CAMERA` and `INTERNET` as
  user-facing permissions (see DECISIONS.md).
- This was all done without a device/emulator — there was none available in this build
  environment, so nothing involving the real camera, the Document Scanner activity, real OCR
  output, or actual network/airplane-mode behavior has been exercised. That's the real device
  check list below.

## What's left / what to check on a real device

These are exactly the things the brief calls out as untestable in CI — they need a real Android
phone:

1. **Document Scanner flow**: tap Document scan / Business card and confirm Google's scanner UI
   launches, genuinely detects and crops a real printed page/card, and supports multiple pages in
   one session.
2. **OCR accuracy**: confirm recognized text actually matches a real document/card, not just that
   the screen renders.
3. **First-use download + airplane mode**: do one scan with network on (lets Play Services fetch
   the Document Scanner module), then switch to airplane mode and do another scan — confirm it
   still works. This is the core trade-off the brief is built around and has not been verified
   against a real device/network in this environment.
4. **Export files**: confirm the PDF/image/.rtf files produced actually open correctly outside the
   app (a PDF viewer, a gallery app, Word/an RTF-capable editor).
5. **App icon**: once real icon files are available (see BLOCKERS.md), regenerate with
   `dart run flutter_launcher_icons` and confirm it on an Android 8+ device/emulator.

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
