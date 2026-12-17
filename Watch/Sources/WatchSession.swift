import SwiftUI
import SwiftData
import WatchKit
import Charts
import Observation
import MariaCore

/// Haptic-guided session on the wrist. Keeps running with the wrist down via a mindfulness runtime session.
@MainActor
@Observable
final class WatchSessionModel: Identifiable {
    let id = UUID()
    let spec: PracticeSpec
    let timeline: Timeline
    let practice: Practice?
    private(set) var elapsed: TimeInterval = 0
    private(set) var segmentIndex = 0
    private(set) var line = ""
    private(set) var breath: BreathState?
    private(set) var isPaused = false
    private(set) var isFinished = false
    private(set) var startedAt = Date()
    /// 3 … 2 … 1 before the first breath; nil once the session runs.
    private(set) var countdown: Int?
    /// Spoken breath cues for this many cycles (Int.max = every cycle).
    let cueCycles: Int
    /// The latest pulse while measuring.
    private(set) var pulse: Int?
    /// After the session: pulse at the start and end, average and curve (nil without readings).
    private(set) var heartRate: HeartRateSummary?
    /// Mood picked on the summary (0 = none yet).
    private(set) var moodAfter = 0
    /// The session went into the journal (30 s and longer), so mood and note can be added.
    private(set) var hasLog = false

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var clockStart = Date()
    @ObservationIgnored private var accumulated: TimeInterval = 0
    @ObservationIgnored private var nextEvent = 0
    @ObservationIgnored private var lastBreathKey = ""
    @ObservationIgnored private let runtime = RuntimeSession()
    @ObservationIgnored private let heart = HeartRateMonitor()
    @ObservationIgnored private var log: SessionLog?
    @ObservationIgnored private let audio = WatchAudio()
    @ObservationIgnored private var started = false

    /// The 3 … 2 … 1 before the first breath (kept for "Again").
    @ObservationIgnored let countdownSeconds: Int

    init(spec: PracticeSpec, practice: Practice?, context: ModelContext, countdown: Int = 0, cueCycles: Int = 2) {
        self.spec = spec
        self.timeline = Timeline(spec: spec)
        self.practice = practice
        self.context = context
        self.countdownSeconds = countdown
        self.cueCycles = cueCycles
    }

    var remaining: TimeInterval { max(0, timeline.duration - elapsed) }
    var segment: Segment? { spec.segments.indices.contains(segmentIndex) ? spec.segments[segmentIndex] : nil }
    var segmentRemaining: TimeInterval { timeline.segmentRemaining(at: elapsed) }

    func start() {
        // onAppear can fire again (e.g. after the wrist is raised) – start only once.
        guard !started else { return }
        started = true
        // Measuring the pulse runs a workout session, which also keeps Maria going with the wrist down;
        // without it (switched off or not allowed) the mindfulness runtime session does that.
        heart.onReading = { [weak self] bpm in self?.pulse = bpm }
        // The workout session failed or was ended by the system: keep running with the runtime session instead.
        heart.onFailure = { [weak self] in
            guard let self, !self.isFinished else { return }
            self.runtime.start()
        }
        if !heart.start() { runtime.start() }
        audio.prepare(for: spec)
        audio.start()
        guard countdownSeconds > 0 else {
            run()
            return
        }
        // Just a short countdown, then straight into the first inhale.
        Task { @MainActor [weak self] in
            guard let self else { return }
            for n in stride(from: self.countdownSeconds, through: 1, by: -1) {
                guard !self.isFinished else { return }
                self.countdown = n
                WKInterfaceDevice.current().play(.click)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            guard !self.isFinished else { return }
            self.countdown = nil
            self.run()
        }
    }

    private func run() {
        startedAt = Date()
        heart.markStart(startedAt)
        clockStart = Date()
        accumulated = 0
        WKInterfaceDevice.current().play(.start)
        scheduleTick(tickInterval)
    }

    /// Ten ticks a second while breathing (haptics and chimes on the beat), four otherwise: the clock shows whole
    /// seconds and bells and lines are timed by the date, so nothing drifts – it just saves the battery during long
    /// silent parts.
    private var tickInterval: TimeInterval {
        guard !isPaused else { return 0.25 }
        return breath != nil || timeline.breath(at: elapsed + 0.3) != nil ? 0.1 : 0.25
    }

    /// Runs `tick` on the main run loop (in place of the timer before) – right there, not in a new Task each time.
    private func scheduleTick(_ interval: TimeInterval) {
        timer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else {
                    timer.invalidate()
                    return
                }
                self.tick()
                self.adjustTickRate()
            }
        }
        t.tolerance = interval / 10
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func adjustTickRate() {
        guard !isFinished, let current = timer, current.isValid else { return }
        let wanted = tickInterval
        if abs(current.timeInterval - wanted) > 0.001 { scheduleTick(wanted) }
    }

