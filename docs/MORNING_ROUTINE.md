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

## Speicher und Sync (kein CloudKit-Schema)

- Die Routine ist JSON (`Routine` in `MariaCore/Routine.swift`, jedes Feld mit Standardwert beim Lesen).
- iPhone und Mac: `UserDefaults` + iCloud-Key-Value-Speicher (`routine.morning`), also auf beiden gleich.
- Apple Watch: bekommt die Routine und die Audio-Dateien (ohne Hintergrundmusik) vom iPhone über WatchConnectivity.
- Jeder Durchlauf wird eine Sitzung im Journal (Art `routine`, `practiceExternalID` `routine.morning`) – daraus die
  tägliche Serie auf allen Geräten. Thalia zählt sie als `kind-routine`, aber nicht als achtsame Minuten.
- Rekorde (Plank, Kälte, Luft anhalten) kommen aus einer lokalen Liste der Durchläufe (`routine-runs.json`) – ohne Puls.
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
