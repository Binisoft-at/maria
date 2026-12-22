#if os(iOS)
import SwiftUI
import WidgetKit
import MariaCore

// The Live Activity's pieces – used by the widget extension (Lock Screen, Dynamic Island, the watch's Smart Stack)
// and by the app's debug widget gallery. Time runs by itself (`Text(timerInterval:)`), so the app only updates on
// a new step, a pause or a resume.

/// The Lock Screen banner: the step (or a practice's segment), its time and where in the whole you are.
/// `compact`: the small family (Apple Watch Smart Stack, CarPlay).
struct LiveActivityContentView: View {
    let attributes: MariaActivityAttributes
    let state: MariaActivityAttributes.ContentState
    var isStale = false
    var compact = false

    var body: some View {
        if compact {
            compactBody
        } else {
            fullBody
        }
    }

    private var fullBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                LiveActivityBadge(attributes: attributes, state: state, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    LiveActivityTitle(text: LiveActivityText.eyebrow(attributes, state).uppercased(),
                                      isPrivate: LiveActivityText.eyebrowIsPrivate(attributes, state), uppercased: true)
                        .font(WidgetFont.eyebrow)
                        .tracking(1.2)
                        .lineLimit(1)
                        .opacity(0.75)
                    LiveActivityTitle(text: LiveActivityText.headline(attributes, state),
                                      isPrivate: LiveActivityText.headlineIsPrivate(attributes, state))
                        .font(WidgetFont.display(20))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer(minLength: 8)
                LiveActivityTimer(state: state, isStale: isStale)
                    .font(WidgetFont.digits(30, weight: .light))
                    .frame(maxWidth: 104, alignment: .trailing)
            }
            LiveActivityProgress(attributes: attributes, state: state)
        }
        .padding(16)
        .foregroundStyle(.white)
        .background {
            LinearGradient(colors: [LiveActivityText.colors(attributes)[0].opacity(0.45), .clear],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private var compactBody: some View {
        HStack(spacing: 8) {
            LiveActivityBadge(attributes: attributes, state: state, size: 30)
            VStack(alignment: .leading, spacing: 0) {
                LiveActivityTitle(text: LiveActivityText.headline(attributes, state),
                                  isPrivate: LiveActivityText.headlineIsPrivate(attributes, state))
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                LiveActivityTimer(state: state, isStale: isStale)
                    .font(WidgetFont.digits(14))
                    .opacity(0.85)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .foregroundStyle(.white)
    }
}

/// The step's symbol on the routine's (or practice's) colours; a seal once it's finished.
struct LiveActivityBadge: View {
    let attributes: MariaActivityAttributes
    let state: MariaActivityAttributes.ContentState
    var size: CGFloat = 44

    var body: some View {
        Image(systemName: state.finished ? "checkmark.seal.fill" : LiveActivityText.symbol(attributes, state))
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background {
                Circle().fill(LinearGradient(colors: LiveActivityText.colors(attributes), startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .accessibilityHidden(true)
    }
}

/// The time: a countdown (timer, challenge, the rest of a practice), else the step's time so far. Paused it stands.
struct LiveActivityTimer: View {
    let state: MariaActivityAttributes.ContentState
    var isStale = false

    var body: some View {
        if state.finished {
            Image(systemName: "checkmark")
                .fontWeight(.bold)
        } else if let timer = state.timerRange, !isStale {
            Text(timerInterval: timer.range, pauseTime: state.pausedAt, countsDown: timer.countsDown, showsHours: false)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .lineLimit(1)
        } else {
            Image(systemName: state.pausedAt != nil ? "pause.fill" : "hourglass")
                .fontWeight(.semibold)
        }
    }
}

/// Where in the whole: one dash per step (routines), or a bar through the practice.
struct LiveActivityProgress: View {
    let attributes: MariaActivityAttributes
    let state: MariaActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !attributes.isPractice && state.stepCount > 1 && state.stepCount <= 14 {
                HStack(spacing: 4) {
                    ForEach(0..<state.stepCount, id: \.self) { i in
                        Capsule()
                            .fill(Color.white.opacity(i < state.stepIndex || state.finished ? 0.95 : (i == state.stepIndex ? 0.6 : 0.22)))
                            .frame(height: 5)
                    }
                }
            } else if attributes.isPractice, let timer = state.timerRange, timer.countsDown, state.pausedAt == nil, !state.finished {
                ProgressView(timerInterval: timer.range, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .tint(.white)
            } else {
                ProgressView(value: attributes.isPractice ? (state.timerFraction() ?? 0) : state.stepFraction())
                    .tint(.white)
            }
            Text(verbatim: LiveActivityText.caption(attributes, state))
                .font(.caption)
                .lineLimit(1)
                .opacity(0.8)
        }
    }
}

/// The Dynamic Island's expanded regions.
struct LiveActivityIslandLeading: View {
    let attributes: MariaActivityAttributes
    let state: MariaActivityAttributes.ContentState

    var body: some View {
        LiveActivityBadge(attributes: attributes, state: state, size: 40)
            .padding(.leading, 4)
    }
}

struct LiveActivityIslandTrailing: View {
    let state: MariaActivityAttributes.ContentState
    var isStale = false

    var body: some View {
        LiveActivityTimer(state: state, isStale: isStale)
            .font(WidgetFont.digits(26, weight: .light))
            .foregroundStyle(.white)
            .frame(width: 84, alignment: .trailing)
            .padding(.trailing, 4)
    }
}

struct LiveActivityIslandCenter: View {
    let attributes: MariaActivityAttributes
    let state: MariaActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            LiveActivityTitle(text: LiveActivityText.headline(attributes, state),
                              isPrivate: LiveActivityText.headlineIsPrivate(attributes, state))
                .font(.system(size: 16, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            LiveActivityTitle(text: LiveActivityText.eyebrow(attributes, state),
                              isPrivate: LiveActivityText.eyebrowIsPrivate(attributes, state))
                .font(.caption2)
                .lineLimit(1)
                .opacity(0.7)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct LiveActivityIslandBottom: View {
    let attributes: MariaActivityAttributes
    let state: MariaActivityAttributes.ContentState

    var body: some View {
        LiveActivityProgress(attributes: attributes, state: state)
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.top, 4)
    }
}

/// The compact island's trailing time – narrow, so the island stays small.
struct LiveActivityCompactTimer: View {
    let state: MariaActivityAttributes.ContentState
    var tint: Color = .white

    var body: some View {
        LiveActivityTimer(state: state)
            .font(WidgetFont.digits(14))
            .foregroundStyle(tint)
            .frame(maxWidth: 44, alignment: .trailing)
    }
}

/// A title that may be private – a prayer's name: marked `privacySensitive`, so it is redacted while the device is
/// locked, where the generic "Quiet moment" stands in for it.
struct LiveActivityTitle: View {
    let text: String
    let isPrivate: Bool
    var uppercased = false
    @Environment(\.redactionReasons) private var redactionReasons

    var body: some View {
        if !isPrivate {
            Text(verbatim: text)
        } else if redactionReasons.contains(.privacy) {
            let generic = LiveActivityText.quietMoment
            Text(verbatim: uppercased ? generic.uppercased() : generic)
        } else {
            Text(verbatim: text)
                .privacySensitive()
        }
    }
}

/// The texts of a Live Activity (never prayer text: step titles only – and a prayer's titles stay private).
enum LiveActivityText {
    /// What a private title shows on a locked device.
    static var quietMoment: String { tr("Quiet moment", "Stiller Moment") }

    /// The eyebrow names the prayer (or its part).
    static func eyebrowIsPrivate(_ attributes: MariaActivityAttributes, _ state: MariaActivityAttributes.ContentState) -> Bool {
        attributes.hidesTitles
    }

    /// The headline names the prayer, or a prayer step of the morning routine – until it is done.
    static func headlineIsPrivate(_ attributes: MariaActivityAttributes, _ state: MariaActivityAttributes.ContentState) -> Bool {
        guard !state.finished else { return false }
        if attributes.hidesTitles { return true }
        return !attributes.isPractice && state.isPrivate == true && !state.stepTitle.isEmpty
    }

    static func symbol(_ attributes: MariaActivityAttributes, _ state: MariaActivityAttributes.ContentState) -> String {
        state.stepSymbol.isEmpty ? attributes.symbol : state.stepSymbol
    }

    static func colors(_ attributes: MariaActivityAttributes) -> [Color] {
        attributes.isPractice ? WidgetInk.palette(attributes.palette) : WidgetInk.sunriseColors
    }

    /// Small text above: the routine (its step is the headline), or the practice's segment.
    static func eyebrow(_ attributes: MariaActivityAttributes, _ state: MariaActivityAttributes.ContentState) -> String {
        if attributes.isPractice, !state.finished, !state.stepTitle.isEmpty { return state.stepTitle }
        return attributes.title
    }

    static func headline(_ attributes: MariaActivityAttributes, _ state: MariaActivityAttributes.ContentState) -> String {
        // One plain word at the end, whatever ran – the run itself already marked it.
        if state.finished { return tr("Done.", "Erledigt.") }
        if attributes.isPractice { return attributes.title }
        return state.stepTitle.isEmpty ? attributes.title : state.stepTitle
    }

    static func caption(_ attributes: MariaActivityAttributes, _ state: MariaActivityAttributes.ContentState) -> String {
        var parts: [String] = []
        if state.finished {
            parts.append(tr("Finished", "Beendet"))
        } else if attributes.isPractice {
            if state.stepCount > 1 { parts.append(tr("Part \(state.stepIndex + 1) of \(state.stepCount)", "Teil \(state.stepIndex + 1) von \(state.stepCount)")) }
        } else if state.stepCount > 1 {
            parts.append(tr("Step \(state.stepIndex + 1) of \(state.stepCount)", "Schritt \(state.stepIndex + 1) von \(state.stepCount)"))
        }
        if !state.finished {
            if state.pausedAt != nil {
                parts.append(tr("Paused", "Pausiert"))
            } else if state.startedAt == nil {
                parts.append(tr("Ready when you are", "Bereit, wenn du es bist"))
            }
        }
        if parts.isEmpty { return attributes.hidesTitles ? quietMoment : attributes.title }
        return parts.joined(separator: " · ")
    }
}
#endif
