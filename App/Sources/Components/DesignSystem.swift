import SwiftUI
import MariaCore

// MARK: - Typography

/// Maria's type (buddy design v1.0): the native system font everywhere, rounded digits for time.
/// The `display…` names stay so every caller keeps compiling; they are SF now, not New York.
extension Font {
    static func display(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .default)
    }

    static let displayLarge = Font.system(.largeTitle, design: .default, weight: .semibold)
    static let displayTitle = Font.system(.title, design: .default, weight: .semibold)
    static let displayTitle2 = Font.system(.title2, design: .default, weight: .semibold)
    static let displayTitle3 = Font.system(.title3, design: .default, weight: .semibold)
    static let displayBody = Font.body

    static func timer(_ size: CGFloat, weight: Font.Weight = .light) -> Font {
        .system(size: size, weight: weight, design: .rounded).monospacedDigit()
    }

    static let eyebrow = Font.system(.caption, design: .default, weight: .semibold)
}

extension Text {
    /// Small uppercase label above titles.
    func eyebrowStyle() -> some View {
        self.font(.eyebrow).tracking(1.4).textCase(.uppercase)
    }
}

/// Display and timer type with a designed size that still follows Dynamic Type: the size grows with the text
/// style it belongs to, up to a cap (large numbers and big titles would otherwise push everything off screen).
/// `Font.display(_:)` / `Font.timer(_:)` stay for places that need a plain `Font` (inside `Text` concatenation).
struct ScaledFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let base: CGFloat
    private let maxScale: CGFloat
    private let weight: Font.Weight
    private let design: Font.Design
    private let monospacedDigits: Bool

    init(size: CGFloat, relativeTo style: Font.TextStyle, weight: Font.Weight, design: Font.Design, monospacedDigits: Bool) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
        base = size
        // Small type may double; big titles and timers grow less – they are already big.
        maxScale = size <= 22 ? 2 : 1.5
        self.weight = weight
        self.design = design
        self.monospacedDigits = monospacedDigits
    }

    func body(content: Content) -> some View {
        let font = Font.system(size: min(size, base * maxScale), weight: weight, design: design)
        return content.font(monospacedDigits ? font.monospacedDigit() : font)
    }

    /// The text style a designed size reads as.
    static func style(for size: CGFloat) -> Font.TextStyle {
        switch size {
        case ..<14: return .footnote
        case ..<18: return .body
        case ..<21: return .title3
        case ..<25: return .title2
        case ..<30: return .title
        default: return .largeTitle
        }
    }
}

extension View {
    /// Display type (system font) that scales with Dynamic Type.
    func displayFont(_ size: CGFloat, weight: Font.Weight = .semibold) -> some View {
        modifier(ScaledFont(size: size, relativeTo: ScaledFont.style(for: size), weight: weight, design: .default, monospacedDigits: false))
    }

    /// Rounded, monospaced digits for time and numbers that scale with Dynamic Type.
    func timerFont(_ size: CGFloat, weight: Font.Weight = .light) -> some View {
        modifier(ScaledFont(size: size, relativeTo: ScaledFont.style(for: size), weight: weight, design: .rounded, monospacedDigits: true))
    }
}

// MARK: - Ambient aura

/// The page background of a screen that still asks for its moment's wash. Buddy design v1.0 pages are calm: this is
/// the plain `Tone.background` now (use `.pageBackground()` in new code); the palette lives on in the artwork only.
/// Kept so every caller keeps compiling while the screens move over.
struct AmbientAura: View {
    var palette: Palette
    var height: CGFloat = 460