    func togglePause() {
        guard countdown == nil else { return }
        if isPaused {
            clockStart = Date()
            isPaused = false
            audio.resume()
        } else {
            accumulated += Date().timeIntervalSince(clockStart)
            isPaused = true
            audio.pause()
        }
        WKInterfaceDevice.current().play(.click)
        adjustTickRate()
    }

    private func tick() {
        guard !isPaused, !isFinished else { return }
        elapsed = min(timeline.duration, accumulated + Date().timeIntervalSince(clockStart))
        let events = timeline.events
        while nextEvent < events.count, events[nextEvent].time <= elapsed {
            let event = events[nextEvent]
            nextEvent += 1
            // After the watch was asleep, don't fire every missed bell or line at once.
            let stale = elapsed - event.time > 2.5
            switch event.kind {
            case .bell where stale: continue
            case .speak(let item) where stale:
                line = SpeechScript.plainText(item.text)
                continue
            default: break
            }
            handle(event)
            if isFinished { return }
        }
        if let current = timeline.breath(at: elapsed) {
            let state = current.pattern.state(at: current.elapsed)
            breath = state
            let key = "\(segmentIndex)-\(state.cycle)-\(state.phase.rawValue)"
            if key != lastBreathKey {
                lastBreathKey = key
                switch state.phase {
                case .inhale, .topUp: WKInterfaceDevice.current().play(.directionUp)
                case .exhale: WKInterfaceDevice.current().play(.directionDown)
                case .holdIn, .holdOut: WKInterfaceDevice.current().play(.click)
                }
                switch state.phase {
                case .inhale: audio.chime(.inhale)
                case .exhale: audio.chime(.exhale)
                case .holdIn, .holdOut: audio.chime(.hold)
                case .topUp: break
                }
                // Spoken cues (Inhale · Hold · Exhale · Let go) for the chosen number of cycles, unless a line
                // is still playing or the segment's own text is about to start.
                let segmentSpeaks = current.elapsed < 1 && !(segment?.text.isEmpty ?? true)
                if state.cycle < cueCycles, !audio.isSpeaking, !segmentSpeaks {
                    audio.speak(VoiceSetup.breathCue(state.phase, practiceStyle: spec.style), gain: 0.85)
                }
            }
        } else {
            breath = nil
        }
    }

    private func handle(_ event: TimelineEvent) {
        switch event.kind {
        case .segmentStart(let index):
            segmentIndex = index
            line = spec.segments[index].caption
            // With sound on, the bowl marks the new part – a system tone on top of it sounded odd.
            if index > 0, !audio.isEnabled { WKInterfaceDevice.current().play(.notification) }
        case .speak(let item):
            line = SpeechScript.plainText(item.text)
            audio.speak(item)
        case .bell(let sound):
            WKInterfaceDevice.current().play(audio.isEnabled ? .click : .retry)
            audio.ring(sound)
        case .end:
            finish(completed: true)
        }
    }

    func finish(completed: Bool) {
        guard !isFinished else { return }
        isFinished = true
        timer?.invalidate()
        runtime.stop()
        heart.stop()
        heartRate = HeartRateSummary.make(heart.readings, duration: elapsed)
        pulse = nil
        if completed {
            // The closing bowl from the timeline is still ringing – let it fade before releasing the speaker.
            let sound = self.audio
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 11_000_000_000)
                sound.stop()
            }
        } else {
            audio.stop()
        }
        WKInterfaceDevice.current().play(completed ? .success : .stop)
        if elapsed >= 30 {
            log = LibraryService.logSession(spec: spec, practice: practice, startedAt: startedAt, duration: elapsed, completed: completed, moodBefore: 0, moodAfter: 0, note: "", source: .watch, in: context)
            hasLog = true
            let start = startedAt
            let end = startedAt.addingTimeInterval(elapsed)
            Task { await HealthService.shared.saveMindfulSession(start: start, end: end) }
        }
    }
}

extension WatchSessionModel {
    /// What the pulse and the mood suggest – research-based, see `SessionCoach`.
    var advice: SessionAdvice {
        SessionCoach.advice(heartRate: heartRate, moodAfter: moodAfter, activating: isActivating)
    }

