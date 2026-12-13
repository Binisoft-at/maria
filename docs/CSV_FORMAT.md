# Maria CSV format (v1)

One file can contain practices with their timeline, spoken cues, field notes, situations (“anchors”), reminders and journal history. It is the same format Maria exports, so you can round-trip, edit in Numbers/Excel, or let an AI write it.

## Rules

- First line is the header. Column order doesn’t matter, unknown columns are ignored, missing columns are empty.
- Separator: comma (semicolon and tab are detected automatically – handy for German Excel).
- Quote fields with commas, quotes or line breaks: `"Hello, world"`; a quote inside a field is doubled: `""`.
- A ```csv code fence and chatter around it (as AIs like to add) is stripped automatically.
- Times: `0:30`, `2:30`, `1:02:03`, `90s`, `8m`, `1.5m`. Log durations without unit are minutes.
- Re-importing a `practice_id` **updates** that practice instead of duplicating it.

## Row types

| type | what it is | important columns |
|---|---|---|
| `practice` | a session / protocol / prayer … | practice_id, title, subtitle, kind, text (description), style, voice, soundscape, tags, collection, symbol, color, priority, breath, duration |
| `segment` | one phase of the timeline | practice_id, title, kind, start, end (or duration), text (spoken), caption (on screen), breath, bell, style |
| `cue` | extra spoken line at an exact time | practice_id, start, text |
| `note` | background card shown with the practice, not spoken | practice_id, title, text |
| `situation` | an “anchor”: situation → practices | title, text, practice_id (ids separated by `;`), style, symbol, color |
| `log` | journal entry (e.g. history from other apps) | date, duration, title, kind, source, mood_before, mood_after, text |
| `reminder` | recurring notification | practice_id, title, weekdays, time |

## Columns

| column | used by | meaning |
|---|---|---|
| `type` | all | practice \| segment \| cue \| note \| situation \| log \| reminder |
| `practice_id` | all but log | Stable slug like ultra-rest-short. Segment/cue/note/reminder rows point to their practice with it. Situation rows: one or more practice ids separated by ; |
| `title` | practice, segment, note, situation, log, reminder | Display name |
| `subtitle` | practice | Short line under the title, e.g. “8 min · after 50 min of work” |
| `kind` | practice, segment, log | practice/log: meditation \| breathing \| mindfulness \| body_scan \| prayer \| break \| anchor \| sleep \| focus \| movement \| timer \| visualization \| custom. segment: speak \| breathe \| rest \| activity \| prayer \| timer |
| `start` | segment, cue | Time from the beginning of the practice, m:ss (0:30) or h:mm:ss |
| `end` | segment | End time m:ss. Or leave start/end empty and use duration – segments then follow each other |
| `duration` | practice, segment, log | m:ss, 90s or 8m. Practice: total length when it has no segments |
| `text` | practice, segment, cue, note, situation, log | Segment/cue: words spoken by the voice. [pause 2s] inserts a pause. Practice/situation: description. Log: personal note |
| `caption` | segment | Short on-screen hint, not spoken |
| `breath` | practice, segment | Breathing pattern in-hold-out-hold in seconds: 4-7-8, 4-4-4-4, 5.5-5.5, 2+1-0-6 (double inhale) |
| `bell` | segment | start \| end \| both \| every 5m (combine with ;) |
| `style` | practice, segment, situation | meditative \| calm \| neutral \| motivational \| prayerful \| sleepy |
| `voice` | practice | male \| female \| apple \| an ElevenLabs voice id (empty = your default voice) |
| `soundscape` | practice | none \| rain \| ocean \| wind \| night \| drone \| bowls \| brown_noise \| pink_noise |
| `tags` | practice | Separated by ; e.g. work;short;calm |
| `collection` | practice | Collection names separated by ; (created if missing) |
| `symbol` | practice, situation | SF Symbol name, e.g. leaf, moon.stars, wind (optional) |
| `color` | practice, situation | dawn \| dusk \| ocean \| forest \| sage \| ember \| night \| mist \| sand \| lavender \| stillwater |
| `priority` | practice | 0 none · 1 low · 2 medium · 3 high |
| `date` | log | When it happened: 2026-11-30T07:15 (ISO 8601) |
| `mood_before` | log | 1 heavy … 5 bright |
| `mood_after` | log | 1 heavy … 5 bright |
| `source` | log | maria \| watch \| insight_timer \| calm \| breathing_app \| freestyle \| imported \| other |
| `weekdays` | reminder | daily \| weekdays \| weekend \| mon;wed;fri |
| `time` | reminder | Time of day, 24h: 07:30 |

## Segment kinds

- **speak** – voice says `text` at the start, then quiet until the next segment.
- **breathe** – paced breathing with the `breath` pattern (orb, chimes, haptics, spoken cues for the first breaths).
- **rest** – silent rest (optional text first).
- **activity** – workout, walk, stretching, journaling: big countdown.
- **prayer** – a prayer or reading, spoken slowly and shown on screen.
- **timer** – unguided silent sitting, usually with `bell` = `start;every 5m`.

## Spoken text markup

- `[pause 2s]` (or `[pause]` = 1.5 s, `[breath]` = 3 s) – deliberate pauses, kept exactly.
- `…` – natural short pause.
- `[count 10]` – counts 1 to 10, one number per second, in the app's language. `[count 10 every 6s]` – one number every 6 s (e.g. per breath). `[countdown 5]` or `[count 5 to 1]` – counts down. German works too: `[zählen 10 alle 6s]`.
- Three or more numbers written in a row ("One… two… three…", "1, 2, 3") are also spoken on a one-second beat.
- The voice speaks sentence by sentence and leaves a short pause after each sentence – longer in slow styles (sleepy 1 s, prayerful 0.8 s, meditative 0.7 s, calm 0.4 s).
- Timing: Maria estimates the spoken length (words, pauses, counts, the pauses between sentences; German about 12 % slower). If the text of a segment doesn't fit, the import lengthens that segment (to the next 5 s) and moves later cues along, so the voice never runs into the next part.
- Keep text shorter than its segment: ~2 words/second for calm speech, ~1.7 for sleepy. Maria warns on import when text is too long or two lines would overlap.

## Breathing patterns

`in-hold-out-hold` in seconds: `4-7-8`, `4-4-4-4` (box), `5.5-5.5` (coherent), `4-0-6-0` (long exhale), `2+1-0-6` (physiological sigh: inhale, top-up sip, long exhale). Also `in 4 hold 7 out 8`.

## Example

```csv
type,practice_id,title,subtitle,kind,start,end,duration,text,caption,breath,bell,style,voice,soundscape,tags,collection,symbol,color,priority,date,mood_before,mood_after,source,weekdays,time
practice,two-minute-reset,Two-Minute Reset,2 min · between meetings,break,,,2:00,"A tiny reset: breathe, soften, return.",,,,calm,,rain,work;quick,Quick Resets,leaf,sage,2,,,,,,
segment,two-minute-reset,Arrive,,speak,0:00,0:20,,Stop for a moment. [pause 2s] Feet on the floor. Shoulders down.,Feet on the floor · shoulders down,,start,,,,,,,,,,,,,,
segment,two-minute-reset,Long exhales,,breathe,0:20,1:20,,Breathe in for four… and out for six.,In 4 · out 6,4-0-6-0,,,,,,,,,,,,,,,
segment,two-minute-reset,Return,,rest,1:20,2:00,,Notice how you feel. [pause 3s] Then go on with the next small step.,,,,,,,,,,,,,,,,,
cue,two-minute-reset,,,,0:55,,,Let the exhale be a little longer.,,,,,,,,,,,,,,,,,
note,two-minute-reset,Why it works,,,,,,A longer exhale activates the parasympathetic nervous system – the body's brake pedal.,,,,,,,,,,,,,,,,,
situation,two-minute-reset;physiological-sigh,Back-to-back meetings,,,,,,No time between calls and a racing head.,,,,calm,,,,,calendar,mist,,,,,,,
log,,Morning sit,,meditation,,,20,Felt calm afterwards,,,,,,,,,,,,2026-11-28T07:10,3,4,insight_timer,,
reminder,two-minute-reset,Midday reset,,,,,,,,,,,,,,,,,,,,,,weekdays,12:30

```

The complete built-in library (including both Ultra-Rest protocols) is in [examples/maria-library.csv](examples/maria-library.csv).