    var body: some View {
        Tone.background
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: - Art cards

enum ArtCardSize {
    case hero, regular, compact, wide

    var height: CGFloat {
        switch self {
        case .hero: return 460
        case .regular: return 270
        case .compact: return 200
        case .wide: return 190
        }
    }

    var titleSize: CGFloat {
        switch self {
        case .hero: return 34
        case .regular: return 22
        case .compact: return 18
        case .wide: return 22
        }
    }

    /// The title's text style (system font, grows with Dynamic Type).
    var titleFont: Font {
        switch self {
        case .hero: return .title.weight(.semibold)
        case .regular, .wide: return .title2.weight(.semibold)
        case .compact: return .headline
        }
    }

    /// Every card shares the calm card corner (buddy design v1.0).
    var cornerRadius: CGFloat { Corner.card }
}

/// A practice as a piece of art: generated landscape, scrim, display title.
struct ArtCard<Accessory: View>: View {
    let practice: Practice
    var size: ArtCardSize = .regular
    var showsMeta = true
    @ViewBuilder var accessory: () -> Accessory

    private var iconSide: CGFloat { size == .compact ? 30 : 36 }
    private var inset: CGFloat { size == .hero ? 22 : 16 }

    var body: some View {
        // The texts set the height (at least the designed one, more at big text sizes); the art fills whatever that
        // is from behind, the symbol sits on top.
        VStack(alignment: .leading, spacing: 0) {
            if showsMeta {
                Text(practice.kind.title).eyebrowStyle().opacity(0.85)
                    .padding(.bottom, 4)
            }
            Text(practice.title)
                .font(size.titleFont)
                .lineLimit(size == .compact ? 2 : 3)
                .multilineTextAlignment(.leading)
                .minimumScaleFactor(0.85)
            if showsMeta {
                Text(practice.subtitle.isEmpty ? practice.durationText : practice.subtitle)
                    .font(.footnote)
                    .opacity(0.85)
                    .lineLimit(1)
                    .padding(.top, 4)
            }
            accessory()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(inset)
        .padding(.top, iconSide + 12)
        .frame(minHeight: size.height, alignment: .bottomLeading)
        .overlay(alignment: .top) {
            HStack(alignment: .top) {
                Image(systemName: practice.symbol)
                    .font(size == .compact ? .footnote : .subheadline)
                    .frame(width: iconSide, height: iconSide)
                    .glassEffect(.clear, in: .circle)
                Spacer()
                if practice.isFavorite {
                    Image(systemName: "heart.fill")
                        .font(.footnote)
                        .frame(width: 30, height: 30)
                        .glassEffect(.clear, in: .circle)
                }
            }
            .padding(inset)
            .allowsHitTesting(false)
        }
        .foregroundStyle(.white)
        // Big text sizes grow the card instead of clipping the title; past AX2 the art can't hold more.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .background {
            ZStack {
                PracticeArt(seed: practice.artSeed, palette: practice.palette, motif: practice.artMotif)
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0), location: 0.35),
                        .init(color: .black.opacity(size == .hero ? 0.55 : 0.5), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous))
        // The shadow of a plain shape behind the card: cheap to draw, unlike a shadow of the whole rendered art.
        .background {
            RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
                .fill(practice.palette.bottom)
                .shadow(color: practice.palette.top.opacity(0.22), radius: size == .hero ? 24 : 14, y: size == .hero ? 14 : 8)
        }
        .accessibilityElement(children: .combine)
    }
}

extension ArtCard where Accessory == EmptyView {
    init(practice: Practice, size: ArtCardSize = .regular, showsMeta: Bool = true) {
        self.init(practice: practice, size: size, showsMeta: showsMeta) { EmptyView() }
    }
}

// MARK: - Section header

/// The one section header of every screen: title, optional line below, optional "See all"-style action.
/// VoiceOver hears it as a heading, and the action says which section it belongs to ("See all, Breathing").
struct SectionHeader: View {
    let title: String
    var subtitle: String?
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: Gap.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Tone.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(verbatim: subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Tone.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: Gap.xs)
            if let actionTitle, let action {
                Button(action: action) {
                    HStack(spacing: 3) {
                        Text(verbatim: actionTitle)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    }
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Tone.accentText)
                .accessibilityLabel(Text(verbatim: "\(actionTitle), \(title)"))
            }
        }
    }
}

/// The earlier name of `SectionHeader`.
typealias ShelfHeader = SectionHeader

// MARK: - Pills

