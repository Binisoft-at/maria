import SwiftUI
import MariaCore

// Buddy design v1.0 components for iPhone, iPad and Mac (see docs/BUDDY_DESIGN.md).

// MARK: - Surfaces

extension View {
    /// A calm card: solid surface, 24 pt continuous corners, a soft shadow in light mode, a hairline in dark mode.
    func surfaceCard(padding: CGFloat = Gap.cardPadding) -> some View {
        modifier(SurfaceCard(padding: padding))
    }

    /// The calm page background behind everything, under the safe areas too. (Lists and forms also need
    /// `.scrollContentBackground(.hidden)` to show it.)
    func pageBackground() -> some View {
        background(Tone.background.ignoresSafeArea())
    }
}

private struct SurfaceCard: ViewModifier {
    let padding: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Corner.card, style: .continuous)
        let isDark = colorScheme == .dark
        return content
            .padding(padding)
            .background {
                shape
                    .fill(Tone.surface)
                    .shadow(color: .black.opacity(isDark ? 0 : 0.06), radius: 10, y: 2)
            }
            .overlay {
                shape
                    .strokeBorder(Tone.divider, lineWidth: 1)
                    .opacity(isDark ? 1 : 0)
                    .allowsHitTesting(false)
            }
    }
}

// MARK: - Buttons

#if os(macOS)
private let actionMinHeight: CGFloat = 32
#else
private let actionMinHeight: CGFloat = 50
#endif

/// The one main action of a screen or card: verb + object ("Choose a session"). Full width when the label is
/// `.frame(maxWidth: .infinity)`.
struct PrimaryActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Tone.actionForeground)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Gap.l)
            .padding(.vertical, Gap.xs)
            .frame(minHeight: actionMinHeight)
            .background(RoundedRectangle(cornerRadius: Corner.button, style: .continuous).fill(Tone.actionFill))
            .contentShape(RoundedRectangle(cornerRadius: Corner.button, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : (isEnabled ? 1 : 0.45))
            .animation(Pace.fastUI, value: configuration.isPressed)
    }
}

/// The quieter second action next to a primary one ("Not now", "Details").
struct SecondaryActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Tone.onSubtle)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Gap.l)
            .padding(.vertical, Gap.xs)
            .frame(minHeight: actionMinHeight)
            .background(RoundedRectangle(cornerRadius: Corner.button, style: .continuous).fill(Tone.subtleSurface))
            .contentShape(RoundedRectangle(cornerRadius: Corner.button, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : (isEnabled ? 1 : 0.45))
            .animation(Pace.fastUI, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PrimaryActionStyle {
    static var primaryAction: PrimaryActionStyle { PrimaryActionStyle() }
}

extension ButtonStyle where Self == SecondaryActionStyle {
    static var secondaryAction: SecondaryActionStyle { SecondaryActionStyle() }
}

// MARK: - Buddy card

/// Maria next to a short, editorial text: an optional context line, a title, one or two sentences, at most one
/// primary and one secondary action. The text grows with Dynamic Type; the figure shrinks first and goes on top at
/// accessibility sizes. Quiet presence shows no figure.
struct BuddyCard<Actions: View>: View {
    let eyebrow: String?
    let title: String
    let message: String?
    let pose: BuddyPose
    /// nil: the user's choice in Settings.
    let presenceOverride: BuddyPresence?
    let actions: Actions
    @AppStorage(BuddyPresence.storageKey) private var storedPresence = BuddyPresence.compact.rawValue
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(eyebrow: String? = nil, title: String, message: String? = nil, pose: BuddyPose = .idle,
         presence: BuddyPresence? = nil, @ViewBuilder actions: () -> Actions) {
        self.eyebrow = eyebrow
        self.title = title
        self.message = message
        self.pose = pose
        self.presenceOverride = presence
        self.actions = actions()
    }

    private var presence: BuddyPresence {
        presenceOverride ?? BuddyPresence(rawValue: storedPresence) ?? .compact
    }

    private var figureSize: CGFloat? {
        switch presence {
        case .full: return 120
        case .compact: return 88
        case .quiet: return nil
        }
    }

    private var hasActions: Bool { !(actions is EmptyView) }

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Gap.s))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Gap.m))
        layout {
            if let figureSize {
                BuddyFigure(pose: pose, size: figureSize)
            }
            VStack(alignment: .leading, spacing: Gap.xs) {
                if let eyebrow {
                    Text(verbatim: eyebrow)
                        .eyebrowStyle()
                        .foregroundStyle(Tone.accentText)
                }
                Text(verbatim: title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Tone.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let message {
                    Text(verbatim: message)
                        .font(.callout)
                        .foregroundStyle(Tone.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if hasActions {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Gap.xs) { actions }
                        VStack(alignment: .leading, spacing: Gap.xs) { actions }
                    }
                    .padding(.top, Gap.xs)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard()
        .accessibilityElement(children: .contain)
    }
}

extension BuddyCard where Actions == EmptyView {
    init(eyebrow: String? = nil, title: String, message: String? = nil, pose: BuddyPose = .idle, presence: BuddyPresence? = nil) {
        self.init(eyebrow: eyebrow, title: title, message: message, pose: pose, presence: presence) { EmptyView() }
    }
}

// MARK: - Empty state

/// Nothing here yet: a small Maria (not in quiet presence), a plain title, one sentence, one action.
struct BuddyEmptyState<Action: View>: View {
    let title: String
    let message: String
    let pose: BuddyPose
    let action: Action
    @AppStorage(BuddyPresence.storageKey) private var storedPresence = BuddyPresence.compact.rawValue

    init(title: String, message: String, pose: BuddyPose = .idle, @ViewBuilder action: () -> Action) {
        self.title = title
        self.message = message
        self.pose = pose
        self.action = action()
    }

    private var showsFigure: Bool {
        (BuddyPresence(rawValue: storedPresence) ?? .compact).showsFigure
    }

    var body: some View {
        VStack(spacing: Gap.m) {
            if showsFigure {
                BuddyFigure(pose: pose, size: 72)
            }
            VStack(spacing: Gap.xs) {
                Text(verbatim: title)
                    .font(.headline)
                    .foregroundStyle(Tone.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: message)
                    .font(.callout)
                    .foregroundStyle(Tone.textSecondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            action
        }
        .frame(maxWidth: 420)
        .padding(.vertical, Gap.xl)
        .padding(.horizontal, Gap.l)
        .frame(maxWidth: .infinity)
    }
}

extension BuddyEmptyState where Action == EmptyView {
    init(title: String, message: String, pose: BuddyPose = .idle) {
        self.init(title: title, message: message, pose: pose) { EmptyView() }
    }
}

// MARK: - Completion

/// A confirmed result in one quiet line: a check mark and words ("Your session is saved.") – the status is always
/// in the text, never only in the colour. Show it only after the save really happened.
struct CompletionNote: View {
    let title: String
    let message: String?

    init(title: String, message: String? = nil) {
        self.title = title
        self.message = message
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Gap.xs) {
            Image(systemName: "checkmark.circle.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(Tone.successText)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Tone.textPrimary)
                if let message {
                    Text(verbatim: message)
                        .font(.footnote)
                        .foregroundStyle(Tone.textSecondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
