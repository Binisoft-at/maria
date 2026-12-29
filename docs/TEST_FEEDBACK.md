# Test-Feedback

Notizen beim Testen sammeln – mit Bildern – und am Ende alle auf einmal exportieren.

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

## Export

- **Als Text kopieren:** eine Nachricht im Chat-Format (`TestFeedbackReport` in MariaCore, getestet) – direkt in den
  Chat einfügen. Die Bilder sind darin benannt (`01-1.jpg` …).
- **Text und Bilder teilen** (iPhone): Teilen-Blatt mit dem Text und allen Bildern, z. B. in eine Chat-App, per AirDrop
  oder Mail.
- **Als ZIP-Datei** (Teilen auf dem iPhone, Sichern am Mac): `feedback.md` + Bilder unter genau diesen Namen.
- Exportierte Notizen bekommen einen Haken; „Exportierte löschen“ räumt sie weg.

Automatisch an den Chat schickt die App noch nichts: das bräuchte einen Empfänger außerhalb des Geräts (siehe
offene Frage im Bericht) – bis dahin Text kopieren bzw. ZIP teilen.
