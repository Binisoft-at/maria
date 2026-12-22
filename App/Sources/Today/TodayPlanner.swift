import SwiftUI
import SwiftData
import MariaCore

/// Decides what Today puts first – one clear "do this now", in this order: whatever is already running, a break
/// the focus cycle is waiting for, the morning routine in the morning, the practice your last check-in picked,
/// something overdue, then the best fit for the moment of the day (with "something else" to shuffle).
@MainActor
enum TodayPlanner {
    struct Plan {
        var now: StartAction?
        /// The hero is a suggestion that "something else" can swap.
        var canShuffle = false
        /// The hero came from the check-in (it offers "check in again").
        var fromCheckIn = false
    }

    static func plan(app: AppModel, practices: [Practice], digest: JournalDigest, checkIn: CheckInRecord?,
                     now date: Date, shift: Int) -> Plan {
        let moment = DayMoment(date: date)

        // 1. Something is running in its pill.
        if let player = app.player, player.isActive, !app.isPlayerPresented {
            let spec = player.spec
            return Plan(now: StartAction(
                id: "resume-player", eyebrow: tr("Now playing", "Läuft gerade"), title: spec.title,
                detail: tr("\(TimeCode.clock(player.remaining)) left", "noch \(TimeCode.clock(player.remaining))"),
                verb: tr("Continue", "Weiter"), verbSymbol: "arrow.up.forward", tint: spec.palette.middle,
                art: .generated(seed: spec.id, palette: spec.palette, motif: spec.artMotif), target: .resumePlayer))
        }
        if let routine = app.routine, routine.isActive, !app.isRoutinePresented {
            return Plan(now: StartAction(
                id: "resume-routine", eyebrow: tr("In progress", "Läuft gerade"), title: routine.routine.displayTitle,
                detail: routine.currentStep?.displayTitle ?? "",
                verb: tr("Continue", "Weiter"), verbSymbol: "arrow.up.forward", tint: Color(hex: 0xC8553D),
                art: .sunrise, target: .resumeRoutine))
        }

        // 2. The focus cycle calls for its break.
        if case .breakDue = app.focus.state, let id = app.focus.dueBreakPracticeID,
           let due = practices.first(where: { $0.externalID == id }) {
            return Plan(now: StartAction(
                id: "break-\(id)", eyebrow: tr("Break time", "Pausenzeit"), title: due.title,
                detail: app.focus.dueBreakIsLong ? tr("100 minutes of work done · \(due.durationText)", "100 Minuten Arbeit geschafft · \(due.durationText)")
                                                 : tr("50 minutes of work done · \(due.durationText)", "50 Minuten Arbeit geschafft · \(due.durationText)"),
                tint: due.palette.middle, art: .practice(due), target: .focusBreak))
        }

        // 3. Morning: the routine, until it is done.
        let store = RoutineStore.shared
        let morning = store.morning
        if moment == .earlyMorning || moment == .morning, !morning.activeSteps.isEmpty, !digest.isDoneToday(morning.logID) {
            let steps = morning.activeSteps.count
            let count: String = steps == 1 ? tr("1 step", "1 Schritt") : tr("\(steps) steps", "\(steps) Schritte")
            let length: String = TimeCode.minutes(store.resolved(morning).estimatedSeconds)
            return Plan(now: StartAction(
                id: "routine-morning", eyebrow: tr("Your morning", "Dein Morgen"), title: tr("Morning routine", "Morgenroutine"),
                detail: count + " · ≈ " + length, verb: tr("Start routine", "Routine starten"),
                tint: Color(hex: 0xC8553D), art: .sunrise, target: .routine(morning.id),
                streak: digest.routineStreak(morning.logID)))
        }

        // 4. The last check-in (within three hours) picked something.
        if let checkIn, checkIn.date.timeIntervalSince(date) > -3 * 3600, let pick = checkIn.result.primary,
           let practice = practices.first(where: { $0.externalID == pick.practiceID }), !digest.isDoneToday(practice.externalID) {
            return Plan(now: StartAction(
                id: "checkin-\(practice.externalID)", eyebrow: tr("From your check-in", "Aus deinem Check-in"),
                title: practice.title, detail: checkIn.result.quadrant.title + " · " + tr("\(pick.minutes) min", "\(pick.minutes) Min."),
                tint: practice.palette.middle, art: .practice(practice), target: .practice(practice)),
                fromCheckIn: true)
        }

        // 5. Planned and overdue.
        if let overdue = practices.filter({ $0.isOverdue }).max(by: { $0.priority < $1.priority }) {
            return Plan(now: StartAction(
                id: "planned-\(overdue.externalID)", eyebrow: tr("Planned", "Geplant"), title: overdue.title,
                detail: overdue.subtitle.isEmpty ? overdue.durationText : overdue.subtitle,
                tint: overdue.palette.middle, art: .practice(overdue), target: .practice(overdue)))
        }

        // 6. The best fit for this moment.
        let candidates = Self.ranked(practices, moment: moment, today: Calendar.current.startOfDay(for: date))
        guard !candidates.isEmpty else { return Plan() }
        let pick = candidates[abs(shift) % candidates.count]
        return Plan(now: StartAction(
            id: "suggest-\(pick.externalID)", eyebrow: eyebrow(for: moment), title: pick.title,
            detail: detail(for: pick),
            tint: pick.palette.middle, art: .practice(pick), target: .practice(pick)),
            canShuffle: candidates.count > 1)
    }

