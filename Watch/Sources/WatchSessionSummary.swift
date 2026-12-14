import SwiftUI
import Charts
import MariaCore

/// After a session: time, pulse at the start and end with average and curve, a suggestion, how you feel and a note.
struct WatchSessionSummary: View {
    @Bindable var model: WatchSessionModel
    let onClose: () -> Void
    /// The same session once more (e.g. another round of breathing).
    var onAgain: (() -> Void)? = nil
    @State private var note = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Image(systemName: "checkmark.seal").font(.title2)
                // The practice's name: "Well done" is what the advice below says when there's nothing more to add.
                Text(verbatim: model.spec.title)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                Text(TimeCode.short(model.elapsed)).font(.caption).opacity(0.8)
                if let heartRate = model.heartRate {
                    pulseCard(heartRate)
                }
                adviceCard
                if model.hasLog {
                    moodRow
                    TextField(tr("Add a note", "Notiz hinzufügen"), text: $note)
                        .onSubmit { model.setNote(note) }
                }
                Button("Done") {
                    if !note.isEmpty { model.setNote(note) }
                    onClose()
                }
                .buttonStyle(.glassProminent)
                if let onAgain {
                    Button {
                        if !note.isEmpty { model.setNote(note) }
                        onAgain()
                    } label: {
                        Label {
                            Text(verbatim: tr("Again", "Nochmal"))
                        } icon: {
                            Image(systemName: "arrow.counterclockwise")
                        }
                    }
                    .buttonStyle(.glass)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
        }
    }

    private func pulseCard(_ heartRate: HeartRateSummary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "heart.fill").foregroundStyle(.red).font(.footnote)
                Text(verbatim: "\(heartRate.start) → \(heartRate.end)")
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                Text(verbatim: tr("bpm", "S/min")).font(.caption2).opacity(0.7)
            }
            Text(verbatim: tr("Average \(heartRate.average) · \(heartRate.low)–\(heartRate.high)",
                              "Ø \(heartRate.average) · \(heartRate.low)–\(heartRate.high)"))
                .font(.caption2)
                .opacity(0.8)
            if heartRate.samples.count >= 2 {
                Chart(heartRate.samples, id: \.t) { sample in
                    LineMark(x: .value("t", sample.t), y: .value("bpm", sample.bpm))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(.red)
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: Double(heartRate.low - 3)...Double(heartRate.high + 3))
                .frame(height: 54)
                .accessibilityLabel(tr("Heart rate curve", "Pulskurve"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.3)))
    }

    private var adviceCard: some View {
        let advice = model.advice
        return VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: advice.headline).font(.footnote.weight(.semibold))
            Text(verbatim: advice.detail).font(.caption2).opacity(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.3)))
    }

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
                    .accessibilityLabel(mood.title)
                    .accessibilityAddTraits(model.moodAfter == mood.rawValue ? .isSelected : [])
                }
            }
        }
    }
}
