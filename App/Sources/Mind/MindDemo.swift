#if DEBUG
import Foundation
import SwiftData
import MariaCore

/// One line of the made-up coach chat in the screenshot runs.
struct CoachDemoItem: Hashable, Sendable {
    let fromPerson: Bool
    let text: String
}

/// Debug-only Mind sample data for the screenshot runs (`ScreenshotMode`): journal entries, weekly checks, a base
/// with goals and notes, check-ins and a coach chat. Only made-up, neutral content – no real names, no faith texts.
/// Writes only into the screenshot run's own folder and defaults (`MariaStore.isScreenshotRun`).
enum MindDemo {
    /// The journal editor opens straight on its privacy step ("What may Maria read?").
    nonisolated(unsafe) static var openPrivacyStep = false
    /// The coach shows its empty first-use state instead of the demo chat.
    nonisolated(unsafe) static var coachEmpty = false

    /// The chat for the coach screenshot: a question about the data, an honest answer that pushes a little, a promise,
    /// a next step.
    static let coachTranscript: [CoachDemoItem] = [
        CoachDemoItem(fromPerson: true, text: tr("How am I doing according to my data?",
                                                 "Wie geht's mir laut meinen Daten?")),
        CoachDemoItem(fromPerson: false, text: tr(
            "Honestly: mixed. Your check-in mood averaged 3 of 5 this week, and on two days you were tired. Your morning routine is strong: done on 6 of 7 days. The evenings are weak: a practice on only three evenings, and your journal says you slept badly. What gets in the way in the evening?",
            "Ehrlich gesagt: gemischt. Deine Stimmung lag bei den Check-ins diese Woche im Schnitt bei 3 von 5, an zwei Tagen warst du müde. Stark ist deine Morgenroutine: an 6 von 7 Tagen gemacht. Schwach ist der Abend: nur an drei Abenden eine Übung, und in deinem Tagebuch steht, dass du schlecht geschlafen hast. Was hält dich abends ab?")),
        CoachDemoItem(fromPerson: true, text: tr("I'm on my phone in the evening, and suddenly it's midnight.",
                                                 "Ich hänge abends am Handy, und plötzlich ist es Mitternacht.")),
        CoachDemoItem(fromPerson: false, text: tr(
            "That's not a flaw in you, it's a habit, and habits can be rebuilt. You wrote yourself that you want to go to bed without your phone. Make it concrete: from what time do you put it away, and where does it go?",
            "Das ist kein Fehler an dir, das ist eine Gewohnheit, und Gewohnheiten kann man umbauen. Du hast selbst geschrieben, dass du ohne Handy ins Bett willst. Mach es konkret: Ab wann legst du es weg, und wo liegt es dann?")),
        CoachDemoItem(fromPerson: true, text: tr("From 10 pm, and it stays in the kitchen. I can do that.",
                                                 "Ab 22 Uhr, und es bleibt in der Küche. Das schaffe ich.")),
        CoachDemoItem(fromPerson: false, text: tr(
            "Good, I'll hold you to your word. For tonight I suggest the 4-7-8 breathing: 5 minutes in bed instead of scrolling. In the next weekly check we'll look at how many evenings it worked.",
            "Gut, ich nehme dich beim Wort. Für heute Abend schlage ich dir die 4-7-8-Atmung vor: 5 Minuten im Bett statt Scrollen. Im nächsten Wochen-Check schauen wir, an wie vielen Abenden es geklappt hat.")),
    ]

    /// Fills the screenshot run's Mind data (journal, weekly checks, base, check-ins). Call
    /// `MindStore.shared.refresh(context:)` afterwards – `prepare(context:)` does both.
    @MainActor
    static func fill() {
        guard MariaStore.isScreenshotRun else { return }
        let now = Date()
        MindStore.shared.debugReplace(entries: entries(now: now), weekly: weeklyChecks(now: now), profile: profile(now: now))
        fillCheckIns(now: now, context: MariaStore.shared.mainContext)
    }

    /// Demo data in, then the numbers worked out from it.
    @MainActor
    static func prepare(context: ModelContext) async {
        fill()
        await MindStore.shared.refresh(context: context)
    }

    /// No Mind data at all: no journal, base, weekly check or check-ins (the demo sessions stay).
    @MainActor
    static func clear() {
        guard MariaStore.isScreenshotRun else { return }
        MindStore.shared.debugClear()
        UserDefaults.standard.removeObject(forKey: CheckInStore.historyKey)
        UserDefaults.standard.removeObject(forKey: CheckInStore.key)
        openPrivacyStep = false
        coachEmpty = false
    }

