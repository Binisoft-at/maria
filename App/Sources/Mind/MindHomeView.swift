import SwiftUI
import SwiftData
import MariaCore
import BinisoftKit

/// The Mind tab: Mind and Soul as two rings, Maria as a coach (the one figure on this screen), the writing journal
/// with today's question, the weekly check, the base and goals, and the session history one tap away.
struct MindHomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The day on screen – moves on when the app comes back (today's question follows the day and the moment).
    @State private var now = Date()

    var body: some View {
        let store = MindStore.shared
        let report = store.today
        // Nothing to show yet: an explanation instead of two empty rings.
        let isEmpty = report != nil && report?.mind.value == nil && report?.soul.value == nil
            && store.entries.isEmpty && store.weeklyChecks.isEmpty
        ScrollView {
            VStack(alignment: .leading, spacing: Gap.xxl) {
                header
                if isEmpty {
                    emptyState
                } else {
                    scoreCard(report, history: store.history)
                }
                coachCard(showsFigure: !isEmpty)
                journalSection(store.entries)
                if !isEmpty {
                    weeklyCard(due: store.weeklyDue, last: store.lastWeekly)
                }
                profileRow(store.profile)
                historyCard
            }
            .padding(.horizontal, Gap.page)
            .padding(.top, 6)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .scrollRevealedTitle(MainTab.mind.title)
        .pageBackground()
        .navigationTitle(Text(verbatim: MainTab.mind.title))
        .inlineNavigationTitle()
        .navigationDestination(for: MindRoute.self) { route in
            switch route {
            case .score(let side): MindScoreView(side: side)
            case .journal: MindJournalListView()
            case .entry(let id): MindEntryView(entryID: id)
            case .profile: MindProfileView()
            case .history:
                // Pushed from Mind: the inline title only (the large one sat half-collapsed over the first card).
                JournalView()
                    .inlineNavigationTitle()
            case .coach: CoachChatView()
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { app.openSettings(.mind) } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel(Text(verbatim: tr("Mind settings", "Mind-Einstellungen")))
            }
        }
        .task {
            MindStore.shared.load()
            // The root refreshes on launch and on return; this only fills in when the numbers are missing or old.
            let isStale = MindStore.shared.lastRefresh.map { Date().timeIntervalSince($0) > 600 } ?? true
            if isStale { await MindStore.shared.refresh(context: context) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { now = Date() }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: MindUI.dayTitle(now))
                .eyebrowStyle()
                .foregroundStyle(Tone.textSecondary)
            Text(verbatim: "Mind & Soul")
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(Tone.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: tr("Your head and your heart, from what you record in Maria.",
                              "Kopf und Herz – aus dem, was du in Maria festhältst."))
                .font(.body)
                .foregroundStyle(Tone.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
    }

    // MARK: Empty

    private var emptyState: some View {
        BuddyEmptyState(title: tr("Mind & Soul start here", "Hier beginnt Mind & Soul"),
                        message: tr("Two numbers from what you record in Maria, a journal in which you decide what Maria may read, and Maria as a coach to talk to. The weekly check is a good first step.",
                                    "Zwei Werte aus dem, was du in Maria festhältst, ein Tagebuch, in dem du bestimmst, was Maria lesen darf, und Maria als Coach zum Reden. Der Wochen-Check ist ein guter erster Schritt."),
                        pose: .explaining) {
            Button { app.sheet = .mindWeekly } label: {
                Text(verbatim: tr("Do the weekly check", "Wochen-Check machen"))
            }
            .buttonStyle(.primaryAction)
        }
        .surfaceCard(padding: 0)
    }

    // MARK: Score

    private func scoreCard(_ report: MindScoreReport?, history: [MindScoreReport]) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .center, spacing: Gap.l))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Gap.m))
        let hints = MindUI.missingHints(report)
        return VStack(alignment: .leading, spacing: Gap.m) {
            layout {
                ForEach(MindSide.allCases) { side in
                    NavigationLink(value: MindRoute.score(side)) {
                        MindScoreRing(side: side, value: report?[side].value,
                                      trend: MindScoreEngine.trend(history, side: side))
                            .frame(maxWidth: .infinity)
                            .contentShape(.rect)
                    }
                    .buttonStyle(PressableCardStyle())
                    .accessibilityHint(Text(verbatim: tr("Shows what goes into it", "Zeigt, was hineinzählt")))
                }
            }
            ForEach(hints, id: \.self) { hint in
                Text(verbatim: hint)
                    .font(.footnote)
                    .foregroundStyle(Tone.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(verbatim: MindUI.estimateNote)
                .font(.caption)
                .foregroundStyle(Tone.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard()
        .redacted(reason: report == nil ? .placeholder : [])
    }

    // MARK: Coach

    private func coachCard(showsFigure: Bool) -> some View {
        BuddyCard(eyebrow: tr("Maria · AI coach", "Maria · KI-Coach"),
                  title: tr("Talk with Maria", "Rede mit Maria"),
                  message: tr("On hard days and for big goals: she looks at what you allow and tells you honestly what she sees.",
                              "An schweren Tagen und für große Ziele: Sie schaut auf das, was du freigibst, und sagt dir ehrlich, was sie sieht."),
                  pose: .explaining,
                  presence: showsFigure ? nil : .quiet) {
            Button { app.openCoach() } label: {
                Text(verbatim: tr("Open chat", "Chat öffnen"))
            }
            .buttonStyle(.primaryAction)
        }
    }

    // MARK: Journal

    private func journalSection(_ entries: [MindJournalEntry]) -> some View {
        let prompt = MindPrompts.daily(for: MindDays.day(now), moment: DayMoment(date: now))
        let question = MindPrompts.question(for: prompt.id)
        let recent = Array(entries.prefix(3))
        return VStack(alignment: .leading, spacing: Gap.s) {
            SectionHeader(title: tr("Journal", "Tagebuch"),
                          subtitle: tr("You decide what Maria may read.", "Du entscheidest, was Maria lesen darf."),
                          actionTitle: entries.isEmpty ? nil : tr("All", "Alle")) {
                app.mindPath.append(MindRoute.journal)
            }
            if let question {
                dailyPromptCard(prompt, question: question)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Gap.xs) { writeButtons }
                VStack(alignment: .leading, spacing: Gap.xs) { writeButtons }
            }
            if !recent.isEmpty {
                VStack(spacing: 0) {
                    ForEach(recent) { entry in
                        NavigationLink(value: MindRoute.entry(entry.id)) {
                            MindEntryRow(entry: entry)
                                .padding(.vertical, Gap.s)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        if entry.id != recent.last?.id {
                            Divider()
                        }
                    }
                }
                .padding(.horizontal, Gap.m)
                .surfaceCard(padding: 0)
            }
        }
    }

    @ViewBuilder
    private var writeButtons: some View {
        Button { app.sheet = .mindWrite(nil) } label: {
            Label { Text(verbatim: tr("Write freely", "Frei schreiben")) } icon: { Image(systemName: "square.and.pencil") }
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.primaryAction)
        Button { app.sheet = .mindPrompts } label: {
            Label { Text(verbatim: tr("Choose a question", "Frage wählen")) } icon: { Image(systemName: "text.bubble") }
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.secondaryAction)
    }

    private func dailyPromptCard(_ prompt: MindPrompt, question: String) -> some View {
        Button { app.sheet = .mindWrite(prompt.id) } label: {
            HStack(alignment: .top, spacing: Gap.s) {
                Image(systemName: prompt.theme.symbol)
                    .font(.title3)
                    .foregroundStyle(Tone.accentText)
                    .frame(minWidth: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Gap.xxs) {
                    Text(verbatim: tr("Question of the day", "Frage des Tages"))
                        .eyebrowStyle()
                        .foregroundStyle(Tone.accentText)
                    Text(verbatim: question)
                        .font(.headline)
                        .foregroundStyle(Tone.textPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: prompt.theme.title)
                        .font(.caption)
                        .foregroundStyle(Tone.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Tone.textSecondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .surfaceCard()
            .contentShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityHint(Text(verbatim: tr("Opens a new entry with this question", "Öffnet einen neuen Eintrag mit dieser Frage")))
    }

    // MARK: Weekly check

    @ViewBuilder
    private func weeklyCard(due: Bool, last: MindWeeklyCheck?) -> some View {
        if due {
            VStack(alignment: .leading, spacing: Gap.s) {
                Label { Text(verbatim: tr("Weekly check · 1 minute", "Wochen-Check · 1 Minute")) } icon: { Image(systemName: "checklist") }
                    .font(.headline)
                    .foregroundStyle(Tone.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: tr("Eight short statements about your last week. They make Mind and Soul more accurate.",
                                  "Acht kurze Aussagen über deine letzte Woche. Sie machen Mind und Soul genauer."))
                    .font(.callout)
                    .foregroundStyle(Tone.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button { app.sheet = .mindWeekly } label: {
                    Text(verbatim: tr("Start the check", "Check starten"))
                }
                .buttonStyle(.secondaryAction)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .surfaceCard()
        } else if let last {
            let next = Calendar.current.date(byAdding: .day, value: 7, to: last.date) ?? last.date
            Label {
                Text(verbatim: tr("Next weekly check on \(MindUI.dayTitle(next))", "Nächster Wochen-Check am \(MindUI.dayTitle(next))"))
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "calendar")
            }
            .font(.footnote)
            .foregroundStyle(Tone.textSecondary)
        }
    }

    // MARK: Base & goals

    private func profileRow(_ profile: MindProfile) -> some View {
        NavigationLink(value: MindRoute.profile) {
            HStack(spacing: Gap.s) {
                Image(systemName: "person.text.rectangle")
                    .font(.title3)
                    .foregroundStyle(Tone.accentText)
                    .frame(minWidth: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: tr("Your base & goals", "Deine Basis & Ziele"))
                        .font(.headline)
                        .foregroundStyle(Tone.textPrimary)
                    Text(verbatim: Self.profileDetail(profile))
                        .font(.subheadline)
                        .foregroundStyle(Tone.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                chevron
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .surfaceCard()
            .contentShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        }
        .buttonStyle(PressableCardStyle())
    }

    private static func profileDetail(_ profile: MindProfile) -> String {
        let base = profile.baseText.trimmed.isEmpty ? tr("No base yet", "Noch keine Basis") : tr("Base added", "Basis eingefügt")
        let open = profile.openGoals.count
        let goals = open == 1 ? tr("1 open goal", "1 offenes Ziel") : tr("\(open) open goals", "\(open) offene Ziele")
        return base + " · " + goals
    }

    // MARK: History

    private var historyCard: some View {
        let digest = JournalStats.shared.digest
        let weekMinutes = Int(digest.seconds(lastDays: 7) / 60)
        let weekStart = Calendar.current.date(byAdding: .day, value: -6, to: digest.today) ?? digest.today
        let sessions = digest.recent.filter { $0.day >= weekStart }.count
        let streak = digest.streak
        return NavigationLink(value: MindRoute.history) {
            VStack(alignment: .leading, spacing: Gap.s) {
                HStack(spacing: Gap.xs) {
                    Label { Text(verbatim: MainTab.journal.title) } icon: { Image(systemName: MainTab.journal.symbol) }
                        .font(.headline)
                        .foregroundStyle(Tone.textPrimary)
                    Spacer(minLength: 0)
                    chevron
                }
                HStack(alignment: .top, spacing: 0) {
                    stat("\(weekMinutes)", tr("min this week", "Min. diese Woche"))
                    // No "0 days": the streak only shows while there is one.
                    if streak > 0 {
                        stat("\(streak)", streak == 1 ? tr("day in a row", "Tag in Folge") : tr("days in a row", "Tage in Folge"))
                    }
                    stat("\(sessions)", sessions == 1 ? tr("session this week", "Sitzung diese Woche") : tr("sessions this week", "Sitzungen diese Woche"))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .redacted(reason: digest.isLoaded ? [] : .placeholder)
            .surfaceCard()
            .contentShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityHint(Text(verbatim: tr("Opens every session by day", "Öffnet alle Sitzungen nach Tagen")))
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(verbatim: value)
                .timerFont(22, weight: .semibold)
                .foregroundStyle(Tone.textPrimary)
            Text(verbatim: label)
                .font(.caption)
                .foregroundStyle(Tone.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Tone.textSecondary)
            .accessibilityHidden(true)
    }
}
