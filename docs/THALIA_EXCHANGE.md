# Maria → Thalia und Hera (Binisoft-Austausch, Format v1)

Maria liefert Thalia und Hera Tatsachen über die gemeinsame App Group `group.at.binisoft.shared`. Beide lesen sie auf
demselben Gerät (Thalia ab 1.12.0, Hera von Anfang an) und rechnen daraus Werte. Kein Netz, kein Server, keine
Schemaänderung. Das Format bleibt v1; Thalia behält die Metriken, die nur Hera nutzt, als unbekannt.

## Plan

1. **Format:** `ExchangeFormat.swift` aus Thalia (`Packages/ThaliaCore/Sources/ThaliaCore`, Stand `main` = Heras Kopie
   in `Packages/SerenaCore`) unverändert nach `Packages/MariaCore/Sources/MariaCore/ExchangeFormat.swift` kopieren –
   ersetzen, nie bearbeiten.
2. **Logik im Core** (`MariaExchange.swift`, nur Foundation, unter Linux getestet):
   - `MariaExchange.facts(from:scores:timeZone:)` – aus reinen Werten (`MariaExchangeSession`, `MariaExchangeScore`)
     die Tatsachen je Tag bauen. `facts(from:timeZone:)` bleibt für Aufrufe ohne Werte.
   - `ThaliaExchangeWriter.sync` – Tagesdateien der letzten 62 Tage abgleichen, ältere löschen.
   - `ThaliaExchangeWriter.writeSource` – `source.json` bei Änderung sofort, sonst höchstens einmal am Tag.
3. **App-Schicht** (`App/Sources/Services/ThaliaExchange.swift`, nur iPhone/iPad/Mac, `#if !os(watchOS)`):
   App-Group-Pfad, Mac-Entitlement-Prüfung (`SecTaskCopyValueForEntitlement`), Darwin-Benachrichtigung,
   Auslöser und der Schalter in den Einstellungen. Die Mind- und Soul-Werte kommen von `MindStore.scoresForExchange()`.
4. **Tests** (`Packages/MariaCore/Tests/MariaCoreTests/ExchangeTests.swift`), Testdateien unter
   `Tests/MariaCoreTests/Fixtures/exchange` (Theo, George, Thalia unverändert aus Thalia; Maria eigene: ein Tag ohne
   und ein Tag mit Stimmungen und Werten).
5. Gemeinsamer ElevenLabs-Schlüssel (Heras Auftrag §3, siehe unten).

## Was Maria liefert

| Tatsache | Wann | Felder |
|---|---|---|
| `habit.done` | je abgeschlossener Sitzung (`completed == true`) | `id` `session-<uuid>`, `ref` `kind-<kindRaw>`, `refTitle` deutscher Name der Art, `title` Titel der Sitzung (falls vorhanden), `value` Minuten der Sitzung (1 Nachkommastelle, 125 s = 2,1) mit `unit` `min` – beides nur, wenn mehr als 0 –, `at` Start, `origin` `app` |
| `value` `mood_before` | je Sitzung, wenn eine Stimmung davor gewählt wurde (1…5) | `id` `mood_before-<uuid>`, `metric`/`value` 1 (schwer) … 5 (hell), `ref` wie die Sitzung (`kind-breathing`), `refTitle` Name der Art, `title` „Stimmung davor“, `at` Start, keine `unit` |
| `value` `mood_after` | je Sitzung, wenn eine Stimmung danach gewählt wurde (1…5) | wie oben, `id` `mood_after-<uuid>`, `title` „Stimmung danach“, `at` Ende (Start + Dauer) |
| `value` `mindful_min` | je Tag mit mehr als 0 Minuten | `id` `mindful_min-JJJJ-MM-TT`, `ref`/`metric` `mindful_min`, `refTitle` „Achtsame Minuten“, `value` Minuten (1 Nachkommastelle), `unit` `min` |
| `value` `mind_score` | je Tag, an dem der Mind-Wert bekannt ist | `id` `mind_score-JJJJ-MM-TT`, `ref`/`metric` `mind_score`, `refTitle` „Mind-Wert“, `value` ganze Zahl 0…100, keine `unit`, kein `at` |
| `value` `soul_score` | je Tag, an dem der Soul-Wert bekannt ist | `id` `soul_score-JJJJ-MM-TT`, `ref`/`metric` `soul_score`, `refTitle` „Soul-Wert“, sonst wie `mind_score` |

