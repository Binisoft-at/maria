import Foundation

/// Works out the Mind and Soul score on the device. Pure and deterministic: same input, same numbers on
/// every device. Never reads Apple Health.
///
/// The score describes how the care for mind and soul went in the seven days that end on a day, from what
/// the person logs in Maria. It is no diagnosis and no grade of the person: a part without data is left out
/// (the other parts count more), and without a self-report (check-in, weekly check, journal rating) there is
/// no number at all – never 0 for "unknown".
///
/// Mind: mood 25 %, calm 15 %, practice 15 %, mood lift 5 %, morning routine 10 %, goals 10 %, weekly check 20 %.
/// Soul: meaning 25 %, connection 20 %, gratitude 20 %, values 15 %, stillness & heart 20 %.
public enum MindScoreEngine {
    /// The score of a day looks at the seven days that end on it.
    public static let windowDays = 7

    /// A weekly check counts for the days up to 13 days after it was answered.
    static let weeklyDays = 14
    /// A side needs this share of its weight (in percent) before it shows a number. 30 % lets the weekly check
    /// alone show Mind (weekly 20 % + goals 10 %), as the missing hint promises.
    static let minimumCoverage = 30
    static let minutesPerDay: Double = 24 * 60

    /// Mind and Soul for `day`. `days` may be in any order and may have gaps; `weekly` holds all checks.
    public static func report(for day: String, days: [MindDayInput], weekly: [MindWeeklyCheck],
                              settings: MindScoreSettings) -> MindScoreReport {
        report(for: day, prepared: Prepared(days: days, weekly: weekly), settings: settings)
    }

    /// One report per day for the `count` days ending on `day`, oldest first.
    public static func history(endingOn day: String, count: Int, days: [MindDayInput], weekly: [MindWeeklyCheck],
                               settings: MindScoreSettings) -> [MindScoreReport] {
        let prepared = Prepared(days: days, weekly: weekly)
        return MindDays.window(endingOn: day, count: count).map { report(for: $0, prepared: prepared, settings: settings) }
    }

    /// Change of `side` against seven days earlier, from a history that ends today. Nil when either value is missing.
    public static func trend(_ history: [MindScoreReport], side: MindSide) -> Int? {
        guard history.count >= 8, let now = history[history.count - 1][side].value,
              let before = history[history.count - 8][side].value else { return nil }
        return now - before
    }

    // MARK: - Report

    static func report(for day: String, prepared: Prepared, settings: MindScoreSettings) -> MindScoreReport {
        let window = MindDays.window(endingOn: day, count: windowDays)
        let inputs = window.map { prepared.days[$0] ?? MindDayInput(day: $0) }
        let check = prepared.weeklyCheck(for: day)
        let hadWeekly = window.last.map { last in prepared.weekly.contains { $0.day <= last } } ?? false
        let data = WindowData(inputs: inputs, check: check, hadWeekly: hadWeekly, settings: settings)
        return MindScoreReport(day: day, mind: mindScore(data), soul: soulScore(data))
    }

    // MARK: - Mind