/// A quick start as a calm capsule on a page: solid subtle surface, the symbol in its tint, the words in the text colour.
struct QuickPill: View {
    let title: LocalizedStringKey
    let symbol: String
    var tint: Color = .accentColor
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Gap.xs) {
                Image(systemName: symbol)
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                Text(title)
                    .foregroundStyle(Tone.onSubtle)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, Gap.m)
            .padding(.vertical, Gap.s)
            .frame(minHeight: 44)
            .background(Capsule().fill(Tone.subtleSurface))
            .contentShape(.capsule)
        }
        .buttonStyle(PressableCardStyle())
    }
}

/// Metadata on artwork and run screens (a glass capsule over the picture).
struct MetaPill: View {
    let text: String
    var symbol: String?

    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol) }
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .glassEffect(.clear, in: .capsule)
    }
}

// MARK: - Press physics

/// Cards that are buttons or links: a small give under the finger (160 ms). With Reduce Motion the card does not
/// move – it only fades a little.
struct PressableCardStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(Pace.fastUI, value: configuration.isPressed)
    }
}

extension View {
    /// Shelf cards settle in as they scroll into the middle and step back a little at the edges (they only fade
    /// with Reduce Motion).
    func shelfScrollTransition() -> some View {
        modifier(ShelfScrollTransition())
    }
}

private struct ShelfScrollTransition: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let scales = !reduceMotion
        return content.scrollTransition(.interactive, axis: .horizontal) { card, phase in
            card
                .scaleEffect(phase.isIdentity || !scales ? 1 : 0.94)
                .opacity(phase.isIdentity ? 1 : 0.82)
        }
    }
}

// MARK: - Ritual rails

/// Prayers and incantations on Today: a quiet label with today's count, then one row of capsules – the next one lit.
struct RitualRail<Item: Identifiable, Content: View>: View {
    let title: String
    let items: [Item]
    let done: Int
    let onAll: () -> Void
    @ViewBuilder var capsule: (Item) -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: Gap.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Gap.xs) {
                Text(verbatim: title)
                    .eyebrowStyle()
                    .foregroundStyle(Tone.textSecondary)
                if done > 0 {
                    Text(verbatim: "\(done)/\(items.count)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Tone.textSecondary)
                        .contentTransition(.numericText())
                }
                Spacer()
                Button(action: onAll) {
                    HStack(spacing: 3) {
                        Text(verbatim: tr("All", "Alle"))
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    }
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Tone.accentText)
                .accessibilityLabel(Text(verbatim: tr("All \(title)", "Alle \(title)")))
            }
            ScrollView(.horizontal) {
                HStack(spacing: Gap.xs) {
                    ForEach(items) { capsule($0) }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }
}

/// One prayer or incantation in a rail: play (or done) mark, name, length. A calm capsule on the page surface; the
/// next one has the filled action mark, a done one a check mark (the state never rests on colour alone).
struct RitualCapsule: View {
    let title: String
    let seconds: Double
    let done: Bool
    /// The one to do next – its mark is filled.
    let isNext: Bool
    /// Kept for callers; the calm capsule takes its colours from the tokens.
    let tint: Color
    /// False while the run covers Today: the check mark waits to land until you are back and can see it.
    var isVisible = true
    let action: () -> Void
    @State private var landed = 0
    @State private var landsWhenVisible = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: Gap.xs) {
                Image(systemName: done ? "checkmark" : "play.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(isNext && !done ? Tone.actionForeground : Tone.accentText)
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: landed)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(isNext && !done ? Tone.actionFill : Tone.subtleSurface))
                Text(verbatim: title)
                    .font(.subheadline.weight(isNext ? .semibold : .medium))
                    .foregroundStyle(done ? Tone.textSecondary : Tone.textPrimary)
                    .lineLimit(1)
                Text(verbatim: TimeCode.minutes(seconds))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Tone.textSecondary)
            }
            .padding(.leading, 10)
            .padding(.trailing, Gap.m)
            .padding(.vertical, Gap.xs)
            .frame(minHeight: 44)
            .background {
                Capsule()
                    .fill(Tone.surface)
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0 : 0.06), radius: 6, y: 1)
            }
            .overlay {
                Capsule()
                    .strokeBorder(Tone.divider, lineWidth: 1)
                    .opacity(colorScheme == .dark ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .contentShape(.capsule)
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: title + (done ? ", " + tr("done today", "heute erledigt") : "")))
        // Done today: the check mark lands with a small bounce and a tap on the wrist – once you see it.
        .sensoryFeedback(.success, trigger: landed)
        .onChange(of: done) { old, new in
            guard new, !old else { return }
            if isVisible { land() } else { landsWhenVisible = true }
        }
        .onChange(of: isVisible) { _, visible in
            guard visible, landsWhenVisible else { return }
            landsWhenVisible = false
            land()
        }
    }

    private func land() {
        // After the cover has slid away.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            withAnimation(Pace.ui) { landed += 1 }
        }
    }

    /// "Dawn · Morning prayer" → "Dawn": a rail shows the short name.
    static func shortTitle(_ title: String) -> String {
        title.components(separatedBy: " · ").first.map { $0.trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty ? nil : $0 } ?? title
    }
}

