import SwiftUI
import SwiftData
import Charts
import MariaCore
import BinisoftKit

/// The history (Verlauf): your week, your rhythm, then every session by day. The numbers come from the shared journal digest
/// (made in the background); the list loads only the last weeks, with "Show earlier" for the rest.
struct JournalView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Prefs.dailyGoalMinutes) private var goalMinutes = 15
    @AppStorage(CheckInStore.historyKey) private var checkInHistory = Data()
    @State private var range = 14
    @State private var sourceFilter: LogSource?
    /// Days of sessions listed (grows with "Show earlier").
    @State private var window = 60
    /// Midnight of the day on screen – moves on when the app comes back on a new day.
    @State private var today = Calendar.current.startOfDay(for: Date())

    private func refreshDay() {
        let fresh = Calendar.current.startOfDay(for: Date())
        if fresh != today { today = fresh }
        JournalStats.shared.refreshIfNewDay()
    }

    private var listStart: Date {
        Calendar.current.date(byAdding: .day, value: -(window - 1), to: today) ?? today
    }

    var body: some View {
        let digest = JournalStats.shared.digest
        let start = listStart
        let hasEarlier = digest.dayTotals.keys.contains { $0 < start }
        let checkIns = CheckInStore.history(from: checkInHistory)
        // Nothing logged yet: the welcome first, and no empty charts full of zeros.
        let isEmptyJournal = digest.isLoaded && digest.sessionCount == 0
        List {
            if let problem = SyncMonitor.shared.currentProblem {
                // Sync trouble shows where your entries are, not only deep in Settings.
                Section {
                    Button { app.openSettings(.sync) } label: {
                        Label { Text(verbatim: problem).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "exclamationmark.icloud") }
                            .font(.subheadline)
                            .foregroundStyle(Tone.warningText)
                    }
                    .buttonStyle(.borderless)
                    .listRowBackground(Tone.surface)
                }
            }
            if isEmptyJournal {
                Section {
                    // The journal's one figure (buddy design v1.0): only while there is nothing to show yet.
                    BuddyEmptyState(title: tr("No sessions yet", "Noch keine Sitzungen"),
                                    message: tr("Finished sessions land here automatically. Log sessions from Insight Timer, Calm or freestyle sits too.",
                                                "Abgeschlossene Sitzungen landen automatisch hier. Trag auch Sitzungen aus Insight Timer, Calm oder freies Sitzen ein."),
                                    pose: .idle) {
                        Button { app.sheet = .logEntry(nil) } label: {
                            Text(verbatim: tr("Log a session", "Sitzung eintragen"))
                        }
                        .buttonStyle(.primaryAction)
                    }
                    .listRowBackground(Color.clear)
                }
            }
            Section {
                if !isEmptyJournal {
                    summary(digest)
                        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                        .listRowBackground(Color.clear)
                    chart(digest)
                        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                        .listRowBackground(Color.clear)
                    heatmap(digest.dayTotals)
                        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                        .listRowBackground(Color.clear)
                }
                moodStrip(checkIns)
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    .listRowBackground(Color.clear)
            }
            JournalEntries(since: start, source: sourceFilter)
            if hasEarlier {
                Section {
                    Button {
                        withAnimation(Pace.ui) { window += 90 }
                    } label: {
                        Label { Text(verbatim: tr("Show earlier sessions", "Frühere Einträge zeigen")) } icon: { Image(systemName: "clock.arrow.circlepath") }
                            .foregroundStyle(Tone.accentText)
                    }
                    .listRowBackground(Tone.surface)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .pageBackground()
        .navigationTitle(Text(verbatim: MainTab.journal.title))
        .onAppear { refreshDay() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshDay() }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker("Source", selection: $sourceFilter) {
                        Text("All sources").tag(LogSource?.none)
                        ForEach(LogSource.allCases) { Label($0.title, systemImage: $0.symbol).tag(LogSource?.some($0)) }
                    }
                    // Built when you share, from the whole history (not only the weeks on screen).
                    ShareLink(item: LazyCSV(name: "maria-history") { [context] in
                        let all = (try? context.fetch(FetchDescriptor<SessionLog>(sortBy: [SortDescriptor(\.startedAt)]))) ?? []
                        return MariaCSV.export(ImportBundle(logs: all.map(\.spec)))
                    }, preview: SharePreview("Maria history")) {
                        Label("Export history as CSV", systemImage: "square.and.arrow.up")
                    }
                } label: { Image(systemName: sourceFilter == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill") }
                .accessibilityLabel(Text(verbatim: tr("Filter and export", "Filtern und exportieren")))
            }
            ToolbarItem(placement: .primaryAction) {
                Button { app.sheet = .logEntry(nil) } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Log a session")
            }
        }
    }

    // MARK: Summary

    private func summary(_ digest: JournalDigest) -> some View {
        let total = digest.totalSeconds
        let avgLift = digest.avgMoodLift
        let totals = digest.dayTotals
        let week = Insights.series(totals, days: 7, endingAt: today)
        let weekMinutes = Int(week.reduce(0) { $0 + $1.seconds } / 60)
        let maxDay = max(60, week.map(\.seconds).max() ?? 60)
        let streak = Insights.currentStreak(days: digest.days, today: today)
        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("This week").eyebrowStyle().foregroundStyle(Tone.textSecondary)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(verbatim: "\(weekMinutes)")
                            .timerFont(46, weight: .semibold)
                            .foregroundStyle(Tone.textPrimary)
                            .contentTransition(.numericText(value: Double(weekMinutes)))
                        Text("minutes").font(.title3).foregroundStyle(Tone.textSecondary)
                    }
                }
                Spacer()
                // Only while there is a run of days (like the routine card): no flame with a 0 after a pause.
                if streak > 0 {
                    Label {
                        Text(verbatim: "\(streak)")
                    } icon: {
                        Image(systemName: "flame.fill").foregroundStyle(.orange)
                    }
                    .timerFont(20, weight: .semibold)
                    .foregroundStyle(Tone.onSubtle)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Capsule().fill(Tone.subtleSurface))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(streak) day streak")
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(week, id: \.day) { item in
                    let isToday = Calendar.current.isDate(item.day, inSameDayAs: today)
                    VStack(spacing: 6) {
                        Capsule()
                            .fill(item.seconds > 0 ? AnyShapeStyle(LinearGradient(colors: [Palette.stillwater.middle.opacity(isToday ? 1 : 0.7), Palette.stillwater.bottom.opacity(isToday ? 1 : 0.55)], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(Color.secondary.opacity(0.15)))
                            .frame(width: 12, height: max(12, 84 * item.seconds / maxDay))
                        Text(item.day.formatted(.dateTime.weekday(.narrow)))
                            .font(.caption2.weight(isToday ? .bold : .regular))
                            .foregroundStyle(isToday ? Tone.textPrimary : Tone.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 108, alignment: .bottom)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(weekMinutes) minutes in the last seven days")
            Divider()
            HStack(alignment: .top, spacing: 0) {
                // No trophies and no "lift": the longest run of days and the average change, plainly.
                tile("\(digest.longestStreak)", tr("longest streak", "längste Serie"), "calendar", Tone.brand)
                tile(TimeCode.minutes(total), tr("all time", "insgesamt"), "hourglass", .teal)
                tile(avgLift.map { String(format: "%+.1f", $0) } ?? "–", tr("mood change", "Stimmungsänderung"), "arrow.up.arrow.down", .pink)
            }
        }
        .surfaceCard()
    }

    private func tile(_ value: String, _ label: String, _ symbol: String, _ tint: Color) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.caption).foregroundStyle(tint).accessibilityHidden(true)
                Text(verbatim: value)
                    .timerFont(18, weight: .semibold)
                    .foregroundStyle(Tone.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Text(verbatim: label)
                .font(.caption2)
                .foregroundStyle(Tone.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: Chart

    private struct DayKind: Identifiable {
        var id: String { "\(day.timeIntervalSince1970)-\(kind.rawValue)" }
        let day: Date
        let kind: PracticeKind
        let minutes: Double
    }

    /// From the digest's recent sessions (the last three months – the longest range).
    private func chartData(_ digest: JournalDigest) -> [DayKind] {
        let start = Calendar.current.date(byAdding: .day, value: -(range - 1), to: today) ?? today
        var totals: [String: DayKind] = [:]
        for entry in digest.recent where entry.day >= start && (sourceFilter == nil || entry.sourceRaw == sourceFilter?.rawValue) {
            let key = "\(entry.day.timeIntervalSince1970)-\(entry.kindRaw)"
            let existing = totals[key]?.minutes ?? 0
            totals[key] = DayKind(day: entry.day, kind: PracticeKind(rawValue: entry.kindRaw) ?? .meditation, minutes: existing + entry.seconds / 60)
        }
        return totals.values.sorted { $0.day < $1.day }
    }

    /// Kinds in the chart, in a stable order, so every kind keeps its own colour.
    private func chartKinds(_ data: [DayKind]) -> [PracticeKind] {
        let present = Set(data.map(\.kind))
        return PracticeKind.allCases.filter { present.contains($0) }
    }

    private func chart(_ digest: JournalDigest) -> some View {
        let data = chartData(digest)
        let kinds = chartKinds(data)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Minutes per day")
                    .font(.headline)
                    .foregroundStyle(Tone.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Picker("Range", selection: $range) {
                    Text("2 W").tag(14)
                    Text("1 M").tag(30)
                    Text("3 M").tag(90)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 180)
            }
            Chart(data) { item in
                BarMark(
                    x: .value("Day", item.day, unit: .day),
                    y: .value("Minutes", item.minutes)
                )
                .foregroundStyle(by: .value("Kind", item.kind.title))
                .cornerRadius(4)
            }
            .chartForegroundStyleScale(domain: kinds.map(\.title), range: kinds.map(\.tint))
            .chartLegend(position: .bottom, spacing: 8)
            .frame(height: 180)
        }
        .surfaceCard()
    }

    // MARK: Check-ins

    /// How you checked in lately (kept on this device), newest first – and the way to check in now.
    private func moodStrip(_ records: [CheckInRecord]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: tr("Check-ins", "Check-ins"))
                    .font(.headline)
                    .foregroundStyle(Tone.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { app.sheet = .checkIn } label: {
                    Label { Text(verbatim: tr("Check in", "Einchecken")) } icon: { Image(systemName: "plus") }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Tone.accentText)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
            }
            if records.isEmpty {
                Text(verbatim: tr("How you feel before you practise – Maria keeps your last check-ins here.",
                                  "Wie es dir vor dem Üben geht – Maria behält deine letzten Check-ins hier."))
                    .font(.subheadline)
                    .foregroundStyle(Tone.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(Array(records.prefix(30)), id: \.date) { record in
                            let quadrant = record.result.quadrant
                            VStack(spacing: 5) {
                                Image(systemName: quadrant.symbol)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 40, height: 40)
                                    .background(Circle().fill(quadrant.palette.middle))
                                Text(record.date.formatted(.dateTime.weekday(.abbreviated)))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Tone.textPrimary)
                                Text(record.date.formatted(date: .omitted, time: .shortened))
                                    .font(.caption2)
                                    .foregroundStyle(Tone.textSecondary)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text(verbatim: quadrant.title + ", " + record.date.formatted(date: .abbreviated, time: .shortened)))
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .surfaceCard()
    }

    // MARK: Heatmap (last 15 weeks)

    private func heatmap(_ totals: [Date: Double]) -> some View {
        let calendar = Calendar.current
        let weeks = 15
        let today = self.today
        let weekday = calendar.component(.weekday, from: today)
        let offsetToWeekStart = (weekday - calendar.firstWeekday + 7) % 7
        let thisWeekStart = calendar.date(byAdding: .day, value: -offsetToWeekStart, to: today) ?? today
        let firstWeekStart = calendar.date(byAdding: .day, value: -7 * (weeks - 1), to: thisWeekStart) ?? today
        let goal = Double(max(1, goalMinutes) * 60)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Consistency")
                .font(.headline)
                .foregroundStyle(Tone.textPrimary)
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .top, spacing: 4) {
                ForEach(0..<weeks, id: \.self) { w in
                    VStack(spacing: 4) {
                        ForEach(0..<7, id: \.self) { d in
                            // startOfDay again: where a clock change falls on midnight, "+ n days" isn't midnight.
                            let day = calendar.startOfDay(for: calendar.date(byAdding: .day, value: w * 7 + d, to: firstWeekStart) ?? today)
                            let seconds = totals[day] ?? 0
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(day > today ? Color.clear : (seconds > 0 ? Palette.stillwater.middle.opacity(0.25 + 0.75 * min(1, seconds / goal)) : Color.secondary.opacity(0.12)))
                                .aspectRatio(1, contentMode: .fit)
                        }
                    }
                }
            }
            Text("Each square is a day; deeper colour = closer to your \(goalMinutes)-minute goal.")
                .font(.caption).foregroundStyle(Tone.textSecondary)
        }
        .surfaceCard()
    }
}

