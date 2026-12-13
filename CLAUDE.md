# Maria – working notes for Claude

Maria – Your Meditation Buddy: iOS + macOS (one source tree) + watchOS, SwiftUI, SwiftData + CloudKit. Binisoft conventions (see `Config/Base.xcconfig`, `docs/SETUP.md`).

## How changes reach the user
- **Every push to `main` builds and uploads to TestFlight automatically** (iOS with the embedded watch app, then macOS). Build number = workflow run number. Internal group "Binisoft Team" gets it automatically. The user tests on device and sends corrections; fix, push to `main`, done – no manual steps for the user.
- Use `[skip ci]` in the commit message only for docs-only commits, or to avoid cancelling a TestFlight run that is in progress (the `testflight-main` concurrency group cancels running uploads on a new push).
- Verify before pushing what can be verified here: `swift` is not available in the container, so CI is the compiler. After pushing, watch the runs with `gh api repos/Binisoft-at/maria/actions/runs` and read job logs via `gh api repos/Binisoft-at/maria/actions/jobs/<id>/logs`. Fix until both CI and TestFlight are green, then tell the user the build number.
- `MariaCore` tests run on Linux in `core.yml`; app targets compile in `ci.yml` (`scripts/ci/build-all.sh` prints an error summary at the end of the log).

## Looking at the UI (screenshots)
- `gh workflow run screenshots.yml --ref <branch>` builds a Debug simulator app and shoots every main screen in light + dark (`scripts/ci/screenshots.sh`). Results land on branch `ui-snapshots` (from main) or `snapshots-<branch>`; fetch with `git fetch origin +refs/heads/ui-snapshots:refs/remotes/origin/ui-snapshots` and `git archive … | tar -x`.
- Screens are opened by Debug-only launch args (`-MariaScreenshot <screen>`, `-MariaDemoData`, see `App/Sources/Root/ScreenshotMode.swift`); the app writes `Documents/screenshot-ready.txt` when the screen is open. Screenshot runs use a local store without CloudKit (the unsigned simulator build has no entitlements – touching CloudKit there traps).
- Add a case to `ScreenshotMode.prepare` and a `shoot` line to the script for new screens.

## Never break iCloud sync
- The SwiftData models in `Shared/Models` are mirrored to CloudKit. The **Production schema only changes when someone deploys it in the CloudKit Console**. A build with new/renamed model properties breaks sync on the user's devices until then.
- `scripts/ci/schema_guard.py` compares the models with `Config/cloudkit-schema.lock`; CI fails and **TestFlight uploads are blocked** if they differ.
- So for corrections: **don't add, rename or retype stored properties of `@Model` classes.** Prefer storing new data inside the existing JSON blobs (`Practice.segmentsData/cuesData/notesData` hold Codable structs from MariaCore – add optional fields there, decoding stays backward compatible), in UserDefaults for device-local settings, or in computed properties.
- If a schema change is truly needed: tell the user first and batch it. Then `python3 scripts/ci/schema_guard.py --update`, push, and ask the user to: run the Maria-macOS Debug build from Xcode → Settings → About → "Initialize iCloud schema (development)" → CloudKit Console → Deploy Schema Changes. Only additive changes are possible in Production (never remove/rename).

## CI / signing facts (learned the hard way)
- macOS jobs run on `macos-15-intel` by default (Apple-silicon runners had no capacity); override with repo variable `MAC_RUNNER`.
- GitHub's macOS runners share one machine identity for Xcode, so automatic signing can't reuse or create development certificates normally. `scripts/ci/asc_cert.py` creates a per-run Apple Development certificate via the App Store Connect API, `testflight.sh` imports it into a temporary keychain and revokes it at the end. Apple allows only one API-created development certificate at a time → upload jobs run with `max-parallel: 1` and the script waits on HTTP 409.
- TestFlight "Run workflow" has an `include_watch` checkbox to ship iOS without the watch app if the watch App ID ever breaks.
- Apple warned: from April 2027 iOS builds need the iOS 27 SDK (Xcode 27) – `scripts/ci/select-xcode.sh` picks the newest non-beta Xcode on the runner.

## Code map
- `Packages/MariaCore` – CSV import/export format (`MariaCSV`), `Timeline`, `BreathPattern`, `SpeechScript`, sound synthesis, check-in engine (`CheckIn.swift`: candidates reference seed ids – a test fails if one is missing), `BreathingOptions` (quick mode / own cycles → `PracticeSpec.applying`; stored per practice in UserDefaults by `BreathingStore`, applied in `AppModel.play`), `VoiceSetup` (voice resolution + clip file names shared by phone and watch), seed library (`SeedLibrary.swift` is generated: edit `scripts/seed/library.py` + modules `world.py`/`visualize.py`, run `python3 scripts/seed/build_seed.py` – it validates that spoken text fits each segment).
- Thalia exchange (`docs/THALIA_EXCHANGE.md`): `ExchangeFormat.swift` is Thalia's reference file, copied verbatim (replace it, never edit it); Maria's facts and the file sync live in `MariaExchange.swift`, the app layer (App Group, triggers, settings switch in iCloud KVS) in `App/Sources/Services/ThaliaExchange.swift`. Never on the watch, never from demo/screenshot/in-memory stores.
- Morning routine (`docs/MORNING_ROUTINE.md`): model/engine/report in MariaCore (`Routine*.swift`, JSON – never schema), `Shared/Services/RoutineStore.swift` (UserDefaults + iCloud KVS, audio folder, local run history, journal session kind `routine` for the streak), iPhone/Mac UI in `App/Sources/Routine`, watch in `Watch/Sources/WatchRoutine*.swift`. Prayer list = routines with one prayer step (`RoutineStore.prayers`, KVS `routine.prayers`, UI `App/Sources/Routine/PrayerListView.swift`); the user's prayer texts are imported in the app, never committed. Free music: `App/Sources/Audio/FreeMusic.swift` (Openverse); Music app playlists: `App/Sources/Audio/MusicLibrary.swift` (iPhone only).
- `Shared/` – SwiftData models, `MariaStore` (CloudKit container `iCloud.at.binisoft.maria`, named explicitly), `LibraryService` (seed, import, de-duplication across devices, journal), `SyncMonitor` (sync status), theme.
- `App/Sources` – iOS/macOS UI; `Player/PlayerModel.swift` runs sessions; `Audio/` (ElevenLabs + Apple speech, procedural ambience, bells).
- `Watch/Sources` – watch app; built-in practices come from the seed so it works before iCloud syncs. `WatchAudio` plays the phone's ElevenLabs clips (sent by `WatchBridge` over WatchConnectivity, iOS side in `App/Sources/Services/WatchBridge.swift`) or a natural Apple voice (`Shared/Services/SpeechVoices.swift` filters novelty/robotic voices), and bowls on the watch speaker (or AirPods via long-form audio).
- Swift 5 language mode; deployment targets iOS/macOS/watchOS 26. Don't hard-code identifiers – they live in `Config/Base.xcconfig`.
- Never commit secrets: the ElevenLabs key lives in the user's iCloud Keychain, Apple keys only in GitHub repository secrets. The repo is public.
