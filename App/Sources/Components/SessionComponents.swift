import SwiftUI
import MariaCore

// The shared grammar of every session screen – the player, the morning routine, a prayer, an incantation – and of
// their summaries: a top bar (minimize on the left, the title in the middle, options on the right), the main element
// in the middle, one primary control below with the secondary ones in a glass group, and a quiet End underneath.
// Type follows Dynamic Type (capped, so a clock never outgrows its screen).

// MARK: - Scaled type

/// A design size that follows the user's text size – up to `maxScale` times the design size.
struct SessionScaledFont: ViewModifier {
    @ScaledMetric private var scaled: CGFloat
    private let base: CGFloat
    private let maxScale: CGFloat
    private let weight: Font.Weight
    private let design: Font.Design
    private let monospacedDigits: Bool
    private let italic: Bool

    init(size: CGFloat, relativeTo style: Font.TextStyle, weight: Font.Weight, design: Font.Design,
         maxScale: CGFloat, monospacedDigits: Bool, italic: Bool) {
        _scaled = ScaledMetric(wrappedValue: size, relativeTo: style)
        base = size
        self.maxScale = maxScale
        self.weight = weight
        self.design = design
        self.monospacedDigits = monospacedDigits
        self.italic = italic
    }

    private var font: Font {
        var font = Font.system(size: min(scaled, base * maxScale), weight: weight, design: design)
        if monospacedDigits { font = font.monospacedDigit() }
        if italic { font = font.italic() }
        return font
    }

    func body(content: Content) -> some View {
        content.font(font)
    }
}

extension View {
    /// Display type on session screens – the system font (buddy design v1.0), scaling with Dynamic Type.
    func sessionDisplay(_ size: CGFloat, relativeTo style: Font.TextStyle = .title, weight: Font.Weight = .semibold,
                        italic: Bool = false, maxScale: CGFloat = 1.5) -> some View {
        modifier(SessionScaledFont(size: size, relativeTo: style, weight: weight, design: .default,
                                   maxScale: maxScale, monospacedDigits: false, italic: italic))
    }

    /// Rounded clock digits on session screens – they grow less with Dynamic Type than text (clocks are big already).
    func sessionTimer(_ size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle, weight: Font.Weight = .light,
                      maxScale: CGFloat = 1.3) -> some View {
        modifier(SessionScaledFont(size: size, relativeTo: style, weight: weight, design: .rounded,
                                   maxScale: maxScale, monospacedDigits: true, italic: false))
    }
}

// MARK: - Buttons

/// A glass circle with a symbol: minimize, options, skip, pause. Grows a little with the text size.
struct SessionIconButton: View {
    let symbol: String
    let label: String
    var diameter: CGFloat = 44
    var font: Font = .headline
    let action: () -> Void
    @ScaledMetric(relativeTo: .body) private var unit: CGFloat = 1

    var body: some View {
        let size = diameter * min(1.35, max(1, unit))
        Button(action: action) {
            Image(systemName: symbol)
                .font(font)
                .frame(width: size, height: size)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel(Text(verbatim: label))
    }
}

/// The face of a top-bar options menu – a glass circle like the other top-bar buttons (the Menu gets
/// `.buttonStyle(.glass)` and `.buttonBorderShape(.circle)`).
struct SessionMenuLabel: View {
    let symbol: String
    @ScaledMetric(relativeTo: .body) private var unit: CGFloat = 1

    var body: some View {
        let size = 44 * min(1.35, max(1, unit))
        Image(systemName: symbol)
            .font(.headline)
            .frame(width: size, height: size)
    }
}

/// The one primary control of a session screen – the largest, most saturated thing on it. At large text sizes it
/// gives up its title for the symbol (VoiceOver still reads the title).
struct SessionPrimaryButton: View {
    let title: String
    let symbol: String
    var tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ViewThatFits(in: .horizontal) {
                Label { Text(verbatim: title) } icon: { Image(systemName: symbol) }
                    .lineLimit(1)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 12)
                    .frame(minWidth: 132)
                Image(systemName: symbol)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 12)
            }
            .font(.title3.weight(.semibold))
            .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.glassProminent)
        .tint(tint)
        .accessibilityLabel(Text(verbatim: title))
    }
}

/// The controls under the main element: secondary glass circles around the primary control.
struct SessionControlGroup<Leading: View, Primary: View, Trailing: View>: View {
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var primary: () -> Primary
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        GlassEffectContainer(spacing: 22) {
            HStack(spacing: 18) {
                leading()
                primary()
                trailing()
            }
        }
    }
}

/// Ending early: always one tap away, always confirmed by the screen that shows it.
struct SessionEndButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label { Text(verbatim: title) } icon: { Image(systemName: "stop.fill") }
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 12)
                // With the glass padding about 44 pt high – the way out is easy to hit.
                .padding(.vertical, 9)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
    }
}

// MARK: - Top bar

/// Minimize (or close) on the left, the title in the middle, options on the right.
struct SessionTopBar<Center: View, Trailing: View>: View {
    let leadingSymbol: String
    let leadingLabel: String
    let leadingAction: () -> Void
    @ViewBuilder var center: () -> Center
    @ViewBuilder var trailing: () -> Trailing
    @ScaledMetric(relativeTo: .body) private var unit: CGFloat = 1

    var body: some View {
        HStack(spacing: 12) {
            SessionIconButton(symbol: leadingSymbol, label: leadingLabel, action: leadingAction)
            center()
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            // Keeps the title centred when there is nothing on the right.
            ZStack {
                Color.clear.frame(width: 44 * min(1.35, max(1, unit)), height: 1)
                trailing()
            }
        }
    }
}

/// The title stack of a session's top bar.
struct SessionTitle: View {
    var eyebrow: String = ""
    var title: String = ""

