import SwiftUI
import MariaCore

// Maria, the meditation buddy (buddy design v1.0, stage 1): a static figure, editorial texts and deterministic
// reactions to confirmed local events. No chat, no generated text. See docs/BUDDY_DESIGN.md.

/// The figure's poses. Every pose is a square image on the same canvas and registration, so poses can swap in place.
enum BuddyPose: String, CaseIterable {
    /// Neutral, calm, closed eyes – the default everywhere.
    case idle
    /// A friendly confirmation after a confirmed result (a saved session) – never before.
    case happy
    /// One hand slightly open towards the text next to it.
    case explaining

    /// Asset name of the pose ("MariaBuddy-idle", …).
    var imageName: String { "MariaBuddy-\(rawValue)" }

    /// The warm arc above the head, a layer of its own (same canvas as the poses).
    static let haloImageName = "MariaBuddy-halo"
    /// The simplified head-and-body mark for small sizes.
    static let avatarImageName = "MariaAvatar"
}

/// How present Maria is in the app: chosen in Settings, stored on this device.
enum BuddyPresence: String, CaseIterable, Identifiable {
    case full, compact, quiet

    static let storageKey = "buddy.presence"

    /// The saved choice (compact until the user picks another).
    static var current: BuddyPresence {
        UserDefaults.standard.string(forKey: storageKey).flatMap(BuddyPresence.init(rawValue:)) ?? .compact
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .full: return tr("Full", "Voll")
        case .compact: return tr("Compact", "Kompakt")
        case .quiet: return tr("Quiet", "Ruhig")
        }
    }

    var detail: String {
        switch self {
        case .full: return tr("Maria appears larger on welcome and explanation screens.", "Maria erscheint größer auf Begrüßungs- und Erklärseiten.")
        case .compact: return tr("A small Maria where she helps – one place per screen.", "Eine kleine Maria, wo sie hilft – ein Platz pro Bildschirm.")
        case .quiet: return tr("No figure and no hints – just your sessions.", "Keine Figur und keine Hinweise – nur deine Sitzungen.")
        }
    }

    /// Whether the figure is shown at all.
    var showsFigure: Bool { self != .quiet }
}

/// The figure. Purely decorative: hidden from VoiceOver – whatever it expresses is also said in text nearby.
/// At accessibility text sizes it shrinks first (to 64 pt at most), so the words get the room.
struct BuddyFigure: View {
    let pose: BuddyPose
    let size: CGFloat
    let halo: Bool
    let breathing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// - Parameters:
    ///   - breathing: a very slow swell (one breath every 6 s) – only on a calm hero the user is looking at.
    ///     Static under Reduce Motion and while the app is not in front.
    init(pose: BuddyPose = .idle, size: CGFloat = 96, halo: Bool = true, breathing: Bool = false) {
        self.pose = pose
        self.size = size
        self.halo = halo
        self.breathing = breathing
    }

    private var side: CGFloat { dynamicTypeSize.isAccessibilitySize ? min(size, 64) : size }
    private var moves: Bool { breathing && !reduceMotion && scenePhase == .active }

    var body: some View {
        Group {
            if moves {
                // 20 fps is plenty for a swell this slow.
                TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { context in
                    figure(swell: Self.swell(at: context.date.timeIntervalSinceReferenceDate))
                }
            } else {
                figure(swell: 0)
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    private func figure(swell: Double) -> some View {
        ZStack {
            if halo {
                Image(BuddyPose.haloImageName)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .opacity(0.8 + 0.2 * swell)
            }
            Image(pose.imageName)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .scaleEffect(1 + 0.012 * swell, anchor: .bottom)
        }
    }

    /// 0 … 1 … 0 over one idle period, eased (a cosine).
    static func swell(at time: TimeInterval) -> Double {
        let phase = time.truncatingRemainder(dividingBy: Pace.idlePeriod) / Pace.idlePeriod
        return (1 - cos(phase * 2 * .pi)) / 2
    }
}

/// The small mark (body and face) for lists, toolbars and tight places. Decorative unless the caller wraps it in a
/// Button with its own label (e.g. "Ask Maria").
struct BuddyAvatar: View {
    let size: CGFloat

    init(size: CGFloat = 32) {
        self.size = size
    }

    var body: some View {
        Image(BuddyPose.avatarImageName)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

extension View {
    /// One gentle nod each time `trigger` changes (a confirmed result) – at most 0.9 s, a 3° tilt and a 2 pt dip.
    /// Nothing under Reduce Motion.
    func buddyNod(trigger: some Equatable) -> some View {
        modifier(BuddyNod(trigger: trigger))
    }
}

private struct BuddyNodFrame {
    var angle: Double = 0
    var dip: CGFloat = 0
}

private struct BuddyNod<Trigger: Equatable>: ViewModifier {
    let trigger: Trigger
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.keyframeAnimator(initialValue: BuddyNodFrame(), trigger: trigger) { view, frame in
                view
                    .rotationEffect(.degrees(frame.angle), anchor: .bottom)
                    .offset(y: frame.dip)
            } keyframes: { _ in
                // 0.72 s in all: down and a little forward, a small settle back, rest.
                KeyframeTrack(\.angle) {
                    CubicKeyframe(3, duration: 0.24)
                    CubicKeyframe(-1, duration: 0.22)
                    CubicKeyframe(0, duration: 0.26)
                }
                KeyframeTrack(\.dip) {
                    CubicKeyframe(2, duration: 0.24)
                    CubicKeyframe(0, duration: 0.48)
                }
            }
        }
    }
}
