# Maria → Thalia (Binisoft-Austausch, Format v1)

Maria liefert Thalia Tatsachen über die gemeinsame App Group `group.at.binisoft.shared`. Thalia liest sie auf
demselben Gerät (ab Thalia 1.12.0) und rechnet daraus Werte. Kein Netz, kein Server, keine Schemaänderung.

## Plan

1. **Format:** `ExchangeFormat.swift` aus Thalia (`Packages/ThaliaCore/Sources/ThaliaCore`) unverändert nach
   `Packages/MariaCore/Sources/MariaCore/ExchangeFormat.swift` kopieren.
2. **Logik im Core** (`MariaExchange.swift`, nur Foundation, unter Linux getestet):
   - `MariaExchange.facts(from:)` – aus reinen Werten (`MariaExchangeSession`) die Tatsachen je Tag bauen.
   - `ThaliaExchangeWriter.sync` – Tagesdateien der letzten 62 Tage abgleichen, ältere löschen.
   - `ThaliaExchangeWriter.writeSource` – `source.json` bei Änderung sofort, sonst höchstens einmal am Tag.
3. **App-Schicht** (`App/Sources/Services/ThaliaExchange.swift`, nur iPhone/iPad/Mac, `#if !os(watchOS)`):
   App-Group-Pfad, Mac-Entitlement-Prüfung (`SecTaskCopyValueForEntitlement`), Darwin-Benachrichtigung,
   Auslöser und der Schalter in den Einstellungen.
4. **Tests** (`Packages/MariaCore/Tests/MariaCoreTests/ExchangeTests.swift`) nach §10, Testdateien unter
   `Tests/MariaCoreTests/Fixtures/exchange` (Theo, George, Thalia unverändert aus Thalia; Maria neu).
5. Version 1.1.0, Bericht.

## Was Maria liefert

| Tatsache | Wann | Felder |
|---|---|---|
| `habit.done` | je abgeschlossener Sitzung (`completed == true`) | `id` `session-<uuid>`, `ref` `kind-<kindRaw>`, `refTitle` deutscher Name der Art, `title` Titel der Sitzung (falls vorhanden), `at` Start, `origin` `app` |
| `value` | je Tag mit mehr als 0 Minuten | `id` `mindful_min-JJJJ-MM-TT`, `ref`/`metric` `mindful_min`, `refTitle` „Achtsame Minuten“, `value` Minuten (1 Nachkommastelle), `unit` `min` |

- Der Tag ist der Kalendertag des Starts (Zeitzone des Geräts); eine Sitzung über Mitternacht zählt zum Starttag.
- `mindful_min` zählt alle abgeschlossenen Sitzungen außer der Art `sleep` (Schlafklänge laufen stundenlang).
- Abgebrochene Sitzungen ergeben nichts. Maria liest nichts aus Apple Health (es schreibt nur Achtsamkeitsminuten
  dorthin) – Werte aus Health kommen nie in den Austausch.
- Journale, die aus anderen Apps importiert wurden (CSV), sind Einträge in Marias eigenem Speicher und werden
  wie andere Sitzungen geliefert.
- `source.json` listet jede Art als `{"id":"kind-<kindRaw>","title":…,"kind":"habit"}` – 13 Arten (die zwölf des
  Auftrags und `visualization` „Visualisierung“, die Maria inzwischen hat).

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
| custom | Eigene Übung |

## Wann geschrieben wird

Entprellt (2 s), abseits des Main-Threads, Fehler nur ins Log:

- nach jedem Speichern (`ModelContext.didSave`),
- nach dem eigenen CloudKit-Import (`NSPersistentCloudKitContainer.eventChangedNotification`, `.import`, `endDate`),
- beim Wechsel in den Vordergrund, beim Tageswechsel (`.NSCalendarDayChanged`),
- wenn der Schalter sich ändert (auch auf einem anderen Gerät).

Jedes Mal werden die letzten 62 Tage aus dem synchronisierten Speicher gebaut; nur geänderte Tage werden
geschrieben (Vergleich ohne `generatedAt`). Danach einmal `at.binisoft.exchange.changed`.

Nie geschrieben wird:

- auf der Apple Watch,
- in Screenshot-/Demo-Läufen (`-MariaScreenshot`, `-MariaDemoData`) und in SwiftUI-Vorschauen,
- wenn der Speicher nicht der iCloud-Speicher ist (lokaler Notfall- oder In-Memory-Speicher),
- solange der Speicher nach einer Neuinstallation noch leer ist und kein iCloud-Import kam (sonst würden
  Thalias Tage kurz geleert),
- am Mac ohne App-Group-Entitlement, auf iPhone/iPad ohne App Group.

## Einstellungen

Einstellungen → Thalia: „An Thalia liefern“ (Standard an), „Zuletzt geschrieben: …“ und der Hinweis
„Thalia übernimmt die Werte, sobald Thalia auf diesem Gerät geöffnet wird.“ Der Schalter liegt im iCloud
Key-Value Store (`thalia.deliver`, Entitlement `com.apple.developer.ubiquity-kvstore-identifier`), damit jedes
Gerät dasselbe schreibt. Aus = alle vorhandenen Tagesdateien werden mit `"facts":[]` neu geschrieben.

## Voraussetzungen

- App Group `group.at.binisoft.shared` an der App ID `at.binisoft.maria` (iPhone/iPad und Mac – dieselbe ID).
  Die Watch (`at.binisoft.maria.watchkitapp`) braucht sie für den Austausch nicht.
- iCloud ist an der App ID schon aktiv (CloudKit); der Key-Value Store gehört zur selben Fähigkeit.