    var body: some View {
        VStack(spacing: 2) {
            if !eyebrow.isEmpty {
                Text(verbatim: eyebrow).eyebrowStyle().opacity(0.75).lineLimit(1)
            }
            if !title.isEmpty {
                Text(verbatim: title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Main elements

/// "Settle in · 3": the big number before a session or a timed step starts. A tap starts at once.
struct SessionCountdownView: View {
    let label: String
    let value: Int
    let onSkip: () -> Void

    var body: some View {
        Button(action: onSkip) {
            VStack(spacing: 2) {
                Text(verbatim: label)
                    .sessionDisplay(24, relativeTo: .title2, weight: .regular)
                    .opacity(0.8)
                Text(verbatim: "\(value)")
                    .sessionDisplay(120, relativeTo: .largeTitle, weight: .light, maxScale: 1.15)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy, value: value)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(label), \(value)"))
        .accessibilityHint(Text(verbatim: tr("Starts now", "Startet sofort")))
    }
}

/// A quiet note at the top of a session screen – optionally with one action.
struct SessionNote: View {
    let text: String
    var symbol: String?
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.subheadline)
                    .accessibilityHidden(true)
            }
            Text(verbatim: text)
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let actionTitle, let action {
                Button(action: action) {
                    Text(verbatim: actionTitle)
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 9)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, actionTitle == nil ? 14 : 8)
        .padding(.vertical, actionTitle == nil ? 9 : 4)
        .frame(maxWidth: 520)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Summaries

/// The top of a summary: a ring that fills, a symbol, the headline and one line under it. The ring fills once, in
/// 0.6 s without delay or bounce (buddy design v1.0: a confirmed result is acknowledged in under 0.9 s); static under
/// Reduce Motion.
struct SessionCelebration: View {
    let symbol: String
    /// 0 … 1 – how far the ring fills.
    let fill: Double
    let title: Text
    var subtitle: Text?
    @State private var ring: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().stroke(.white.opacity(0.18), lineWidth: 4)
                Circle()
                    .trim(from: 0, to: ring)
                    .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: symbol)
                    .font(.system(size: 34, weight: .light))
                    .symbolRenderingMode(.hierarchical)
            }
            .frame(width: 96, height: 96)
            .accessibilityHidden(true)
            title
                .sessionDisplay(40, relativeTo: .largeTitle, maxScale: 1.3)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.7)
            if let subtitle {
                subtitle
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .opacity(0.85)
            }
        }
        .accessibilityElement(children: .combine)
        .onAppear {
            let target = max(0.06, min(1, fill))
            if reduceMotion {
                ring = target
            } else {
                withAnimation(.timingCurve(0.2, 0, 0, 1, duration: Pace.gesture)) { ring = target }
            }
        }
    }
}

/// A section of a summary that folds away – its title stays as the summary of what's inside.
struct SessionDisclosure<Content: View>: View {
    let title: String
    let detail: String
    let content: () -> Content
    @State private var isExpanded: Bool

    init(title: String, detail: String = "", expanded: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.detail = detail
        self.content = content
        _isExpanded = State(initialValue: expanded)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.snappy) { isExpanded.toggle() }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: title)
                        .sessionDisplay(22, relativeTo: .title3)
                    if !detail.isEmpty {
                        Text(verbatim: detail)
                            .font(.subheadline)
                            .opacity(0.7)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .font(.subheadline.weight(.semibold))
                        .rotationEffect(.degrees(isExpanded ? 0 : -90))
                        .opacity(0.7)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(Text(verbatim: isExpanded ? tr("Expanded", "Aufgeklappt") : tr("Collapsed", "Zugeklappt")))
            if isExpanded {
                content()
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

/// The bottom of a summary: Done (and maybe Again), always in reach while the details scroll by.
struct SessionActionBar<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        GlassEffectContainer(spacing: 14) {
            HStack(spacing: 12) {
                content()
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - The big clock

/// The clock of a session screen at its largest: heavy rounded digits as wide as the space allows, filled with a
/// gradient and lifted by a soft shadow, so they read on any colour. The digits roll as they change. They don't
/// follow Dynamic Type – they already fill the width; VoiceOver reads `accessibilityText`.
struct SessionHeroDigits: View {
    let text: String
    /// The longest text this clock shows during the step (e.g. "10:00") – keeps the size steady while it counts.
    var template: String = ""
    var colors: [Color] = [.white]
    /// A coloured halo around the digits.
    var glow: Color = .clear
    var countsDown = true
    var maxSize: CGFloat = 320
    var accessibilityText: String = ""

    var body: some View {
        GeometryReader { geo in
            let characters = CGFloat(max(3, max(text.count, template.count)))
            // A rounded heavy digit is about 0.62 of the type size wide.
            let byWidth = geo.size.width / (characters * 0.62)
            let size = max(24, min(maxSize, geo.size.height * 0.92, byWidth))
            Text(verbatim: text)
                .font(.system(size: size, weight: .heavy, design: .rounded).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.2)
                .foregroundStyle(LinearGradient(colors: colors.isEmpty ? [.white] : colors, startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.32), radius: 14, y: 6)
                .shadow(color: glow.opacity(0.5), radius: 26)
                .contentTransition(.numericText(countsDown: countsDown))
                .animation(.snappy(duration: 0.35), value: text)
                .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilityText.isEmpty ? text : accessibilityText))
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// A quiet glass capsule with a symbol and a title – Skip, Start over, the steps – under the primary control.
struct SessionCapsuleButton: View {
    let title: String
    let symbol: String
    var tint: Color?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label { Text(verbatim: title) } icon: { Image(systemName: symbol) }
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .tint(tint)
    }
}