    static func mindScore(_ d: WindowData) -> MindScore {
        var parts: [Part] = []

        // Mood: every 1…5 mood signal of the window.
        let moods = d.checkInMoods + d.sessionMoods + d.journalMoods
        if moods.isEmpty {
            parts.append(Part(id: "mood", weight: 25, value: nil,
                              detail: tr("No mood in these \(windowDays) days – a check-in or your mood after a session fills this.",
                                         "In diesen \(windowDays) Tagen keine Stimmung – ein Check-in oder deine Stimmung nach einer Sitzung füllt das.")))
        } else {
            var sources: [String] = []
            if !d.checkInMoods.isEmpty { sources.append(Text.checkIns(d.checkInMoods.count)) }
            if !d.sessionMoods.isEmpty { sources.append(Text.sessions(d.sessionMoods.count)) }
            if !d.journalMoods.isEmpty { sources.append(Text.journalEntries(d.journalMoods.count)) }
            let average = mean(moods)
            sources.append(tr("mood \(Text.decimal(average)) of 5 on average",
                              "Stimmung im Schnitt \(Text.decimal(average)) von 5"))
            parts.append(Part(id: "mood", weight: 25, value: ratingValue(average), detail: Text.list(sources)))
        }

        // Calm: how restless the mind was in the check-ins.
        if d.checkIns.isEmpty {
            parts.append(Part(id: "calm", weight: 15, value: nil,
                              detail: tr("No check-in in these \(windowDays) days.", "In diesen \(windowDays) Tagen kein Check-in.")))
        } else {
            let values = d.checkIns.map(calmValue)
            let restless = d.checkIns.filter { tenseCount($0) > 0 }.count
            let count = Text.checkIns(d.checkIns.count)
            let detail: String
            switch (d.checkIns.count, restless) {
            case (1, 0): detail = tr("1 check-in, without a restless mind", "1 Check-in, ohne unruhigen Kopf")
            case (1, _): detail = tr("1 check-in, with a restless mind", "1 Check-in, mit unruhigem Kopf")
            case (_, 0): detail = tr("\(count), none with a restless mind", "\(count), keiner mit unruhigem Kopf")
            default: detail = tr("\(count), \(restless) with a restless mind", "\(count), \(restless) davon mit unruhigem Kopf")
            }
            parts.append(Part(id: "calm", weight: 15, value: mean(values), detail: detail))
        }

        // Practice: each day's mindful minutes against the daily goal. Zero minutes with other activity is honest data.
        if d.hasAnyInput {
            let goal = d.goalMinutes
            let shares = d.inputs.map { min(1, $0.mindfulMinutes / goal) }
            let total = Int(sum(d.inputs.map(\.mindfulMinutes)).rounded())
            let met = d.inputs.filter { $0.mindfulMinutes >= goal }.count
            let goalText = Text.amount(goal)
            let metText: String
            switch met {
            case 0: metText = tr("met on no day", "an keinem Tag erreicht")
            case 1: metText = tr("met on 1 day", "an 1 Tag erreicht")
            default: metText = tr("met on \(met) days", "an \(met) Tagen erreicht")
            }
            let detail = tr("\(total) min in \(windowDays) days, daily goal of \(goalText) min \(metText)",
                            "\(total) Min. in \(windowDays) Tagen, Tagesziel von \(goalText) Min. \(metText)")
            parts.append(Part(id: "practice", weight: 15, value: mean(shares) * 100, detail: detail))
        } else {
            parts.append(Part(id: "practice", weight: 15, value: nil,
                              detail: tr("Nothing logged in these \(windowDays) days yet.",
                                         "In diesen \(windowDays) Tagen noch nichts festgehalten.")))
        }

        // Mood lift: mood after minus mood before a session.
        if d.lifts.isEmpty {
            parts.append(Part(id: "lift", weight: 5, value: nil,
                              detail: tr("Rate your mood before and after a session to fill this.",
                                         "Bewerte deine Stimmung vor und nach einer Sitzung, dann füllt sich das.")))
        } else {
            let average = mean(d.lifts)
            let lift = Text.signed(average)
            let detail = d.lifts.count == 1
                ? tr("1 session with mood before and after, \(lift)",
                     "1 Sitzung mit Stimmung davor und danach, \(lift)")
                : tr("\(d.lifts.count) sessions with mood before and after, \(lift) on average",
                     "\(d.lifts.count) Sitzungen mit Stimmung davor und danach, im Schnitt \(lift)")
            parts.append(Part(id: "lift", weight: 5, value: clamp(50 + 25 * average), detail: detail))
        }

        // Morning routine: done on the days it was planned.
        let planned = d.inputs.filter(\.routinePlanned).count
        if planned == 0 {
            parts.append(Part(id: "rhythm", weight: 10, value: nil,
                              detail: tr("No morning routine planned in these days.",
                                         "In diesen Tagen keine Morgenroutine geplant.")))
        } else {
            let done = d.inputs.filter { $0.routinePlanned && $0.routineDone }.count
            parts.append(Part(id: "rhythm", weight: 10, value: min(1, Double(done) / Double(planned)) * 100,
                              detail: tr("Done on \(done) of \(planned) planned days",
                                         "An \(done) von \(planned) geplanten Tagen gemacht")))
        }

        // Goals: the weekly statement and practice that fits the chosen goals.
        var goalValues: [Double] = []
        var goalTexts: [String] = []
        if let rating = d.weekly(.goals) {
            goalValues.append(ratingValue(Double(rating)))
            goalTexts.append(tr("weekly check \(rating) of 5", "Wochen-Check \(rating) von 5"))
        }
        if d.settings.hasGoals, d.hasAnyInput {
            let goalDays = d.inputs.filter { $0.goalMinutes > 0 }.count
            goalValues.append(min(1, Double(goalDays) / 4) * 100)
            goalTexts.append(Text.goalPractice(goalDays))
        }
        if goalValues.isEmpty {
            let detail: String
            if d.settings.hasGoals {
                detail = tr("Nothing logged for your goals in these days.", "In diesen Tagen nichts für deine Ziele festgehalten.")
            } else if d.check != nil {
                detail = d.weeklyMissing
            } else {
                detail = tr("Choose goals in Maria or do the weekly check to fill this.",
                            "Wähle Ziele in Maria oder mach den Wochen-Check, dann füllt sich das.")
            }
            parts.append(Part(id: "goals", weight: 10, value: nil, detail: detail))
        } else {
            parts.append(Part(id: "goals", weight: 10, value: mean(goalValues), detail: Text.sentence(Text.list(goalTexts))))
        }

        // Weekly check: calm, energy and focus.
        let weeklyItems: [MindWeeklyItem] = [.calm, .energy, .focus]
        let answered = weeklyItems.compactMap { item in d.weekly(item).map { (item, $0) } }
        if answered.isEmpty {
            parts.append(Part(id: "weekly", weight: 20, value: nil, detail: d.weeklyMissing))
        } else {
            let values = answered.map { ratingValue(Double($0.1)) }
            let items = answered.map { "\(Text.itemLabel($0.0)) \($0.1)" }.joined(separator: ", ")
            parts.append(Part(id: "weekly", weight: 20, value: mean(values),
                              detail: "\(d.weeklyWhen): \(items) " + tr("(of 5)", "(von 5)")))
        }

        let selfReport = !moods.isEmpty || !d.checkIns.isEmpty || !answered.isEmpty
        return score(.mind, parts: parts, selfReport: selfReport,
                     hint: tr("Do a few check-ins or the weekly check, then Maria can show your Mind score.",
                              "Mach ein paar Check-ins oder den Wochen-Check, dann kann Maria deinen Mind-Wert zeigen."))
    }

