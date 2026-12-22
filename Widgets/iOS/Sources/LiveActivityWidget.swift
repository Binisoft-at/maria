import SwiftUI
import WidgetKit
import ActivityKit
import MariaCore

/// A running routine, prayer, incantation or practice on the Lock Screen, in the Dynamic Island and – through the
/// small family – in the Apple Watch's Smart Stack. Tapping brings it to the front (`maria://now`); a finished one
/// opens Today.
struct MariaLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MariaActivityAttributes.self) { context in
            LiveActivityLockScreen(attributes: context.attributes, state: context.state, isStale: context.isStale)
                .activityBackgroundTint(WidgetInk.activityBackground)
                .activitySystemActionForegroundColor(.white)
                .widgetURL(context.state.finished ? MariaDeepLink.today : MariaDeepLink.now)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    LiveActivityIslandLeading(attributes: context.attributes, state: context.state)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    LiveActivityIslandTrailing(state: context.state, isStale: context.isStale)
                }
                DynamicIslandExpandedRegion(.center) {
                    LiveActivityIslandCenter(attributes: context.attributes, state: context.state)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    LiveActivityIslandBottom(attributes: context.attributes, state: context.state)
                }
            } compactLeading: {
                Image(systemName: context.state.finished ? "checkmark.seal.fill" : LiveActivityText.symbol(context.attributes, context.state))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(LiveActivityText.colors(context.attributes)[1])
            } compactTrailing: {
                LiveActivityCompactTimer(state: context.state, tint: LiveActivityText.colors(context.attributes)[2])
            } minimal: {
                Image(systemName: context.state.finished ? "checkmark.seal.fill" : LiveActivityText.symbol(context.attributes, context.state))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(LiveActivityText.colors(context.attributes)[1])
            }
            .widgetURL(context.state.finished ? MariaDeepLink.today : MariaDeepLink.now)
            .keylineTint(LiveActivityText.colors(context.attributes)[1])
        }
        .supplementalActivityFamilies([.small])
    }
}

/// Picks the layout for the family: the full banner on the iPhone, a compact row in the watch's Smart Stack.
struct LiveActivityLockScreen: View {
    @Environment(\.activityFamily) private var family
    let attributes: MariaActivityAttributes
    let state: MariaActivityAttributes.ContentState
    var isStale = false

    var body: some View {
        LiveActivityContentView(attributes: attributes, state: state, isStale: isStale, compact: family == .small)
    }
}
