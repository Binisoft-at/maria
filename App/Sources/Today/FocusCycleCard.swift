import SwiftUI
import SwiftData
import MariaCore

/// Work block → Ultra-Rest break. 50 min work, short break; every 2nd block the long one.
struct FocusCycleCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            content(now: timeline.date)
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let focus = app.focus
        let palette = Palette.stillwater
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Focus cycle", systemImage: "scope")
                    .font(.headline)
                Spacer()
                Text("Block \(focus.nextBlock) · \(focus.completedBlocksToday) done today")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            switch focus.state {
            case .idle:
                Text("Work \(focus.cycle.workMinutes) min, then Maria guides you through Ultra-Rest. Every \(focus.cycle.blocksBeforeLongBreak). block gets the long break.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button {
                    focus.start()
                    Haptics.play(.medium)
                } label: {
                    Label("Start \(focus.cycle.workMinutes)-min work block", systemImage: "play.fill")
                }
                .buttonStyle(.glassProminent)
                .tint(palette.middle)
            case .working(let ends, _):
                let remaining = max(0, ends.timeIntervalSince(now))
                let total = Double(focus.cycle.workMinutes * 60)
                HStack(alignment: .center, spacing: 16) {
                    Text(TimeCode.clock(remaining))
                        .font(.system(size: 40, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: min(1, max(0, 1 - remaining / total)))
                            .tint(palette.middle)
                        Text(focus.dueBreakIsLong ? "Then: long Ultra-Rest (16 min)" : "Then: short Ultra-Rest (8 min)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Button(role: .destructive) { focus.stop() } label: { Label("Stop", systemImage: "stop.fill") }
                        .buttonStyle(.glass)
                    Button { startBreak() } label: { Label("Break now", systemImage: "cup.and.saucer") }
                        .buttonStyle(.glass)
                }
                .onAppear { focus.refresh(now: now) }
                .onChange(of: remaining <= 0) { _, done in if done { focus.refresh() } }
            case .breakDue:
                Text(focus.dueBreakIsLong ? "100 minutes done. Time for the long Ultra-Rest." : "50 minutes done. Time for a short Ultra-Rest.")
                    .font(.subheadline.weight(.medium))
                HStack {
                    Button { startBreak() } label: { Label("Start break", systemImage: "play.fill") }
                        .buttonStyle(.glassProminent)
                        .tint(palette.middle)
                    Button("Skip") { focus.completeBreak() }
                        .buttonStyle(.glass)
                }
            }
        }
        .padding(20)
        .glassEffect(.regular.tint(palette.middle.opacity(0.12)), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private func startBreak() {
        guard let id = app.focus.dueBreakPracticeID else { return }
        app.focus.completeBreak()
        app.startPractice(externalID: id, context: context)
    }
}