/// The sessions since a day, grouped by day, newest first – only these are loaded.
private struct JournalEntries: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query private var logs: [SessionLog]
    let source: LogSource?

    init(since start: Date, source: LogSource?) {
        self.source = source
        _logs = Query(filter: #Predicate<SessionLog> { $0.startedAt >= start },
                      sort: \SessionLog.startedAt, order: .reverse)
    }

    private var groupedByDay: [(day: Date, logs: [SessionLog])] {
        let calendar = Calendar.current
        let shown = source.map { filter in logs.filter { $0.source == filter } } ?? logs
        let groups = Dictionary(grouping: shown) { calendar.startOfDay(for: $0.startedAt) }
        return groups.keys.sorted(by: >).map { (day: $0, logs: groups[$0] ?? []) }
    }

    private func delete(_ log: SessionLog) {
        context.delete(log)
        try? context.save()
        // Widgets and the watch summary must not keep counting it.
        SharedSummary.update(context: context)
    }

    var body: some View {
        ForEach(groupedByDay, id: \.day) { group in
            Section {
                ForEach(group.logs) { log in
                    Button { app.sheet = .logEntry(log) } label: { LogRow(log: log) }
                        .buttonStyle(.plain)
                        .listRowBackground(Tone.surface)
                        .swipeActions {
                            Button(role: .destructive) {
                                delete(log)
                            } label: { Label("Delete", systemImage: "trash") }
                        }
                        .swipeActions(edge: .leading) {
                            if !log.practiceExternalID.isEmpty {
                                Button { app.startPractice(externalID: log.practiceExternalID, context: context) } label: { Label { Text(verbatim: tr("Start again", "Nochmal starten")) } icon: { Image(systemName: "play.fill") } }
                                    .tint(log.kind.tint)
                            }
                        }
                        .contextMenu {
                            Button { app.sheet = .logEntry(log) } label: { Label("Edit", systemImage: "pencil") }
                            if !log.practiceExternalID.isEmpty {
                                Button { app.startPractice(externalID: log.practiceExternalID, context: context) } label: { Label { Text(verbatim: tr("Start again", "Nochmal starten")) } icon: { Image(systemName: "play.fill") } }
                            }
                            Button(role: .destructive) { delete(log) } label: { Label("Delete", systemImage: "trash") }
                        }
                }
            } header: {
                HStack {
                    Text(group.day.formatted(.dateTime.weekday(.wide).day().month()))
                    Spacer()
                    Text(TimeCode.minutes(group.logs.reduce(0) { $0 + $1.durationSeconds }))
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct LogRow: View {
    let log: SessionLog

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if log.practiceExternalID.isEmpty {
                    Circle().fill(log.kind.tint.opacity(0.15))
                    Image(systemName: log.source.symbol)
                        .font(.callout)
                        .foregroundStyle(log.kind.tint)
                } else {
                    PracticeArt(seed: log.practiceExternalID, palette: log.kind.defaultPalette, motif: ArtMotif(kind: log.kind))
                        .clipShape(Circle())
                    Image(systemName: log.kind.symbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.3), radius: 2)
                }
            }
            .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(log.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Tone.textPrimary)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text(log.startedAt.formatted(date: .omitted, time: .shortened))
                    Text("·")
                    Label(log.source.title, systemImage: log.source.symbol).labelStyle(.titleOnly)
                    if !log.completed { Text("· ended early") }
                }
                .font(.caption)
                .foregroundStyle(Tone.textSecondary)
                if !log.note.isEmpty {
                    Text(log.note).font(.caption).foregroundStyle(Tone.textSecondary).lineLimit(2)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text(TimeCode.minutes(log.durationSeconds))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Tone.textPrimary)
                if let after = Mood(rawValue: log.moodAfter) {
                    Image(systemName: after.symbol).foregroundStyle(after.color).font(.caption)
                }
            }
        }
        .contentShape(Rectangle())
    }
}

