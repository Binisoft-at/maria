import SwiftUI
import SwiftData
import WatchKit
import MariaCore

/// A home card as it is – or scrollable at the large accessibility text sizes, where it no longer fits a page.
struct WatchCardFit<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        if typeSize.isAccessibilitySize {
            ScrollView { content }
        } else {
            content
        }
    }
}

// MARK: - Page 1: Now

/// The first page: the one thing that fits now, with a big Start (double tap starts it, too).
struct WatchNowCard: View {
    let pick: WatchPick
    let snapshot: WatchHomeSnapshot
    let goal: Int
    /// The page is on screen – only then does the double tap start it.
    let isFront: Bool
    let start: () -> Void
    let breatheShort: () -> Void

    var body: some View {
        WatchCardFit {
            if case .allDone = pick {
                allDone
            } else {
                card
            }
        }
        .foregroundStyle(.white)
        .scenePadding(.horizontal)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(symbolTint)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(.white.opacity(0.18)))
                    .accessibilityHidden(true)
                Text(verbatim: title)
                    .font(.title3.bold())
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
            }
            HStack(spacing: 10) {
                detailRow
                Spacer(minLength: 0)
                if streak > 0 {
                    StreakChip(days: streak)
                }
            }
            .font(.footnote.weight(.semibold))
            .opacity(0.9)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(verbatim: eyebrow + ", " + detail))
            Spacer(minLength: 0)
            Button(action: start) {
                Image(systemName: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(buttonTint)
            .handGestureShortcut(.primaryAction, isEnabled: isFront)
            .accessibilityLabel(Text(verbatim: tr("Start", "Starten")))
            .accessibilityHint(Text(verbatim: tr("Starts \(title)", "Startet \(title)")))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Today's goal is met: the ring, and a short breather if you like. Laid out like the other cards (ring beside
    /// the words) – a big ring on its own line pushed the button off the 40 mm screen.
    private var allDone: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                GoalRing(fraction: 1, lineWidth: 4, tint: .green) {
                    Image(systemName: "checkmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.green)
                }
                .frame(width: 36, height: 36)
                .accessibilityHidden(true)
                Text(verbatim: tr("All done", "Alles erledigt"))
                    .font(.title3.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            // Today's minutes as the one number.
            Text(verbatim: "\(Int(snapshot.todaySeconds / 60))′")
                .font(.system(size: 40, weight: .semibold, design: .rounded).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(Text(verbatim: tr("\(Int(snapshot.todaySeconds / 60)) of \(goal) minutes today",
                                                      "\(Int(snapshot.todaySeconds / 60)) von \(goal) Minuten heute")))
            Spacer(minLength: 0)
            Button(action: breatheShort) {
                HStack(spacing: 4) {
                    Image(systemName: "wind")
                    Text(verbatim: "3′")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .accessibilityLabel(Text(verbatim: tr("Breathe 3 min", "3 Min. atmen")))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var eyebrow: String {
        switch pick {
        case .routine: return tr("This morning", "Heute Morgen")
        case .prayer, .incantation: return tr("Around now", "Jetzt dran")
        case .breathe, .allDone:
            return tr("\(Int(snapshot.todaySeconds / 60)) of \(goal) min today", "\(Int(snapshot.todaySeconds / 60)) von \(goal) Min. heute")
        }
    }

    private var title: String {
        switch pick {
        case .routine(let routine), .prayer(let routine), .incantation(let routine): return routine.displayTitle
        case .breathe: return tr("Breathe", "Atmen")
        case .allDone: return tr("All done", "Alles erledigt")
        }
    }

    private var detail: String {
        switch pick {
        case .routine(let routine):
            let steps = routine.activeSteps.count
            let minutes = max(1, Int((routine.estimatedSeconds / 60).rounded()))
            return tr("\(steps) steps · \(minutes) min", "\(steps) Schritte · \(minutes) Min.")
        case .prayer(let routine), .incantation(let routine):
            return TimeCode.minutes(routine.estimatedSeconds)
        case .breathe(let preset):
            return "\(preset.name) · \(WatchBreatheSetup.savedMinutes(for: preset)) \(tr("min", "Min."))"
        case .allDone:
            return ""
        }
    }

    /// The card's numbers as symbols: steps and minutes – the breathing's name stays a word.
    @ViewBuilder
    private var detailRow: some View {
        switch pick {
        case .routine(let routine):
            let minutes = max(1, Int((routine.estimatedSeconds / 60).rounded()))
            if routine.activeSteps.count > 1 {
                HStack(spacing: 2) {
                    Image(systemName: "list.bullet")
                    Text(verbatim: "\(routine.activeSteps.count)").monospacedDigit()
                }
            }
            minutesChip(minutes)
        case .prayer(let routine), .incantation(let routine):
            minutesChip(max(1, Int((routine.estimatedSeconds / 60).rounded())))
        case .breathe(let preset):
            Text(verbatim: preset.name)
            minutesChip(WatchBreatheSetup.savedMinutes(for: preset))
        case .allDone:
            EmptyView()
        }
    }

    private func minutesChip(_ minutes: Int) -> some View {
        HStack(spacing: 2) {
            Image(systemName: "timer")
            Text(verbatim: "\(minutes)′").monospacedDigit()
        }
    }

    private var symbol: String {
        switch pick {
        case .routine: return "sunrise.fill"
        case .prayer: return "hands.sparkles.fill"
        case .incantation: return "megaphone.fill"
        case .breathe(let preset): return preset.symbol
        case .allDone: return "checkmark"
        }
    }

    private var symbolTint: Color {
        switch pick {
        case .routine: return .yellow
        case .prayer: return .orange
        case .incantation: return .yellow
        case .breathe, .allDone: return .white
        }
    }

    private var buttonTint: Color {
        switch pick {
        case .routine: return .orange
        case .prayer: return .indigo
        case .incantation: return .pink
        case .breathe, .allDone: return Palette.ocean.tint
        }
    }

    private var streak: Int {
        switch pick {
        case .routine: return snapshot.routineStreak
        case .breathe: return snapshot.breathingStreak
        case .prayer, .incantation, .allDone: return 0
        }
    }
}

// MARK: - Page 2: Breathe

/// The favorite breathing: one tap (or a double tap) starts it for the minutes chosen last.
struct WatchBreatheCard: View {
    let preset: NamedBreathPattern
    let minutes: Int
    let streak: Int
    let isFront: Bool
    let start: () -> Void
    let adjust: () -> Void
    let others: () -> Void

    var body: some View {
        WatchCardFit {
            VStack(spacing: 4) {
                HStack(spacing: 8) {
                    BreathOrb(scale: 0.85, animation: nil, animationValue: 0,
                              inner: Color.white.mix(with: Palette.ocean.tint, by: 0.3), outer: Palette.ocean.tint,
                              dimmed: false) {
                        Image(systemName: preset.symbol)
                            .font(.headline)
                            .foregroundStyle(.white)
                    }
                    .frame(width: 44, height: 44)
                    .accessibilityHidden(true)
                    // The streak beside the word, so the card keeps its height on 40 mm.
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(verbatim: tr("Breathe", "Atmen"))
                                .font(.title3.bold())
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Spacer(minLength: 0)
                            if streak > 0 {
                                StreakChip(days: streak, tint: .cyan)
                            }
                        }
                        HStack(spacing: 6) {
                            Text(verbatim: preset.name)
                                .lineLimit(1)
                            HStack(spacing: 2) {
                                Image(systemName: "timer")
                                Text(verbatim: "\(minutes)′").monospacedDigit()
                            }
                            .fixedSize()
                        }
                        .font(.footnote.weight(.semibold))
                        .opacity(0.85)
                        .minimumScaleFactor(0.75)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(verbatim: tr("\(preset.name), \(minutes) minutes", "\(preset.name), \(minutes) Minuten")))
                    }
                }
                Spacer(minLength: 0)
                Button(action: start) {
                    Image(systemName: "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(Palette.ocean.tint)
                .handGestureShortcut(.primaryAction, isEnabled: isFront)
                .accessibilityLabel(Text(verbatim: tr("Start", "Starten")))
                .accessibilityHint(Text(verbatim: tr("Starts \(preset.name) for \(minutes) minutes", "Startet \(preset.name) für \(minutes) Minuten")))
                HStack(spacing: 6) {
                    smallButton(tr("Adjust", "Anpassen"), symbol: "slider.horizontal.3", action: adjust)
                    smallButton(tr("Others", "Andere"), symbol: "list.bullet", action: others)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .foregroundStyle(.white)
        .scenePadding(.horizontal)
    }

    /// A small capsule – the page keeps one big button.
    private func smallButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            FittingLabel(title: title, symbol: symbol)
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 30)
                .background(Capsule().fill(.white.opacity(0.16)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Page 3: Prayers and incantations

/// Your prayers and incantations (from the iPhone): the ones not done yet first, closest to their usual time.
struct WatchPrayersPage: View {
    let prayers: [Routine]
    let incantations: [Routine]
    let snapshot: WatchHomeSnapshot
    let hour: Double
    let soundOn: Bool
    /// Changes when the page should scroll to the incantations.
    let focus: Int
    let start: (Routine) -> Void
    let help: (Routine) -> Void

    private static let incantationsAnchor = "incantations"

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if !prayers.isEmpty {
                    Section {
                        ForEach(sorted(prayers)) { prayer in
                            Button { start(prayer) } label: { prayerRow(prayer) }
                        }
                    } header: {
                        Text(verbatim: tr("Prayers", "Gebete"))
                    }
                }
                if !incantations.isEmpty {
                    Section {
                        ForEach(Array(sorted(incantations).enumerated()), id: \.element.id) { index, incantation in
                            let ready = soundOn && RoutineStore.shared.isPlayable(incantation)
                            Button {
                                if ready { start(incantation) } else { help(incantation) }
                            } label: {
                                incantationRow(incantation, ready: ready)
                            }
                            .id(index == 0 ? Self.incantationsAnchor : incantation.id)
                        }
                    } header: {
                        Text(verbatim: tr("Incantations", "Incantations"))
                    }
                }
            }
            .onAppear {
                if focus > 0 { proxy.scrollTo(Self.incantationsAnchor, anchor: .top) }
            }
            .onChange(of: focus) { _, _ in
                withAnimation { proxy.scrollTo(Self.incantationsAnchor, anchor: .top) }
            }
        }
    }

    /// Not done before done; then the one whose usual time is closest; otherwise the order of your list.
    private func sorted(_ list: [Routine]) -> [Routine] {
        func distance(_ routine: Routine) -> Double {
            guard let usual = snapshot.usualHour[routine.logID] else { return 99 }
            let gap = abs(hour - usual)
            return min(gap, 24 - gap)
        }
        return list.enumerated().sorted { a, b in
            let doneA = snapshot.doneToday.contains(a.element.logID)
            let doneB = snapshot.doneToday.contains(b.element.logID)
            if doneA != doneB { return !doneA }
            let da = distance(a.element), db = distance(b.element)
            if da != db { return da < db }
            return a.offset < b.offset
        }.map(\.element)
    }

    private func prayerRow(_ prayer: Routine) -> some View {
        let done = snapshot.doneToday.contains(prayer.logID)
        return HStack(spacing: 8) {
            Image(systemName: done ? "checkmark.circle.fill" : "hands.sparkles")
                .foregroundStyle(done ? Color.green : Color.orange)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: prayer.displayTitle)
                    .font(.headline)
                    .lineLimit(1)
                Text(verbatim: WatchTime.minutes(prayer.estimatedSeconds))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text(verbatim: TimeCode.minutes(prayer.estimatedSeconds)))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(verbatim: done ? tr("done today", "heute erledigt") : ""))
    }

    private func incantationRow(_ incantation: Routine, ready: Bool) -> some View {
        let done = snapshot.doneToday.contains(incantation.logID)
        let caption: String
        if !soundOn {
            caption = tr("Sound is off", "Ton ist aus")
        } else if !ready {
            caption = tr("Coming from your iPhone …", "Kommt vom iPhone …")
        } else {
            caption = WatchTime.minutes(incantation.estimatedSeconds)
        }
        return HStack(spacing: 8) {
            Image(systemName: done ? "checkmark.circle.fill" : (ready ? "megaphone.fill" : "iphone.and.arrow.forward"))
                .foregroundStyle(done ? Color.green : (ready ? Color.yellow : Color.secondary))
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: incantation.displayTitle)
                    .font(.headline)
                    .lineLimit(1)
                    .opacity(ready ? 1 : 0.7)
                Text(verbatim: caption)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(verbatim: done ? tr("done today", "heute erledigt") : ""))
        .accessibilityHint(Text(verbatim: ready ? "" : tr("Shows why it can't play yet", "Zeigt, warum sie noch nicht spielt")))
    }
}

/// Why an incantation doesn't play yet – and a way to ask the iPhone again.
struct WatchIncantationHelp: View {
    let incantation: Routine
    let soundOn: Bool
    @State private var requested = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: soundOn ? "iphone.and.arrow.forward" : "speaker.slash.fill")
                    .font(.title2)
                    .foregroundStyle(.yellow)
                    .accessibilityHidden(true)
                Text(verbatim: incantation.displayTitle)
                    .font(.headline)
                Text(verbatim: soundOn
                     ? tr("The recording is still on its way. Open Maria on your iPhone – recordings come over while both are nearby.",
                          "Die Aufnahme ist noch unterwegs. Öffne Maria auf dem iPhone – Aufnahmen kommen, solange beide in der Nähe sind.")
                     : tr("Sound is off on the watch. Turn it on in the settings to play incantations.",
                          "Der Ton ist auf der Watch aus. Schalte ihn in den Einstellungen ein, um Incantations zu spielen."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if soundOn {
                    if requested {
                        Label {
                            Text(verbatim: tr("Asked your iPhone", "iPhone gefragt"))
                        } icon: {
                            Image(systemName: "checkmark.circle.fill")
                        }
                        .font(.footnote)
                        .foregroundStyle(.green)
                    } else if WatchBridge.isPhoneReachable {
                        Button {
                            let missing = RoutineAudio.names(in: incantation, includeMusic: false).filter { !RoutineAudio.exists($0) }
                            WatchBridge.shared.requestRoutineAudio(missing)
                            WKInterfaceDevice.current().play(.click)
                            requested = true
                        } label: {
                            Label {
                                Text(verbatim: tr("Request again", "Erneut anfragen"))
                            } icon: {
                                Image(systemName: "arrow.clockwise")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                    } else {
                        Text(verbatim: tr("Your iPhone isn't reachable right now.", "Dein iPhone ist gerade nicht erreichbar."))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(Text(verbatim: tr("Incantation", "Incantation")))
    }
}

// MARK: - Page 4: Practices

/// Breaks, the timer, the library, logging and your favorites.
struct WatchPracticesPage: View {
    let favorites: [Practice]
    let startBuiltIn: (String) -> Void
    let start: (Practice) -> Void

    var body: some View {
        List {
            Section("Breaks") {
                breakRow("Short Ultra-Rest", "8 min", "cup.and.saucer", id: "ultra-rest-short")
                breakRow("Long Ultra-Rest", "16 min", "cup.and.saucer.fill", id: "ultra-rest-long")
            }
            Section {
                NavigationLink(value: WatchRoute.timer) {
                    Label("Silent timer", systemImage: "timer")
                }
                NavigationLink(value: WatchRoute.library) {
                    Label("Library", systemImage: "books.vertical")
                }
                NavigationLink(value: WatchRoute.log) {
                    Label("Log a session", systemImage: "plus.circle")
                }
            }
            if !favorites.isEmpty {
                Section("Favorites") {
                    ForEach(favorites) { practice in
                        Button {
                            start(practice)
                        } label: {
                            HStack {
                                Image(systemName: practice.symbol).foregroundStyle(practice.palette.tint)
                                VStack(alignment: .leading) {
                                    Text(practice.title).lineLimit(2)
                                    Text(practice.durationText).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func breakRow(_ title: LocalizedStringKey, _ subtitle: LocalizedStringKey, _ symbol: String, id: String) -> some View {
        Button {
            startBuiltIn(id)
        } label: {
            HStack {
                Image(systemName: symbol).font(.title3).foregroundStyle(Palette.stillwater.bottom)
                VStack(alignment: .leading) {
                    Text(title)
                    Text(subtitle).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - Page 5: Today

/// Today's ring, the days in a row (only the counters that run) and the last sessions. Before the first session Maria
/// sits where the last sessions will be – still, with one line (buddy design v1.0: static on the watch).
struct WatchTodayPage: View {
    let snapshot: WatchHomeSnapshot
    let goal: Int
    let recent: [SessionLog]
    /// "A short moment is enough": over to the breathing page.
    var breathe: () -> Void = {}
    @AppStorage("watch.heartRate.cardDone") private var healthCardDone = false
    @State private var asking = false

    /// One counter: its days, symbol and colour, and what VoiceOver says after the number.
    private struct StreakItem: Identifiable {
        let id: String
        let days: Int
        let tint: Color
        let label: String
    }

    /// The counters that run – a pause shows none instead of zeros.
    private var streaks: [StreakItem] {
        let all = [
            StreakItem(id: "flame.fill", days: snapshot.streak, tint: .orange, label: tr("days in a row", "Tage in Folge")),
            StreakItem(id: "wind", days: snapshot.breathingStreak, tint: .cyan, label: tr("days of breathing in a row", "Tage Atmen in Folge")),
            StreakItem(id: "sunrise.fill", days: snapshot.routineStreak, tint: .yellow,
                       label: tr("mornings with the routine in a row", "Morgen mit Routine in Folge")),
        ]
        return all.filter { $0.days > 0 }
    }

    var body: some View {
        List {
            Section {
                TodayRing(seconds: snapshot.todaySeconds, goalMinutes: goal, streak: snapshot.streak)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
            Section {
                let running = streaks
                if running.isEmpty {
                    // No counter runs (a pause, or nothing yet): no zeros – one gentle way in.
                    Button(action: breathe) {
                        Label {
                            Text(verbatim: tr("A short moment is enough.", "Ein kurzer Moment reicht."))
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "wind")
                                .foregroundStyle(Tone.accentText)
                        }
                        .font(.footnote)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .accessibilityHint(Text(verbatim: tr("Opens Breathe", "Öffnet Atmen")))
                } else {
                    HStack(spacing: 4) {
                        ForEach(running) { item in
                            streakCell(item.days, symbol: item.id, tint: item.tint, label: item.label)
                        }
                    }
                    .listRowBackground(Color.clear)
                }
            }
            // The pulse permission once, in context: what it is for, then the system's question.
            if HeartRateMonitor.needsAuthorization && !healthCardDone {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Label {
                            Text(verbatim: tr("Pulse during sessions", "Puls während der Übungen"))
                        } icon: {
                            Image(systemName: "heart.fill").foregroundStyle(.red)
                        }
                        .font(.headline)
                        Text(verbatim: tr("See how your pulse settles – it stays on your watch.", "Sieh, wie dein Puls ruhiger wird – er bleibt auf deiner Watch."))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Button {
                            asking = true
                            Task {
                                await HeartRateMonitor.requestAuthorizationIfNeeded()
                                asking = false
                                healthCardDone = true
                            }
                        } label: {
                            Text(verbatim: tr("Allow", "Erlauben")).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(.red)
                        .disabled(asking)
                        Button {
                            healthCardDone = true
                        } label: {
                            Text(verbatim: tr("Not now", "Jetzt nicht")).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                }
            }
            if recent.isEmpty {
                if BuddyPresence.current.showsFigure {
                    Section {
                        HStack(alignment: .center, spacing: 8) {
                            BuddyAvatar(size: 28)
                            Text(verbatim: tr("Pick a session that suits you today.", "Wähle eine Sitzung, die heute zu dir passt."))
                                .font(.footnote)
                                .foregroundStyle(Tone.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .listRowBackground(Color.clear)
                    }
                }
            } else {
                Section("Recent") {
                    ForEach(recent) { log in
                        VStack(alignment: .leading) {
                            Text(log.title).font(.footnote).lineLimit(1)
                            Text("\(WatchTime.minutes(log.durationSeconds)) · \(log.startedAt.formatted(.relative(presentation: .named)))")
                                .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func streakCell(_ days: Int, symbol: String, tint: Color, label: String) -> some View {
        VStack(spacing: 2) {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tint)
            Text(verbatim: "\(days)")
                .font(.headline.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Tone.surface))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(days) \(label)"))
    }
}

/// Today's minutes towards the goal – read as one sentence by VoiceOver.
struct TodayRing: View {
    let seconds: Double
    let goalMinutes: Int
    let streak: Int

    var body: some View {
        let fraction = min(1, seconds / Double(max(1, goalMinutes) * 60))
        let minutes = Int(seconds / 60)
        VStack(spacing: 4) {
            GoalRing(fraction: fraction, lineWidth: 8, track: Palette.stillwater.middle.opacity(0.35), tint: Palette.stillwater.bottom) {
                Text(verbatim: "\(minutes)′")
                    .font(.title2.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .frame(width: 76, height: 76)
            HStack(spacing: 3) {
                Image(systemName: "target")
                Text(verbatim: "\(goalMinutes)′").monospacedDigit()
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: streak > 0
            ? tr("\(minutes) of \(goalMinutes) minutes today, \(streak)-day streak", "\(minutes) von \(goalMinutes) Minuten heute, \(streak) Tage in Folge")
            : tr("\(minutes) of \(goalMinutes) minutes today", "\(minutes) von \(goalMinutes) Minuten heute")))
    }
}

// MARK: - Settings

/// Sound, goal, Health and iCloud – behind the gear on the home screen.
struct WatchSettingsView: View {
    @AppStorage("watch.goal") private var goal = 15
    @AppStorage("health.enabled") private var healthEnabled = false
    @AppStorage(WatchSound.enabledKey) private var soundOn = true
    @AppStorage(WatchSound.voiceKey) private var voiceOn = true
    @AppStorage(WatchSound.chimesKey) private var chimesOn = false
    @AppStorage(WatchSound.headphonesKey) private var headphones = false
    @AppStorage(WatchSound.volumeKey) private var volume = 1.0
    @AppStorage(WatchBreatheSetup.everyCycleKey) private var voiceEveryBreath = true
    @AppStorage(HeartRateMonitor.enabledKey) private var measurePulse = true

    var body: some View {
        List {
            Section {
                Toggle("Sound", isOn: $soundOn)
                if soundOn {
                    Toggle("Voice guidance", isOn: $voiceOn)
                    if voiceOn {
                        LabeledContent("Voice", value: voiceStatus)
                        // The voice says every inhale and exhale – or only the first two breaths.
                        Toggle(isOn: $voiceEveryBreath) {
                            Text(verbatim: tr("Voice on every breath", "Stimme bei jedem Atemzug"))
                        }
                    }
                    Toggle("Breath chimes", isOn: $chimesOn)
                    Toggle("AirPods", isOn: $headphones)
                    // Maria's voice and bowls below the watch's own volume (e.g. a quiet morning); the crown and − / +
                    // on the controls page change it during a session and the routine, too.
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: tr("Volume", "Lautstärke"))
                        Slider(value: $volume, in: 0.1...1, step: 0.1)
                            .accessibilityLabel(Text(verbatim: tr("Volume", "Lautstärke")))
                    }
                }
            } header: {
                Text("Sound")
            } footer: {
                Text(headphones ? "Sessions ask for your AirPods or headphones when they start." : "Voice and singing bowls play on the watch speaker. Lines you have generated on the iPhone play here in the same voice.")
            }
            Section("Settings") {
                Stepper("Goal \(goal) min", value: $goal, in: 5...120, step: 5)
                Toggle("Apple Health", isOn: $healthEnabled)
                    .onChange(of: healthEnabled) { _, on in
                        if on { Task { _ = await HealthService.shared.requestAuthorization() } }
                    }
                Toggle(tr("Measure heart rate", "Puls messen"), isOn: $measurePulse)
                    .onChange(of: measurePulse) { _, on in
                        if on { Task { await HeartRateMonitor.requestAuthorizationIfNeeded() } }
                    }
            }
            Section {
                NavigationLink(value: WatchRoute.theaterHelp) {
                    Label {
                        Text(verbatim: tr("Theater Mode", "Kinomodus"))
                    } icon: {
                        Image(systemName: "theatermasks.fill")
                    }
                }
            } header: {
                Text(verbatim: tr("Morning routine", "Morgenroutine"))
            } footer: {
                Text(verbatim: tr("How a Shortcut turns it off and starts the routine.", "Wie ein Kurzbefehl ihn ausschaltet und die Routine startet."))
            }
            WatchSyncSection()
        }
        .navigationTitle(Text(verbatim: tr("Settings", "Einstellungen")))
    }

    private var voiceStatus: String {
        let clips = WatchBridge.clipCount
        if WatchBridge.setup?.usesElevenLabs == true, clips > 0 { return tr("iPhone · \(clips) lines", "iPhone · \(clips) Zeilen") }
        return "Apple"
    }
}

/// Its own view: sync events re-render just these rows.
struct WatchSyncSection: View {
    var body: some View {
        Section("iCloud") {
            LabeledContent("Upload", value: SyncMonitor.shared.line(SyncMonitor.shared.lastExport))
            LabeledContent("Download", value: SyncMonitor.shared.line(SyncMonitor.shared.lastImport))
            if let error = SyncMonitor.shared.currentProblem {
                Text(error).font(.caption2).foregroundStyle(.orange)
            }
        }
    }
}
