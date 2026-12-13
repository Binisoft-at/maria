# Exchange fixtures (Binisoft-Austausch, format v1)

Laid out like the shared App Group `group.at.binisoft.shared`: `<App>/exchange/source.json`,
`<App>/exchange/days/<YYYY-MM-DD>.json`, `Thalia/exchange/catalog.json`. Neutral example data only.

- `Theo`, `George`, `Thalia` – copied unchanged from Thalia's repo
  (`Packages/ThaliaCore/Tests/ThaliaCoreTests/Fixtures/exchange`), so Maria reads exactly what Thalia reads.
- `Maria` – what Maria writes for one sample day (Europe/Vienna): a meditation of 10 min, a break of 5 min,
  sleep sounds of 60 min and an aborted breathing session → three `habit.done` and `mindful_min` 15.
  `ExchangeTests.swift` builds the same day and compares.
