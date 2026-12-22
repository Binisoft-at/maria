import SwiftUI
import SwiftData
import MariaCore

/// Work block → Ultra-Rest break. 50 min work, short break; every 2nd block the long one.
struct FocusCycleCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context

    var body: some View {
        // Only a running block needs the second-by-second countdown; idle or break-due, the card stays still.
        if case .working = app.focus.state {
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                content(now: timeline.date)
            }
        } else {
            content(now: Date())
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let focus = app.focus
        let palette = Palette.stillwater
        HStack(alignment: .center, spacing: 18) {
            dial(focus: focus, now: now, palette: palette)
            VStack(alignment: .leading, spacing: 6) {
                Text("Focus cycle").eyebrowStyle().foregroundStyle(palette.middle)
                switch focus.state {
                case .idle:
                    Text("Work in blocks, rest in between.")
                        .font(.displayTitle3)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(focus.cycle.workMinutes) min work, then Ultra-Rest. \(focus.completedBlocksToday) done today.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button {
                        focus.start()
                        Haptics.play(.medium)
                    } label: {
                        Label("Start block \(focus.nextBlock)", systemImage: "play.fill").font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(palette.middle)
                    .padding(.top, 4)
                case .working(let ends, _):
                    let remaining = max(0, ends.timeIntervalSince(now))
                    Text(TimeCode.clock(remaining))
                        .timerFont(34, weight: .medium)
                        .contentTransition(.numericText(countsDown: true))
                    Text(focus.dueBreakIsLong ? "Then the long Ultra-Rest · 16 min" : "Then a short Ultra-Rest · 8 min")
                        .font(.footnote).foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Button { startBreak() } label: { Label("Break now", systemImage: "cup.and.saucer").font(.subheadline.weight(.semibold)) }
                            .buttonStyle(.glass)
                        Button(role: .destructive) { focus.stop() } label: { Image(systemName: "stop.fill") }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.circle)
                            .accessibilityLabel("Stop focus block")
                    }
                    .padding(.top, 4)
                    .onAppear { focus.refresh(now: now) }
                    .onChange(of: remaining <= 0) { _, done in if done { focus.refresh() } }
                case .breakDue:
                    Text(focus.dueBreakIsLong ? "Time for the long break." : "Time for a short break.")
                        .font(.displayTitle3)
                    Text(focus.dueBreakIsLong ? "100 minutes of work done." : "50 minutes of work done.")
                        .font(.footnote).foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Button { startBreak() } label: { Label("Start break", systemImage: "play.fill").font(.subheadline.weight(.semibold)) }
                            .buttonStyle(.glassProminent)
                            .tint(palette.middle)
                        Button("Skip") { focus.completeBreak() }
                            .buttonStyle(.glass)
                    }
                    .padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .glassEffect(.regular.tint(palette.middle.opacity(0.1)), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func dial(focus: FocusTimer, now: Date, palette: Palette) -> some View {
        let progress: Double
        switch focus.state {
        case .idle: progress = 0
        case .working(let ends, _):
            let total = Double(focus.cycle.workMinutes * 60)
            progress = min(1, max(0, 1 - ends.timeIntervalSince(now) / total))
        case .breakDue: progress = 1
        }
        return ZStack {
            Circle().stroke(palette.middle.opacity(0.15), lineWidth: 7)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(palette.middle, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: focus.state == .idle ? "scope" : (progressIsBreak(focus) ? "cup.and.saucer.fill" : "brain.head.profile"))
                .font(.title3)
                .foregroundStyle(palette.middle)
        }
        .frame(width: 64, height: 64)
        .accessibilityHidden(true)
    }

    private func progressIsBreak(_ focus: FocusTimer) -> Bool {
        if case .breakDue = focus.state { return true }
        return false
    }

    private func startBreak() {
        guard let id = app.focus.dueBreakPracticeID else { return }
        app.focus.completeBreak()
        app.startPractice(externalID: id, context: context)
    }
}
