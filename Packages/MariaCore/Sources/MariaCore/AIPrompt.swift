import Foundation

/// Builds the prompt you paste into any AI (ChatGPT, Claude, Gemini …) so it answers with a Maria CSV.
public enum AIPrompt {
    public enum Preset: String, CaseIterable, Identifiable, Sendable {
        case fromDocument
        case situations
        case breakProtocol
        case breathing
        case meditation
        case visualization
        case prayer
        case history

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .fromDocument: return tr("Turn a document into a session", "Ein Dokument in eine Sitzung verwandeln")
            case .situations: return tr("Anchors for my situations", "Anker für meine Situationen")
            case .breakProtocol: return tr("A break protocol", "Ein Pausenprotokoll")
            case .breathing: return tr("Breathing sessions", "Atemsitzungen")
            case .meditation: return tr("A guided meditation", "Eine geführte Meditation")
            case .visualization: return tr("Visualize a goal", "Ein Ziel visualisieren")
            case .prayer: return tr("A prayer session", "Eine Gebetssitzung")
            case .history: return tr("Import my history", "Meinen Verlauf importieren")
            }
        }

        public var symbol: String {
            switch self {
            case .fromDocument: return "doc.text.viewfinder"
            case .situations: return "lifepreserver"
            case .breakProtocol: return "cup.and.saucer"
            case .breathing: return "wind"
            case .meditation: return "figure.mind.and.body"
            case .visualization: return "eye"
            case .prayer: return "hands.sparkles"
            case .history: return "clock.arrow.circlepath"
            }
        }

        /// Editable starting text for the goal (in the app language – the AI understands both).
        /// CSV keywords such as `style calm` or `log rows` stay English.
        public var goalTemplate: String {
            switch self {
            case .fromDocument:
                return tr("Turn the attached document into guided sessions. Keep its structure, phases and timings exactly. Every phase becomes a segment with a short spoken instruction; extra reminders become cues; background knowledge becomes note rows.",
                          "Mach aus dem angehängten Dokument geführte Sitzungen. Übernimm Struktur, Phasen und Zeiten genau. Jede Phase wird ein segment mit einer kurzen gesprochenen Anleitung; zusätzliche Erinnerungen werden cues; Hintergrundwissen kommt in note-Zeilen.")
            case .situations:
                return tr("Create situational anchors for these recurring situations: [list them]. For each situation write two short practices (3–5 min): a calm one (style calm) and a motivational one (style motivational), and link both with a situation row.",
                          "Erstelle Anker für diese wiederkehrenden Situationen: [Situationen aufzählen]. Schreib für jede Situation zwei kurze Übungen (3–5 Min.): eine ruhige (style calm) und eine motivierende (style motivational), und verknüpfe beide mit einer situation-Zeile.")
            case .breakProtocol:
                return tr("Create a [10]-minute break protocol for [context] that contains: [e.g. 3 min rest, 5 min workout, 2 min walk]. Add a short spoken instruction for every part and a few gentle cues.",
                          "Erstelle ein [10]-minütiges Pausenprotokoll für [Kontext] mit: [z. B. 3 Min. Ruhe, 5 Min. Workout, 2 Min. Gehen]. Gib jedem Teil eine kurze gesprochene Anleitung und ein paar sanfte cues.")
            case .breathing:
                return tr("Create 3 breathing sessions (2, 5 and 10 minutes) for [goal, e.g. calming down before presentations]. Use suitable breathing patterns and explain each in one spoken sentence.",
                          "Erstelle 3 Atemsitzungen (2, 5 und 10 Minuten) für [Ziel, z. B. vor Präsentationen ruhig werden]. Verwende passende Atemmuster und erkläre jedes in einem gesprochenen Satz.")
            case .meditation:
                return tr("Create a [15]-minute guided meditation about [topic]. Leave long silences between the spoken parts.",
                          "Erstelle eine [15]-minütige geführte Meditation über [Thema]. Lass lange Stille zwischen den gesprochenen Teilen.")
            case .visualization:
                return tr("Create a [10]-minute visualization (kind visualization) for my goal: [goal, deadline, why it matters]. Follow the research: first person, all senses, real tempo; rehearse the concrete steps, not only the result; name my main inner obstacle and end with an if-then plan I repeat (WOOP). Leave silence to imagine.",
                          "Erstelle eine [10]-minütige Visualisierung (kind visualization) für mein Ziel: [Ziel, Frist, warum es mir wichtig ist]. Folge der Forschung: Ich-Perspektive, alle Sinne, echtes Tempo; probe die konkreten Schritte, nicht nur das Ergebnis; benenne mein größtes inneres Hindernis und schließe mit einem Wenn-dann-Plan, den ich wiederhole (WOOP). Lass Stille zum Vorstellen.")
            case .prayer:
                return tr("Create a [5]-minute prayer session about [intention], spoken slowly, with time for silence and personal words.",
                          "Erstelle eine [5]-minütige Gebetssitzung zu [Anliegen], langsam gesprochen, mit Zeit für Stille und eigene Worte.")
            case .history:
                return tr("Convert the attached meditation history (export from Insight Timer / Calm / another app) into log rows. Use the original date and time, the duration in minutes and the right source.",
                          "Wandle den angehängten Meditationsverlauf (Export aus Insight Timer / Calm / einer anderen App) in log-Zeilen um. Verwende das ursprüngliche Datum und die Uhrzeit, die Dauer in Minuten und die richtige source.")
            }
        }
    }

    /// The prompt stays English (AIs follow it best). `language` decides the language of the content:
    /// German asks for German titles, texts, captions, cues and notes (du-form) with the CSV keywords in English;
    /// English writes the spoken text in `preferredLanguage`.
    public static func make(goal: String, preferredLanguage: String = "English", language: AppLanguage = .current) -> String {
        let columnList = MariaCSV.columns.map { "- \($0.name) (\($0.usedBy)): \($0.help)" }.joined(separator: "\n")
        let languageRule = language == .de
            ? "Write all titles, subtitles, descriptions, spoken texts, captions, cues and notes in German unless my goal says otherwise: informal \"du\", calm, natural spoken German – warm, simple, present tense. Keep the header, the row types and every keyword (kind, style, bell, voice, soundscape, color, source, weekdays, breath patterns, [pause]/[count] markup) in English exactly as listed above. The example below is in English: copy its structure and keywords, write its content in German. No emojis, no markdown inside cells."
            : "Write the spoken text in \(preferredLanguage) unless my goal says otherwise: warm, simple, second person, present tense. No emojis, no markdown inside cells."
        return """
        You are creating an import file for Maria, a meditation, breathing and break app. Maria reads one CSV file and builds everything from it: sessions with a timeline, the spoken voice guidance (generated with ElevenLabs), situations, reminders and journal history.

        ## My goal
        \(goal.trimmed.isEmpty ? "Create a useful guided session." : goal.trimmed)

        ## Output
        Answer with ONLY the CSV inside a single ```csv code block. No explanations before or after.

        ## CSV format
        - The first line is exactly this header:
        \(MariaCSV.header.joined(separator: ","))
        - Comma separated. Wrap a field in double quotes when it contains a comma, a quote or a line break; write a quote inside a field as two quotes ("").
        - Leave columns empty when they don't apply to a row type.
        - Row types: practice, segment, cue, note, situation, log, reminder.

        Columns:
        \(columnList)

        ## How to write good sessions
        1. Each practice gets one `practice` row first, followed by its `segment` rows in order. Segments use start/end times from 0:00 (m:ss) and must not overlap or leave gaps.
        2. A segment's `text` is spoken once at the start of the segment, sentence by sentence with a short pause after each sentence, then it is quiet until the next segment. Keep it clearly shorter than the segment – calm speech is about 2 words per second, sleepy speech about 1.7 (German a little slower). Use [pause 3s] for deliberate pauses inside the text. Counting must follow a beat: write [count 10] (one number per second), [count 10 every 6s] (one number per breath) or [countdown 5] instead of writing the numbers out. If a text is too long for its segment, Maria lengthens the segment on import.
        3. For long quiet phases add `cue` rows (absolute time from 0:00) for gentle reminders. Leave at least 20 seconds of silence between spoken parts in meditative sessions.
        4. Breathing: segment kind `breathe` plus a `breath` pattern (e.g. 4-7-8). Maria animates the rhythm and guides each breath, so the text only introduces it.
        5. Workouts, walks, stretching, journaling: segment kind `activity` with a short, motivating text.
        6. Background knowledge the user should read but not hear goes into `note` rows (title + text).
        7. Situations (“Before a hard conversation”, “Can’t sleep” …) are `situation` rows whose practice_id lists the matching practices separated by ;
        8. Journal history from other apps becomes `log` rows (date as 2026-11-30T07:15, duration in minutes, source).
        9. Choose `style` per practice: meditative, calm, neutral, motivational, prayerful or sleepy. The same voice then speaks in that way.
        10. practice_id: lowercase-with-dashes, unique and stable (re-importing the same id updates the practice).
        11. \(languageRule)

        ## Example (shortened)
        ```csv
        \(exampleCSV.trimmed)
        ```
        """
    }

    /// Small, complete example used in the prompt, the docs and the unit tests.
    public static let exampleCSV = """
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
    """
}
