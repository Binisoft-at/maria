import SwiftUI
import SwiftData
import MariaCore

// The shared "start something" building blocks: Today's Now card, the quick tiles, the ritual rows. One verb
// everywhere ("Start"), one tap to begin, the card itself opens the details.

/// What a start card starts.
enum StartTarget {
    /// The morning routine, a prayer or an incantation of your lists (by routine id).
    case routine(String)
    case practice(Practice)
    case spec(PracticeSpec)
    /// The break the focus cycle is waiting for.
    case focusBreak
    /// Back into a session or routine that is running in its pill.
    case resumePlayer
    case resumeRoutine
}

/// One suggestion of what to do now, in the shape every start card shares.
struct StartAction: Identifiable {
    enum Art {
        case practice(Practice)
        case generated(seed: String, palette: Palette, motif: ArtMotif)
        case sunrise
    }

    var id: String
    var eyebrow: String
    var title: String
    var detail: String
    var verb: String = tr("Start", "Starten")
    var verbSymbol: String = "play.fill"
    var tint: Color
    var art: Art
    var target: StartTarget
    /// Days in a row (routines and prayers); 0 hides the flame.
    var streak = 0

    /// The practice behind the card, if any: tapping the card opens its page.
    var practice: Practice? {
        if case .practice(let practice) = art { return practice }
        return nil
    }

    var isRoutine: Bool {
        if case .routine = target { return true }
        if case .resumeRoutine = target { return true }
        return false
    }
}

extension AppModel {
    /// Starts what a card stands for.
    func start(_ target: StartTarget, context: ModelContext) {
        switch target {
        case .routine(let id): startRoutine(context: context, id: id)
        case .practice(let practice): play(practice, context: context)
        case .spec(let spec): play(spec: spec, context: context)
        case .focusBreak:
            // `startPractice` also marks the break as taken.
            if let id = focus.dueBreakPracticeID { startPractice(externalID: id, context: context) }
        case .resumePlayer: isPlayerPresented = true
        case .resumeRoutine: restoreRoutine()
        }
    }
}

// MARK: - Now card

/// Today's one big card: the thing that fits this moment, with Start right on it. A tap on the card (not the
/// button) opens the practice; a second, quiet button offers "something else" or "edit".
struct NowCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    let action: StartAction
    var secondaryTitle: String?
    var secondarySymbol: String?
    var secondary: (() -> Void)?
    /// Tapping the card itself; nil starts it.
    var open: (() -> Void)?

    var body: some View {
        // The texts and buttons set the height (at least 300 pt); the art is the button behind them.
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: action.title)
                    .font(.title.weight(.semibold))
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if !action.detail.isEmpty {
                    Text(verbatim: action.detail)
                        .font(.subheadline)
                        .opacity(0.88)
                        .lineLimit(2)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            controls
                .padding(.top, 14)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .padding(.top, 52)
        .frame(minHeight: 300, alignment: .bottomLeading)
        .overlay(alignment: .top) { topRow }
        .foregroundStyle(.white)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .background { cardButton }
        .clipShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        .background {
            RoundedRectangle(cornerRadius: Corner.card, style: .continuous)
                .fill(action.tint)
                .shadow(color: action.tint.opacity(0.3), radius: 22, y: 12)
        }
        // Art underneath: the token buttons resolve to their dark values (light fill, dark text) – readable on the art.
        .environment(\.colorScheme, .dark)
    }

    /// Eyebrow on the left, the streak on the right.
    private var topRow: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(verbatim: action.eyebrow)
                .eyebrowStyle()
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .glassEffect(.clear, in: .capsule)
            Spacer(minLength: 8)
            if action.streak > 0 {
                StreakBadge(streak: action.streak)
            }
        }
        .padding(22)
        .allowsHitTesting(false)
    }

    /// The whole card is a button (behind the texts, which let touches through).
    private var cardButton: some View {
        Button {
            if let open { open() } else { app.start(action.target, context: context) }
        } label: {
            ZStack {
                artwork
                LinearGradient(stops: [.init(color: .black.opacity(0.12), location: 0),
                                       .init(color: .black.opacity(0), location: 0.3),
                                       .init(color: .black.opacity(0.58), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .buttonStyle(DimOnPressStyle())
        .accessibilityLabel(Text(verbatim: [action.eyebrow, action.title, action.detail].filter { !$0.isEmpty }.joined(separator: ", ")))
        .accessibilityHint(Text(verbatim: open == nil ? tr("Starts it", "Startet es") : tr("Opens the details", "Öffnet die Details")))
    }

    @ViewBuilder
    private var artwork: some View {
        switch action.art {
        case .practice(let practice):
            PracticeArt(seed: practice.artSeed, palette: practice.palette, motif: practice.artMotif)
        case .generated(let seed, let palette, let motif):
            PracticeArt(seed: seed, palette: palette, motif: motif)
        case .sunrise:
            SunriseSurface()
        }
    }

    /// Start and the quiet second action side by side – stacked when big text needs the width.
    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Gap.s) {
                startButton
                secondaryButton
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: Gap.xs) {
                startButton
                secondaryButton
            }
        }
    }

    private var startButton: some View {
        Button {
            app.start(action.target, context: context)
        } label: {
            Label { Text(verbatim: action.verb) } icon: { Image(systemName: action.verbSymbol) }
                .font(.headline)
        }
        .buttonStyle(.primaryAction)
        .accessibilityLabel(Text(verbatim: "\(action.verb): \(action.title)"))
    }

    @ViewBuilder
    private var secondaryButton: some View {
        if let secondary, let secondaryTitle {
            Button(action: secondary) {
                Label { Text(verbatim: secondaryTitle) } icon: { Image(systemName: secondarySymbol ?? "ellipsis") }
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.secondaryAction)
        }
    }
}

/// The art under a card's texts fades a little under the finger, like the action buttons (the texts on top stay).
private struct DimOnPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(Pace.fastUI, value: configuration.isPressed)
    }
}

// MARK: - Quick tiles

/// A small square start: icon, name, length. Long-press for the variants.
struct QuickTile: View {
    let title: String
    let detail: String
    let symbol: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(tint.opacity(0.15)))
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                Text(verbatim: title)
                    .font(.headline)
                    .foregroundStyle(Tone.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: detail)
                    .font(.caption)
                    .foregroundStyle(Tone.textSecondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
            .surfaceCard(padding: Gap.m)
            .contentShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityElement(children: .combine)
    }
}