    // MARK: - The data

    /// `days` before today at `hour:minute`, never later than a few minutes ago.
    private static func date(_ days: Int, _ hour: Int, _ minute: Int, now: Date) -> Date {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        guard let day = calendar.date(byAdding: .day, value: -days, to: today),
              let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) else {
            return now.addingTimeInterval(-Double(days) * 86_400 - 600)
        }
        return min(date, now.addingTimeInterval(-Double(days + 1) * 300))
    }

    private static func demoID(_ n: Int) -> UUID {
        UUID(uuidString: String(format: "6D1A0000-0000-4000-8000-%012ld", n)) ?? UUID()
    }

    /// Five entries over the last six days: free writing and prompts, some shared with Maria, some private.
    private static func entries(now: Date) -> [MindJournalEntry] {
        func part(_ n: Int, _ prompt: String?, _ en: String, _ de: String, _ sharing: MindSharing) -> MindJournalPart {
            MindJournalPart(id: demoID(100 + n), promptID: prompt.flatMap { Self.promptID($0) }, text: tr(en, de), sharing: sharing)
        }
        return [
            MindJournalEntry(id: demoID(1), createdAt: date(0, 7, 50, now: now), parts: [
                part(1, nil,
                     "The presentation is today. I'm nervous, but well prepared. I want to speak slowly and leave pauses.",
                     "Heute ist die Präsentation. Ich bin nervös, aber gut vorbereitet. Ich will langsam sprechen und Pausen lassen.",
                     .shared),
                part(2, "hard-name-it",
                     "Fear that the words will be gone. Written down, it gets smaller.",
                     "Angst, dass mir die Worte fehlen. Aufgeschrieben wird sie kleiner.",
                     .keepPrivate),
            ], mood: 3),
            MindJournalEntry(id: demoID(2), createdAt: date(1, 21, 35, now: now), parts: [
                part(3, "gratitude-three",
                     "A long walk at lunchtime.\nA call with my sister.\nTraining felt easier than I thought.",
                     "Ein langer Spaziergang in der Mittagspause.\nEin Anruf von meiner Schwester.\nDas Training war leichter als gedacht.",
                     .shared),
            ], mood: 4, meaning: 4),
            MindJournalEntry(id: demoID(3), createdAt: date(2, 22, 5, now: now), parts: [
                part(4, "evening-differently",
                     "Started too many things at once. Tomorrow the most important task first, then e-mails.",
                     "Zu viel auf einmal angefangen. Morgen zuerst die wichtigste Aufgabe, dann die Mails.",
                     .keepPrivate),
            ], mood: 2, meaning: 3),
            MindJournalEntry(id: demoID(4), createdAt: date(4, 20, 40, now: now), parts: [
                part(5, "performance-win",
                     "I had the difficult talk with the team instead of putting it off again.",
                     "Das schwierige Gespräch mit dem Team geführt, statt es weiter aufzuschieben.",
                     .shared),
                part(6, "meaning-today",
                     "A colleague said my calm helped her in the meeting.",
                     "Eine Kollegin hat gesagt, dass ihr meine Ruhe im Meeting geholfen hat.",
                     .shared),
            ], mood: 4, meaning: 5),
            MindJournalEntry(id: demoID(5), createdAt: date(5, 7, 20, now: now), parts: [
                part(7, nil,
                     "Slept badly. I notice I stay on my phone too long in the evening. Tonight: to bed without the phone.",
                     "Schlecht geschlafen. Ich merke, dass ich abends zu lange am Handy bin. Heute ohne Handy ins Bett.",
                     .shared),
            ], mood: 2),
        ]
    }

    /// The prompt id when the catalogue has it, otherwise free writing.
    private static func promptID(_ id: String) -> String? {
        MindPrompts.prompt(id: id) != nil ? id : nil
    }

    /// Two weekly checks, a week apart (the next one is due).
    private static func weeklyChecks(now: Date) -> [MindWeeklyCheck] {
        func check(_ n: Int, daysAgo: Int, _ answers: [MindWeeklyItem: Int]) -> MindWeeklyCheck {
            let when = date(daysAgo, 19, 30, now: now)
            return MindWeeklyCheck(id: demoID(200 + n), date: when, day: MindDays.day(when),
                                   answers: Dictionary(uniqueKeysWithValues: answers.map { ($0.key.rawValue, $0.value) }))
        }
        return [
            check(1, daysAgo: 8, [.calm: 3, .energy: 3, .focus: 4, .goals: 3, .meaning: 4, .connection: 4, .gratitude: 4, .values: 3]),
            check(2, daysAgo: 15, [.calm: 2, .energy: 3, .focus: 3, .goals: 3, .meaning: 3, .connection: 4, .gratitude: 3]),
        ]
    }

    /// A short base as another AI might summarise it, two goals, two notes Maria keeps.
    private static func profile(now: Date) -> MindProfile {
        MindProfile(
            baseText: tr("""
                - Stress rises before deadlines and presentations
                - Exercise and breathing practices help me quickly
                - Hard to switch off in the evening, too long on the phone
                - Goal: sleep more calmly, stay relaxed before appointments
                """, """
                - Stress steigt vor Abgaben und Präsentationen
                - Bewegung und Atemübungen helfen mir schnell
                - Abends schwer abschalten, zu lange am Handy
                - Ziel: ruhiger schlafen, gelassener vor Terminen
                """),
            baseUpdatedAt: date(12, 18, 0, now: now),
            shareBase: true,
            goals: [
                MindGoal(id: demoID(301), title: tr("In bed before 11 pm", "Vor 23 Uhr im Bett"),
                         why: tr("So I'm clear-headed in the morning", "Damit ich morgens klar bin"),
                         createdAt: date(10, 21, 0, now: now)),
                MindGoal(id: demoID(302), title: tr("Give the presentation calmly", "Die Präsentation ruhig halten"),
                         why: tr("I want to show what I can do", "Ich will zeigen, was ich kann"),
                         createdAt: date(6, 18, 30, now: now)),
            ],
            memory: [
                MindMemoryNote(id: demoID(401), text: tr("Box breathing helps you most before presentations.",
                                                         "Vor Präsentationen hilft dir die Box-Atmung am meisten."),
                               createdAt: date(9, 20, 0, now: now)),
                MindMemoryNote(id: demoID(402), text: tr("You want to be told things straight, not spared.",
                                                         "Du willst ehrlich angesprochen werden, nicht geschont."),
                               createdAt: date(6, 18, 40, now: now)),
            ],
            style: .honest
        )
    }

    /// Eight check-ins over the last ten days, the way the check-in screen saves them.
    @MainActor
    private static func fillCheckIns(now: Date, context: ModelContext) {
        let catalog = CheckInStore.catalog(LibraryService.allPractices(in: context))
        let plan: [(days: Int, hour: Int, minute: Int, answers: CheckInAnswers)] = [
            (0, 8, 15, CheckInAnswers(energy: 4, pleasantness: 3, mind: [.worried], body: [.tense], need: .calm, minutes: 5)),
            (1, 19, 30, CheckInAnswers(energy: 3, pleasantness: 4, mind: [.clear], body: [.relaxed], need: .presence, minutes: 10)),
            (2, 13, 0, CheckInAnswers(energy: 2, pleasantness: 2, mind: [.scattered, .foggy], body: [.tired], need: .energy, minutes: 5)),
            (3, 9, 0, CheckInAnswers(energy: 3, pleasantness: 3, mind: [.racing], body: [.restless], need: .focus, minutes: 10)),
            (4, 18, 45, CheckInAnswers(energy: 4, pleasantness: 4, mind: [.clear], need: .perform, minutes: 10)),
            (5, 7, 40, CheckInAnswers(energy: 2, pleasantness: 2, mind: [.heavy], body: [.tired], need: .rest, minutes: 10)),
            (7, 12, 20, CheckInAnswers(energy: 3, pleasantness: 4, body: [.relaxed], need: .calm, minutes: 5)),
            (9, 20, 10, CheckInAnswers(energy: 3, pleasantness: 3, mind: [.worried], body: [.shallowBreath], need: .sleep, minutes: 10)),
        ]
        var records: [CheckInRecord] = []
        for item in plan {
            let when = date(item.days, item.hour, item.minute, now: now)
            let result = CheckIn.recommend(item.answers, catalog: catalog, moment: DayMoment(date: when))
            records.append(CheckInRecord(date: when, answers: item.answers, result: result))
        }
        let defaults = UserDefaults.standard
        let existing = CheckInStore.history(from: defaults.data(forKey: CheckInStore.historyKey) ?? Data())
        // Again on the next screenshot: the demo check-ins replace themselves, others stay.
        let others = existing.filter { record in !records.contains { abs($0.date.timeIntervalSince(record.date)) < 60 } }
        let list = Array((records + others).sorted { $0.date > $1.date }.prefix(CheckInStore.historyLimit))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(list) {
            defaults.set(data, forKey: CheckInStore.historyKey)
        }
    }
}
#endif
