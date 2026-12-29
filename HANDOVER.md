# Handover

ClearScan 1.3.0: a private, offline document, card and photo scanner for Android, in Flutter.
See DECISIONS.md for the reasons behind things and BLOCKERS.md for what needs the owner.

## Where things are

| Path | What |
|---|---|
| `lib/screens/` | home, new_scan (mode sheet and capture), scan_detail (the main screen), page_viewer, adjust, scanner (documents and cards), crop, capture (photo camera), text_editor, settings |
| `lib/widgets/` | export sheet, tag editor, dialogs, shared helpers |
| `lib/data/` | SQLite schema (v2) and `ScanRepository` |
| `lib/services/` | page files, image filters, text recognition, automatic shutter, page tidying, card parsing, export, `native.dart` (channels) |
| `android/.../MainActivity.kt` | channels, picture chooser, folder export, contacts |
| `android/.../ScannerCamera.kt` | the scanner's camera: preview, live frames, photos |
| `android/.../PageFinder.kt`, `PageGeometry.kt`, `PageScanner.kt` | find the page, exact corners, flatten |
| `android/.../HandwritingReader.kt`, `TextLayout.kt`, `LineDecoder.kt` | find and read handwriting, put it in order, dictionary |
| `android/app/src/main/assets/handwriting/` | the handwriting models and word list, with sources and licences |
| `android/app/src/main/assets/page_finder/` | the page finder model |
| `tool/page_finder/`, `tool/handwriting/` | how the models were trained |

## Working on it

Flutter 3.27.1, Android SDK 35, JDK 17 or 21.

    flutter pub get
    flutter analyze --fatal-infos
    flutter test
    flutter build apk --release --target-platform android-arm64

## Checked

- Automated: image filters, page storage and rescue, database migration, card parsing, exports, the
  handwriting flow, and every screen, including at double text size. The camera screen runs against a simulated
  camera that checks the controls are visible and reach it.
- In an Android 11 emulator, using the release build: starts with no internet permission and no
  crash, moves a version 1.0 page out of the cache, opens a scan, reads printed-mode text, shows the
  camera controls, takes a photo and saves it. ML Kit's statistics
  upload is refused ("Transport backend 'cct' is not registered").
- Handwriting accuracy, on a computer with the same model files: see DECISIONS.md.
- Handwriting in the emulator (it has no hardware acceleration, so this takes hours): both models load, and
  with the finder's picture size cut from 1280 to 512 it found the lines and read the first one correctly but
  for one space. The run was stopped there, so a full page on a phone, and how long it takes, is untested.
- Page finder: measured on real phone photos on a computer, with the app's own code. See DECISIONS.md.
- Scanner in the emulator, with a photo of a receipt as its camera: live picture shows upright, the page
  is found and the shutter fires by itself. The emulator's camera then loses the photo (it stamps it with a
  negative time), which showed that the scanner restarts a stalled camera and carries on. With that one
  step replaced by a picture file, the rest ran through: flattened, cleaned, saved, temporary copies
  deleted, text read.

## Needs a real phone

1. Handwriting on your own notes: how accurate, and how long per page.
2. Plain photo: flash, exposure, zoom and tap-to-focus visibly work.
3. Hands-free scan of several pages: is the outline quick, does it wait for each page turn, are the
   crops right? Then again in airplane mode.
4. Save to a folder, and open the PDF and Word files elsewhere.
5. Add to phone contacts from a business card.
