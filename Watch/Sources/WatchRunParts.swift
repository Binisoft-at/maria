import SwiftUI
import WatchKit
import MariaCore

/// The pages of a run on the wrist, laid out like the Workout app: controls on the left, the run itself in the
/// middle (where every run starts), what comes next on the right.
enum WatchRunPage: Hashable { case controls, main, upNext }

/// The colours of the routine's moments – shared by the run's backdrop and the home screen's cards, so a prayer
/// looks the same before and while it runs.
enum WatchHues {
    static func hsb(_ hue: Double, _ saturation: Double, _ brightness: Double) -> Color {
        Color(hue: hue, saturation: saturation, brightness: brightness)
    }

    /// The morning routine: a sunrise.
    static var sunrise: [Color] { [hsb(0.08, 0.75, 0.55), hsb(0.96, 0.6, 0.32)] }
    static var prayer: [Color] { [hsb(0.75, 0.35, 0.36), hsb(0.1, 0.45, 0.18)] }
    static var incantation: [Color] { [hsb(0.9, 0.55, 0.45), hsb(0.06, 0.65, 0.2)] }
    static var finished: [Color] { [hsb(0.08, 0.7, 0.55), hsb(0.95, 0.55, 0.22)] }

    /// A practice palette as a page background: its deep top colour into a darkened middle – white text stays
    /// readable (the palettes' light bottom colours would not).
    static func palette(_ palette: Palette) -> [Color] {
        [palette.top, palette.middle.mix(with: .black, by: 0.45)]
    }

    static func gradient(_ colors: [Color]) -> LinearGradient {
        LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }
}

/// The breathing orb of a session and of the routine's Wim Hof step: a soft light that grows on the inhale and
/// shrinks on the exhale, its label (phase, count) in the middle. Dimmed (Always-On) it keeps only its outline and
/// stops moving.
struct BreathOrb<Label: View>: View {
    let scale: Double
    /// How the orb moves to a new scale (nil: it jumps).
    let animation: Animation?
    /// The value whose change runs `animation` – the scale itself, or a key that changes once per breath phase.
    let animationValue: Double
    let inner: Color
    let outer: Color
    let dimmed: Bool
    let label: Label

    init(scale: Double, animation: Animation?, animationValue: Double, inner: Color, outer: Color, dimmed: Bool,
         @ViewBuilder label: () -> Label) {
        self.scale = scale
        self.animation = animation
        self.animationValue = animationValue
        self.inner = inner
        self.outer = outer
        self.dimmed = dimmed
        self.label = label()
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [inner.opacity(dimmed ? 0 : 0.95), outer.opacity(dimmed ? 0 : 0.45)],
                                     center: .center, startRadius: 2, endRadius: 62))
                .overlay(Circle().strokeBorder(.white.opacity(dimmed ? 0.45 : 0.7), lineWidth: 1.5))
                .scaleEffect(scale)
                .animation(dimmed ? nil : animation, value: animationValue)
            label
        }
        .aspectRatio(1, contentMode: .fit)
    }

    /// The Wim Hof orb's ice blue.
    static var iceInner: Color { Color(red: 0.6, green: 0.92, blue: 1) }
    static var iceOuter: Color { Color(red: 0.1, green: 0.42, blue: 0.75) }
}

/// "Paused" over a run's main element – one tap goes on, no need to swipe to the controls for that.
struct PausedBadge: View {
    let resume: () -> Void

    var body: some View {
        Button(action: resume) {
            Label {
                Text(verbatim: tr("Paused", "Pausiert"))
            } icon: {
                Image(systemName: "play.fill")
            }
            .font(.headline)
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(.black.opacity(0.6)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: tr("Resume", "Fortsetzen")))
    }
}

/// One control on a run's controls page: a big tinted pill with its symbol and the word below – like the Workout app.
struct WatchRunControl: View {
    let title: String
    let symbol: String
    let tint: Color
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(Capsule().fill(tint.opacity(0.22)))
                Text(verbatim: title)
                    .font(.caption2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.35)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityAddTraits(.isButton)
    }
}

/// What one cell of the controls page does.
struct WatchRunControlItem: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let tint: Color
    var isEnabled = true
    let action: () -> Void
}

/// The controls page of every run: up to four big controls in a 2 × 2 grid from the top, the way the Workout app
/// has them – the same place for End and Pause in a session and in the routine.
struct WatchRunControlsPage: View {
    let controls: [WatchRunControlItem]

    private var rows: [[WatchRunControlItem]] {
        stride(from: 0, to: controls.count, by: 2).map { Array(controls[$0..<min($0 + 2, controls.count)]) }
    }

    var body: some View {
        let rows = self.rows
        VStack(spacing: 0) {
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(rows.indices, id: \.self) { r in
                    GridRow {
                        ForEach(rows[r]) { item in
                            WatchRunControl(title: item.title, symbol: item.symbol, tint: item.tint, action: item.action)
                                .disabled(!item.isEnabled)
                        }
                        if rows[r].count == 1 {
                            Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }
}

/// Shown for a moment while the crown changes the volume.
struct VolumeCapsule: View {
    let level: Double

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: level < 0.35 ? "speaker.wave.1.fill" : "speaker.wave.3.fill")
                .font(.caption2.weight(.semibold))
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25))
                Capsule().fill(.white).frame(width: 56 * min(1, max(0, level)))
            }
            .frame(width: 56, height: 5)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Capsule().fill(.black.opacity(0.6)))
        .foregroundStyle(.white)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: tr("Volume", "Lautstärke")))
        .accessibilityValue(Text(verbatim: "\(Int((level * 100).rounded())) %"))
    }
}

/// A ring towards today's goal – on the home screen's top bar, the "done for today" card and the Today page.
struct GoalRing<Center: View>: View {
    let fraction: Double
    var lineWidth: CGFloat = 7
    var track: Color = .white.opacity(0.22)
    var tint: Color = Palette.stillwater.bottom
    let center: Center

    init(fraction: Double, lineWidth: CGFloat = 7, track: Color = .white.opacity(0.22), tint: Color = Palette.stillwater.bottom,
         @ViewBuilder center: () -> Center) {
        self.fraction = fraction
        self.lineWidth = lineWidth
        self.track = track
        self.tint = tint
        self.center = center()
    }

    var body: some View {
        ZStack {
            Circle().stroke(track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(1, max(0, fraction)))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            center
        }
        .padding(lineWidth / 2)
    }
}

/// Symbol and word – or just the symbol when the word doesn't fit (three buttons side by side on 40 / 41 mm).
/// VoiceOver always reads the word.
struct FittingLabel: View {
    let title: String
    let symbol: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Label {
                Text(verbatim: title)
            } icon: {
                Image(systemName: symbol)
            }
            .lineLimit(1)
            .fixedSize()
            Image(systemName: symbol)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: title))
    }
}

/// A small capsule with a flame and the streak.
struct StreakChip: View {
    let days: Int
    var tint: Color = .orange

    var body: some View {
        Label {
            Text(verbatim: "\(days)")
        } icon: {
            Image(systemName: "flame.fill")
        }
        .font(.caption2.weight(.semibold).monospacedDigit())
        .foregroundStyle(tint)
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: days == 1 ? tr("1-day streak", "1 Tag in Folge") : tr("\(days)-day streak", "\(days) Tage in Folge")))
    }
}