    /// Fast or inhale-heavy breathing raises the pulse on purpose.
    private var isActivating: Bool {
        spec.segments.contains { segment in
            guard segment.kind == .breathe, let pattern = segment.breath else { return false }
            return pattern.breathsPerMinute >= 12 || pattern.inhale + pattern.topUp > pattern.exhale
        }
    }

    func setMood(_ value: Int) {
        moodAfter = value
        WKInterfaceDevice.current().play(.click)
        guard let log else { return }
        log.moodAfter = value
        try? context.save()
    }

    /// Your own words go into the journal – the pulse never does (Health data stays out of iCloud).
    func setNote(_ text: String) {
        guard let log else { return }
        log.note = text.trimmingCharacters(in: .whitespacesAndNewlines)
        try? context.save()
    }
}

final class RuntimeSession: NSObject, WKExtendedRuntimeSessionDelegate {
    private var session: WKExtendedRuntimeSession?

    func start() {
        // Never two at once (the fallback after a failed workout session can come on top of a running one).
        guard session == nil else { return }
        // Screenshot runs: the simulator relaunches a terminated app to recover the session – without the screenshot
        // arguments, so that launch would open the iCloud store of an unsigned build and trap.
        guard !MariaStore.isScreenshotRun else { return }
        let s = WKExtendedRuntimeSession()
        s.delegate = self
        s.start()
        session = s
    }

    func stop() {
        session?.invalidate()
        session = nil
    }

    func extendedRuntimeSession(_ extendedRuntimeSession: WKExtendedRuntimeSession, didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason, error: Error?) {}
    func extendedRuntimeSessionDidStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {}
    func extendedRuntimeSessionWillExpire(_ extendedRuntimeSession: WKExtendedRuntimeSession) {}
}

struct WatchSessionView: View {
    @Bindable var model: WatchSessionModel
    let onClose: () -> Void
    /// The same session once more, straight from the summary.
    var onAgain: (() -> Void)? = nil
    @State private var page: WatchRunPage = .main
    @State private var asksToEnd = false

