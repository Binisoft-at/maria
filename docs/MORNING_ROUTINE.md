# Morgenroutine

Eine eigene Ablaufform neben den Übungen: Schritte nacheinander, mit schnellen Aktionen (Start, Pause, Erledigt,
Überspringen, Beenden) auf iPhone, Mac und vor allem der Apple Watch. Am Ende kommen harte Fakten (Dauer, Serie,
Rekorde, Puls) und weiche Fakten: was im Körper und im Kopf wahrscheinlich passiert ist, mit deinen Zahlen und den
Studien dazu.

## Standard-Ablauf

| Schritt | Art | Standard |
|---|---|---|
| Wasser | Abhaken | Start → Erledigt |
| Kalt duschen | Timer | 2 Min. (schnell: 1 / 2 Min.), Zeit alle 30 s angesagt, endet von selbst, Watch-Wassersperre |
| Zähne putzen | Abhaken | Start → Erledigt |
| Plank | Challenge | 5 Min.; läuft über das Ziel weiter (mit Feuer), die echte Zeit zählt |
| Atmung | Wim Hof | 3 Runden × 30 Atemzüge, Tempo einstellbar, Luft anhalten bis „Atmen“, 15 s Erholungsatemzug |
| Gebet | Gebet | Vorlesen / Nur Text / Nur Klänge; gelernte Teile nur noch mit Klang |
| Morgen-Incantations | Audio | eigene Aufnahmen und/oder Affirmationen (eine je Zeile) über Musik |

Jeder Schritt lässt sich ausschalten, umbenennen, verschieben und einstellen; neue Schritte kommen aus denselben sechs
Arten (Abhaken, Timer, Challenge, Wim-Hof-Atmung, Gebet, Audio & Affirmationen).

## Ablauf-Bildschirm (iPhone und Mac)

- **Die Uhr in der Mitte, so groß wie die Breite es zulässt** (`SessionHeroDigits`): schwere, runde Ziffern mit
  Farbverlauf und Schatten. Darüber der Schritt mit Zustand (Bereit · Zurück dabei · Läuft · Pausiert · Erledigt),
  darunter genau eine Hauptaktion.
- **Keine Kreise, Ringe oder Orbs in der Mitte.** Alle Bewegung sitzt im Leuchten am Bildschirmrand
  (`MariaEdgeGlow` in `Shared/Theme/VividPalette.swift`), und **dieser Rahmen ist die Uhr des Schritts** – auf
  iPhone, Mac und Watch gleich (`RoutineTimeRing` in MariaCore, getestet; iPhone/Mac: `RoutineRunModel.timeMeasure`,
  Watch: `WatchRoutineModel.timeMeasure`, gezeichnet in `Watch/Sources/WatchRoutineStage.swift`):
  - Er füllt sich ab 12 Uhr im Uhrzeigersinn; was noch kommt, bleibt schwach. Die Farben stehen still – wie weit das
    Licht ist, ist die Zeit.
  - Voll beim **Soll**: Ziel von Timer, Kaltdusche, Plank – weiße Kerbe bei 12 Uhr, danach läuft innen eine zweite
    Runde in Weißgold, der Rekord ist ein goldener Punkt, bis du ihn überholst.
  - Voll bei der **erwarteten Zeit**: Median deiner letzten 7 Läufe dieses Schritts auf dem Gerät, sonst die
    Schätzung. Gebet und Incantations Teil für Teil nach ihrer Länge – der Rahmen springt mit, wenn du früher
    weitergehst, und wartet am Ende des Teils. Darüber bleibt er einfach voll (keine Frist).
  - Wim Hof: jede Atemrunde und die Erholung füllen den Rahmen; das Luftanhalten hat kein Soll und daher keinen Ring.
  - Dazu atmet das Leuchten bei Wim Hof mit (ein = nach innen, aus = zurück), flackert in den letzten 10 Sekunden
    einmal pro Sekunde und leuchtet bei „erledigt“ auf. Vor dem Start und in der Pause leuchtet der Rahmen ruhig. Mit
    „Bewegung reduzieren“ steht alles still und zeigt die Zeit trotzdem.