    // MARK: - Soul

    static func soulScore(_ d: WindowData) -> MindScore {
        var parts: [Part] = []

        // Meaning: the weekly statement and the journal's "how meaningful did the day feel".
        var meaningValues: [Double] = []
        var meaningTexts: [String] = []
        if let rating = d.weekly(.meaning) {
            meaningValues.append(ratingValue(Double(rating)))
            meaningTexts.append(tr("weekly check \(rating) of 5", "Wochen-Check \(rating) von 5"))
        }
        if !d.journalMeaning.isEmpty {
            let average = mean(d.journalMeaning)
            meaningValues.append(ratingValue(average))
            meaningTexts.append(d.journalMeaning.count == 1
                ? tr("1 journal rating \(Text.decimal(average)) of 5",
                     "1 Tagebuch-Bewertung \(Text.decimal(average)) von 5")
                : tr("\(d.journalMeaning.count) journal ratings \(Text.decimal(average)) of 5 on average",
                     "\(d.journalMeaning.count) Tagebuch-Bewertungen im Schnitt \(Text.decimal(average)) von 5"))
        }
        if meaningValues.isEmpty {
            parts.append(Part(id: "meaning", weight: 25, value: nil,
                              detail: tr("Rate in your journal how meaningful the day felt, or do the weekly check.",
                                         "Bewerte im Tagebuch, wie sinnvoll sich der Tag anfühlte, oder mach den Wochen-Check.")))
        } else {
            parts.append(Part(id: "meaning", weight: 25, value: mean(meaningValues),
                              detail: Text.sentence(Text.list(meaningTexts))))
        }

        parts.append(weeklyPart(id: "connection", weight: 20, item: .connection, d))

        // Gratitude: the weekly statement or days with gratitude notes, whichever is higher.
        var gratitudeValues: [Double] = []
        var gratitudeTexts: [String] = []
        if let rating = d.weekly(.gratitude) {
            gratitudeValues.append(ratingValue(Double(rating)))
            gratitudeTexts.append(tr("weekly check \(rating) of 5", "Wochen-Check \(rating) von 5"))
        }
        let gratitudeDays = d.inputs.filter { $0.gratitudeNotes > 0 }.count
        if gratitudeDays > 0 {
            gratitudeValues.append(min(1, Double(gratitudeDays) / 3) * 100)
            gratitudeTexts.append(gratitudeDays == 1
                ? tr("gratitude on 1 day", "Dankbarkeit an 1 Tag")
                : tr("gratitude on \(gratitudeDays) days", "Dankbarkeit an \(gratitudeDays) Tagen"))
        }
        if let best = gratitudeValues.max() {
            parts.append(Part(id: "gratitude", weight: 20, value: best, detail: Text.sentence(Text.list(gratitudeTexts))))
        } else {
            parts.append(Part(id: "gratitude", weight: 20, value: nil,
                              detail: tr("A gratitude entry in your journal or the weekly check fills this.",
                                         "Ein Dankbarkeits-Eintrag im Tagebuch oder der Wochen-Check füllt das.")))
        }

        parts.append(weeklyPart(id: "values", weight: 15, item: .values, d))

        // Stillness & heart: days with a heart practice or a journal entry. No penalty for people who never do these.
        let stillDays = d.inputs.filter { $0.heartPractices > 0 || $0.journalEntries > 0 }.count
        if stillDays == 0 {
            parts.append(Part(id: "stillness", weight: 20, value: nil,
                              detail: tr("A journal entry or a heart practice fills this.",
                                         "Ein Tagebucheintrag oder eine Herzensübung füllt das.")))
        } else {
            parts.append(Part(id: "stillness", weight: 20, value: min(1, Double(stillDays) / 4) * 100,
                              detail: tr("Journal or heart practice on \(stillDays) of \(windowDays) days",
                                         "Tagebuch oder Herzensübung an \(stillDays) von \(windowDays) Tagen")))
        }

        let soulItems: [MindWeeklyItem] = [.meaning, .connection, .gratitude, .values]
        let selfReport = soulItems.contains { d.weekly($0) != nil } || !d.journalMeaning.isEmpty
        return score(.soul, parts: parts, selfReport: selfReport,
                     hint: tr("Do the weekly check or rate in your journal how meaningful the day felt, then Maria can show your Soul score.",
                              "Mach den Wochen-Check oder bewerte im Tagebuch, wie sinnvoll sich der Tag anfühlte, dann kann Maria deinen Soul-Wert zeigen."))
    }