- Der Tag einer Sitzung ist der Kalendertag ihres Starts (Zeitzone des Geräts); eine Sitzung über Mitternacht zählt
  zum Starttag – auch ihr `mood_after`, dessen `at` dann schon auf den nächsten Tag fällt.
- `mindful_min` zählt alle abgeschlossenen Sitzungen außer den Arten `sleep` (Schlafklänge laufen stundenlang) und
  `routine` (eine Morgenroutine mit Dusche und Zähneputzen ist keine Achtsamkeit am Stück). Die Minuten auf
  `habit.done` stehen dagegen bei jeder Sitzung, auch bei `sleep` und `routine` – Hera filtert nach Art.
- Stimmung 0 heißt „nicht gewählt“ und ergibt keine Tatsache, ebenso Werte außerhalb von 1…5. Notizen gehen nie hinaus;
  `MariaExchangeSession` hat dafür nicht einmal ein Feld. Check-in-Stimmungen (nur auf dem Gerät) gehen nicht hinaus.
- `mind_score`/`soul_score`: nil heißt „zu wenig Daten“ und ergibt keine Tatsache – nie 0. Werte außerhalb von
  0…100 werden begrenzt, ungültige Tage weggelassen. Auch Tage ohne Sitzung bekommen ihre Werte. Kein `at`, damit eine
  Neuberechnung mit derselben Zahl die Datei nicht ändert. Jedes Gerät liefert dieselbe Zahl: `MindStore` legt die
  fertigen Tageswerte (≤ 63 Tage) im iCloud Key-Value Store (`mind.scores`) ab, der Austausch liest nur diese.
- Reihenfolge je Tag: nach `at` (Tatsachen ohne `at` zuerst), dann `id` – also `mind_score-…`, `mindful_min-…`,
  `soul_score-…`, dann die Sitzungen und Stimmungen nach Zeit. Gleiche Eingabe in anderer Reihenfolge = dieselben Bytes.
- Abgebrochene Sitzungen ergeben nichts. Maria liest nichts aus Apple Health (es schreibt nur Achtsamkeitsminuten
  dorthin) – Werte aus Health kommen nie in den Austausch, auch nicht in die Mind- und Soul-Werte.
- Journale, die aus anderen Apps importiert wurden (CSV), sind Einträge in Marias eigenem Speicher und werden
  wie andere Sitzungen geliefert.
- Nie im Austausch: Notizen, Tagebuchtexte, Chats mit dem Coach, die Basis, Gebets- und Affirmationstexte, Namen.
- `source.json` listet jede Art als `{"id":"kind-<kindRaw>","title":…,"kind":"habit"}` – 14 Arten (die zwölf des
  ersten Auftrags, `visualization` „Visualisierung“ und `routine` „Routine“). Die Metriken stehen nicht darin (Hera
  liest die Refs nicht; Thalia braucht sie nicht).

| `kindRaw` | Name |
|---|---|
| meditation | Meditation |
| breathing | Atmung |
| mindfulness | Achtsamkeit |
| body_scan | Body-Scan |
| prayer | Gebet |
| break | Pause |
| anchor | Anker |
| sleep | Schlaf |
| focus | Fokus |
| movement | Bewegung |
| timer | Timer |
| visualization | Visualisierung |
| routine | Routine |
| custom | Eigene Übung |

Beispiel (2026-11-21, Testdatei `Maria/exchange/days/2026-11-21.json`): Atmung 5,5 min mit Stimmung 2 → 4,
Meditation 23:50 für 30 min nur mit Stimmung danach, Mind 72, Soul 64.

