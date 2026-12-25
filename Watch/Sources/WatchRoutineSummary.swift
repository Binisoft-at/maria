import SwiftUI
import MariaCore

/// After the routine, one number per page – swipe or turn the crown down: the time (with steps, streak and records as
/// small symbols), then each number of the morning on its own page (cold, plank, breaths, the longest hold), the pulse
/// from → to with its curve and top peaks, how you feel, and at the end what research says (tap for the details) and a
/// note. Done sits top right (double tap) on every page.
struct WatchRoutineSummary: View {
    let model: WatchRoutineModel
    let onClose: () -> Void
    @State private var note = ""
    @State private var page = "time"

    /// The numbers worth a page of their own (time, steps and streak are on the first page).
    private static let tileIDs = ["cold", "plank", "breaths", "hold"]

    private var tiles: [RoutineFact] { model.hardFacts.filter { Self.tileIDs.contains($0.id) } }

    var body: some View {
        let background = WatchHues.gradient(WatchHues.finished)
        return TabView(selection: $page) {
            if let run = model.run {
                timePage(run)
                    .tag("time")
                    .containerBackground(background, for: .tabView)
            }
            ForEach(tiles) { fact in
                factPage(fact)
                    .tag("fact-\(fact.id)")
                    .containerBackground(background, for: .tabView)
            }
            if let heartRate = model.heartRate {
                WatchPulsePage(heartRate: heartRate, marks: topPeaks.map { HeartRateSample(t: $0.t, bpm: Double($0.bpm)) })
                    .tag("pulse")
                    .containerBackground(background, for: .tabView)
            }
            if model.hasLog {
                WatchMoodPage(selected: model.moodAfter) { model.setMood($0) }
                    .padding(.horizontal, 4)
                    .tag("mood")
                    .containerBackground(background, for: .tabView)
            }
            if model.hasLog || !model.rankedSoftFacts.isEmpty {
                morePage
                    .tag("more")
                    .containerBackground(background, for: .tabView)
            }
        }
        .tabViewStyle(.verticalPage)
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .mariaDebugShowPage)) { note in
            if let name = note.object as? String, name != "main" { page = name }
        }
        #endif
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if !note.isEmpty { model.setNote(note) }
                    onClose()
                } label: {
                    Image(systemName: "checkmark")
                }
                .tint(.green)
                .handGestureShortcut(.primaryAction)
                .accessibilityLabel(Text(verbatim: tr("Done", "Fertig")))
            }
        }
    }

    // MARK: Pages

    /// The time as the one number under the sun; steps, streak and records as small symbols below.
    private func timePage(_ run: RoutineRun) -> some View {
        let complete = run.doneCount >= run.steps.count && !run.steps.isEmpty
        let records = tiles.filter { $0.id != "hold" && model.isRecord($0) }.count
        let headline = RoutineReport.headline(run, isPrayer: model.routine.isPrayer, isIncantation: model.routine.isIncantation)
        var label = "\(headline) \(TimeCode.short(run.seconds))"
        if run.steps.count > 1 { label += tr(", \(run.doneCount) of \(run.steps.count) steps", ", \(run.doneCount) von \(run.steps.count) Schritten") }
        if model.streak > 0 { label += ", " + (model.streak == 1 ? tr("1-day streak", "1 Tag in Folge") : tr("\(model.streak)-day streak", "\(model.streak) Tage in Folge")) }
        if records > 0 { label += ", " + tr("new record", "neuer Rekord") }
        return WatchMetric(symbol: complete ? "sun.max.fill" : "sunrise.fill", tint: .yellow, value: TimeCode.clock(run.seconds),
                           label: label) {
            HStack(spacing: 10) {
                if run.steps.count > 1 {
                    chip("checkmark.circle.fill", "\(run.doneCount)/\(run.steps.count)", tint: .green)
                }
                if model.streak > 0 {
                    chip("flame.fill", "\(model.streak)", tint: .orange)
                }
                if records > 0 {
                    chip("trophy.fill", records > 1 ? "\(records)" : "", tint: .yellow)
                }
            }
        }
        .padding(.horizontal, 6)
    }

    private func chip(_ symbol: String, _ value: String, tint: Color) -> some View {
        HStack(spacing: 2) {
            Image(systemName: symbol).foregroundStyle(tint)
            if !value.isEmpty {
                Text(verbatim: value).monospacedDigit()
            }
        }
        .font(.footnote.weight(.semibold))
        .lineLimit(1)
    }

    /// One number of the morning: its symbol, the value, and below it a gold trophy with the gain on a new record,
    /// the record to beat (faint), or a spark the first time. The longest breath hold is a plain value – never a record.
    private func factPage(_ fact: RoutineFact) -> some View {
        let isRecord = fact.id != "hold" && model.isRecord(fact)
        let effect: RoutineEffect? = fact.id == "cold" ? .cold : fact.id == "plank" ? .plank : nil
        let seconds: TimeInterval? = effect.flatMap { model.run?.done($0)?.seconds }
        let previous: TimeInterval = effect == .cold ? model.bests.cold : effect == .plank ? model.bests.plank : 0
        let label = fact.detail.isEmpty ? "\(fact.title) \(fact.value)" : "\(fact.title) \(fact.value), \(fact.detail)"
        return WatchMetric(symbol: fact.symbol, tint: isRecord ? .yellow : .white, value: fact.value, label: label) {
            if let seconds, isRecord {
                HStack(spacing: 3) {
                    Image(systemName: "trophy.fill")
                    Text(verbatim: "+" + TimeCode.clock(max(0, seconds - previous)))
                        .monospacedDigit()
                }
                .font(.footnote.weight(.bold))
                .foregroundStyle(.yellow)
            } else if let seconds, previous > 0 {
                // The record to beat – a tie shows just the trophy, not the same number twice.
                HStack(spacing: 3) {
                    Image(systemName: "trophy")
                    if Int(seconds) != Int(previous) {
                        Text(verbatim: TimeCode.clock(previous))
                            .monospacedDigit()
                    }
                }
                .font(.footnote.weight(.semibold))
                .opacity(0.7)
            } else if seconds != nil {
                // The first time: nothing to beat yet.
                Image(systemName: "sparkles")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.yellow)
            }
        }
        .padding(.horizontal, 6)
    }

    /// The three highest peaks, in the order they happened.
    private var topPeaks: [RoutinePeak] {
        let top = Set(model.peaks.sorted { $0.bpm > $1.bpm }.prefix(3).map(\.id))
        return model.peaks.filter { top.contains($0.id) }
    }

    // MARK: What it did

    /// What research says, one line per effect – the studies and your numbers one tap away – and a note.
    private var morePage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                let facts = model.rankedSoftFacts
                if !facts.isEmpty {
                    Image(systemName: "book.fill")
                        .font(.footnote.weight(.semibold))
                        .opacity(0.8)
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(Text(verbatim: tr("Research", "Forschung")))
                    ForEach(facts) { fact in
                        NavigationLink {
                            WatchFactDetail(fact: fact)
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Image(systemName: fact.symbol)
                                    .font(.caption)
                                    .foregroundStyle(.yellow)
                                    .frame(width: 16)
                                Text(verbatim: fact.title)
                                    .font(.footnote)
                                    .multilineTextAlignment(.leading)
                                    .lineLimit(3)
                                Spacer(minLength: 2)
                                Image(systemName: "chevron.forward")
                                    .font(.caption2.weight(.semibold))
                                    .opacity(0.5)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.3)))
                            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                if model.hasLog {
                    // A pencil as the placeholder – VoiceOver reads the words.
                    TextField(text: $note, prompt: Text(Image(systemName: "square.and.pencil"))) {
                        Text(verbatim: tr("Add a note", "Notiz hinzufügen"))
                    }
                    .onSubmit { model.setNote(note) }
                    .padding(.top, 4)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
        }
    }
}

/// One effect in full: what probably happened, with your numbers, and the studies behind it.
struct WatchFactDetail: View {
    let fact: RoutineFact

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: fact.symbol)
                    .font(.title3)
                    .foregroundStyle(.yellow)
                    .accessibilityHidden(true)
                Text(verbatim: fact.title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                if !fact.detail.isEmpty {
                    Text(verbatim: fact.detail)
                        .font(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !fact.source.isEmpty {
                    Text(verbatim: fact.source)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.white)
        }
        .containerBackground(WatchHues.gradient(WatchHues.finished), for: .navigation)
    }
}