    /// A part that only the weekly check fills.
    static func weeklyPart(id: String, weight: Int, item: MindWeeklyItem, _ d: WindowData) -> Part {
        guard let rating = d.weekly(item) else { return Part(id: id, weight: weight, value: nil, detail: d.weeklyMissing) }
        return Part(id: id, weight: weight, value: ratingValue(Double(rating)),
                    detail: "\(d.weeklyWhen): \(rating) " + tr("of 5", "von 5"))
    }

    // MARK: - Combining

    /// One component while it is worked out: weight in percent so sums stay exact.
    struct Part {
        let id: String
        let weight: Int
        let value: Double?
        let detail: String
    }

    static func score(_ side: MindSide, parts: [Part], selfReport: Bool, hint: String) -> MindScore {
        let components = parts.map { part in
            MindComponent(id: part.id, title: title(of: part.id), detail: part.detail,
                          weight: Double(part.weight) / 100, value: part.value.map { Int(clamp($0).rounded()) })
        }
        let available = parts.compactMap { part in part.value.map { (part.weight, clamp($0)) } }
        let coverage = available.reduce(0) { $0 + $1.0 }
        var value: Int?
        if coverage >= minimumCoverage, selfReport {
            let weighted = sum(available.map { Double($0.0) * $0.1 })
            value = min(100, max(0, Int((weighted / Double(coverage)).rounded())))
        }
        return MindScore(side: side, value: value, coverage: Double(coverage) / 100, components: components,
                         missingHint: value == nil ? hint : nil)
    }