- **Farbwelten je Schritt** (`VividPalette`): Kälte eisig Cyan → Blau → Violett, Plank Feuer Orange → Magenta → Gold,
  Atmung Türkis → Grün → Limette, Gebet Morgenrot → Bernstein → Lavendel, Abhaken Minze → Himmelblau; dahinter ein
  langsam ziehendes 4×4-Mesh.
- **Restzeit ohne Hinschauen** (`RoutineCountdown` in MariaCore, getestet): der Bildschirm bleibt die ganze Routine
  an (auch pausiert); gesprochen „Noch 1 Minute“, „Noch 30 Sekunden“, „Noch 10 Sekunden“, dann „Fünf … Eins“ auf die
  Sekunde und am Ziel eine eigene Glocke. Alle 10 Sekunden ein leises Ticken. Ohne Stimme tragen Ticken, hellere
  Töne für die letzten Sekunden, die Schlussglocke und Haptik die Zeit.
- **Jeder Schritt beginnt und endet klar:** Bereit (Name groß, „Starten“, bei Timern 3-2-1 mit leisen Tönen und
  einem hellen Ton zum Los), am Ende ein kurzer Moment „Geschafft!“ mit Zeit und Ergebnis (Rekord, Runden) und
  „Als Nächstes: …“, dann ist der nächste Schritt bereit. Der erste Schritt startet von selbst, spätere
  zeitgesteuerte Schritte mit einem Tipp.
- **Alles bleibt erreichbar:** „Zurück“ jederzeit (im Erledigt-Moment öffnet es den Schritt wieder), nach „Weiter“
  6 Sekunden „Rückgängig“, und ein Tipp auf einen erledigten Schritt im Streifen oder in „Schritte“ springt zurück –
  mit seiner Zeit („Weitermachen“ oder „Von vorn“). Ein Schritt, zu dem man nur geschaut hat, behält mit
  „Lassen wie es war“ sein Ergebnis; Journal und Übersicht zählen jeden Schritt genau einmal.
- **Reihenfolge ändern:** im Editor „Reihenfolge“ (Ziehgriffe) oder „Nach oben/unten“ im Kontextmenü; während einer
  Routine unter „Schritte“ die kommenden Schritte ziehen – optional „Diese Reihenfolge auch nächstes Mal“.

## Speicher und Sync (kein CloudKit-Schema)

- Die Routine ist JSON (`Routine` in `MariaCore/Routine.swift`, jedes Feld mit Standardwert beim Lesen).
- iPhone und Mac: `UserDefaults` + iCloud-Key-Value-Speicher (`routine.morning`), also auf beiden gleich.
- Apple Watch: bekommt die Routine und die Audio-Dateien (ohne Hintergrundmusik) vom iPhone über WatchConnectivity.
- Jeder Durchlauf wird eine Sitzung im Journal (Art `routine`, `practiceExternalID` `routine.morning`) – daraus die
  tägliche Serie auf allen Geräten. Thalia zählt sie als `kind-routine`, aber nicht als achtsame Minuten.
- Rekorde (Plank, Kälte) kommen aus einer lokalen Liste der Durchläufe (`routine-runs.json`) – ohne Puls. Beim Luftanhalten
  zeigt die Zusammenfassung den längsten Wert ohne Rekord oder Pokal: Atemanhalten ist kein Wettkampf (Sicherheit).
- Pulswerte bleiben auf dem Gerät und werden nie gespeichert (App Review 5.1.3): auf der Watch live gemessen, auf dem
  iPhone nach dem Durchlauf aus Apple Health gelesen.

## Stimme

Alle festen Sätze (Zeitansagen, „Halbzeit“, „Noch 30 Sekunden“, Wim-Hof-Ansagen, Gebetsteile, Affirmationen) erzeugt
das iPhone einmal als ElevenLabs-Clips (`RoutinePhrases`) und schickt sie an die Watch. Danach funktioniert alles
offline; nur geänderte Sätze werden neu erzeugt.

## Wecken

iOS erlaubt Apps nicht, Wecker oder Schlafende zu lesen. Zwei Wege:

1. **Nach dem Wecker (empfohlen):** Kurzbefehle-App → Automation → „Wecker“ → „Wird gestoppt“ → Aktion
   „Maria: Morgenroutine starten“. Oder „Schlaf“ → „Aufwachen“.
