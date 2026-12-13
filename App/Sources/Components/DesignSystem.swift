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