    static func title(of id: String) -> String {
        switch id {
        case "mood": return tr("Mood", "Stimmung")
        case "calm": return tr("Calm", "Ruhe")
        case "practice": return tr("Practice", "Übung")
        case "lift": return tr("Mood lift", "Wirkung der Übungen")
        case "rhythm": return tr("Morning routine", "Morgenroutine")
        case "goals": return tr("Goals", "Ziele")
        case "weekly": return tr("Weekly check", "Wochen-Check")
        case "meaning": return tr("Meaning", "Sinn")
        case "connection": return tr("Connection", "Verbundenheit")
        case "gratitude": return tr("Gratitude", "Dankbarkeit")
        case "values": return tr("Values", "Werte")
        case "stillness": return tr("Stillness & heart", "Stille & Herz")
        default: return id
        }
    }

    // MARK: - Values

    /// States that mean a restless mind in a check-in.
    static let tenseStates: Set<String> = [
        MindState.racing.rawValue, MindState.worried.rawValue, MindState.scattered.rawValue,
        MindState.irritated.rawValue, MindState.selfCritical.rawValue, MindState.heavy.rawValue,
        MindState.foggy.rawValue,
    ]

    static func tenseCount(_ signal: MindCheckInSignal) -> Int {
        Set(signal.mindStates).intersection(tenseStates).count
    }

    /// 100 for a calm, clear check-in; less for each restless state (at most four count) and for "wound up".
    static func calmValue(_ signal: MindCheckInSignal) -> Double {
        var value = 100 - 18 * min(4, tenseCount(signal))
        if signal.energy >= 4 && signal.pleasantness <= 2 { value -= 25 }
        if signal.mindStates.contains(MindState.clear.rawValue) { value += 15 }
        return Double(min(100, max(0, value)))
    }

    /// A 1…5 rating (or an average of them) on 0…100.
    static func ratingValue(_ rating: Double) -> Double { (rating - 1) / 4 * 100 }

    static func clamp(_ value: Double) -> Double { min(100, max(0, value)) }

    /// Sum in a fixed order, so the same numbers give the same result whatever order they came in.
    static func sum(_ values: [Double]) -> Double { values.sorted().reduce(0, +) }

    static func mean(_ values: [Double]) -> Double { values.isEmpty ? 0 : sum(values) / Double(values.count) }

    static func mean(_ values: [Int]) -> Double {
        values.isEmpty ? 0 : Double(values.reduce(0, +)) / Double(values.count)
    }

    // MARK: - Prepared input

    /// The inputs by day (duplicates merged, malformed days dropped) and the valid weekly checks, newest first.
    struct Prepared {
        let days: [String: MindDayInput]
        let weekly: [MindWeeklyCheck]

        init(days: [MindDayInput], weekly: [MindWeeklyCheck]) {
            var groups: [String: [MindDayInput]] = [:]
            for input in days {
                guard let day = MindDays.day(input.day, adding: 0) else { continue }
                groups[day, default: []].append(input)
            }
            var merged: [String: MindDayInput] = [:]
            for (day, inputs) in groups { merged[day] = MindScoreEngine.merge(inputs, day: day) }
            self.days = merged

            let valid: [MindWeeklyCheck] = weekly.compactMap { check in
                guard let day = MindDays.day(check.day, adding: 0),
                      MindWeeklyItem.allCases.contains(where: { check.value($0) != nil }) else { return nil }
                var copy = check
                copy.day = day
                return copy
            }
            self.weekly = valid.sorted { a, b in
                if a.day != b.day { return a.day > b.day }
                if a.date != b.date { return a.date > b.date }
                return a.id.uuidString > b.id.uuidString
            }
        }

