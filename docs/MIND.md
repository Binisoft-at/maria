# Mind & Soul – developer note

The Mind module has three parts: a **Mind and Soul score**, a **writing journal** with a per-part privacy choice,
and **Maria as an AI coach** in a chat. iPhone and Mac only – nothing of it runs on the watch or in widgets.

## Where things live

| Part | Code |
|---|---|
| Data types (score inputs/results, journal, profile, weekly check, coach snapshot, proposals) | `Packages/MariaCore/Sources/MariaCore/MindModels.swift` |
| Score engine | `MindScoreEngine.swift` (MariaCore, Linux-tested) |
| Journal prompts, file encoding, day signals | `MindJournalBook.swift` (MariaCore) |
| Safety check, help numbers, privacy filter | `MindSafety.swift` (MariaCore) |
| Coach system prompt, context lines, tools | `MindCoach.swift` (MariaCore) |
| Store, signals from the app's data, demo data | `App/Sources/Mind/MindStore.swift`, `MindSignals.swift`, `MindDemo.swift` |
| Screens (Mind tab, score, journal, editor, weekly check, base & goals, settings, Today card) | `App/Sources/Mind/` |
| Chat, consent texts, "what Claude gets" log, key import | `App/Sources/Coach/` |
| AI client (key, consent, models, streaming, tools, usage) | `Vendor/BinisoftKit` (copied from the Binisoft handbook kit, never edited here) |
| Delivery to Hera/Thalia | `MariaExchange.swift` (MariaCore), `App/Sources/Services/ThaliaExchange.swift`, `docs/THALIA_EXCHANGE.md` |

## Storage – device only, no schema change

Journal, profile ("base", goals, memory notes, coach style), weekly checks and the chat are JSON files in
`Application Support/Mind/` (`journal.json`, `profile.json`, `weekly.json`, `coach-chat.json`; screenshot runs use
`Mind-Screenshots/`). They are not SwiftData models, so the CloudKit schema does not change and nothing of it syncs
through iCloud. iPhone and Mac keep their own journal and chat; Settings → Mind & journal exports everything as one
JSON file and deletes everything.

Only the daily score numbers are shared between devices (iCloud key-value store `mind.scores`, per day the value
with the higher data coverage wins) so every device delivers the same number to Hera.

## Delivery to Hera and Thalia

Behind the existing exchange switch ("Share with Thalia and Hera", iCloud KVS `thalia.deliver`):

- `<group.at.binisoft.shared>/Maria/hera/score.json` – the score file agreed with Hera (`HeraScoreFile` in
  MariaCore): per day and kind (`mind`, `soul`) the value 0–100, the parts with data (id, value, weight in percent,
  short English/German names), a confidence from the data coverage and, on the newest day only, one tip with a
  `maria://` link. Last 62 days, at most 128 KB, written only while `<group>/Hera/` exists, otherwise removed; atomic,
  file protection until first unlock, excluded from backup; then the Darwin notification
  `at.binisoft.maria.hera.changed`. Never journal text, chat, notes or Health values.
- The exchange day files carry `mind_score` / `soul_score` value facts for Thalia (`docs/THALIA_EXCHANGE.md`).

## Score

`MindScoreEngine` looks at the 7 days that end on a day. Missing parts are left out and the weights of the rest are
renormalised; without enough data (coverage below 0.3 or no self-report) the score is "not enough data yet", never 0.

- **Mind**: mood (check-ins, mood after sessions, journal mood), calm (check-in states), practice (minutes against
  the daily goal), mood lift from sessions, morning routine on planned days, goals, weekly check (calm, energy,
  focus).
- **Soul**: meaning (weekly check, journal rating), connection, gratitude (weekly check, gratitude prompts), values,
  stillness and heart practices. Prayers count only when the person does them; nothing is lost for people who don't.

Apple Health values (heart rate) are never part of the score. The screens say what it is: an estimate from what the
person records in Maria, not a diagnosis.

## Journal and privacy

An entry has parts – free writing or an answer to a question (`MindPrompts`, no spiritual prompts). After saving,
the editor asks per part whether Maria may read it; every part starts private, and an undecided part counts as
private. Only shared parts ever reach the coach's tools. Private parts still count towards the score on the device
(the score leaves the device only as two numbers).

## Coach

- The person adds their own Anthropic API key (or takes it over from another Binisoft app) and gives consent
  (`CoachConsent`, raise `CoachConsent.version` when the app starts sending something new). Without both, the chat
  shows the setup.
- The system prompt is fixed and byte-stable (`MindCoachPrompt.system`); dates, the coach style, a short brief of
  numbers and notes about proposal cards go into context lines of the user turn.
- Read tools: scores, check-ins, practice, routines (prayer counts only when chosen), shared journal parts, profile
  (base only when allowed), weekly checks, practices to propose. Proposal tools create cards; the person starts,
  adds or saves – the AI never changes anything itself.
- Before sending: `SafetyCheck` answers emergency, crisis and medication questions with fixed text and help numbers
  (nothing is sent); `PrivacyFilter` removes e-mail addresses, keys, IBANs and phone numbers from everything that
  goes out. Settings → Maria coach → "What Claude gets" shows what was sent since the app started.
- Data protection facts for the person: what is sent goes to Anthropic (USA); Anthropic does not train on it; by
  default conversations are not kept, some models keep them up to 30 days and flagged content can be kept longer; the
  person pays Anthropic per answer.

## Screenshots

`45-mind`, `46-mind-score`, `47-mind-soul`, `48-mind-journal`, `49-mind-write`, `50-mind-privacy`, `51-mind-weekly`,
`52-mind-profile`, `53-coach`, `54-coach-setup`, `55-mind-empty` (cases in `App/Sources/Root/ScreenshotMode.swift`,
demo data in `App/Sources/Mind/MindDemo.swift`). Screenshot runs never touch the network or the keychain.
