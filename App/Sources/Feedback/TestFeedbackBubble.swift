#if os(iOS)
import SwiftUI
import UIKit
import MariaCore

/// The window that holds only the test-feedback button: above every screen – sheets, the routine, the player – and
/// just as big as the button, so the rest of the screen and the status bar stay the app's.
final class FeedbackBubbleWindow: UIWindow {}

/// The floating test-feedback button (TestFlight and Debug builds, or switched on in Settings › About). A tap takes a
/// picture of the screen and opens the notes with it; hold it for the list or to hide it; drag it to either side.
@MainActor
enum TestFeedbackBubble {
    private static var window: FeedbackBubbleWindow?
    private static var isSuspended = false
    /// What is open right now (set by the root view) – goes into the note.
    static var place: @MainActor () -> String = { "" }

    private static let side: CGFloat = 52
    private static let positionKey = "testFeedback.bubblePosition"

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: TestFeedbackStore.bubbleKey) as? Bool ?? TestFeedbackStore.isBetaBuild
    }

    /// Shows or removes the button as the setting says (never in screenshot runs).
    static func refresh() {
        if isEnabled && !MariaStore.isScreenshotRun {
            install()
        } else {
            window?.isHidden = true
            window = nil
        }
    }

    /// Hidden while the notes are open.
    static func suspend(_ suspended: Bool) {
        isSuspended = suspended
        window?.isHidden = suspended
        if !suspended { (window?.rootViewController as? BubbleController)?.updateBadge() }
    }

    #if DEBUG
    /// Screenshot runs: the button over the screen (never there otherwise in those runs).
    static func showForScreenshot() {
        install()
    }
    #endif

    static func hide() {
        UserDefaults.standard.set(false, forKey: TestFeedbackStore.bubbleKey)
        refresh()
    }

    private static func install() {
        guard window == nil, let scene = activeScene else { return }
        let bubble = FeedbackBubbleWindow(windowScene: scene)
        bubble.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue + 20)
        bubble.backgroundColor = .clear
        bubble.rootViewController = BubbleController()
        bubble.frame = CGRect(origin: savedOrigin(in: scene), size: CGSize(width: side, height: side))
        bubble.isHidden = isSuspended
        window = bubble
    }

    // MARK: Position

    private static func savedOrigin(in scene: UIWindowScene) -> CGPoint {
        let bounds = scene.screen.bounds
        let stored = UserDefaults.standard.array(forKey: positionKey) as? [Double]
        let left = (stored?.first ?? 1) < 0.5
        let y = CGFloat(stored?.last ?? 0.62) * bounds.height
        return clamped(CGPoint(x: left ? 0 : bounds.width, y: y), in: scene)
    }

    /// At the nearer side, inside the safe area.
    fileprivate static func clamped(_ center: CGPoint, in scene: UIWindowScene) -> CGPoint {
        let bounds = scene.screen.bounds
        let insets = scene.windows.first { !($0 is FeedbackBubbleWindow) }?.safeAreaInsets ?? .zero
        let left = center.x < bounds.midX
        let x = left ? max(6, insets.left + 2) : bounds.width - side - max(6, insets.right + 2)
        let y = min(max(center.y - side / 2, insets.top + 8), bounds.height - side - insets.bottom - 8)
        return CGPoint(x: x, y: y)
    }

    fileprivate static func moved(to origin: CGPoint) {
        guard let bubble = window, let scene = bubble.windowScene else { return }
        let center = CGPoint(x: origin.x + side / 2, y: origin.y + side / 2)
        let snapped = clamped(center, in: scene)
        UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0.4, options: [],
                       animations: { bubble.frame.origin = snapped }, completion: nil)
        let bounds = scene.screen.bounds
        UserDefaults.standard.set([snapped.x < bounds.midX ? 0.0 : 1.0, Double((snapped.y + side / 2) / bounds.height)], forKey: positionKey)
    }

    fileprivate static func moveWindow(to origin: CGPoint) {
        window?.frame.origin = origin
    }

    fileprivate static var origin: CGPoint { window?.frame.origin ?? .zero }

    // MARK: Opening the notes

    /// A picture of the screen as it is, then the notes.
    static func open(capture: Bool) {
        let image = capture ? TestFeedbackCapture.screen() : nil
        TestFeedbackStore.shared.startDraft(with: image, place: place())
        present()
    }

    /// The notes as a sheet over whatever is on screen.
    static func present() {
        guard let top = topController(), !(top is TestFeedbackHost) else { return }
        let host = TestFeedbackHost(rootView: AnyView(EmptyView()))
        host.rootView = AnyView(TestFeedbackView(onClose: { [weak host] in host?.dismiss(animated: true) }))
        host.modalPresentationStyle = .pageSheet
        if let sheet = host.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
        }
        top.present(host, animated: true)
    }

    /// The share sheet for an export (over the notes).
    static func share(_ items: [Any], completion: @escaping (Bool) -> Void) {
        guard let top = topController() else { return }
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, _ in completion(completed) }
        if let popover = controller.popoverPresentationController {
            popover.sourceView = top.view
            popover.sourceRect = CGRect(x: top.view.bounds.maxX - 60, y: 40, width: 1, height: 1)
        }
        top.present(controller, animated: true)
    }

    // MARK: Windows

    static var activeScene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }

    private static func topController() -> UIViewController? {
        guard let scene = activeScene else { return nil }
        let main = scene.windows.first { !($0 is FeedbackBubbleWindow) && $0.isKeyWindow }
            ?? scene.windows.first { !($0 is FeedbackBubbleWindow) }
        var top = main?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}

