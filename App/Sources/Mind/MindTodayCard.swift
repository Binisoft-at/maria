import SwiftUI
import MariaCore

/// Mind and Soul on Today, below the rhythm: two numbers with their symbols and the way to Maria – one tap opens the
/// Mind tab. No figure (Today's header already has the one). Hidden until there is a number or a journal entry.
struct MindTodayCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let store = MindStore.shared
        let report = store.today
        let mind = report?.mind.value
        let soul = report?.soul.value
        if mind != nil || soul != nil || !store.entries.isEmpty {
            Button { app.openMind() } label: {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Gap.l) {
                        numbers(mind: mind, soul: soul)
                        Spacer(minLength: Gap.xs)
                        talkLink
                    }
                    VStack(alignment: .leading, spacing: Gap.s) {
                        numbers(mind: mind, soul: soul)
                        talkLink
                    }
                }
                .padding(.vertical, Gap.m)
                .padding(.horizontal, Gap.l)
                .frame(maxWidth: .infinity, alignment: .leading)
                .surfaceCard(padding: 0)
                .contentShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
            }
            .buttonStyle(PressableCardStyle())
            .accessibilityLabel(Text(verbatim: label(mind: mind, soul: soul, history: store.history)))
            .accessibilityHint(Text(verbatim: tr("Opens Mind", "Öffnet Mind")))
        }
    }

    private func numbers(mind: Int?, soul: Int?) -> some View {
        HStack(spacing: Gap.l) {
            number(.mind, mind)
            number(.soul, soul)
        }
    }

    private func number(_ side: MindSide, _ value: Int?) -> some View {
        HStack(spacing: Gap.xs) {
            Image(systemName: side.symbol)
                .font(.title3)
                .foregroundStyle(MindUI.tint(side))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: value.map { "\($0)" } ?? "–")
                    .timerFont(22, weight: .semibold)
                    .foregroundStyle(value == nil ? Tone.textSecondary : Tone.textPrimary)
                    .contentTransition(.numericText(value: Double(value ?? 0)))
                Text(verbatim: side.title)
                    .font(.caption)
                    .foregroundStyle(Tone.textSecondary)
            }
        }
    }

    private var talkLink: some View {
        HStack(spacing: Gap.xxs) {
            Text(verbatim: tr("Talk with Maria", "Rede mit Maria"))
                .font(.subheadline.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .accessibilityHidden(true)
        }
        .foregroundStyle(Tone.accentText)
    }

    private func label(mind: Int?, soul: Int?, history: [MindScoreReport]) -> String {
        let parts = [
            MindUI.scoreLabel(side: .mind, value: mind, trend: MindScoreEngine.trend(history, side: .mind)),
            MindUI.scoreLabel(side: .soul, value: soul, trend: MindScoreEngine.trend(history, side: .soul)),
            tr("Talk with Maria", "Rede mit Maria"),
        ]
        return parts.joined(separator: ". ")
    }
}
