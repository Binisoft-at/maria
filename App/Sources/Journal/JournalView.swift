import SwiftUI
import SwiftData
import Charts
import MariaCore

struct JournalView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \SessionLog.startedAt, order: .reverse) private var logs: [SessionLog]
    @AppStorage(Prefs.dailyGoalMinutes) private var goalMinutes = 15
    @State private var range = 14
    @State private var sourceFilter: LogSource?
    /// Midnight of the day on screen – moves on when the app comes back on a new day.
    @State private var today = Calendar.current.startOfDay(for: Date())

    /// Everything the summary and the heatmap need, from one pass over the journal.
    private struct Overview {
        var totals: [Date: Double] = [:]
        var total: Double = 0
        var avgLift: Double?
    }

    private func makeOverview() -> Overview {
        let calendar = Calendar.current
        var overview = Overview()
        var liftSum = 0
        var liftCount = 0
        for log in logs {
            overview.totals[calendar.startOfDay(for: log.startedAt), default: 0] += log.durationSeconds
            overview.total += log.durationSeconds
            if let delta = log.moodDelta {
                liftSum += delta
                liftCount += 1
            }
        }
        overview.avgLift = liftCount == 0 ? nil : Double(liftSum) / Double(liftCount)
        return overview
    }

    private func delete(_ log: SessionLog) {
        context.delete(log)
        try? context.save()
        // Widgets and the watch summary must not keep counting it.
        SharedSummary.update(context: context)
    }

    private func refreshDay() {
        let fresh = Calendar.current.startOfDay(for: Date())
        if fresh != today { today = fresh }
    }

    private var filteredLogs: [SessionLog] {
        guard let sourceFilter else { return logs }
        return logs.filter { $0.source == sourceFilter }
    }

    var body: some View {
        let overview = makeOverview()
        List {
            Section {
                summary(overview)
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    .listRowBackground(Color.clear)
                chart
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    .listRowBackground(Color.clear)
                heatmap(overview.totals)
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    .listRowBackground(Color.clear)
            }
            if logs.isEmpty {
                Section {
                    EmptyHint(symbol: "book.closed", title: "No sessions yet", message: "Finished sessions land here automatically. Log sessions from Insight Timer, Calm or freestyle sits too.", actionTitle: "Log a session") {
                        app.sheet = .logEntry(nil)
                    }
                    .listRowBackground(Color.clear)
                }
            }
            ForEach(groupedByDay, id: \.day) { group in
                Section {
                    ForEach(group.logs) { log in
                        Button { app.sheet = .logEntry(log) } label: { LogRow(log: log) }
                            .buttonStyle(.plain)
                            .swipeActions {
                                Button(role: .destructive) {
                                    delete(log)
                                } label: { Label("Delete", systemImage: "trash") }
                            }
                            .swipeActions(edge: .leading) {
                                if !log.practiceExternalID.isEmpty {
                                    Button { app.startPractice(externalID: log.practiceExternalID, context: context) } label: { Label("Play again", systemImage: "play.fill") }
                                        .tint(log.kind.tint)
                                }
                            }
                            .contextMenu {
                                Button { app.sheet = .logEntry(log) } label: { Label("Edit", systemImage: "pencil") }
                                if !log.practiceExternalID.isEmpty {
                                    Button { app.startPractice(externalID: log.practiceExternalID, context: context) } label: { Label("Play again", systemImage: "play.fill") }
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
                }
            }
        }
        .navigationTitle("Journal")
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
                    ShareLink(item: LazyCSV(name: "maria-journal") { [logs] in MariaCSV.export(ImportBundle(logs: logs.map(\.spec))) }, preview: SharePreview("Maria journal")) {
                        Label("Export journal CSV", systemImage: "square.and.arrow.up")
                    }
                } label: { Image(systemName: "line.3.horizontal.decrease.circle") }
            }
            ToolbarItem(placement: .primaryAction) {
                Button { app.sheet = .logEntry(nil) } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Log a session")
            }
        }
    }

    private var groupedByDay: [(day: Date, logs: [SessionLog])] {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: filteredLogs) { calendar.startOfDay(for: $0.startedAt) }
        return groups.keys.sorted(by: >).map { (day: $0, logs: groups[$0] ?? []) }
    }

    // MARK: Summary

    private func summary(_ overview: Overview) -> some View {
        let days = Set(overview.totals.keys)
        let total = overview.total
        let avgLift = overview.avgLift
        let totals = overview.totals
        let week = Insights.series(totals, days: 7, endingAt: today)
        let weekMinutes = Int(week.reduce(0) { $0 + $1.seconds } / 60)
        let maxDay = max(60, week.map(\.seconds).max() ?? 60)
        let streak = Insights.currentStreak(days: days, today: today)
        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("This week").eyebrowStyle().foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(weekMinutes)").font(.display(46))
                        Text("minutes").font(.system(.title3, design: .serif)).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Label("\(streak)", systemImage: "flame.fill")
                    .font(.timer(20, weight: .semibold))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Capsule().fill(Color.orange.opacity(0.14)))
                    .accessibilityLabel("\(streak) day streak")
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
                            .foregroundStyle(isToday ? .primary : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 108, alignment: .bottom)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(weekMinutes) minutes in the last seven days")
            Divider()
            HStack(spacing: 0) {
                tile("\(Insights.longestStreak(days: days))", "best streak", "trophy.fill", .yellow)
                tile(TimeCode.minutes(total), "all time", "hourglass", .teal)
                tile(avgLift.map { String(format: "%+.1f", $0) } ?? "–", "mood lift", "sun.max.fill", .pink)
            }
        }
        .padding(20)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private func tile(_ value: String, _ label: LocalizedStringKey, _ symbol: String, _ tint: Color) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.caption).foregroundStyle(tint)
                Text(value).font(.timer(18, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            Text(label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Chart

    private struct DayKind: Identifiable {
        var id: String { "\(day.timeIntervalSince1970)-\(kind.rawValue)" }
        let day: Date
        let kind: PracticeKind
        let minutes: Double
    }

    private var chartData: [DayKind] {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: -(range - 1), to: today) ?? today
        var totals: [String: DayKind] = [:]
        for log in filteredLogs where log.startedAt >= start {
            let day = calendar.startOfDay(for: log.startedAt)
            let key = "\(day.timeIntervalSince1970)-\(log.kindRaw)"
            let existing = totals[key]?.minutes ?? 0
            totals[key] = DayKind(day: day, kind: log.kind, minutes: existing + log.durationSeconds / 60)
        }
        return totals.values.sorted { $0.day < $1.day }
    }

    /// Kinds in the chart, in a stable order, so every kind keeps its own colour.
    private func chartKinds(_ data: [DayKind]) -> [PracticeKind] {
        let present = Set(data.map(\.kind))
        return PracticeKind.allCases.filter { present.contains($0) }
    }

    private var chart: some View {
        let data = chartData
        let kinds = chartKinds(data)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Minutes per day").font(.displayTitle3)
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
        .padding(18)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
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
            Text("Consistency").font(.displayTitle3)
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
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(18)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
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
                Text(log.title).font(.system(.body, design: .serif, weight: .medium)).lineLimit(1)
                HStack(spacing: 6) {
                    Text(log.startedAt.formatted(date: .omitted, time: .shortened))
                    Text("·")
                    Label(log.source.title, systemImage: log.source.symbol).labelStyle(.titleOnly)
                    if !log.completed { Text("· ended early") }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if !log.note.isEmpty {
                    Text(log.note).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text(TimeCode.minutes(log.durationSeconds)).font(.subheadline.weight(.semibold).monospacedDigit())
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
                                    .buttonStyle(.glass)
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
            .navigationTitle(log == nil ? "Log a session" : "Edit entry")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
        }
    }

    private func save() {
        let finalTitle = title.trimmingCharacters(in: .whitespaces).isEmpty ? "\(kind.title) · \(source.title)" : title
        if let log {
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
            context.insert(SessionLog(startedAt: date, durationSeconds: minutes * 60, title: finalTitle, kind: kind, source: source, plannedSeconds: minutes * 60, moodBefore: moodBefore, moodAfter: moodAfter, note: note, deviceName: DeviceInfo.name))
            #if os(iOS)
            let start = date
            let end = date.addingTimeInterval(minutes * 60)
            Task { await HealthService.shared.saveMindfulSession(start: start, end: end) }
            #endif
        }
        try? context.save()
        SharedSummary.update(context: context)
        app.show(log == nil ? String(localized: "Logged \(Int(minutes)) min") : String(localized: "Saved"))
        dismiss()
    }
}
