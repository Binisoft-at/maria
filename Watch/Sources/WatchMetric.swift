import SwiftUI
import Charts
import MariaCore

// One number per view: before, during and after a run every page carries a single number – its symbol says what it
// is (no units, no words; VoiceOver reads the whole sentence). Anything else on the page is a symbol or a curve.

/// Times without units.
enum WatchTime {
    /// Always-On: whole minutes with the minute mark ("4′", "<1′") – the seconds would stand still between two updates.
    static func minutes(_ seconds: TimeInterval) -> String {
        let value = seconds.isFinite ? max(0, seconds) : 0
        if value < 45 { return "<1′" }
        return "\(Int((value / 60).rounded()))′"
    }
}

/// A symbol above, the number as large as the page allows, an optional small mark below (a trend, a trophy, a curve).
struct WatchMetric<Below: View>: View {
    let symbol: String
    var tint: Color = .white
    let value: String
    /// What VoiceOver reads ("Pulse from 72 to 64").
    let label: String
    var countsDown = false
    let below: Below
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(symbol: String, tint: Color = .white, value: String, label: String, countsDown: Bool = false,
         @ViewBuilder below: () -> Below) {
        self.symbol = symbol
        self.tint = tint
        self.value = value
        self.label = label
        self.countsDown = countsDown
        self.below = below()
    }

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(tint)
                .symbolRenderingMode(.hierarchical)
            Text(verbatim: value)
                .font(.system(size: 64, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.35)
                .contentTransition(reduceMotion ? .identity : .numericText(countsDown: countsDown))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: value)
            below
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: label))
    }
}

extension WatchMetric where Below == EmptyView {
    init(symbol: String, tint: Color = .white, value: String, label: String, countsDown: Bool = false) {
        self.init(symbol: symbol, tint: tint, value: value, label: label, countsDown: countsDown) { EmptyView() }
    }
}

/// The pulse after a run: "72→64" as the one number, the change as an arrow below ("↓8", green when it fell), the curve
/// under it.
struct WatchPulsePage: View {
    let heartRate: HeartRateSummary
    /// Points on the curve (the routine marks its top peaks).
    var marks: [HeartRateSample] = []

    var body: some View {
        VStack(spacing: 4) {
            WatchMetric(symbol: "heart.fill", tint: .red, value: "\(heartRate.start)→\(heartRate.end)",
                        label: Self.label(heartRate)) {
                PulseTrend(change: heartRate.change)
            }
            if heartRate.samples.count >= 2 {
                PulseCurve(heartRate: heartRate, marks: marks)
                    .frame(height: 40)
            }
        }
        .padding(.horizontal, 6)
    }

    static func label(_ heartRate: HeartRateSummary) -> String {
        tr("Pulse from \(heartRate.start) to \(heartRate.end), average \(heartRate.average)",
           "Puls von \(heartRate.start) auf \(heartRate.end), Durchschnitt \(heartRate.average)")
    }
}

/// "↓8" in green (calmer), "↑5" in orange, "=" when it stayed.
struct PulseTrend: View {
    let change: Int

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: change < 0 ? "arrow.down" : change > 0 ? "arrow.up" : "equal")
            if change != 0 {
                Text(verbatim: "\(abs(change))")
            }
        }
        .font(.footnote.weight(.bold).monospacedDigit())
        .foregroundStyle(change < 0 ? Color.green : change > 0 ? Color.orange : Color.white.opacity(0.8))
        .accessibilityHidden(true)
    }
}

/// The pulse curve, no axes – the marks as white dots.
struct PulseCurve: View {
    let heartRate: HeartRateSummary
    var marks: [HeartRateSample] = []

    var body: some View {
        let top = max(heartRate.high, Int(marks.map(\.bpm).max() ?? 0))
        Chart {
            ForEach(Array(heartRate.samples.enumerated()), id: \.offset) { _, sample in
                LineMark(x: .value("t", sample.t), y: .value("bpm", sample.bpm))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(.red)
            }
            ForEach(Array(marks.enumerated()), id: \.offset) { _, mark in
                PointMark(x: .value("t", mark.t), y: .value("bpm", mark.bpm))
                    .symbolSize(22)
                    .foregroundStyle(.white)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: Double(heartRate.low - 3)...Double(top + 3))
        .accessibilityHidden(true)
    }
}

/// How you feel, as five symbols – the question needs no words.
struct WatchMoodPage: View {
    let selected: Int
    let pick: (Int) -> Void

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "face.smiling")
                .font(.title3.weight(.semibold))
                .symbolRenderingMode(.hierarchical)
                .accessibilityHidden(true)
            HStack(spacing: 2) {
                ForEach(Mood.allCases) { mood in
                    Button { pick(mood.rawValue) } label: {
                        // Scaled to the slot: five symbols in one row fit the 40 mm screen, too.
                        Image(systemName: mood.symbol)
                            .resizable()
                            .scaledToFit()
                            .symbolVariant(selected == mood.rawValue ? .fill : .none)
                            .foregroundStyle(selected == mood.rawValue ? mood.color : .white.opacity(0.7))
                            .frame(height: 26)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: mood.title))
                    .accessibilityAddTraits(selected == mood.rawValue ? .isSelected : [])
                }
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: tr("How do you feel?", "Wie fühlst du dich?")))
    }
}

/// Dots for rounds or parts: done filled, the current one bright, the rest faint – a count without a number.
struct WatchRoundDots: View {
    let current: Int
    let total: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<max(0, min(total, 12)), id: \.self) { i in
                Circle()
                    .fill(.white.opacity(i < current - 1 ? 0.75 : i == current - 1 ? 1 : 0.28))
                    .frame(width: i == current - 1 ? 7 : 5, height: i == current - 1 ? 7 : 5)
            }
        }
        .accessibilityHidden(true)
    }
}

extension BreathPhase {
    /// The phase as a symbol: up to breathe in, down to breathe out, a pause to hold.
    var symbol: String {
        switch self {
        case .inhale: return "arrow.up"
        case .topUp: return "arrow.up.to.line"
        case .holdIn: return "pause.fill"
        case .exhale: return "arrow.down"
        case .holdOut: return "pause"
        }
    }
}

/// The rhythm of a breathing as symbols and seconds: ↑4 ⏸7 ↓8.
struct BreathRhythmRow: View {
    let pattern: BreathPattern
    /// One small line (lists) instead of the big symbols over big digits.
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 5 : 8) {
            ForEach(Array(pattern.phases.enumerated()), id: \.offset) { _, item in
                if compact {
                    HStack(spacing: 1) {
                        Image(systemName: item.phase.symbol).imageScale(.small)
                        Text(verbatim: Self.seconds(item.duration)).monospacedDigit()
                    }
                } else {
                    VStack(spacing: 0) {
                        Image(systemName: item.phase.symbol)
                            .font(.caption.weight(.bold))
                            .opacity(0.85)
                        Text(verbatim: Self.seconds(item.duration))
                            .font(.system(.title2, design: .rounded).weight(.semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: pattern.summary))
    }

    static func seconds(_ value: Double) -> String {
        value == value.rounded() ? "\(Int(value))" : String(format: "%.1f", value)
    }
}