struct LogEditorView: View {
    let log: SessionLog?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app

    @State private var date: Date
    @State private var minutes: Double
    @State private var title: String
    @State private var kind: PracticeKind
    @State private var source: LogSource
    @State private var moodBefore: Int
    @State private var moodAfter: Int
    @State private var note: String
    /// The last save didn't go through: the sheet stays open with everything typed, and offers to try again.
    @State private var saveFailed = false
    /// Against double taps while a save runs.
    @State private var isSaving = false

    init(log: SessionLog?) {
        self.log = log
        _date = State(initialValue: log?.startedAt ?? Date().addingTimeInterval(-600))
        _minutes = State(initialValue: (log?.durationSeconds ?? 600) / 60)
        _title = State(initialValue: log?.title ?? "")
        _kind = State(initialValue: log?.kind ?? .meditation)
        _source = State(initialValue: log?.source ?? .freestyle)
        _moodBefore = State(initialValue: log?.moodBefore ?? 0)
        _moodAfter = State(initialValue: log?.moodAfter ?? 0)
        _note = State(initialValue: log?.note ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Where", selection: $source) {
                        ForEach(LogSource.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                    Picker("Kind", selection: $kind) {
                        ForEach(PracticeKind.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                    TextField("Title (e.g. “Morning sit”)", text: $title)
                }
                Section("When & how long") {
                    // A session can't start in the future (it would count towards a day that hasn't come yet).
                    DatePicker("Started", selection: $date, in: ...max(Date(), log?.startedAt ?? Date()))
                    Stepper(value: $minutes, in: 1...240, step: 1) {
                        Text("\(Int(minutes)) min").monospacedDigit()
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach([3, 5, 10, 15, 20, 30, 45, 60], id: \.self) { m in
                                Button("\(m)") { minutes = Double(m) }
                                    .buttonStyle(.secondaryAction)
                                    .accessibilityAddTraits(Int(minutes) == m ? .isSelected : [])
                            }
                        }
                    }
                }
                Section("Mood before") { MoodPicker(mood: $moodBefore) }
                Section("Mood after") { MoodPicker(mood: $moodAfter) }
                Section("Note") {
                    TextField("What did you notice?", text: $note, axis: .vertical).lineLimit(2...8)
                }
                if log != nil {
                    Section {
                        Button("Delete entry", role: .destructive) {
                            if let log { context.delete(log) }
                            try? context.save()
                            SharedSummary.update(context: context)
                            dismiss()
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .pageBackground()
            .safeAreaInset(edge: .bottom) {
                if saveFailed { saveFailedNote }
            }
            .navigationTitle(log == nil ? "Log a session" : "Edit entry")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(isSaving)
                }
            }
        }
    }

    /// Shown when saving failed: what happened, that nothing typed is lost, and one way to try again.
    private var saveFailedNote: some View {
        VStack(alignment: .leading, spacing: Gap.s) {
            Label {
                Text(verbatim: Self.saveFailedText)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Tone.errorText)
            Button { save() } label: {
                Text(verbatim: tr("Save again", "Erneut speichern"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.primaryAction)
            .disabled(isSaving)
        }
        .surfaceCard(padding: Gap.m)
        .padding(.horizontal, Gap.page)
        .padding(.bottom, Gap.xs)
        .transition(.opacity)
    }

    private static var saveFailedText: String {
        tr("Saving didn’t work. Your entry is still here.", "Das Speichern hat nicht geklappt. Deine Eingabe ist noch da.")
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        let finalTitle = title.trimmingCharacters(in: .whitespaces).isEmpty ? "\(kind.title) · \(source.title)" : title
        var inserted: SessionLog?
        var restore: (() -> Void)?
        if let log {
            // What the entry was, to put back if the save fails (nothing half-changed stays behind).
            // The raw kind and source, so an unknown value from a newer app version comes back unchanged.
            let original = (startedAt: log.startedAt, duration: log.durationSeconds, planned: log.plannedSeconds, title: log.title,
                            kindRaw: log.kindRaw, sourceRaw: log.sourceRaw, moodBefore: log.moodBefore, moodAfter: log.moodAfter, note: log.note)
            restore = {
                log.startedAt = original.startedAt
                log.durationSeconds = original.duration
                log.plannedSeconds = original.planned
                log.title = original.title
                log.kindRaw = original.kindRaw
                log.sourceRaw = original.sourceRaw
                log.moodBefore = original.moodBefore
                log.moodAfter = original.moodAfter
                log.note = original.note
            }
            log.startedAt = date
            // Only a changed length is written back: editing a note must not round a 12.5-minute session,
            // and the planned length of a session that ended early stays what it was.
            if abs(minutes * 60 - log.durationSeconds) >= 1 {
                log.durationSeconds = minutes * 60
                if log.plannedSeconds <= 0 { log.plannedSeconds = minutes * 60 }
            }
            log.title = finalTitle
            log.kind = kind
            log.source = source
            log.moodBefore = moodBefore
            log.moodAfter = moodAfter
            log.note = note
        } else {
            let entry = SessionLog(startedAt: date, durationSeconds: minutes * 60, title: finalTitle, kind: kind, source: source, plannedSeconds: minutes * 60, moodBefore: moodBefore, moodAfter: moodAfter, note: note, deviceName: DeviceInfo.name)
            context.insert(entry)
            inserted = entry
        }
        do {
            try context.save()
        } catch {
            // The form keeps everything; the store goes back to how it was, so "Save again" starts clean and a
            // cancelled sheet leaves nothing behind for a later save to pick up.
            if let inserted { context.delete(inserted) }
            restore?()
            isSaving = false
            withAnimation(Pace.ui) { saveFailed = true }
            AccessibilityNotification.Announcement(Self.saveFailedText).post()
            return
        }
        #if os(iOS)
        if log == nil {
            let start = date
            let end = date.addingTimeInterval(minutes * 60)
            Task { await HealthService.shared.saveMindfulSession(start: start, end: end) }
        }
        #endif
        SharedSummary.update(context: context)
        app.show(log == nil ? String(localized: "Logged \(Int(minutes)) min") : String(localized: "Saved"))
        dismiss()
    }
}
