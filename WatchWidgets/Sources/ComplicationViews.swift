import SwiftUI
import WidgetKit
import MariaCore

// The complications' faces. On a watch face they draw in the face's tint (`widgetAccentable` marks what takes the
// accent); in the Smart Stack and on full-colour faces Maria's own colours show.

/// Maria's colours for the watch widgets (the app's look, under their own names – the extension has no app code).
enum WatchComplicationInk {
    static func color(_ hex: UInt32, _ opacity: Double = 1) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }

    static var sunrise: [Color] { [color(0x3B2C6B), color(0x9A3D52), color(0xD06A3E)] }
    static var stillwater: [Color] { Palette.stillwater.hexStops.map { color($0) } }
    static var ocean: [Color] { Palette.ocean.hexStops.map { color($0) } }
    static var gold: Color { color(0xFFD27A) }
    static var sun: Color { color(0xF6AE2D) }
    static var peach: Color { color(0xE8B08A) }
    static var flame: Color { color(0xFF7A3D) }
    /// The ocean palette's light end.
    static var sky: Color { color(0x8FD3F4) }
}

/// The Smart Stack's background (faces remove it).
struct WatchComplicationSurface: View {
    let colors: [Color]

    var body: some View {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(Color.black.opacity(0.25))
    }
}

/// Where a tap on a complication goes.
enum WatchComplicationLink {
    /// Not done: the routine. Done: the next open prayer (or incantation), else the watch's home – never a restart.
    /// No morning routine: a breath.
    static func routine(for snapshot: WidgetSnapshot, on date: Date) -> URL {
        guard snapshot.morning != nil else { return MariaDeepLink.breathe }
        if !snapshot.morningDone(on: date) { return MariaDeepLink.routine }
        if snapshot.nextPrayer(on: date) != nil { return MariaDeepLink.prayers }
        if snapshot.incantations.contains(where: { !$0.streak.isDone(on: date) }) { return MariaDeepLink.incantations }
        return MariaDeepLink.watchHome
    }
}

// MARK: - Morning routine

struct RoutineComplicationView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: WatchSnapshotEntry

    private var snapshot: WidgetSnapshot { entry.snapshot }
    private var date: Date { entry.date }
    private var done: Bool { snapshot.morningDone(on: date) }
    private var streak: Int { snapshot.morning?.streak.current(on: date) ?? 0 }
    private var fullColor: Bool { renderingMode == .fullColor }

    private var symbol: String {
        guard snapshot.morning != nil else { return "wind" }
        return done ? "checkmark.seal.fill" : "sunrise.fill"
    }

    private var symbolColor: Color {
        guard fullColor else { return .primary }
        return done ? WatchComplicationInk.gold : WatchComplicationInk.sun
    }

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryCorner: corner
        case .accessoryInline: inline
        default: rectangular
        }
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: symbol)
                    .font(.system(size: snapshot.morning == nil || streak == 0 ? 20 : 15, weight: .semibold))
                    .foregroundStyle(symbolColor)
                    .widgetAccentable()
                // The days in a row – after a pause just the symbol, never a "0".
                if snapshot.morning != nil && streak > 0 {
                    Text(verbatim: "\(streak)")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.6)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilityText))
    }

    private var corner: some View {
        Image(systemName: symbol)
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(symbolColor)
            .widgetAccentable()
            .widgetLabel {
                Text(verbatim: cornerText)
            }
            .accessibilityLabel(Text(verbatim: accessibilityText))
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .foregroundStyle(symbolColor)
                    .widgetAccentable()
                Text(verbatim: snapshot.morning?.title ?? tr("Breathe", "Atmen"))
                    .lineLimit(1)
            }
            .font(.headline)
            Text(verbatim: detailText)
                .font(.caption)
                .lineLimit(1)
            if let extra = extraText {
                Text(verbatim: extra)
                    .font(.caption)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
                    .privacySensitive()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var inline: some View {
        Label {
            Text(verbatim: inlineText)
        } icon: {
            Image(systemName: symbol)
        }
    }

    // MARK: Texts

    private var cornerText: String {
        guard let morning = snapshot.morning else { return tr("Breathe", "Atmen") }
        if done { return streak > 0 ? WatchComplicationText.days(streak) : tr("Done", "Erledigt") }
        return TimeCode.minutes(morning.seconds)
    }

    private var detailText: String {
        guard let morning = snapshot.morning else { return tr("One quiet minute", "Eine ruhige Minute") }
        if done {
            let label = tr("Morning done", "Morgen erledigt")
            return streak > 0 ? label + " · " + WatchComplicationText.days(streak) : label
        }
        return WatchComplicationText.steps(morning.stepCount) + " · ≈ " + TimeCode.minutes(morning.seconds)
    }

    /// Done: the next prayer. Open: the days in a row (none after a pause).
    private var extraText: String? {
        guard snapshot.morning != nil else { return nil }
        if done {
            return snapshot.nextPrayer(on: date).map { tr("Next: ", "Als Nächstes: ") + $0.title }
        }
        return streak > 0 ? tr("Streak: ", "Serie: ") + WatchComplicationText.days(streak) : nil
    }

    private var inlineText: String {
        guard let morning = snapshot.morning else { return tr("Breathe · 1 min", "Atmen · 1 Min.") }
        if done {
            let label = tr("Morning done", "Morgen erledigt")
            return streak > 0 ? label + " · \(streak)" : label
        }
        return morning.title + " · " + TimeCode.minutes(morning.seconds)
    }

    private var accessibilityText: String {
        guard snapshot.morning != nil else { return tr("Breathe", "Atmen") }
        let state = done ? tr("Morning done", "Morgen erledigt") : tr("Morning routine open", "Morgenroutine offen")
        return streak > 0 ? state + ", " + WatchComplicationText.days(streak) : state
    }
}

