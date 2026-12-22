import SwiftUI
import Charts
import MariaCore

/// After the routine – the first screen says it all: the headline, time · steps · streak, the records you beat (plank
/// and cold – a breath hold is a plain value, never a record); then how you feel, your numbers, the pulse with its top
/// peaks and what research says about it (one line each, tap for the details). Done sits top right (double tap).
struct WatchRoutineSummary: View {
    let model: WatchRoutineModel
    let onClose: () -> Void
    @State private var note = ""

    /// The numbers worth a tile (time, steps and streak are in the row at the top).
    private static let tileIDs = ["cold", "plank", "breaths", "hold"]

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                if let run = model.run {
                    header(run)
                    statsRow(run)
                }
                records
                if model.hasLog {
                    moodRow
                }
                factGrid
                if let heartRate = model.heartRate {
                    pulseCard(heartRate)
                }
                softFacts
                if model.hasLog {
                    TextField(tr("Add a note", "Notiz hinzufügen"), text: $note)
                        .onSubmit { model.setNote(note) }
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
        }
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

    private func header(_ run: RoutineRun) -> some View {
        let complete = run.doneCount >= run.steps.count && !run.steps.isEmpty
        return VStack(spacing: 2) {
            Image(systemName: complete ? "sun.max.fill" : "sunrise.fill")
                .font(.title3)
                .foregroundStyle(.yellow)
                .accessibilityHidden(true)
            Text(verbatim: RoutineReport.headline(run, isPrayer: model.routine.isPrayer, isIncantation: model.routine.isIncantation))
                .font(.system(.headline, design: .rounded).weight(.bold))
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.8)
            Text(verbatim: model.routine.displayTitle)
                .font(.caption2)
                .opacity(0.75)
                .lineLimit(1)
        }
    }

    /// Time · steps · streak in one row.
    private func statsRow(_ run: RoutineRun) -> some View {
        HStack(spacing: 4) {
            stat(TimeCode.clock(run.seconds), label: tr("Time", "Dauer"), symbol: "clock")
            stat("\(run.doneCount)/\(run.steps.count)", label: tr("Steps", "Schritte"), symbol: "checkmark.circle")
            // No flame with a 0.
            if model.streak > 0 {
                stat("\(model.streak)", label: tr("Streak", "Serie"), symbol: "flame.fill", tint: .orange)
            }
        }
    }

    private func stat(_ value: String, label: String, symbol: String, tint: Color = .white) -> some View {
        VStack(spacing: 1) {
            Text(verbatim: value)
                .font(.headline.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            HStack(spacing: 2) {
                Image(systemName: symbol).foregroundStyle(tint)
                Text(verbatim: label).lineLimit(1).minimumScaleFactor(0.7)
            }
            .font(.caption2)
            .opacity(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.black.opacity(0.3)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(label) \(value)"))
    }

    /// The records beaten this morning – right on the first screen (never the breath hold).
    @ViewBuilder
    private var records: some View {
        let beaten = model.hardFacts.filter { $0.id != "hold" && model.isRecord($0) }
        if !beaten.isEmpty {
            VStack(spacing: 4) {
                ForEach(beaten) { fact in
                    HStack(spacing: 4) {
                        Image(systemName: "trophy.fill")
                        Text(verbatim: tr("New record", "Neuer Rekord"))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Spacer(minLength: 2)
                        Image(systemName: fact.symbol)
                        Text(verbatim: fact.value)
                            .monospacedDigit()
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.yellow)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(.yellow.opacity(0.18)))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: tr("New record: \(fact.title) \(fact.value)", "Neuer Rekord: \(fact.title) \(fact.value)")))
                }
            }
        }
    }

    // MARK: Numbers

    @ViewBuilder
    private var factGrid: some View {
        let tiles = model.hardFacts.filter { Self.tileIDs.contains($0.id) }
        if !tiles.isEmpty {
            let rows = stride(from: 0, to: tiles.count, by: 2).map { Array(tiles[$0..<min($0 + 2, tiles.count)]) }
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(rows.indices, id: \.self) { r in
                    GridRow {
                        ForEach(rows[r]) { fact in
                            factTile(fact)
                        }
                        if rows[r].count == 1 {
                            Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                        }
                    }
                }
            }
        }
    }

    /// One number: its name, the value and how it compares (the record itself is in the row above).
    private func factTile(_ fact: RoutineFact) -> some View {
        // The longest breath hold is shown as a plain value – no trophy, no gold.
        let isRecord = fact.id != "hold" && model.isRecord(fact)
        return VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 3) {
                Image(systemName: fact.symbol)
                Text(verbatim: fact.title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .font(.caption2)
            .opacity(0.8)
            Text(verbatim: fact.value)
                .font(.system(.headline, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if !fact.detail.isEmpty {
                HStack(spacing: 2) {
                    if isRecord { Image(systemName: "trophy.fill") }
                    Text(verbatim: fact.detail)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .font(.caption2.weight(isRecord ? .semibold : .regular))
                .foregroundStyle(isRecord ? Color.yellow : Color.white.opacity(0.7))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.black.opacity(0.3)))
        .accessibilityElement(children: .combine)
    }

    // MARK: Pulse

    /// The three highest peaks, in the order they happened.
    private var topPeaks: [RoutinePeak] {
        let top = Set(model.peaks.sorted { $0.bpm > $1.bpm }.prefix(3).map(\.id))
        return model.peaks.filter { top.contains($0.id) }
    }

    private func pulseCard(_ heartRate: HeartRateSummary) -> some View {
        let peaks = topPeaks
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "heart.fill").foregroundStyle(.red).font(.footnote)
                Text(verbatim: "\(heartRate.start) → \(heartRate.high) → \(heartRate.end)")
                    .font(.system(.headline, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Text(verbatim: tr("Average \(heartRate.average) · \(heartRate.low)–\(heartRate.high) bpm",
                              "Ø \(heartRate.average) · \(heartRate.low)–\(heartRate.high) S/min"))
                .font(.caption2)
                .opacity(0.8)
            if heartRate.samples.count >= 2 {
                Chart {
                    ForEach(Array(heartRate.samples.enumerated()), id: \.offset) { _, sample in
                        LineMark(x: .value("t", sample.t), y: .value("bpm", sample.bpm))
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(.red)
                    }
                    ForEach(peaks) { peak in
                        PointMark(x: .value("t", peak.t), y: .value("bpm", Double(peak.bpm)))
                            .symbolSize(22)
                            .foregroundStyle(.white)
                    }
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: Double(heartRate.low - 4)...Double(max(heartRate.high, peaks.map(\.bpm).max() ?? 0) + 4))
                .frame(height: 54)
                .accessibilityLabel(Text(verbatim: tr("Heart rate curve", "Pulskurve")))
            }
            // The top peaks, by step.
            ForEach(peaks) { peak in
                HStack(spacing: 4) {
                    Image(systemName: peak.symbol)
                        .frame(width: 16)
                    Text(verbatim: peak.title)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 2)
                    Text(verbatim: "↑\(peak.bpm)")
                        .monospacedDigit()
                        .fontWeight(.semibold)
                }
                .font(.caption2)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: tr("\(peak.title): up to \(peak.bpm)", "\(peak.title): bis \(peak.bpm)")))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.3)))
    }

    // MARK: What it did

    /// One line per effect – the studies and your numbers one tap away.
    @ViewBuilder
    private var softFacts: some View {
        let facts = model.rankedSoftFacts
        if !facts.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: tr("Research", "Forschung"))
                    .font(.footnote.weight(.semibold))
                    .opacity(0.8)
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
        }
    }

    // MARK: Mood

    private var moodRow: some View {
        VStack(spacing: 4) {
            Text(verbatim: tr("How do you feel?", "Wie fühlst du dich?")).font(.caption2).opacity(0.8)
            HStack(spacing: 4) {
                ForEach(Mood.allCases) { mood in
                    Button {
                        model.setMood(mood.rawValue)
                    } label: {
                        // The whole cell is the button – five icons alone were too small to hit on 40 mm.
                        Image(systemName: mood.symbol)
                            .font(.title3)
                            .symbolVariant(model.moodAfter == mood.rawValue ? .fill : .none)
                            .foregroundStyle(model.moodAfter == mood.rawValue ? mood.color : .white.opacity(0.7))
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: mood.title))
                    .accessibilityAddTraits(model.moodAfter == mood.rawValue ? .isSelected : [])
                }
            }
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