```json
{"v":1,"source":"maria","day":"2026-11-21","generatedAt":"2026-11-22T22:30:00+01:00","facts":[
 {"id":"mind_score-2026-11-21","kind":"value","metric":"mind_score","value":72,"ref":"mind_score","refTitle":"Mind-Wert","origin":"app"},
 {"id":"mindful_min-2026-11-21","kind":"value","metric":"mindful_min","value":35.5,"unit":"min","ref":"mindful_min","refTitle":"Achtsame Minuten","origin":"app"},
 {"id":"soul_score-2026-11-21","kind":"value","metric":"soul_score","value":64,"ref":"soul_score","refTitle":"Soul-Wert","origin":"app"},
 {"id":"mood_before-0F3A0000-0000-4000-8000-000000000001","kind":"value","metric":"mood_before","value":2,"ref":"kind-breathing","refTitle":"Atmung","title":"Stimmung davor","at":"2026-11-21T12:45:00+01:00","origin":"app"},
 {"id":"session-0F3A0000-0000-4000-8000-000000000001","kind":"habit.done","ref":"kind-breathing","refTitle":"Atmung","title":"Vier-Sieben-Acht","value":5.5,"unit":"min","at":"2026-11-21T12:45:00+01:00","origin":"app"},
 {"id":"mood_after-0F3A0000-0000-4000-8000-000000000001","kind":"value","metric":"mood_after","value":4,"ref":"kind-breathing","refTitle":"Atmung","title":"Stimmung danach","at":"2026-11-21T12:50:30+01:00","origin":"app"},
 {"id":"session-0F3A0000-0000-4000-8000-000000000002","kind":"habit.done","ref":"kind-meditation","refTitle":"Meditation","title":"Abendstille","value":30,"unit":"min","at":"2026-11-21T23:50:00+01:00","origin":"app"},
 {"id":"mood_after-0F3A0000-0000-4000-8000-000000000002","kind":"value","metric":"mood_after","value":5,"ref":"kind-meditation","refTitle":"Meditation","title":"Stimmung danach","at":"2026-11-22T00:20:00+01:00","origin":"app"}]}
```

## Wann geschrieben wird

Entprellt, abseits des Main-Threads, Fehler nur ins Log:

- 10 s nach jedem Speichern (`ModelContext.didSave` – ein ganzes Sitzungsende mit Stimmung und Notiz ergibt einen
  Schreibvorgang) und nach jedem Speichern im Mind-Bereich (Tagebuch, Wochen-Check, Basis, neue Werte: `MindStore` ruft
  `ThaliaSync.shared.schedule(after: ThaliaSync.saveDelay)`),
- 2 s nach dem eigenen CloudKit-Import (`NSPersistentCloudKitContainer.eventChangedNotification`, `.import`, `endDate`),
- 2 s nach dem Wechsel in den Vordergrund und beim Tageswechsel (`.NSCalendarDayChanged`),
- 2 s nach einer Änderung im iCloud Key-Value Store (der Schalter oder die Mind- und Soul-Werte eines anderen Geräts).

Jedes Mal werden die letzten 62 Tage aus dem synchronisierten Speicher gebaut; nur geänderte Tage werden
geschrieben (Vergleich ohne `generatedAt`). Danach einmal `at.binisoft.exchange.changed`.

Nie geschrieben wird:

- auf der Apple Watch,
- in Screenshot-/Demo-Läufen (`-MariaScreenshot`, `-MariaDemoData`) und in SwiftUI-Vorschauen,
- wenn der Speicher nicht der iCloud-Speicher ist (lokaler Notfall- oder In-Memory-Speicher),
- solange der Speicher nach einer Neuinstallation noch leer ist und kein iCloud-Import kam (sonst würden
  Thalias Tage kurz geleert) – dann auch keine Mind- und Soul-Werte,
- am Mac ohne App-Group-Entitlement, auf iPhone/iPad ohne App Group.

## Einstellungen

Einstellungen → Daten & Verbindungen: „Mit Thalia und Hera teilen“ (früher „An Thalia liefern“, Standard an), „Zuletzt geschrieben:
…“ und der Hinweis „Das geht hinaus: jede Sitzung mit Titel und Minuten, deine Stimmung davor und danach, wenn du eine
gewählt hast, und die täglichen Mind- und Soul-Werte. Nie deine Notizen, Tagebuchtexte oder Chats. Thalia und Hera
übernehmen es, sobald du sie auf diesem Gerät öffnest.“ Der Schalter liegt weiter im iCloud Key-Value Store
(`thalia.deliver`, Entitlement `com.apple.developer.ubiquity-kvstore-identifier`), damit jedes Gerät dasselbe schreibt.
Aus = alle vorhandenen Tagesdateien werden mit `"facts":[]` neu geschrieben.

## Gemeinsamer ElevenLabs-Schlüssel

Heras Auftrag §3: Der ElevenLabs-Schlüssel gilt für alle Binisoft-Apps (`App/Sources/Services/Keychain.swift`,
`VoiceService`).

- Ort: generisches Passwort, Service `at.binisoft.shared`, Account `elevenlabs.apiKey`, Access Group = Info.plist
  `SharedKeychainGroup` (= `$(SHARED_KEYCHAIN_GROUP)`, also `TEAMID.at.binisoft.shared`), synchronisiert über den
  iCloud-Schlüsselbund, `kSecAttrAccessibleAfterFirstUnlock`, am Mac `kSecUseDataProtectionKeychain`.
