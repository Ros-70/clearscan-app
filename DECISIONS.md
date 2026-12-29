# Decisions

Why ClearScan is built the way it is. Newest thinking wins; superseded choices have been removed.

## Offline by enforcement, not promise

- **No `INTERNET` permission in any build type.** Android then refuses every connection the app, or a
  library inside it, attempts. CI inspects the finished APK and fails if the permission reappears.
- ML Kit bundles a usage-statistics uploader. Its backend is removed from the manifest as well.
- `ACCESS_NETWORK_STATE` stays. It only lets a library ask whether a network exists, and newer
  Android versions can throw if a library schedules network-dependent work without it.
- Google cloud backup is switched off (`allowBackup=false` plus extraction rules); it would have
  uploaded scans.
- Until 1.1, document and card scans ran in Google's scanner inside Play services, a separate app with
  internet access. 1.2 replaced it (below), so nothing is handed to another app any more.
- Side effect: `flutter run` hot reload needs a network socket and doesn't work. Accepted.

## Document scanner

- **Own scanner, own model.** The published page-finding models were too weak on real phone photos, so
  a small network was trained for this app. Method and data: `tool/page_finder/README.md`.
- The network marks page and corners on a thumbnail. `PageGeometry.kt` then fits four straight edges and
  sharpens them on the full photo. Live frames get one quick look; a taken photo gets eight, including
  a closer second pass.
- Results, running the app's own Kotlin code over real phone photos from an independent data set. The
  second set was looked at once, at the end:

  | | Development set (112) | Final test (48) |
  |---|---|---|
  | Outline clearly wrong (overlap under 90%) | 1 | 1 |
  | Typical corner error, of the picture's size | 1.0% | 1.0% |
  | DocAligner (published models), clearly wrong | 14 at best | not run |

  Loose sheets and receipts do best; books, where "the page" is debatable, do worst. A4 sheets came out
  at A4 proportions in 28 of 28 photos (using hand-marked corners).
- The app knows when it is unsure. Below 0.8 confidence the user checks the corners; both final-test
  pages that were off by more than 5% fell below it. In 300 everyday photos, 5% passed 0.7 (needed for
  automatic capture), most of them of prints, posters or framed pictures.
- Cut-off pages are never photographed automatically: 0 of 27 in the test, with a 1% border margin.
- The test photos are licensed for non-commercial use: used for measuring only, never for training, and
  not in the repo.
- **As little fiddling as possible:** the photo is taken by itself once a page has been clear, whole
  and still for 0.7 seconds; it then waits for the next page. Pages come out in their true proportions (A4,
  Letter and card sizes snap exactly), turned upright by their text, with shadows removed. The user
  only sees the crop screen before saving if the edges were unclear.
- Every automatic step can be undone: the photo and corners are kept beside the page, so Crop works
  later, and clean-up is an ordinary edit. This roughly doubles the storage per page.
- Cards are cropped but not whitened, since many are coloured on purpose. If a card has rounded corners,
  the bits of table left in them are painted white.
- Each side of a page is moved in to where the table stops showing, at most about 2%. Losing a sliver of
  margin looks better than a sliver of table.
- The camera is CameraX driven directly (`ScannerCamera.kt`): the Flutter camera plugin can't deliver
  small live frames alongside full-size photos.
- Temporary photos are deleted as soon as a page is stored or discarded, and strays at start-up.

## Text recognition

- **Printed text:** ML Kit, bundled Latin model.
- **Handwriting:** ML Kit isn't trained for cursive, so `HandwritingReader.kt` uses two small networks
  with ONNX Runtime on the phone. One finds pieces of writing, the other reads them (PP-OCRv6 by
  PaddlePaddle, Apache 2.0). `LineDecoder.kt` settles close calls with a dictionary.
- Version 1.2 used TrOCR with a line finder of our own. It did well on scanned test lines and badly on
  real notes, where it often invented text. The lesson: measure on phone photos of real notes. Those now
  come from GNHK (CC BY 4.0), 687 photographed pages from around the world.
- The reader was trained further on 465 of those pages and on lines drawn in handwriting fonts, then
  blended 70/30 with the original, which beat both. Method: `tool/handwriting/README.md`.
- Results, running the app's own Kotlin code. The final test pages were used once, at the end:

  | | Words found | Of the words written out, right |
  |---|---|---|
  | Version 1.2, 25 development pages | 28% | 17% |
  | Now, same 25 pages | 80% | 80% |
  | Now, all 50 development pages | 82% | 82% |
  | **Now, final test, 172 pages** | **80%** | **76%** |

  Half of the final test pages came out above 82%, a tenth below 59%. "Right" is understated: the test
  counts words its authors marked as unreadable as wrong. On neat cursive test pages, 8.4% of letters are
  wrong, much as before.
- The dictionary only changes a word that isn't in it, and only if the scores were close. It adds about
  3 points but can still turn an unusual name into a common word.
- Not tried: large language-and-vision models. They read better but are gigabytes in size.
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
- The cameras write to the app's *cache*, which Android may empty. Pages are moved to permanent
  storage. Start-up also rescues pages version 1.0 left there.
- Edits never touch the original: it is kept as `<page>.orig.jpg`, with settings in `<page>.edit.json`.
- Camera pictures are rotated upright on import, because filters and line positions ignore EXIF rotation.
- Tags are one comma-separated column; a separate table isn't worth it at personal scale.

## Images and export

- All image work runs off the UI thread.
- "Document" and "B & W" compare each area with its surroundings, so shadows disappear instead of
  turning black. The prototype's fixed cut-off is gone.
- PDFs are always built from the current pages.
- Word export is `.rtf`: opens in Word, no extra dependency.
- Saving to a folder never overwrites: Android adds "(1)". Version 1.0 deleted any same-named file first.

## Camera

- Both cameras have flash, exposure and tap-to-focus. Zoom is only in Plain photo: for a page, moving
  closer gives a better picture.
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
