# Exchange fixtures (Binisoft-Austausch, format v1)

Laid out like the shared App Group `group.at.binisoft.shared`: `<App>/exchange/source.json`,
`<App>/exchange/days/<YYYY-MM-DD>.json`, `Thalia/exchange/catalog.json`. Neutral example data only.

- `Theo`, `George`, `Thalia` – copied unchanged from Thalia's repo
  (`Packages/ThaliaCore/Tests/ThaliaCoreTests/Fixtures/exchange`), so Maria reads exactly what Thalia reads.
- `Maria` – what Maria writes (Europe/Vienna), built again by `ExchangeTests.swift` and compared:
  - `2026-11-22`: a meditation of 10 min, a break of 5 min, sleep sounds of 60 min and an aborted breathing
    session → three `habit.done` with their minutes and `mindful_min` 15.
  - `2026-11-21`: a breathing session of 5.5 min with the mood 2 before and 4 after, a meditation from 23:50 for
    30 min with only a mood after (its `mood_after` carries the next day's time) and the day's Mind 72 and Soul 64
    → `mind_score`, `mindful_min` 35.5, `soul_score`, two `habit.done`, one `mood_before`, two `mood_after`.
  - `source.json`: the 14 kinds as habit refs.