        /// The newest check answered on `day` or in the 13 days before it, and how many days ago that was.
        func weeklyCheck(for day: String) -> (check: MindWeeklyCheck, daysAgo: Int)? {
            let recent = MindDays.window(endingOn: day, count: MindScoreEngine.weeklyDays)
            for check in weekly {
                if let index = recent.firstIndex(of: check.day) { return (check, recent.count - 1 - index) }
            }
            return nil
        }
    }

    /// Several inputs for one day as one: counts and minutes add up, lists join, flags combine. Broken amounts
    /// (negative, not finite) count as nothing; a day has at most 24 hours of minutes.
    static func merge(_ inputs: [MindDayInput], day: String) -> MindDayInput {
        func amount(_ value: Double) -> Double { value.isFinite ? min(minutesPerDay, max(0, value)) : 0 }
        var merged = MindDayInput(day: day)
        merged.mindfulMinutes = min(minutesPerDay, sum(inputs.map { amount($0.mindfulMinutes) }))
        merged.goalMinutes = min(minutesPerDay, sum(inputs.map { amount($0.goalMinutes) }))
        for input in inputs {
            merged.checkIns += input.checkIns
            merged.sessionMoodsAfter += input.sessionMoodsAfter
            merged.moodLifts += input.moodLifts
            merged.routinePlanned = merged.routinePlanned || input.routinePlanned
            merged.routineDone = merged.routineDone || input.routineDone
            merged.journalEntries += max(0, input.journalEntries)
            merged.journalMoods += input.journalMoods
            merged.journalMeaning += input.journalMeaning
            merged.gratitudeNotes += max(0, input.gratitudeNotes)
            merged.heartPractices += max(0, input.heartPractices)
        }
        return merged
    }

    // MARK: - The window's data

    /// What the seven days hold, already checked (ratings within 1…5, lifts within −4…4).
    struct WindowData {
        let inputs: [MindDayInput]
        let check: (check: MindWeeklyCheck, daysAgo: Int)?
        let hadWeekly: Bool
        let settings: MindScoreSettings

        let checkIns: [MindCheckInSignal]
        let checkInMoods: [Int]
        let sessionMoods: [Int]
        let journalMoods: [Int]
        let journalMeaning: [Int]
        let lifts: [Int]
        let hasAnyInput: Bool

        init(inputs: [MindDayInput], check: (check: MindWeeklyCheck, daysAgo: Int)?, hadWeekly: Bool,
             settings: MindScoreSettings) {
            self.inputs = inputs
            self.check = check
            self.hadWeekly = hadWeekly
            self.settings = settings
            let rating = 1...5
            let allCheckIns = inputs.flatMap(\.checkIns)
            checkIns = allCheckIns.filter { rating.contains($0.energy) && rating.contains($0.pleasantness) }
            checkInMoods = allCheckIns.map(\.pleasantness).filter(rating.contains)
            sessionMoods = inputs.flatMap(\.sessionMoodsAfter).filter(rating.contains)
            journalMoods = inputs.flatMap(\.journalMoods).filter(rating.contains)
            journalMeaning = inputs.flatMap(\.journalMeaning).filter(rating.contains)
            lifts = inputs.flatMap(\.moodLifts).filter((-4...4).contains)
            hasAnyInput = inputs.contains { input in
                !input.checkIns.isEmpty || !input.sessionMoodsAfter.isEmpty || !input.moodLifts.isEmpty
                    || input.mindfulMinutes > 0 || input.goalMinutes > 0 || input.routinePlanned || input.routineDone
                    || input.journalEntries > 0 || !input.journalMoods.isEmpty || !input.journalMeaning.isEmpty
                    || input.gratitudeNotes > 0 || input.heartPractices > 0
            }
        }

        /// The daily goal in minutes, at least one.
        var goalMinutes: Double {
            let goal = settings.dailyGoalMinutes
            return goal.isFinite ? min(MindScoreEngine.minutesPerDay, max(1, goal)) : MindScoreSettings().dailyGoalMinutes
        }