// MARK: - Zoom transitions (iOS)

extension View {
    @ViewBuilder
    func zoomSource<ID: Hashable>(id: ID, in namespace: Namespace.ID) -> some View {
        #if os(iOS)
        self.matchedTransitionSource(id: id, in: namespace)
        #else
        self
        #endif
    }

    @ViewBuilder
    func zoomDestination<ID: Hashable>(id: ID, in namespace: Namespace.ID) -> some View {
        #if os(iOS)
        self.navigationTransition(.zoom(sourceID: id, in: namespace))
        #else
        self
        #endif
    }

    /// For screens with their own display header: the navigation bar title stays empty until the
    /// header has scrolled away, then fades in (App Store / Music style).
    func scrollRevealedTitle(_ title: String, after threshold: CGFloat = 110) -> some View {
        modifier(ScrollRevealedTitle(title: title, threshold: threshold))
    }

    /// Hides the navigation bar background so artwork can run under it.
    @ViewBuilder
    func transparentNavigationBar() -> some View {
        #if os(iOS)
        self.toolbarBackground(.hidden, for: .navigationBar)
        #else
        self
        #endif
    }
}

struct ScrollRevealedTitle: ViewModifier {
    let title: String
    let threshold: CGFloat
    @State private var revealed = false

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top > threshold
            } action: { _, isPast in
                withAnimation(Pace.ui) { revealed = isPast }
            }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title)
                        .font(.headline)
                        .lineLimit(1)
                        .opacity(revealed ? 1 : 0)
                        .accessibilityHidden(!revealed)
                }
            }
        #else
        content
        #endif
    }
}

// MARK: - Goals (onboarding personalisation, device-local)

enum UserGoal: String, CaseIterable, Identifiable {
    case breaks, stress, sleep, breathing, focus, prayer, mornings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .breaks: return String(localized: "Better breaks")
        case .stress: return String(localized: "Less stress")
        case .sleep: return String(localized: "Sleep")
        case .breathing: return String(localized: "Breathwork")
        case .focus: return String(localized: "Focus")
        case .prayer: return String(localized: "Prayer")
        case .mornings: return String(localized: "Calm mornings")
        }
    }

    var symbol: String {
        switch self {
        case .breaks: return "cup.and.saucer"
        case .stress: return "leaf"
        case .sleep: return "moon.stars"
        case .breathing: return "wind"
        case .focus: return "scope"
        case .prayer: return "hands.sparkles"
        case .mornings: return "sunrise"
        }
    }

    var kinds: [PracticeKind] {
        switch self {
        case .breaks: return [.breakProtocol, .movement]
        case .stress: return [.anchor, .breathing, .mindfulness]
        case .sleep: return [.sleep, .bodyScan]
        case .breathing: return [.breathing]
        case .focus: return [.focus, .visualization, .breakProtocol]
        case .prayer: return [.prayer]
        case .mornings: return [.mindfulness, .meditation]
        }
    }

    static let storageKey = "profile.goals"

    static var saved: [UserGoal] {
        (UserDefaults.standard.string(forKey: storageKey) ?? "")
            .split(separator: ",").compactMap { UserGoal(rawValue: String($0)) }
    }

    static func save(_ goals: Set<UserGoal>) {
        UserDefaults.standard.set(goals.map(\.rawValue).sorted().joined(separator: ","), forKey: storageKey)
    }
}
