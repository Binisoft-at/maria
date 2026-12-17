import SwiftUI
import MariaCore

// MARK: - Typography

/// Maria's type: New York (serif) for display and spoken words, SF for interface, rounded digits for time.
extension Font {
    static func display(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }

    static let displayLarge = Font.system(.largeTitle, design: .serif, weight: .semibold)
    static let displayTitle = Font.system(.title, design: .serif, weight: .semibold)
    static let displayTitle2 = Font.system(.title2, design: .serif, weight: .semibold)
    static let displayTitle3 = Font.system(.title3, design: .serif, weight: .semibold)
    static let displayBody = Font.system(.body, design: .serif)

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

// MARK: - Ambient aura

/// A soft wash of the moment's palette behind the top of a screen, fading into the system background.
struct AmbientAura: View {
    var palette: Palette
    var height: CGFloat = 460

    var body: some View {
        LinearGradient(
            stops: [
                .init(color: palette.middle.opacity(0.42), location: 0),
                .init(color: palette.bottom.opacity(0.22), location: 0.45),
                .init(color: palette.bottom.opacity(0), location: 1),
            ],
            startPoint: .top, endPoint: .bottom
        )
        .frame(height: height)
        .frame(maxHeight: .infinity, alignment: .top)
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

    var titleFont: Font {
        switch self {
        case .hero: return .display(34)
        case .regular: return .display(22)
        case .compact: return .display(18)
        case .wide: return .display(22)
        }
    }
}

/// A practice as a piece of art: generated landscape, scrim, serif title.
struct ArtCard<Accessory: View>: View {
    let practice: Practice
    var size: ArtCardSize = .regular
    var showsMeta = true
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            PracticeArt(seed: practice.artSeed, palette: practice.palette, motif: practice.artMotif)
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0), location: 0.35),
                    .init(color: .black.opacity(size == .hero ? 0.55 : 0.5), location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            )
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    Image(systemName: practice.symbol)
                        .font(size == .compact ? .footnote : .subheadline)
                        .frame(width: size == .compact ? 30 : 36, height: size == .compact ? 30 : 36)
                        .glassEffect(.clear, in: .circle)
                    Spacer()
                    if practice.isFavorite {
                        Image(systemName: "heart.fill")
                            .font(.footnote)
                            .frame(width: 30, height: 30)
                            .glassEffect(.clear, in: .circle)
                    }
                }
                Spacer(minLength: 12)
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
            .foregroundStyle(.white)
            .padding(size == .hero ? 22 : 16)
        }
        .frame(height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: size == .hero ? 34 : 26, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: size == .hero ? 34 : 26, style: .continuous))
        .shadow(color: practice.palette.top.opacity(0.22), radius: size == .hero ? 24 : 14, y: size == .hero ? 14 : 8)
        .accessibilityElement(children: .combine)
    }
}

extension ArtCard where Accessory == EmptyView {
    init(practice: Practice, size: ArtCardSize = .regular, showsMeta: Bool = true) {
        self.init(practice: practice, size: size, showsMeta: showsMeta) { EmptyView() }
    }
}

// MARK: - Section header

struct ShelfHeader: View {
    let title: String
    var subtitle: String?
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.displayTitle2)
                if let subtitle {
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let actionTitle, let action {
                Button(action: action) {
                    HStack(spacing: 3) {
                        Text(actionTitle)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    }
                    .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            }
        }
    }
}

// MARK: - Pills

/// Glass capsule used for quick starts and metadata.
struct QuickPill: View {
    let title: LocalizedStringKey
    let symbol: String
    var tint: Color = .accentColor
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .foregroundStyle(tint)
                Text(title)
                    .foregroundStyle(.primary)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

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

/// Cards that are buttons or links: a small, springy give under the finger – the card feels like an object.
struct PressableCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .brightness(configuration.isPressed ? -0.03 : 0)
            .animation(.spring(response: 0.28, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

extension View {
    /// Shelf cards settle in as they scroll into the middle and step back a little at the edges.
    func shelfScrollTransition() -> some View {
        scrollTransition(.interactive, axis: .horizontal) { content, phase in
            content
                .scaleEffect(phase.isIdentity ? 1 : 0.94)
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
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: title)
                    .eyebrowStyle()
                    .foregroundStyle(.secondary)
                if done > 0 {
                    Text(verbatim: "\(done)/\(items.count)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .contentTransition(.numericText())
                }
                Spacer()
                Button(action: onAll) {
                    Text(verbatim: tr("All", "Alle"))
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.borderless)
            }
            ScrollView(.horizontal) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(items) { capsule($0) }
                    }
                    .padding(.vertical, 2)
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }
}

/// One prayer or incantation in a rail: play (or done) mark, name, length.
struct RitualCapsule: View {
    let title: String
    let seconds: Double
    let done: Bool
    /// The one to do next – its mark is filled.
    let isNext: Bool
    let tint: Color
    /// False while the run covers Today: the check mark waits to land until you are back and can see it.
    var isVisible = true
    let action: () -> Void
    @State private var landed = 0
    @State private var landsWhenVisible = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: done ? "checkmark" : "play.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(done ? AnyShapeStyle(.secondary) : AnyShapeStyle(isNext ? Color.white : tint))
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: landed)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(done ? Color.clear : tint.opacity(isNext ? 1 : 0.14)))
                    .overlay(Circle().strokeBorder(.secondary.opacity(done ? 0.4 : 0), lineWidth: 1))
                Text(verbatim: title)
                    .font(.subheadline.weight(isNext ? .semibold : .medium))
                    .foregroundStyle(done ? .secondary : .primary)
                    .lineLimit(1)
                Text(verbatim: TimeCode.minutes(seconds))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .padding(.leading, 7)
            .padding(.trailing, 14)
            .padding(.vertical, 7)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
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
            withAnimation(.snappy) { landed += 1 }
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

    /// For screens with their own serif header: the navigation bar title stays empty until the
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
                withAnimation(.easeInOut(duration: 0.22)) { revealed = isPast }
            }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title)
                        .font(.display(17))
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
