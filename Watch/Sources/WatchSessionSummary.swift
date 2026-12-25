import SwiftUI
import MariaCore

/// After a session, one number per page – swipe or turn the crown down: the time, the pulse from → to with its curve,
/// how you feel (five symbols), then the suggestion (tap for more), a note and "Again". Done sits top right (double
/// tap) on every page – the run is already over, so it isn't a close button that could end it.
struct WatchSessionSummary: View {
    @Bindable var model: WatchSessionModel
    let onClose: () -> Void
    /// The same session once more (e.g. another round of breathing).
    var onAgain: (() -> Void)? = nil
    @State private var note = ""
    @State private var showsAdvice = false
    @State private var page: Page = .time

    enum Page: Hashable { case time, pulse, mood, more }

    var body: some View {
        let background = WatchHues.gradient(WatchHues.palette(model.spec.palette))
        return TabView(selection: $page) {
            timePage
                .tag(Page.time)
                .containerBackground(background, for: .tabView)
            if let heartRate = model.heartRate {
                WatchPulsePage(heartRate: heartRate)
                    .tag(Page.pulse)
                    .containerBackground(background, for: .tabView)
            }
            if model.hasLog {
                WatchMoodPage(selected: model.moodAfter) { model.setMood($0) }
                    .padding(.horizontal, 4)
                    .tag(Page.mood)
                    .containerBackground(background, for: .tabView)
            }
            morePage
                .tag(Page.more)
                .containerBackground(background, for: .tabView)
        }
        .tabViewStyle(.verticalPage)
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .mariaDebugShowPage)) { note in
            switch note.object as? String {
            case "pulse": page = .pulse
            case "mood": page = .mood
            case "more": page = .more
            default: break
            }
        }
        #endif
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

    /// The time – the one number – under the seal in the practice's colour; what happened to the journal entry below.
    private var timePage: some View {
        VStack(spacing: 6) {
            WatchMetric(symbol: "checkmark.seal.fill", tint: model.spec.palette.bottom, value: TimeCode.clock(model.elapsed),
                        label: "\(model.spec.title): \(TimeCode.short(model.elapsed))")
            journalState
        }
        .padding(.horizontal, 6)
    }

    /// The suggestion, a note and "Again" – the words, at the end.
    private var morePage: some View {
        ScrollView {
            VStack(spacing: 8) {
                adviceCard
                if model.hasLog {
                    // A pencil as the placeholder – VoiceOver reads the words.
                    TextField(text: $note, prompt: Text(Image(systemName: "square.and.pencil"))) {
                        Text(verbatim: tr("Add a note", "Notiz hinzufügen"))
                    }
                    .onSubmit { model.setNote(note) }
                }
                if let onAgain {
                    Button {
                        saveNote()
                        onAgain()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    .accessibilityLabel(Text(verbatim: tr("Again", "Nochmal")))
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
        }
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
}
