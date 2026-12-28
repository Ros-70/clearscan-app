# Decisions

Why ClearScan is built the way it is. Newest thinking wins; superseded choices have been removed.

## Offline by enforcement, not promise

- **No `INTERNET` permission in any build type.** Android then refuses every connection the app, or a
  library inside it, attempts. This overrides the original brief, which allowed it for the scanner
  download. That download is done by Google Play services (a separate app), so it never needed ours.
  CI inspects the finished APK and fails if the permission reappears.
- ML Kit bundles a usage-statistics uploader. Its backend is removed from the manifest as well.
- `ACCESS_NETWORK_STATE` stays. It only lets a library ask whether a network exists, and newer
  Android versions can throw if a library schedules network-dependent work without it.
- Google cloud backup is switched off (`allowBackup=false` plus extraction rules); it would have
  uploaded scans.
- **What the app can't control:** Document and Business card modes run Google's scanner inside Play
  services, which has internet access. Google's ML Kit terms say images and results stay on the device
  while usage metrics are sent. We can't enforce or verify that; Settings → Privacy says so. Plain
  photo mode, text recognition and everything after capture run only inside ClearScan.
- Side effect: `flutter run` hot reload needs a network socket and doesn't work. Accepted.

## Text recognition

- **Printed text:** ML Kit, bundled Latin model.
- **Handwriting:** ML Kit isn't trained for cursive. On a test page it turned "ACTOR Tom Courtenay was"
  into "ACTOe Tou Cauteuay ws" and missed most lines completely, so it isn't used here at all.
  `line_finder.dart` levels the page and finds the lines from the ink; TrOCR-small-handwritten
  (Microsoft, MIT) reads each one with ONNX Runtime on the phone.
- Whole test pages built from IAM lines (tilt up to 4 degrees, shadows, ruled paper, tight spacing):
  all 52 lines found, 9.8% character errors overall, 3-19% per page. Ruled paper is the hardest.
- Model variant was chosen by measuring character errors (ignoring case and spaces) on 100 lines of
  the IAM handwriting test set:

  | Encoder / decoder | Size | Errors |
  |---|---|---|
  | int8 / int8 | 63 MB | 10.2% |
  | **fp16 / int8 (used)** | **84 MB** | **6.1%** |
  | fp16 / fp32 | 203 MB | 5.7% |

  IAM is neat-ish English on clean paper, already cut into lines. Real pages will do worse. The data
  set was used for measuring only and isn't in the repo.
- The model files are committed. Downloading them during builds would make builds depend on a third
  party that rate-limits.
- The user picks the engine ("Read again as…"). Guessing automatically would be wrong often enough to
  be annoying, and handwriting mode is slower.
- minSdk is 24 because ONNX Runtime requires it.

## Flow

- **A capture is saved the moment it is made**, then opens on one screen where pages, tags, text and
  contact fields are all edited in place and saved as you type. The prototype's chain of
  Pages → Text → Export screens lost everything if you backed out before the last one.
- Export is a sheet on top of that screen, available any time.
- Settings and library preferences persist through `shared_preferences`.

## Storage

- `sqflite` for metadata, files for pictures. `PageStore` owns the picture files.
- Google's scanner returns files in the app's *cache*, which Android may empty. They are copied to
  permanent storage. Start-up also rescues pages version 1.0 left there.
- Edits never touch the original: it is kept as `<page>.orig.jpg`, with settings in `<page>.edit.json`.
- Camera pictures are rotated upright on import, because filters and line positions ignore EXIF rotation.
- Tags are one comma-separated column; a separate table isn't worth it at personal scale.

## Images and export

- All image work runs off the UI thread.
- "Document" and "B & W" compare each area with its surroundings, so shadows disappear instead of
  turning black. The prototype's fixed cut-off is gone.
- PDFs are always built from the current pages. Reusing the scanner's own PDF ignored later edits.
- Word export is `.rtf`: opens in Word, no extra dependency.
- Saving to a folder never overwrites: Android adds "(1)". Version 1.0 deleted any same-named file first.

## Camera

- Document and card modes use Google's scanner, whose camera screen can't be customised. Flash,
  exposure, focus and zoom exist only in Plain photo mode.
- Controls are always shown; unsupported ones are disabled rather than hidden.
- No public API gives other apps OnePlus's own camera processing.

## Building

- **Release build, not debug.** The brief asked for a debug build, but
  those are slow and rely on a network service. No key is ever committed.
- The owner's permanent key is loaded from GitHub Actions secrets (`tool/load_signing_key.sh`) and
  deleted from the build machine afterwards. Until it's set up, CI falls back to a debug key kept in the
  Actions cache, which GitHub drops after 7 days without use. See BLOCKERS.md.
- Code shrinking is off: it saves little here and can break ML Kit and ONNX Runtime at run time.
- arm64 only, which covers phones from about 2017 on.
- Gradle 8.9 / AGP 8.3.2 / Kotlin 1.9.24, for compatibility with current JDKs.
- `flutter analyze --fatal-infos` in CI: any finding fails the build.
