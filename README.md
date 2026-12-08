<p align="center"><img src="docs/assets/icon.png" width="128" alt="Maria app icon"></p>

# Maria – Your Meditation Buddy

Meditation, breathing, break protocols, prayers and situational “anchors” in one calm app for **iPhone, iPad, Mac and Apple Watch** – synced through your private iCloud, spoken by your favourite **ElevenLabs** voice (or Apple’s), and fed by **any AI** through a simple CSV format.

- **Ultra-Rest built in** – short (8 min) and long (16 min) break protocols, timed to the second, with a focus-cycle timer that calls you after 50/100 minutes of work.
- **Create anything with an AI** – Maria writes the prompt, your AI answers with CSV, Maria builds the session, timeline, cues, notes, anchors, reminders and journal entries – and generates the voice.
- **Anchors** – recurring situations (“before a hard conversation”, “anger spike”) linked to calm and motivational practices.
- **Check-in** – energy × pleasantness, mind, body, need and time available → one evidence-based practice with its length and the research behind it (`MariaCore/CheckIn.swift`).
- **World traditions & visualizations** – Ānāpānasati, Zazen, Yoga Nidra, Tonglen, Dhikr, Centering Prayer, Autogenic Training … plus research-based success visualizations (WOOP, Best Possible Self, mental rehearsal).
- **Breathing your way** – every breathing practice runs guided or quick (a short intro, then straight into the rhythm, no outro), with your own number of cycles per practice.
- **Journal** – streaks, minutes, mood lift and a consistency heatmap, including sessions from Insight Timer, Calm, The Breathing App or freestyle sits.
- **Apple-native** – SwiftUI + Liquid Glass, SwiftData + CloudKit, HealthKit mindful minutes, App Intents/Siri, Now Playing controls, Mac menu bar, watchOS voice (your ElevenLabs clips are sent from the iPhone), bowls and haptics.

## Docs

| | |
|---|---|
| [docs/SETUP.md](docs/SETUP.md) | Apple portal, App Store Connect, GitHub secrets, CloudKit – step by step |
| [docs/CSV_FORMAT.md](docs/CSV_FORMAT.md) | The import/export format (what the AI writes) |
| [docs/AI_PROMPT.md](docs/AI_PROMPT.md) | Copy-paste prompt for ChatGPT / Claude / Gemini |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | How the code is organised |
| [docs/examples/maria-library.csv](docs/examples/maria-library.csv) | The built-in library in CSV form (incl. Ultra-Rest) |

## Build

```bash
brew install xcodegen
cp Config/Local.xcconfig.example Config/Local.xcconfig   # put your Team ID in (branch: main)
make open
```

`make test-core` runs the platform-independent tests (also on Linux). CI builds iOS, watchOS and macOS on every push to `main`; the TestFlight workflow archives and uploads both apps once the repository secrets exist.

Binisoft conventions: bundle IDs live only in `Config/Base.xcconfig`, `project.yml` is the source of truth (the `.xcodeproj` is generated), no secrets in the repo.