/// The notes' sheet when the button opened them.
final class TestFeedbackHost: UIHostingController<AnyView> {}

/// The button itself: a tap writes a note about this screen, holding it offers the list and hiding it.
private final class BubbleController: UIViewController {
    private let button = UIButton(type: .system)
    private let badge = UILabel()
    /// Where the drag began: the button's origin and the finger, in screen points.
    private var start: CGPoint = .zero
    private var touch: CGPoint = .zero

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        var config = UIButton.Configuration.filled()
        config.image = UIImage(systemName: "ladybug.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
        config.cornerStyle = .capsule
        config.baseBackgroundColor = UIColor(red: 0.44, green: 0.25, blue: 0.56, alpha: 0.9)
        config.baseForegroundColor = .white
        button.configuration = config
        button.frame = view.bounds.insetBy(dx: 5, dy: 5)
        button.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        button.layer.shadowColor = UIColor.black.cgColor
        button.layer.shadowOpacity = 0.3
        button.layer.shadowRadius = 5
        button.layer.shadowOffset = CGSize(width: 0, height: 2)
        button.accessibilityLabel = tr("Test feedback", "Test-Feedback")
        button.accessibilityHint = tr("Writes a note about this screen", "Schreibt eine Notiz zu diesem Bildschirm")
        button.addAction(UIAction { _ in TestFeedbackBubble.open(capture: true) }, for: .primaryActionTriggered)
        button.menu = UIMenu(children: [
            UIAction(title: tr("Note about this screen", "Notiz zu diesem Bildschirm"), image: UIImage(systemName: "camera.viewfinder")) { _ in
                TestFeedbackBubble.open(capture: true)
            },
            UIAction(title: tr("Open the list", "Liste öffnen"), image: UIImage(systemName: "list.bullet")) { _ in
                TestFeedbackBubble.open(capture: false)
            },
            UIAction(title: tr("Hide button (Settings › About)", "Knopf ausblenden (Einstellungen › Über)"),
                     image: UIImage(systemName: "eye.slash"), attributes: .destructive) { _ in
                TestFeedbackBubble.hide()
            },
        ])
        view.addSubview(button)

        badge.font = .systemFont(ofSize: 11, weight: .bold)
        badge.textColor = .white
        badge.textAlignment = .center
        badge.backgroundColor = .systemRed
        badge.layer.cornerRadius = 9
        badge.layer.masksToBounds = true
        badge.frame = CGRect(x: view.bounds.width - 20, y: 0, width: 20, height: 18)
        badge.autoresizingMask = [.flexibleLeftMargin, .flexibleBottomMargin]
        badge.isAccessibilityElement = false
        view.addSubview(badge)
        updateBadge()

        let pan = UIPanGestureRecognizer(target: self, action: #selector(dragged(_:)))
        view.addGestureRecognizer(pan)
    }

    /// How many notes wait to be exported.
    func updateBadge() {
        let count = TestFeedbackStore.shared.newCount
        badge.text = count > 99 ? "99" : "\(count)"
        badge.isHidden = count == 0
    }

    @objc private func dragged(_ pan: UIPanGestureRecognizer) {
        // The window moves with the finger, so the finger is measured on the screen, not in the window.
        let finger = screenPoint(pan)
        switch pan.state {
        case .began:
            start = TestFeedbackBubble.origin
            touch = finger
        case .changed:
            TestFeedbackBubble.moveWindow(to: CGPoint(x: start.x + finger.x - touch.x, y: start.y + finger.y - touch.y))
        case .ended, .cancelled:
            TestFeedbackBubble.moved(to: TestFeedbackBubble.origin)
        default:
            break
        }
    }

    private func screenPoint(_ pan: UIPanGestureRecognizer) -> CGPoint {
        let local = pan.location(in: view)
        guard let screen = view.window?.windowScene?.screen else { return local }
        return view.convert(local, to: screen.coordinateSpace)
    }
}
#endif