        func weekly(_ item: MindWeeklyItem) -> Int? { check?.check.value(item) }

        /// "Weekly check 3 days ago" / "Wochen-Check vor 3 Tagen".
        var weeklyWhen: String {
            switch check?.daysAgo ?? 0 {
            case 0: return tr("Weekly check today", "Wochen-Check heute")
            case 1: return tr("Weekly check yesterday", "Wochen-Check gestern")
            case let days: return tr("Weekly check \(days) days ago", "Wochen-Check vor \(days) Tagen")
            }
        }

        var weeklyMissing: String {
            if check != nil { return tr("Skipped in the weekly check.", "Im Wochen-Check übersprungen.") }
            if hadWeekly {
                return tr("No weekly check in the last \(MindScoreEngine.weeklyDays) days.",
                          "Kein Wochen-Check in den letzten \(MindScoreEngine.weeklyDays) Tagen.")
            }
            return tr("No weekly check yet.", "Noch kein Wochen-Check.")
        }
    }

    // MARK: - Texts

    /// Detail texts. Numbers are formatted here (not by the process locale) so every device writes the same.
    enum Text {
        /// One decimal; German uses a decimal comma.
        static func decimal(_ value: Double) -> String {
            guard let tenths = tenths(value) else { return "-" }
            let magnitude = abs(tenths)
            return (tenths < 0 ? "-" : "") + "\(magnitude / 10)" + tr(".", ",") + "\(magnitude % 10)"
        }

        /// One decimal with a sign: "+0.5", "-1.0", "0.0".
        static func signed(_ value: Double) -> String {
            let text = decimal(value)
            return (tenths(value) ?? 0) > 0 ? "+" + text : text
        }

        /// `value` in tenths, rounded; nil when it is not a number.
        static func tenths(_ value: Double) -> Int? {
            value.isFinite ? Int((min(1e9, max(-1e9, value)) * 10).rounded()) : nil
        }

        /// A whole number without decimals, otherwise one decimal.
        static func amount(_ value: Double) -> String {
            value == value.rounded() && abs(value) < 1_000_000 ? "\(Int(value))" : decimal(value)
        }

        static func checkIns(_ count: Int) -> String {
            count == 1 ? tr("1 check-in", "1 Check-in") : tr("\(count) check-ins", "\(count) Check-ins")
        }

        static func sessions(_ count: Int) -> String {
            count == 1 ? tr("1 session", "1 Sitzung") : tr("\(count) sessions", "\(count) Sitzungen")
        }

        static func journalEntries(_ count: Int) -> String {
            count == 1 ? tr("1 journal entry", "1 Tagebucheintrag") : tr("\(count) journal entries", "\(count) Tagebucheinträge")
        }

        static func goalPractice(_ days: Int) -> String {
            switch days {
            case 0: return tr("no practice for your goals", "keine Übung für deine Ziele")
            case 1: return tr("practice for your goals on 1 day", "Übung für deine Ziele an 1 Tag")
            default: return tr("practice for your goals on \(days) days", "Übung für deine Ziele an \(days) Tagen")
            }
        }

        static func itemLabel(_ item: MindWeeklyItem) -> String {
            switch item {
            case .calm: return tr("calm", "Ruhe")
            case .energy: return tr("energy", "Energie")
            case .focus: return tr("focus", "Fokus")
            case .goals: return tr("goals", "Ziele")
            case .meaning: return tr("meaning", "Sinn")
            case .connection: return tr("connection", "Verbundenheit")
            case .gratitude: return tr("gratitude", "Dankbarkeit")
            case .values: return tr("values", "Werte")
            }
        }

        static func list(_ parts: [String]) -> String { parts.joined(separator: ", ") }

        /// The first letter in upper case ("weekly check 4 of 5" → "Weekly check 4 of 5").
        static func sentence(_ text: String) -> String {
            guard let first = text.first else { return text }
            return first.uppercased() + text.dropFirst()
        }
    }
}
