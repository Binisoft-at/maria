import SwiftUI
import Charts
import MariaCore

/// After the routine: the headline, what you did (time, steps, streak, records), your pulse with the peak of each
/// step, what it probably did for body and mind – and how you feel, with a note for the journal.
struct WatchRoutineSummary: View {
    let model: WatchRoutineModel
    let onClose: () -> Void
    @State private var note = ""
    @State private var showsAllFacts = false

    /// Soft facts shown before "More".
    private static let factLimit = 3

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if let run = model.run {
                    header(run)
                }
                factGrid
                if let heartRate = model.heartRate {
                    pulseCard(heartRate)
                }
                softFacts
                if model.hasLog {
                    moodRow
                    TextField(tr("Add a note", "Notiz hinzufügen"), text: $note)
                        .onSubmit { model.setNote(note) }
                }
                Button {
                    if !note.isEmpty { model.setNote(note) }
                    onClose()
                } label: {
                    Text(verbatim: tr("Done", "Fertig"))
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
        }
    }

    private func header(_ run: RoutineRun) -> some View {
        let complete = run.doneCount >= run.steps.count && !run.steps.isEmpty
        return VStack(spacing: 2) {
            Image(systemName: complete ? "sun.max.fill" : "sunrise.fill")
                .font(.title2)
                .foregroundStyle(.yellow)
            Text(verbatim: RoutineReport.headline(run, isPrayer: model.routine.isPrayer, isIncantation: model.routine.isIncantation))
                .font(.system(.title3, design: .rounded).weight(.bold))
                .multilineTextAlignment(.center)
            Text(verbatim: model.routine.displayTitle)
                .font(.caption2)
                .opacity(0.75)
        }
    }

    // MARK: Hard facts

    private var factGrid: some View {
        let facts = model.hardFacts.filter { $0.id != "pulse" }
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
            ForEach(facts) { fact in
                factTile(fact)
            }
        }
    }

    private func factTile(_ fact: RoutineFact) -> some View {
        let isRecord = fact.detail == tr("New record!", "Neuer Rekord!")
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.black.opacity(0.3)))
    }

    // MARK: Pulse

    private func pulseCard(_ heartRate: HeartRateSummary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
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
                    ForEach(model.peaks) { peak in
                        PointMark(x: .value("t", peak.t), y: .value("bpm", Double(peak.bpm)))
                            .symbolSize(22)
                            .foregroundStyle(.white)
                    }
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: Double(heartRate.low - 4)...Double(max(heartRate.high, model.peaks.map(\.bpm).max() ?? 0) + 4))
                .frame(height: 60)
                .accessibilityLabel(Text(verbatim: tr("Heart rate curve", "Pulskurve")))
            }
            // The peak of each step.
            ForEach(model.peaks) { peak in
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
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.3)))
    }

    // MARK: Soft facts

    @ViewBuilder
    private var softFacts: some View {
        let facts = model.rankedSoftFacts
        let shown = showsAllFacts ? facts : Array(facts.prefix(Self.factLimit))
        ForEach(shown) { fact in
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: fact.symbol)
                        .font(.caption2)
                        .foregroundStyle(.yellow)
                    Text(verbatim: fact.title)
                        .font(.footnote.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(verbatim: fact.detail)
                    .font(.caption2)
                    .opacity(0.9)
                    .fixedSize(horizontal: false, vertical: true)
                if !fact.source.isEmpty {
                    Text(verbatim: fact.source)
                        .font(.system(size: 10))
                        .opacity(0.55)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.3)))
        }
        if !showsAllFacts && facts.count > Self.factLimit {
            Button {
                showsAllFacts = true
            } label: {
                Text(verbatim: tr("\(facts.count - Self.factLimit) more", "\(facts.count - Self.factLimit) weitere"))
                    .font(.footnote)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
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
