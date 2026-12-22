import SwiftUI
import Charts
import MariaCore

/// After a session: the time first, the pulse in one line, how you feel, the suggestion (tap for more), a note and
/// "Again". Done sits top right (double tap) – the run is already over, so it isn't a close button that could end it.
struct WatchSessionSummary: View {
    @Bindable var model: WatchSessionModel
    let onClose: () -> Void
    /// The same session once more (e.g. another round of breathing).
    var onAgain: (() -> Void)? = nil
    @State private var note = ""
    @State private var showsAdvice = false

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                hero
                journalState
                if let heartRate = model.heartRate {
                    pulseRow(heartRate)
                }
                if model.hasLog {
                    moodRow
                }
                adviceCard
                if model.hasLog {
                    TextField(tr("Add a note", "Notiz hinzufügen"), text: $note)
                        .onSubmit { model.setNote(note) }
                }
                if let onAgain {
                    Button {
                        saveNote()
                        onAgain()
                    } label: {
                        Label {
                            Text(verbatim: tr("Again", "Nochmal"))
                        } icon: {
                            Image(systemName: "arrow.counterclockwise")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    saveNote()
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

    private func saveNote() {
        if !note.isEmpty { model.setNote(note) }
    }

    /// The seal in the practice's colour, the time big, the practice's name small.
    private var hero: some View {
        VStack(spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.title3)
                    .foregroundStyle(model.spec.palette.bottom)
                    .accessibilityHidden(true)
                Text(verbatim: TimeCode.clock(model.elapsed))
                    .font(.title2.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityLabel(Text(verbatim: TimeCode.short(model.elapsed)))
            }
            // The practice's name: "Well done" is what the advice below says when there's nothing more to add.
            Text(verbatim: model.spec.title)
                .font(.caption)
                .opacity(0.8)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .accessibilityElement(children: .combine)
    }

    /// Only what really happened: a save that failed (with a way to save again), a second try that worked, or – under
    /// 30 seconds – that nothing went into the journal.
    @ViewBuilder
    private var journalState: some View {
        if model.saveFailed {
            VStack(spacing: 4) {
                Label {
                    Text(verbatim: tr("Saving didn't work.", "Das Speichern hat nicht geklappt."))
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.footnote)
                .foregroundStyle(Tone.warningText)
                Button { model.retrySave() } label: {
                    Label {
                        Text(verbatim: tr("Save again", "Erneut speichern"))
                    } icon: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            }
        } else if model.savedOnRetry {
            Label {
                Text(verbatim: tr("Saved.", "Gespeichert."))
            } icon: {
                Image(systemName: "checkmark.circle.fill")
            }
            .font(.footnote)
            .foregroundStyle(Tone.successText)
        } else if !model.hasLog && model.elapsed < 30 {
            Text(verbatim: tr("Under 30 seconds nothing is saved.", "Unter 30 Sekunden wird nichts gespeichert."))
                .font(.caption2)
                .multilineTextAlignment(.center)
                .opacity(0.8)
        }
    }

    /// "72 → 64 bpm" with a small curve beside it.
    private func pulseRow(_ heartRate: HeartRateSummary) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "heart.fill")
                .font(.footnote)
                .foregroundStyle(.red)
            Text(verbatim: "\(heartRate.start) → \(heartRate.end)")
                .font(.system(.headline, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(verbatim: tr("bpm", "S/min"))
                .font(.caption2)
                .opacity(0.7)
            Spacer(minLength: 2)
            if heartRate.samples.count >= 2 {
                Chart(heartRate.samples, id: \.t) { sample in
                    LineMark(x: .value("t", sample.t), y: .value("bpm", sample.bpm))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(.red)
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: Double(heartRate.low - 3)...Double(heartRate.high + 3))
                .frame(width: 52, height: 24)
                .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.3)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: tr("Pulse from \(heartRate.start) to \(heartRate.end), average \(heartRate.average)",
                                              "Puls von \(heartRate.start) auf \(heartRate.end), Durchschnitt \(heartRate.average)")))
    }

    /// The suggestion's headline – tap for the reason.
    private var adviceCard: some View {
        let advice = model.advice
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { showsAdvice.toggle() }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(verbatim: advice.headline)
                        .font(.footnote.weight(.semibold))
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 2)
                    if !advice.detail.isEmpty {
                        Image(systemName: showsAdvice ? "chevron.up" : "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .opacity(0.7)
                    }
                }
                if showsAdvice && !advice.detail.isEmpty {
                    Text(verbatim: advice.detail)
                        .font(.caption2)
                        .opacity(0.85)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.3)))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(advice.detail.isEmpty)
        .accessibilityHint(Text(verbatim: showsAdvice ? "" : tr("Shows why", "Zeigt warum")))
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
                    .accessibilityLabel(Text(verbatim: mood.title))
                    .accessibilityAddTraits(model.moodAfter == mood.rawValue ? .isSelected : [])
                }
            }
        }
    }
}