    /// "5 min · end the day in thanks": the length once – most subtitles already begin with it.
    static func detail(for practice: Practice) -> String {
        let subtitle = practice.subtitle.trimmingCharacters(in: .whitespaces)
        let duration = practice.durationText
        if subtitle.isEmpty { return duration }
        if subtitle.range(of: duration, options: [.anchored, .caseInsensitive]) != nil { return subtitle }
        return duration + " · " + subtitle
    }

    /// The moment's kinds for proactive suggestions. Prayer only for people who chose it (the "Prayer" goal) – then
    /// first in the evening and the early morning; spiritual content is never proposed unasked.
    static func suggestedKinds(for moment: DayMoment) -> [PracticeKind] {
        let kinds = moment.suggestedKinds.filter { $0 != .prayer }
        guard SuggestionRule.prayerChosen, moment == .evening || moment == .earlyMorning else { return kinds }
        return [.prayer] + kinds
    }

    /// Best practices for this moment: the moment's kinds and your goals, favourites and priority up, things you
    /// already did today down. Spiritual practices only when `SuggestionRule` allows proposing them.
    static func ranked(_ practices: [Practice], moment: DayMoment, today: Date) -> [Practice] {
        let goalKinds = Set(UserGoal.saved.flatMap(\.kinds))
        let kinds = suggestedKinds(for: moment)
        func score(_ p: Practice) -> Double {
            var s = 0.0
            if let index = kinds.firstIndex(of: p.kind) { s += Double(4 - min(index, 3)) * 1.5 }
            if goalKinds.contains(p.kind) { s += 2 }
            if p.isFavorite { s += 1.5 }
            s += Double(p.priority) * 0.5
            if let last = p.lastPlayedAt, last >= today { s -= 3 }
            return s
        }
        // Each practice scored once (not twice per comparison while sorting).
        var scored: [(practice: Practice, score: Double)] = []
        for practice in practices where SuggestionRule.mayPropose(practice) {
            let value = score(practice)
            if value > 0 { scored.append((practice: practice, score: value)) }
        }
        scored.sort { (a: (practice: Practice, score: Double), b: (practice: Practice, score: Double)) -> Bool in
            if a.score != b.score { return a.score > b.score }
            return a.practice.title < b.practice.title
        }
        return scored.prefix(6).map { $0.practice }
    }

    /// What Maria's card on Today says – decided only from the journal digest and the clock (no model, nothing stored):
    /// a first visit, a return after a pause, or a normal day.
    static func buddyState(digest: JournalDigest, hasPractices: Bool, now: Date, calendar: Calendar = .current) -> TodayBuddyState {
        guard digest.isLoaded else { return .normal }
        if digest.sessionCount == 0 { return hasPractices ? .firstUse : .normal }
        guard let newest = digest.days.max(),
              let gap = calendar.dateComponents([.day], from: calendar.startOfDay(for: newest), to: calendar.startOfDay(for: now)).day
        else { return .normal }
        // Three calendar days or more without a session. Gone again with the next logged session.
        return gap >= 3 ? .reentry : .normal
    }

    private static func eyebrow(for moment: DayMoment) -> String {
        switch moment {
        case .earlyMorning, .morning: return tr("For your morning", "Für deinen Morgen")
        case .midday: return tr("For your midday", "Für deinen Mittag")
        case .afternoon: return tr("For your afternoon", "Für deinen Nachmittag")
        case .evening: return tr("For your evening", "Für deinen Abend")
        case .night: return tr("For the night", "Für die Nacht")
        }
    }
}

/// The words on Today's buddy card. Passive: a card on Today, never a notification, never about missed days.
enum TodayBuddyState: Equatable {
    /// The moment's greeting and invitation.
    case normal
    /// No session in the journal yet: "Pick a session that suits you today."
    case firstUse
    /// Back after a pause of three days or more: "You can start with a short moment."
    case reentry
}

/// Today's clock. Screenshot runs can set it (`-MariaNow 07:30`) to show the morning or the evening page.
enum TodayClock {
    static func now() -> Date {
        #if DEBUG
        if let raw = UserDefaults.standard.string(forKey: "MariaNow") {
            let parts = raw.split(separator: ":").compactMap { Int($0) }
            if parts.count == 2,
               let date = Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: Date()) {
                return date
            }
        }
        #endif
        return Date()
    }
}
