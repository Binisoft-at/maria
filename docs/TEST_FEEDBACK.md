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

Alle Binisoft-Apps senden ihre Testnotizen in **ein** privates Repository, `Binisoft-at/test-notes`. Die Regeln
(Version 1) stehen in dessen README; Maria setzt sie in `App/Sources/Feedback/TestFeedbackInbox.swift` um:

- **Verbinden, einmal für alle Apps:** In der Liste „Test-Postfach“ einen fein abgestuften GitHub-Token eingeben (nur
  für dieses Repository, *Contents* und *Pull requests* mit Lesen und Schreiben). Die App fragt GitHub, ob das
  Repository privat ist, und legt Repository + Token als **einen** Eintrag in den gemeinsamen Schlüsselbund
  (Dienst `at.binisoft.test-notes`, Konto `github`, synchronisiert über iCloud). Hat eine andere Binisoft-App schon
  verbunden, ist Maria sofort verbunden. „Test-Postfach trennen“ trennt alle Apps – die App sagt das vorher.
- **Senden:** „Ans Test-Postfach senden“ (unter der Liste, auch im Export-Menü) schickt alle neuen Notizen. Vorher
  fragt die App GitHub, ob das Repository privat ist – sonst geht nichts raus.
- Ein Senden = ein Commit auf dem Zweig `inbox-maria` (legt die App bei Bedarf von `main` an):
  `maria/<yyyy-MM-dd-HHmmss>/notes.md`, die Bilder (`01-1.jpg` …, so benannt wie im Text) und `log.txt`.
- Danach ein Kommentar im offenen Pull Request `inbox-maria → main`: erste Zeile
  `<!-- binisoft-test-notes v1 app=maria -->`, dann der Text (max. 60 000 Zeichen, nach jedem „@“ ein unsichtbares
  Zeichen) und der Ordner. Die Entwicklungs-Session folgt diesem Pull Request – der Kommentar kommt dort als
  Nachricht an. Gibt es den Pull Request (noch) nicht, ist der Commit allein die Sendung.
- `log.txt` enthält nur Zahlen und Statuscodes (Build, Gerät, Anzahl Notizen/Bilder, die letzten Sendungen mit
  „sent“/„failed 401/403“ …) – nie einen Text, einen Wert oder den Token.
- Gesendete Notizen bekommen den Haken. Sind alle schon draußen, sendet der Knopf alle noch einmal.
- Kein Netz, abgelehnter Token: Meldung, die Notizen bleiben auf dem Gerät.
- Kein Token im Build und keiner im Repository: er liegt nur im Schlüsselbund des Besitzers.

## Export

- **Als Text kopieren:** eine Nachricht im Chat-Format (`TestFeedbackReport` in MariaCore, getestet) – direkt in den
  Chat einfügen. Die Bilder sind darin benannt (`01-1.jpg` …).
- **Text und Bilder teilen** (iPhone): Teilen-Blatt mit dem Text und allen Bildern, z. B. in eine Chat-App, per AirDrop
  oder Mail.
- **Als ZIP-Datei** (Teilen auf dem iPhone, Sichern am Mac): `feedback.md` + Bilder unter genau diesen Namen.
- Exportierte Notizen bekommen einen Haken; „Exportierte löschen“ räumt sie weg.

Senden und Export schließen sich nicht aus: ohne Netz oder in einem Build ohne Postfach bleibt „Als Text kopieren“.
