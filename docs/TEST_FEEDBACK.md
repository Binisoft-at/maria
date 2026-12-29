# Test-Feedback

Notizen beim Testen sammeln – mit Bildern – und am Ende alle auf einmal senden oder exportieren.

## Wo

- **iPhone/iPad:** ein kleiner Knopf (Marienkäfer) schwebt über jedem Bildschirm, auch über der Routine, dem Player
  und Sheets (eigenes kleines Fenster, `App/Sources/Feedback/TestFeedbackBubble.swift`).
  - Antippen: nimmt ein Bild des Bildschirms auf und öffnet die Notiz damit.
  - Gedrückt halten: „Notiz zu diesem Bildschirm“, „Liste öffnen“ oder „Knopf ausblenden“.
  - Ziehen: an den linken oder rechten Rand.
  - Die rote Zahl zeigt, wie viele Notizen noch nicht exportiert sind.
- **Mac:** Hilfe › Test-Feedback … (⌥⌘F). Ein eigenes Fenster neben der App; das Hauptfenster kommt als Bild mit, und
  „Fenster“ nimmt es erneut auf.
- **Überall:** Einstellungen › Über › Test-Feedback … und der Schalter „Feedback-Knopf auf jedem Bildschirm“.
- In TestFlight- und Debug-Builds ist der Knopf an, im App-Store-Build aus (einschaltbar). In Screenshot-Läufen nie.

## Notizen

- Text plus Bilder: das automatische Bildschirmbild, Bilder aus Fotos (z. B. Watch-Screenshots) bzw. Dateien am Mac.
- „Hinzufügen“ legt die Notiz in die Liste; „Fertig“ behält eine Notiz mit Text, ein Bild allein wird verworfen.
- Jede Notiz merkt sich Zeit, Build und was offen war („Routine · Plank“).
- Nur auf dem Gerät: `Application Support/TestFeedback` (JSON + JPEG, max. 1600 px). Kein SwiftData, kein iCloud,
  nichts auf der Watch.

## Senden ans Test-Postfach

„Ans Test-Postfach senden“ (Knopf unter der Liste, auch im Export-Menü) schickt alle neuen Notizen samt Bildern in
ein **privates** GitHub-Repository (`MARIA_FEEDBACK_REPO` in `Config/Base.xcconfig`, `App/Sources/Feedback/TestFeedbackInbox.swift`):

- Ein Senden = ein Commit auf dem Zweig `inbox`: `inbox/<Datum-Zeit>-<Gerät>-<4 Zeichen>/feedback.md` + `01-1.jpg` …
  (genau wie die ZIP-Datei).
- Danach derselbe Text als Kommentar im offenen Pull Request `inbox → main` dieses Repositorys. Die Entwicklungs-Session
  folgt diesem Pull Request – der Kommentar kommt dort als Nachricht an, als wäre er im Chat getippt. Folgt gerade
  keine Session, liegt alles im Repository, bis jemand „Feedback“ sagt.
- Gesendete Notizen bekommen den Haken. Sind alle schon draußen, sendet der Knopf alle noch einmal.
- Kein Netz, abgelaufener Schlüssel: Meldung, die Notizen bleiben auf dem Gerät.

Einrichtung (einmal):
1. Privates Repository `Binisoft-at/maria-feedback` mit Zweig `main` (README), Zweig `inbox` und offenem Pull Request
   `inbox → main` („Test-Feedback-Postfach“, nie mergen).
2. Fein abgestufter GitHub-Token (Fine-grained PAT) nur für dieses Repository: *Contents* Lesen/Schreiben,
   *Pull requests* Lesen/Schreiben.
3. Den Token als Repository-Secret `FEEDBACK_GITHUB_TOKEN` in `Binisoft-at/maria` speichern. Der nächste
   TestFlight-Build hat ihn (`scripts/ci/testflight.sh` schreibt ihn als Hex in das git-ignorierte
   `Config/Feedback.xcconfig`, nie auf die Kommandozeile – die Logs werden als Artefakt hochgeladen).

Ohne Secret (Debug, CI, Screenshots) gibt es den Knopf nicht. Der Token steckt im TestFlight-Build und könnte aus ihm
gelesen werden – er darf nur dieses eine Postfach. **Vor einem App-Store-Release das Secret löschen** (oder den Token
widerrufen); die App bietet das Senden ohnehin nur in TestFlight- und Debug-Builds an.

## Export

- **Als Text kopieren:** eine Nachricht im Chat-Format (`TestFeedbackReport` in MariaCore, getestet) – direkt in den
  Chat einfügen. Die Bilder sind darin benannt (`01-1.jpg` …).
- **Text und Bilder teilen** (iPhone): Teilen-Blatt mit dem Text und allen Bildern, z. B. in eine Chat-App, per AirDrop
  oder Mail.
- **Als ZIP-Datei** (Teilen auf dem iPhone, Sichern am Mac): `feedback.md` + Bilder unter genau diesen Namen.
- Exportierte Notizen bekommen einen Haken; „Exportierte löschen“ räumt sie weg.

Senden und Export schließen sich nicht aus: ohne Netz oder in einem Build ohne Postfach bleibt „Als Text kopieren“.
