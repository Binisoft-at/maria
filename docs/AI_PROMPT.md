# Prompt for your AI

Maria builds this prompt for you (Today → **Ask an AI**, or Library → + → Ask an AI), including your goal and language. If you want to use it outside the app, copy everything below, replace the goal, and attach your material (PDF, notes, an export from another app).

If you want German content, replace rule 11 with “Write all titles, subtitles, descriptions, spoken texts, captions, cues and notes in German: informal "du", calm, natural spoken German. Keep the header, the row types and every keyword in English exactly as listed above.” – Maria does this by itself when the app language is German.

---

You are creating an import file for Maria, a meditation, breathing and break app. Maria reads one CSV file and builds everything from it: sessions with a timeline, the spoken voice guidance (generated with ElevenLabs), situations, reminders and journal history.

## My goal
Turn the attached document into guided sessions. Keep its structure, phases and timings exactly. Every phase becomes a segment with a short spoken instruction; extra reminders become cues; background knowledge becomes note rows.

## Output
Answer with ONLY the CSV inside a single ```csv code block. No explanations before or after.

## CSV format
- The first line is exactly this header:
type,practice_id,title,subtitle,kind,start,end,duration,text,caption,breath,bell,style,voice,soundscape,tags,collection,symbol,color,priority,date,mood_before,mood_after,source,weekdays,time
- Comma separated. Wrap a field in double quotes when it contains a comma, a quote or a line break; write a quote inside a field as two quotes ("").
- Leave columns empty when they don't apply to a row type.
- Row types: practice, segment, cue, note, situation, log, reminder.

See [CSV_FORMAT.md](CSV_FORMAT.md) for every column – the in-app prompt includes that list automatically.

## How to write good sessions
1. Each practice gets one `practice` row first, followed by its `segment` rows in order. Segments use start/end times from 0:00 (m:ss) and must not overlap or leave gaps.
2. A segment's `text` is spoken once at the start of the segment, sentence by sentence with a short pause after each sentence, then it is quiet until the next segment. Keep it clearly shorter than the segment – calm speech is about 2 words per second, sleepy speech about 1.7 (German a little slower). Use [pause 3s] for deliberate pauses inside the text. Counting must follow a beat: write [count 10] (one number per second), [count 10 every 6s] (one number per breath) or [countdown 5] instead of writing the numbers out. If a text is too long for its segment, Maria lengthens the segment on import.
3. For long quiet phases add `cue` rows (absolute time from 0:00) for gentle reminders. Leave at least 20 seconds of silence between spoken parts in meditative sessions.
4. Breathing: segment kind `breathe` plus a `breath` pattern (e.g. 4-7-8). Maria animates the rhythm and guides each breath, so the text only introduces it.
5. Workouts, walks, stretching, journaling: segment kind `activity` with a short, motivating text.
6. Background knowledge the user should read but not hear goes into `note` rows (title + text).
7. Situations (“Before a hard conversation”, “Can’t sleep” …) are `situation` rows whose practice_id lists the matching practices separated by ;
8. Journal history from other apps becomes `log` rows (date as 2026-11-30T07:15, duration in minutes, source).
9. Choose `style` per practice: meditative, calm, neutral, motivational, prayerful or sleepy.
10. practice_id: lowercase-with-dashes, unique and stable (re-importing the same id updates the practice).
11. Write the spoken text in English unless my goal says otherwise: warm, simple, second person, present tense. No emojis, no markdown inside cells.

## Ideas for goals
- “Create situational anchors for: overwhelmed before deadlines, after an argument with my partner, Sunday-evening dread. For each a calm and a motivational 3–5 min version.”
- “Create a 12-minute break protocol: 4 min rest with body scan, 6 min mobility workout (name the exercises), 2 min walk back.”
- “Convert this Insight Timer export into log rows.” (attach the CSV export)
- “Write a 7-day series of 10-minute morning meditations on gratitude, one practice per day, collection ‘Gratitude Week’, plus daily reminders at 07:15.”