    /// The session on the middle page alone; pause and end one swipe to the right (no close button – ending
    /// always asks first).
    var body: some View {
        let palette = model.spec.palette
        return ZStack {
            PracticeArt(seed: model.spec.id, palette: palette, motif: model.spec.artMotif, showsOrb: false)
                .ignoresSafeArea()
            Color.black.opacity(0.28).ignoresSafeArea()
            if model.isFinished {
                WatchSessionSummary(model: model, onClose: onClose, onAgain: onAgain)
            } else {
                TabView(selection: $page) {
                    controlsPage
                        .tag(WatchRunPage.controls)
                    main
                        .tag(WatchRunPage.main)
                }
                .tabViewStyle(.page)
            }
        }
        .onAppear { model.start() }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .mariaDebugShowPage)) { note in
            page = WatchRunPage.debug(note.object as? String)
        }
        #endif
        .confirmationDialog(Text(verbatim: tr("End the session?", "Übung beenden?")), isPresented: $asksToEnd, titleVisibility: .visible) {
            Button(role: .destructive) { model.finish(completed: false) } label: { Text(verbatim: tr("End", "Beenden")) }
            Button(role: .cancel) {} label: { Text(verbatim: tr("Keep going", "Weitermachen")) }
        } message: {
            Text(verbatim: tr("The time so far is kept.", "Die Zeit bis jetzt bleibt gespeichert."))
        }
    }

    // MARK: The session (middle page)

    @ViewBuilder
    private var main: some View {
        if let count = model.countdown {
            VStack(spacing: 4) {
                Text("\(count)")
                    .font(.system(size: 64, weight: .light, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.easeOut(duration: 0.25), value: count)
                Text(BreathPhase.inhale.title)
                    .font(.caption)
                    .opacity(0.8)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 6) {
                Spacer(minLength: 0)
                if let breath = model.breath {
                    // The orb takes the room the buttons had: as big as the screen allows.
                    Circle()
                        .fill(.white.opacity(0.25))
                        .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1.5))
                        .aspectRatio(1, contentMode: .fit)
                        .frame(minWidth: 70, maxWidth: 124, minHeight: 70, maxHeight: 124)
                        .scaleEffect(breath.orbScale)
                        .animation(.easeInOut(duration: 0.15), value: breath.orbScale)
                        .overlay(
                            Text(breath.phase.title)
                                .font(.system(.title3, design: .rounded).weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .padding(.horizontal, 8)
                        )
                } else {
                    Text(model.segment?.title ?? "")
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                    Text(TimeCode.clock(model.segmentRemaining))
                        .font(.system(size: 48, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                if !model.line.isEmpty {
                    Text(model.line)
                        .font(.caption2)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .opacity(0.85)
                }
                Spacer(minLength: 0)
                footer
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
            .overlay {
                // Paused: one tap on the word goes on.
                if model.isPaused {
                    Button { model.togglePause() } label: {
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
        }
    }

    /// Pulse and the time left – small, under everything.
    private var footer: some View {
        HStack(spacing: 6) {
            if let pulse = model.pulse {
                Label {
                    Text(verbatim: "\(pulse)")
                } icon: {
                    Image(systemName: "heart.fill").foregroundStyle(.red)
                }
                .labelStyle(.titleAndIcon)
            }
            Text(verbatim: "−" + TimeCode.clock(model.remaining))
        }
        .font(.caption2.monospacedDigit())
        .opacity(0.75)
    }

    // MARK: Controls (left page)

    private var controlsPage: some View {
        HStack(spacing: 8) {
            WatchRunControl(title: tr("End", "Beenden"), symbol: "xmark", tint: .red) { asksToEnd = true }
            WatchRunControl(title: model.isPaused ? tr("Resume", "Weiter") : tr("Pause", "Pause"),
                            symbol: model.isPaused ? "play.fill" : "pause.fill", tint: .yellow) {
                model.togglePause()
                withAnimation(.easeInOut(duration: 0.3)) { page = .main }
            }
            .disabled(model.countdown != nil)
        }
        .padding(.horizontal, 4)
        .frame(maxHeight: .infinity)
    }
}

struct WatchQuickLogView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    // What you logged last time – the same class or walk is usually logged again.
    @AppStorage("watch.log.minutes") private var minutes = 10.0
    @AppStorage("watch.log.kind") private var kind: PracticeKind = .meditation
    @AppStorage("watch.log.source") private var source: LogSource = .freestyle
    @State private var mood = 0
    @FocusState private var crownOnMinutes: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Text("\(Int(minutes)) min")
                    .font(.system(size: 36, weight: .light, design: .rounded))
                    .monospacedDigit()
                    .padding(.horizontal, 6)
                    .background(RoundedRectangle(cornerRadius: 12).strokeBorder(crownOnMinutes ? Color.green : Color.clear, lineWidth: 1.5))
                    .focusable()
                    .focused($crownOnMinutes)
                    .digitalCrownRotation($minutes, from: 1, through: 180, by: 1, sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
                    .onTapGesture { crownOnMinutes = true }
                Picker("Kind", selection: $kind) {
                    ForEach([PracticeKind.meditation, .breathing, .mindfulness, .visualization, .prayer, .breakProtocol, .bodyScan, .sleep, .movement], id: \.self) {
                        Label($0.title, systemImage: $0.symbol).tag($0)
                    }
                }
                .frame(height: 50)
                Picker("Where", selection: $source) {
                    ForEach(LogSource.allCases) { Text($0.title).tag($0) }
                }
                .frame(height: 50)
                HStack(spacing: 4) {
                    ForEach(Mood.allCases) { m in
                        Button {
                            mood = m.rawValue
                        } label: {
                            Image(systemName: m.symbol)
                                .font(.title3)
                                .symbolVariant(mood == m.rawValue ? .fill : .none)
                                .foregroundStyle(mood == m.rawValue ? m.color : .secondary)
                                .frame(maxWidth: .infinity, minHeight: 38)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: m.title))
                        .accessibilityAddTraits(mood == m.rawValue ? .isSelected : [])
                    }
                }
                Button("Save") {
                    let start = Date().addingTimeInterval(-minutes * 60)
                    context.insert(SessionLog(startedAt: start, durationSeconds: minutes * 60, title: "\(kind.title) · \(source.title)", kind: kind, source: source, plannedSeconds: minutes * 60, moodAfter: mood, deviceName: DeviceInfo.name))
                    try? context.save()
                    WKInterfaceDevice.current().play(.success)
                    let end = Date()
                    Task { await HealthService.shared.saveMindfulSession(start: start, end: end) }
                    dismiss()
                }
                .buttonStyle(.glassProminent)
            }
        }
        .navigationTitle("Log")
        .onAppear {
            // Whole minutes within the crown's range (the stored value may be from the middle of a turn).
            minutes = min(180, max(1, minutes.rounded()))
            crownOnMinutes = true
        }
    }
}

#if DEBUG
extension WatchSessionModel {
    /// Screenshot mode: the summary after `seconds` of the session.
    func debugFinish(after seconds: TimeInterval) {
        guard !isFinished else { return }
        countdown = nil
        startedAt = Date().addingTimeInterval(-seconds)
        elapsed = seconds
        finish(completed: true)
    }
}
#endif