2. **Erinnerung in Maria:** feste Uhrzeit und Wochentage im Routine-Editor; die Mitteilung kommt auch auf der Watch an.

## Gebetstext einfügen

Im Editor beim Schritt „Gebet“ → „Text einfügen“:

```
[Stehen]
# Eröffnung
Erster Teil …

Zweiter Teil …

[Verbeugung]
Dritter Teil …
```

Leerzeile = neuer Teil, `# Titel` benennt den Teil, `[Position]` gilt bis zur nächsten Position. `3×` am Anfang eines
Teils spricht ihn dreimal, `# Vorbereitung (40 s)` gibt dem Teil eine eigene, längere Zeit (nach dem Vorlesen wartet
Maria, bis sie um ist). Der Text bleibt privat auf deinen Geräten und in deinem iCloud, nie im Repo.

## Gebetsliste

Einstellungen → Gebete (oder die Karte „Gebete“ auf Heute). Mehrere Gebete auf einmal importieren – einfügen oder aus
einer Textdatei:

```
== Morgengebet ==
> Morgendämmerung · 2 Zyklen

[Stehen]
# Beginn
…

== Abendgebet ==
…
```

- Jedes Gebet ist eine eigene kleine Routine (`Routine.prayer`, KVS-Schlüssel `routine.prayers`, an die Watch
  komprimiert im Application Context), mit eigener Serie (`routine.<id>`) und als Journal-Art `prayer`
  (Thalia: `kind-prayer`).
- Der Gebets-Schritt der Morgenroutine kann ein Gebet der Liste nutzen (`PrayerOptions.source`): Text, Modus und was du
  auswendig kannst, kommen dann von dort.
- Erneuter Import mit gleichem Namen aktualisiert das Gebet; auswendig Gelerntes bleibt gelernt. Gleiche Worte in jedem
  Zyklus werden zusammen als gelernt markiert.

## Hintergrundmusik

Klangteppiche von Maria (offline erzeugt), eigene Audio-Dateien, freie Musik aus Openverse (Creative Commons,
ohne Konto) oder eine Playlist bzw. ein Titel aus der Musik-App (nur iPhone, `MusicLibrary.swift`: startet in der
Musik-App, Marias Klänge mischen sich dazu, pausiert am Ende des Schritts; nur Musik = der Schritt dauert bis „Fertig“).
Ein gewählter Openverse-Titel wird geladen, spielt offline und behält seine Quellenangabe.

## Weiche Fakten – Quellen

- Wasser: Ganio et al. 2011, *Br J Nutr* 106:1535; Armstrong et al. 2012, *J Nutr* 142:382 – schon 1–2 %
  Flüssigkeitsmangel dämpfen Aufmerksamkeit und Stimmung.
- Kälte: Buijze et al. 2016, *PLoS ONE* 11:e0161749 – 30–90 s kalt am Ende der Dusche, 29 % weniger Krankheitstage
  (3.018 Personen); Šrámek et al. 2000, *Eur J Appl Physiol* 81:436 – Noradrenalin und Dopamin steigen im kalten Wasser.
- Zähne: Chang et al. 2020, *Eur J Prev Cardiol* 27:1835 – ≥ 3× täglich putzen: 10 % weniger Vorhofflimmern, 12 %
  weniger Herzschwäche (161.000 Personen, 10 Jahre).
- Plank: Edwards et al. 2023, *Br J Sports Med* 57:1317 – isometrisches Training senkt den Blutdruck am stärksten
  (−8,2 / −4,0 mmHg).
- Wim Hof: Kox et al. 2014, *PNAS* 111:7379 – Adrenalin steigt, Entzündungsreaktion deutlich schwächer.
- Gebet: Bernardi et al. 2001, *BMJ* 323:1446 – Rosenkranz und Mantras bringen den Atem auf ~6/Min., die
  Herzratenvariabilität steigt.
- Affirmationen: Cascio et al. 2016, *Soc Cogn Affect Neurosci* 11:621; Creswell et al. 2005, *Psychol Sci* 16:846.
- Gewohnheit: Lally et al. 2010, *Eur J Soc Psychol* 40:998 – im Schnitt 66 Tage bis zur Automatik, ein
  verpasster Tag schadet kaum.
- Puls-Erholung: Cole et al. 1999, *NEJM* 341:1351.