// MARK: - Mindful minutes

struct MinutesComplicationView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: WatchSnapshotEntry

    private var snapshot: WidgetSnapshot { entry.snapshot }
    private var minutes: Int { snapshot.minutes(on: entry.date) }
    private var goal: Int { max(1, snapshot.goalMinutes) }
    private var streak: Int { snapshot.practice.current(on: entry.date) }
    private var value: Double { Double(min(minutes, goal)) }
    private var tint: Color { renderingMode == .fullColor ? WatchComplicationInk.peach : .primary }

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryCorner: corner
        case .accessoryInline: inline
        default: rectangular
        }
    }

    private var circular: some View {
        Gauge(value: value, in: 0...Double(goal)) {
            Image(systemName: "leaf.fill")
        } currentValueLabel: {
            Text(verbatim: "\(minutes)")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(tint)
        .widgetAccentable()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: WatchComplicationText.minutesOfGoal(minutes, goal)))
    }

    private var corner: some View {
        Text(verbatim: "\(minutes)")
            .font(.system(size: 20, weight: .bold, design: .rounded))
            .monospacedDigit()
            .widgetAccentable()
            .widgetLabel {
                Gauge(value: value, in: 0...Double(goal)) {
                    Text(verbatim: tr("min", "Min."))
                } currentValueLabel: {
                    Text(verbatim: "\(minutes)")
                } minimumValueLabel: {
                    Text(verbatim: "0")
                } maximumValueLabel: {
                    Text(verbatim: "\(goal)")
                }
                .tint(tint)
            }
            .accessibilityLabel(Text(verbatim: WatchComplicationText.minutesOfGoal(minutes, goal)))
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: "leaf.fill")
                    .foregroundStyle(tint)
                    .widgetAccentable()
                Text(verbatim: tr("Mindful today", "Achtsam heute"))
                    .lineLimit(1)
            }
            .font(.headline)
            Gauge(value: value, in: 0...Double(goal)) {
                EmptyView()
            }
            .gaugeStyle(.accessoryLinearCapacity)
            .tint(tint)
            .widgetAccentable()
            Text(verbatim: rectangularDetail)
                .font(.caption)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var rectangularDetail: String {
        let text = WatchComplicationText.minutesOfGoal(minutes, goal)
        return streak > 0 ? text + " · " + WatchComplicationText.days(streak) : text
    }

    private var inline: some View {
        Label {
            Text(verbatim: inlineText)
        } icon: {
            Image(systemName: "leaf.fill")
        }
    }

    private var inlineText: String {
        let text = "\(minutes)/\(goal) " + tr("min", "Min.")
        return streak > 0 ? text + " · \(streak)" : text
    }
}

// MARK: - Breathe

struct BreatheComplicationView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: WatchSnapshotEntry

    private var tint: Color { renderingMode == .fullColor ? WatchComplicationInk.sky : .primary }

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "wind")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(tint)
                    .widgetAccentable()
            }
            .accessibilityLabel(Text(verbatim: tr("Breathe", "Atmen")))
        case .accessoryCorner:
            Image(systemName: "wind")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(tint)
                .widgetAccentable()
                .widgetLabel {
                    Text(verbatim: tr("Breathe", "Atmen"))
                }
        case .accessoryInline:
            Label {
                Text(verbatim: tr("Breathe", "Atmen"))
            } icon: {
                Image(systemName: "wind")
            }
        default:
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Image(systemName: "wind")
                        .foregroundStyle(tint)
                        .widgetAccentable()
                    Text(verbatim: tr("Breathe", "Atmen"))
                }
                .font(.headline)
                Text(verbatim: tr("One quiet minute", "Eine ruhige Minute"))
                    .font(.caption)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Short texts (the shared `WidgetText` with the watch's own names, so the views read well).
enum WatchComplicationText {
    static func days(_ count: Int) -> String { WidgetText.days(count) }
    static func steps(_ count: Int) -> String { WidgetText.steps(count) }
    static func minutesOfGoal(_ minutes: Int, _ goal: Int) -> String { WidgetText.minutesOfGoal(minutes, goal) }
}