- Lesen: erst der gemeinsame Eintrag, dann der alte (Service `at.binisoft.maria`, derselbe Account). Gibt es nur den
  alten, wird er einmal je Start in den gemeinsamen geschrieben; der alte wird erst gelöscht, wenn der neue wieder
  gelesen werden kann.
- Speichern schreibt den gemeinsamen Eintrag (und löscht danach den alten); Entfernen löscht beide – auch für die
  anderen Apps. Kommt Maria in den Vordergrund, wird nachgesehen, ob eine andere App den Schlüssel gesetzt oder
  entfernt hat.
- Ohne Gruppe (Schlüssel fehlt, leer, „$(“, ohne Team-Präfix wie im unsignierten Build) bleibt alles wie vorher.
- Einstellungen → Stimme: „Deine anderen Binisoft-Apps nutzen denselben Schlüssel. Entfernst du ihn hier, fehlt er
  auch dort.“ Der Schlüssel wird nie geloggt oder angezeigt (nur die letzten vier Zeichen).
- Die Watch bekommt den Schlüssel nie; sie spielt die Sätze, die das iPhone erzeugt hat.
- Hinweis: Ein Gerät mit einer älteren Maria-Version liest nur den alten Eintrag. Sobald eine neue Version ihn
  verschoben hat, fehlt er dort bis zum Update.

## Voraussetzungen

- App Group `group.at.binisoft.shared` an der App ID `at.binisoft.maria` (iPhone/iPad und Mac – dieselbe ID).
  Die Watch (`at.binisoft.maria.watchkitapp`) braucht sie für den Austausch nicht.
- iCloud ist an der App ID schon aktiv (CloudKit); der Key-Value Store gehört zur selben Fähigkeit.
- Keychain-Gruppe `$(SHARED_KEYCHAIN_GROUP)` in den Entitlements (iOS und macOS, schon vorhanden) und der Info.plist-Schlüssel
  `SharedKeychainGroup`.

## Order for Hera

Maria now delivers what Hera's Maria order asked for, and two day figures more. Paste this into a Hera session.

````markdown
# Order: Hera reads Maria's Mind and Soul numbers, minutes and moods per session (Binisoft exchange, format v1)

Maria now delivers what Hera's Maria order asked for – minutes on every `habit.done`, `mood_before`/`mood_after` per session –
and two day figures, `mind_score` and `soul_score`. The format stays v1; Thalia keeps the new metrics as unknown. Work by the
handbook: logic in HeraCore with tests, texts in HeraGuide, docs/ALGORITHMS.md and docs/SISTER-APPS.md, version up, TestFlight,
short report.

## 0. What Maria sends (all `origin` "app", nothing from Apple Health, no text of the person)
- `habit.done` per completed session: `id` `session-<uuid>`, `ref` `kind-<kind>`, `at` = start, now with `value` = minutes
  (1 decimal) and `unit` "min" when the session lasted more than 0 min. Also for `kind-sleep` and `kind-routine` – leave
  those two out of calm minutes, as `mindful_min` does.
- `mood_before` / `mood_after` (kind "value"): 1 heavy … 5 bright, only when the person chose one. `id` `<metric>-<session uuid>`,
  `ref` = the session's ref, `at` = start / end. A session that ends after midnight stays in its start day's file, so its
  `mood_after` can carry the next day's time. The uuid is upper case in Maria; compare ids case-insensitively.
- `mind_score` / `soul_score` (kind "value"): whole numbers 0…100, one per day, `id` `<metric>-<day>`, no `unit`, no `at`.
  Missing means "not enough data" – never 0.
  - What they mean: Maria's own estimate for that day, worked out on the device from the 7 days that end on it. **Mind** =
    mood, calm, energy, practice and goals (check-ins, moods around sessions, mindful minutes against the daily goal, the
    morning routine, the person's goals, the weekly self-check). **Soul** = meaning, connection, gratitude, values and
    stillness (journal ratings and entries as counts, gratitude and heart practices, the weekly self-check). No journal or
    chat text goes in or out; nothing from Apple Health.
  - Not a diagnosis and not a measurement: a self-reported trend. Every device delivers the same number (synced in Maria);
    the last few days can still change while the person adds data.

```json
{"v":1,"source":"maria","day":"2026-11-21","generatedAt":"2026-11-22T22:30:00+01:00","facts":[
 {"id":"mind_score-2026-11-21","kind":"value","metric":"mind_score","value":72,"ref":"mind_score","refTitle":"Mind-Wert","origin":"app"},
 {"id":"mindful_min-2026-11-21","kind":"value","metric":"mindful_min","value":35.5,"unit":"min","ref":"mindful_min","refTitle":"Achtsame Minuten","origin":"app"},
 {"id":"soul_score-2026-11-21","kind":"value","metric":"soul_score","value":64,"ref":"soul_score","refTitle":"Soul-Wert","origin":"app"},
 {"id":"mood_before-0F3A0000-0000-4000-8000-000000000001","kind":"value","metric":"mood_before","value":2,"ref":"kind-breathing","refTitle":"Atmung","title":"Stimmung davor","at":"2026-11-21T12:45:00+01:00","origin":"app"},
 {"id":"session-0F3A0000-0000-4000-8000-000000000001","kind":"habit.done","ref":"kind-breathing","refTitle":"Atmung","title":"Vier-Sieben-Acht","value":5.5,"unit":"min","at":"2026-11-21T12:45:00+01:00","origin":"app"},
 {"id":"mood_after-0F3A0000-0000-4000-8000-000000000001","kind":"value","metric":"mood_after","value":4,"ref":"kind-breathing","refTitle":"Atmung","title":"Stimmung danach","at":"2026-11-21T12:50:30+01:00","origin":"app"},
 {"id":"session-0F3A0000-0000-4000-8000-000000000002","kind":"habit.done","ref":"kind-meditation","refTitle":"Meditation","title":"Abendstille","value":30,"unit":"min","at":"2026-11-21T23:50:00+01:00","origin":"app"},
 {"id":"mood_after-0F3A0000-0000-4000-8000-000000000002","kind":"value","metric":"mood_after","value":5,"ref":"kind-meditation","refTitle":"Meditation","title":"Stimmung danach","at":"2026-11-22T00:20:00+01:00","origin":"app"}]}
```

## 1. Reading (`AppFacts`)
- `Calm` gets `minutes: Double?` (`value` when `unit` == "min"), `moodBefore`/`moodAfter: Double?`, joined by record id:
  `mood_before-<uuid>`/`mood_after-<uuid>` belong to `session-<uuid>` (case-insensitive). A mood without its session is dropped;
  values outside 1…5 are dropped. Two sessions on one day keep their own moods and minutes (no longer one value in `extra`).
- `mindScore: Double?`, `soulScore: Double?` from `(.maria, "mind_score")`/`(.maria, "soul_score")`, the day's value,
  outside 0…100 or not a number dropped. Not in `extra` any more. A missing score is never 0 (`AppCoverage.isZeroKnown` must
  not apply).

## 2. Showing
- `MetricID.mindScore`, `.soulScore` in group `.mind` (`.number(decimals: 0)`, `.latest`, `.higherIsBetter`, 0...100); guides in
  MetricGuides+Mind.swift with the meaning above ("Maria's own estimate from the last 7 days – no diagnosis"); `AppsBoard.metrics`
  `.maria: [.mindfulMinutes, .mindScore, .soulScore]`; `SiblingApp.maria.gives` adds "Mind and Soul numbers / Mind- und
  Soul-Werte".
- `DayRun.others`: `result[.mindScore] = facts?.mindScore`, the same for soul.
- `calmMinutes` per kind from `Calm.minutes` (sleep and routine left out) instead of only on one-kind days.
- SetupGuide "maria": Maria's switch is now called "Share with Thalia and Hera" / "Mit Thalia und Hera teilen" (Settings →
  Data & connections, on by default, key `thalia.deliver` unchanged).

## 3. Not in Hera's scores
Stress, Energy, Recovery and Sleep stay as they are. ALGORITHMS "Not included, and why": Maria's numbers are the person's own
judgement, not a measurement. `.mood` stays Apple Health + Hera's check-in (Maria may also write State of Mind to Health:
never count twice). The session moods may show next to a session, never as the day's mood.

## Tests
A Maria file with mind_score 72 gives 72; 140, -1 or "nan" give nil; a missing score stays nil, never 0; `origin` "health"
ignored; two sessions keep their own moods and minutes; a mood without its session is dropped; a `mood_after` with the next
day's time stays on the file's day; `mindful_min` and all old results unchanged.

## Rules
Numbers only – Maria sends no text of the person. No CloudKit schema change. Public repo: neutral examples.

## Report
Version and build, where both numbers show.
````

### Note for Thalia

In Hera's order "Thalia knows Hera" (`docs/SISTER-APPS.md` in Hera), the `extended` list already has `mood_before` and
`mood_after`; add `mind_score` and `soul_score` to it, so Thalia doesn't list Maria's two day figures as unknown.
