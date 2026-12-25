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
    /// The orb: the size it is heading for in this breath phase, how long that takes and a key that changes once per
    /// phase – the view animates once per phase instead of following every tick.
    private(set) var orbTarget = BreathPattern.minScale
    private(set) var orbDuration: TimeInterval = 0
    private(set) var orbKey = 0
    private(set) var isPaused = false
    private(set) var isFinished = false
    private(set) var startedAt = Date()
    /// 3 … 2 … 1 before the first breath; nil once the session runs.
    private(set) var countdown: Int?
    /// Spoken breath cues for this many cycles (Int.max = every cycle).
    let cueCycles: Int
    /// The latest pulse while measuring.
    private(set) var pulse: Int?
    /// The first pulse of this session – the pulse page shows how far it has come since.
    private(set) var firstPulse: Int?
    /// After the session: pulse at the start and end, average and curve (nil without readings).
    private(set) var heartRate: HeartRateSummary?
    /// Mood picked on the summary (0 = none yet).
    private(set) var moodAfter = 0
    /// The session went into the journal (30 s and longer), so mood and note can be added.
    private(set) var hasLog = false
    /// Saving the journal entry didn't work – the summary says so and offers to save again (nothing is claimed as
    /// kept until it is).
    private(set) var saveFailed = false
    /// Saved on a second try (the summary confirms it).
    private(set) var savedOnRetry = false
    /// The voice is muted for this session (controls page).
    private(set) var isVoiceMuted = false
    /// Breath chimes (the watch setting, also switched from the controls page).
    private(set) var chimesOn = WatchSound.chimes

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var clockStart = Date()
    @ObservationIgnored private var accumulated: TimeInterval = 0
    @ObservationIgnored private var nextEvent = 0
    @ObservationIgnored private var lastBreathKey = ""
    /// The breath phase the orb was last sent off for.
    @ObservationIgnored private var orbPhase = ""
    @ObservationIgnored private let runtime = RuntimeSession()
    @ObservationIgnored private let heart = HeartRateMonitor()
    @ObservationIgnored private var log: SessionLog?
    @ObservationIgnored private let audio = WatchAudio()
    @ObservationIgnored private var started = false
    /// The closing bell has rung (the bowl, or its haptic with sound off) – the end needs no second signal.
    @ObservationIgnored private var closingCued = false
    /// The clock runs (after the countdown).
    @ObservationIgnored private var running = false
    /// Always-On or the screen off: no tick just for the seconds on the clock.
    @ObservationIgnored private var lowPower = false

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

    /// Breaths in the breathing part running now (nil outside breathing).
    var breathCount: Int? {
        guard breath != nil, let segment, segment.kind == .breathe else { return nil }
        let count = (segment.breath ?? .coherent).cycles(in: segment.duration)
        return count > 0 ? count : nil
    }

    /// The voice can be muted (sound and voice are on in the watch's settings).
    var hasVoice: Bool { audio.isEnabled && WatchSound.voice }
    /// Breath chimes can be switched (sound on, and there is breathing).
    var hasChimes: Bool { audio.isEnabled && spec.hasBreathing }
    /// Sound is on – the crown sets Maria's volume.
    var hasSound: Bool { audio.isEnabled }

    func start() {
        // onAppear can fire again (e.g. after the wrist is raised) – start only once.
        guard !started else { return }
        started = true
        // Notifications wait in the list while the session runs.
        WatchRunState.began(id)
        // Measuring the pulse runs a workout session, which also keeps Maria going with the wrist down;
        // without it (switched off or not allowed) the mindfulness runtime session does that.
        heart.onReading = { [weak self] bpm in
            guard let self else { return }
            if self.firstPulse == nil { self.firstPulse = bpm }
            self.pulse = bpm
        }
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
        running = true
        // The first inhale's haptic is the start – a start tone right before it ran into it.
        if timeline.breath(at: 0) == nil { WKInterfaceDevice.current().play(.start) }
        tick()
        scheduleNext()
    }

    private var clockElapsed: TimeInterval { accumulated + Date().timeIntervalSince(clockStart) }

    /// Wakes up exactly when something happens – the next bell or line, the next breath phase (haptic, chime, cue)
    /// and the next second of the clock (with the wrist down: the next change of the minutes shown). A silent
    /// 10-minute timer needs about 600 wake-ups with the screen on and about ten with the wrist down, instead of
    /// 2,400; nothing drifts because everything is timed by the date.
    private func scheduleNext() {
        timer?.invalidate()
        timer = nil
        guard running, !isPaused, !isFinished else { return }
        let now = min(timeline.duration, clockElapsed)
        var due = timeline.duration
        if lowPower {
            // Always-On shows rounded minutes (`TimeCode.minutes`): wake when the number shown changes – a silent
            // timer has no other event to wake for, and its minutes would stand still until the end.
            for left in [timeline.duration - now, timeline.segmentRemaining(at: now)] where left > 45 {
                let shown = (left / 60).rounded()
                due = min(due, now + left - max(45, (shown - 0.5) * 60) + 0.05)
            }
        } else {
            due = min(due, (now + 0.02).rounded(.down) + 1)
        }
        if nextEvent < timeline.events.count { due = min(due, timeline.events[nextEvent].time) }
        if let current = timeline.breath(at: now) {
            let state = current.pattern.state(at: current.elapsed)
            due = min(due, now + state.remaining)
        }
        let delay = max(0.02, due - now)
        let t = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.tick()
                self.scheduleNext()
            }
        }
        t.tolerance = min(0.05, delay / 10)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Always-On or the screen off: the clock shows minutes, so it needs no tick every second.
    func setLowPower(_ on: Bool) {
        guard on != lowPower else { return }
        lowPower = on
        guard running, !isPaused, !isFinished else { return }
        // Back on screen: the clock catches up at once.
        if !on { tick() }
        scheduleNext()
    }

    func togglePause() {
        guard countdown == nil, running, !isFinished else { return }
        if isPaused {
            clockStart = Date()
            isPaused = false
            audio.resume()
            // The orb picks up the rest of its phase.
            orbPhase = ""
            tick()
            scheduleNext()
        } else {
            accumulated += Date().timeIntervalSince(clockStart)
            isPaused = true
            audio.pause()
            timer?.invalidate()
            timer = nil
            // The orb stays where it is.
            if let current = timeline.breath(at: accumulated) {
                orbTarget = current.pattern.state(at: current.elapsed).orbScale
                orbDuration = 0
                orbKey += 1
            }
        }
        WKInterfaceDevice.current().play(.click)
    }

    func toggleVoice() {
        isVoiceMuted.toggle()
        audio.voiceMuted = isVoiceMuted
        if isVoiceMuted { audio.interruptSpeech() }
        WKInterfaceDevice.current().play(.click)
    }

    func toggleChimes() {
        chimesOn.toggle()
        UserDefaults.standard.set(chimesOn, forKey: WatchSound.chimesKey)
        WKInterfaceDevice.current().play(.click)
    }

    func setVolume(_ value: Double) {
        audio.setVolume(Float(value))
    }

    private func tick() {
        guard running, !isPaused, !isFinished else { return }
        elapsed = min(timeline.duration, clockElapsed)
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
            if key != orbPhase {
                // Once per phase: where the orb ends up and how long it takes to get there.
                orbPhase = key
                orbTarget = current.pattern.state(at: current.elapsed + max(0, state.remaining - 0.01)).orbScale
                orbDuration = state.remaining
                orbKey += 1
            }
        } else {
            breath = nil
            orbPhase = ""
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
            if sound == .closing { closingCued = true }
        case .end:
            finish(completed: true)
        }
    }

    func finish(completed: Bool) {
        guard !isFinished else { return }
        // The exact time (the clock may not have ticked for a while – Always-On, wrist down).
        if running { elapsed = min(timeline.duration, isPaused ? accumulated : clockElapsed) }
        isFinished = true
        WatchRunState.ended(id)
        timer?.invalidate()
        timer = nil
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
        // One clear end, never two: a completed session had its closing bell – the bowl with sound on, a haptic with
        // sound off – so no success tone stacks on top of it (only a bell skipped after sleep is made up for here).
        if !completed {
            WKInterfaceDevice.current().play(.stop)
        } else if !closingCued {
            WKInterfaceDevice.current().play(audio.isEnabled ? .click : .retry)
        }
        if elapsed >= 30 {
            log = LibraryService.recordSession(spec: spec, practice: practice, startedAt: startedAt, duration: elapsed, completed: completed,
                                               moodBefore: 0, moodAfter: 0, note: "", source: .watch, in: context)
            hasLog = log != nil
            saveFailed = log == nil
            let start = startedAt
            let end = startedAt.addingTimeInterval(elapsed)
            Task { await HealthService.shared.saveMindfulSession(start: start, end: end) }
        }
    }
}

extension WatchSessionModel {
    /// Saves the journal entry again after a failed save (the entry is still there, unsaved).
    func retrySave() {
        guard saveFailed else { return }
        if LibraryService.retrySave(in: context) {
            // The entry from the failed first save is now stored: find it again, so mood and note attach to it.
            if log == nil {
                let start = startedAt
                let externalID = spec.id
                var descriptor = FetchDescriptor<SessionLog>(predicate: #Predicate<SessionLog> { $0.startedAt == start && $0.practiceExternalID == externalID })
                descriptor.fetchLimit = 1
                log = (try? context.fetch(descriptor))?.first
            }
            hasLog = log != nil
            saveFailed = false
            savedOnRetry = true
            WKInterfaceDevice.current().play(.click)
        } else {
            WKInterfaceDevice.current().play(.failure)
        }
    }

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
        // Never two at once (the fallback after a failed workout session can come on top of a running one) – but one
        // the system has ended (expired, failed to start) is replaced, so a later step can keep Maria in front again.
        if let session, session.state != .invalid { return }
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
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.scenePhase) private var scenePhase
    @State private var page: WatchRunPage = .main
    @State private var asksToEnd = false
    /// The crown sets Maria's volume during the session.
    @State private var crownVolume = Double(WatchSound.volume)
    @State private var volumeTurns = 0
    @State private var showsVolume = false
    @FocusState private var crownOnVolume: Bool

    /// The session on the middle page alone; pause and end one swipe to the right (no close button – ending
    /// always asks first).
    var body: some View {
        let palette = model.spec.palette
        return ZStack {
            PracticeArt(seed: model.spec.id, palette: palette, motif: model.spec.artMotif, showsOrb: false)
                .ignoresSafeArea()
            // Always-On: the bright artwork steps back, the words and the time stay white.
            Color.black.opacity(dimmed ? 0.65 : 0.28).ignoresSafeArea()
            if model.isFinished {
                WatchSessionSummary(model: model, onClose: onClose, onAgain: onAgain)
            } else {
                TabView(selection: $page) {
                    controlsPage
                        .tag(WatchRunPage.controls)
                    main
                        .tag(WatchRunPage.main)
                    // One number per page: breathing keeps its seconds in the orb, so the time left gets its own page;
                    // the pulse gets one as soon as there is a reading.
                    if model.spec.hasBreathing {
                        timePage
                            .tag(WatchRunPage.time)
                    }
                    if model.pulse != nil {
                        pulsePage
                            .tag(WatchRunPage.pulse)
                    }
                }
                .tabViewStyle(.page)
            }
        }
        .onAppear { model.start() }
        // The crown on the session and − / + on the controls page set the same volume.
        .onChange(of: crownVolume) { _, value in
            model.setVolume(value)
            // The level shows on the session page only – the controls page has its own bar.
            if page == .main { volumeTurns += 1 }
        }
        // Back on the session page, the crown is the volume again (the controls page scrolls with it).
        .onChange(of: page) { _, newPage in
            crownOnVolume = newPage == .main
        }
        .onChange(of: dimmed, initial: true) { _, isDimmed in
            model.setLowPower(isDimmed || scenePhase != .active)
        }
        .onChange(of: scenePhase) { _, phase in
            model.setLowPower(dimmed || phase != .active)
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .mariaDebugShowPage)) { note in
            page = WatchRunPage.debug(note.object as? String)
        }
        #endif
        .confirmationDialog(Text(verbatim: tr("End the session?", "Übung beenden?")), isPresented: $asksToEnd, titleVisibility: .visible) {
            Button(role: .destructive) { model.finish(completed: false) } label: { Text(verbatim: tr("End", "Beenden")) }
            Button(role: .cancel) {} label: { Text(verbatim: tr("Keep going", "Weitermachen")) }
        } message: {
            // The journal keeps sessions from 30 seconds on – say so before ending, not after.
            Text(verbatim: model.elapsed < 30
                 ? tr("Under 30 seconds nothing is saved.", "Unter 30 Sekunden wird nichts gespeichert.")
                 : tr("The time so far is kept.", "Die Zeit bis jetzt bleibt gespeichert."))
        }
    }

    // MARK: The session (middle page)

    private var main: some View {
        mainContent
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // The crown is Maria's volume here – no need to leave the session for it.
            .focusable(model.hasSound)
            .focused($crownOnVolume)
            .digitalCrownRotation($crownVolume, from: 0.1, through: 1, by: 0.05, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
            .task(id: volumeTurns) {
                guard volumeTurns > 0 else { return }
                withAnimation(.easeOut(duration: 0.15)) { showsVolume = true }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeIn(duration: 0.3)) { showsVolume = false }
            }
            .overlay(alignment: .top) {
                if showsVolume {
                    VolumeCapsule(level: crownVolume)
                        .transition(.opacity)
                }
            }
            .onAppear { crownOnVolume = true }
    }

    /// One number on the page: the countdown, the seconds of the breath phase in the orb, or the time left. The
    /// session's progress runs around it as a ring – no second number, no words.
    @ViewBuilder
    private var mainContent: some View {
        if let count = model.countdown {
            VStack(spacing: 4) {
                Text("\(count)")
                    .font(.system(size: 64, weight: .light, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.easeOut(duration: 0.25), value: count)
                // The first breath goes in.
                Image(systemName: BreathPhase.inhale.symbol)
                    .font(.title3.weight(.semibold))
                    .opacity(0.85)
                    .accessibilityLabel(Text(BreathPhase.inhale.title))
            }
            .foregroundStyle(.white)
        } else {
            GoalRing(fraction: progress, lineWidth: 4, track: .white.opacity(0.18), tint: .white.opacity(dimmed ? 0.5 : 0.9)) {
                Group {
                    if let breath = model.breath {
                        orb(breath)
                            .padding(8)
                    } else {
                        timeLeft
                    }
                }
            }
            .animation(dimmed ? nil : .linear(duration: 1), value: progress)
            .foregroundStyle(.white)
            .padding(4)
            .overlay {
                if model.isPaused {
                    // One tap – or the double tap – goes on; pausing is on the controls page.
                    PausedBadge { model.togglePause() }
                        .handGestureShortcut(.primaryAction, isEnabled: page == .main)
                }
            }
        }
    }

    /// 0 … 1 through the whole session.
    private var progress: Double {
        let total = model.timeline.duration
        return total > 0 ? min(1, max(0, model.elapsed / total)) : 0
    }

    /// A session without breathing: the time left as the one number, the part's name small above it.
    private var timeLeft: some View {
        VStack(spacing: 0) {
            if let title = model.segment?.title, !title.isEmpty, model.spec.segments.count > 1 {
                Text(verbatim: title)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .opacity(0.8)
            }
            // Always-On: whole minutes – the seconds would stand still between two updates.
            Text(verbatim: dimmed ? WatchTime.minutes(model.remaining) : TimeCode.clock(model.remaining))
                .font(.system(size: 46, weight: .light, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText(countsDown: true))
        }
        .padding(.horizontal, 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: tr("\(TimeCode.short(model.remaining)) left", "noch \(TimeCode.short(model.remaining))")))
    }

    /// The orb as big as the ring allows: the phase as a symbol, its seconds as the one number.
    private func orb(_ breath: BreathState) -> some View {
        let palette = model.spec.palette
        let still = model.isPaused || model.orbDuration <= 0
        let showsSeconds = !dimmed && !model.isPaused
        return BreathOrb(scale: model.orbTarget,
                         animation: still ? nil : .easeInOut(duration: model.orbDuration),
                         animationValue: Double(model.orbKey),
                         inner: Color.white.mix(with: palette.tint, by: 0.3),
                         outer: palette.tint,
                         dimmed: dimmed) {
            VStack(spacing: 0) {
                Image(systemName: breath.phase.symbol)
                    .font(showsSeconds ? .footnote.weight(.bold) : .title2.weight(.bold))
                if showsSeconds {
                    Text(verbatim: "\(max(1, Int(breath.remaining.rounded(.up))))")
                        .font(.system(size: 40, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .contentTransition(.numericText(countsDown: true))
                }
            }
            .padding(.horizontal, 8)
        }
        .frame(minWidth: 70, maxWidth: 132, minHeight: 70, maxHeight: 132)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(breath.phase.title))
        .accessibilityValue(Text(verbatim: breathValue(breath)))
    }

    private func breathValue(_ breath: BreathState) -> String {
        guard let total = model.breathCount else { return "" }
        let number = min(total, breath.cycle + 1)
        return tr("breath \(number) of \(total)", "Atemzug \(number) von \(total)")
    }

    // MARK: One number per page (right of the session)

    /// The time left – an hourglass instead of a unit.
    private var timePage: some View {
        WatchMetric(symbol: "hourglass", value: dimmed ? WatchTime.minutes(model.remaining) : TimeCode.clock(model.remaining),
                    label: tr("\(TimeCode.short(model.remaining)) left", "noch \(TimeCode.short(model.remaining))"),
                    countsDown: true)
            .padding(.horizontal, 6)
    }

    /// The pulse right now, and how far it has come since the start (↓6 in green when it fell).
    @ViewBuilder
    private var pulsePage: some View {
        if let pulse = model.pulse {
            WatchMetric(symbol: "heart.fill", tint: .red, value: "\(pulse)",
                        label: tr("Pulse \(pulse)", "Puls \(pulse)")) {
                if let first = model.firstPulse {
                    PulseTrend(change: pulse - first)
                }
            }
            .padding(.horizontal, 6)
        }
    }

    // MARK: Controls (left page)

    private var controlsPage: some View {
        var controls = [
            WatchRunControlItem(id: "end", title: tr("End", "Beenden"), symbol: "xmark", tint: .red) { asksToEnd = true },
            WatchRunControlItem(id: "pause", title: model.isPaused ? tr("Resume", "Weiter") : tr("Pause", "Pause"),
                                symbol: model.isPaused ? "play.fill" : "pause.fill", tint: .yellow,
                                isEnabled: model.countdown == nil) {
                model.togglePause()
                withAnimation(.easeInOut(duration: 0.3)) { page = .main }
            },
        ]
        if model.hasVoice {
            controls.append(WatchRunControlItem(id: "voice", title: model.isVoiceMuted ? tr("Voice on", "Stimme an") : tr("Mute", "Stumm"),
                                                symbol: model.isVoiceMuted ? "speaker.wave.2.fill" : "speaker.slash.fill",
                                                tint: .mint) { model.toggleVoice() })
        }
        if model.hasChimes {
            controls.append(WatchRunControlItem(id: "chimes", title: model.chimesOn ? tr("No chimes", "Ohne Klänge") : tr("Chimes", "Klänge"),
                                                symbol: model.chimesOn ? "bell.slash.fill" : "bell.fill",
                                                tint: .cyan) { model.toggleChimes() })
        }
        return WatchRunControlsPage(controls: controls, volume: model.hasSound ? $crownVolume : nil)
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
    /// The entry couldn't be saved: the form stays (locked, so the retry saves what you see) and says so.
    @State private var saveFailed = false
    @State private var pendingStart: Date?
    @FocusState private var crownOnMinutes: Bool

    var body: some View {
        // Save stays in view at the bottom; the rest scrolls above it.
        ScrollView {
            VStack(spacing: 10) {
                if saveFailed {
                    Label {
                        Text(verbatim: tr("Saving didn't work. Your entry is still here.", "Das Speichern hat nicht geklappt. Deine Eingabe ist noch da."))
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                    }
                    .font(.footnote)
                    .foregroundStyle(Tone.warningText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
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
            }
            .disabled(saveFailed)
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                save()
            } label: {
                Label {
                    if saveFailed {
                        Text(verbatim: tr("Save again", "Erneut speichern"))
                    } else {
                        Text("Save")
                    }
                } icon: {
                    Image(systemName: saveFailed ? "arrow.clockwise" : "checkmark")
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(.green)
            .handGestureShortcut(.primaryAction)
        }
        .navigationTitle("Log")
        .onAppear {
            // Whole minutes within the crown's range (the stored value may be from the middle of a turn).
            minutes = min(180, max(1, minutes.rounded()))
            crownOnMinutes = true
        }
    }

    /// Into the journal – and only once it is really saved: a quiet tap (no success tone), Apple Health, back. A failed
    /// save keeps the form open; saving again saves the same entry (never a second one).
    private func save() {
        if saveFailed, let start = pendingStart {
            guard LibraryService.retrySave(in: context) else {
                WKInterfaceDevice.current().play(.failure)
                return
            }
            saved(from: start)
            return
        }
        let start = Date().addingTimeInterval(-minutes * 60)
        // A manual entry: no practice behind it – the kind and where, for as long as you say.
        let spec = PracticeSpec(id: "", title: "\(kind.title) · \(source.title)", kind: kind,
                                segments: [Segment(kind: .timer, title: kind.title, duration: minutes * 60)])
        guard LibraryService.recordSession(spec: spec, practice: nil, startedAt: start, duration: minutes * 60, completed: true,
                                           moodBefore: 0, moodAfter: mood, note: "", source: source, in: context) != nil else {
            pendingStart = start
            saveFailed = true
            WKInterfaceDevice.current().play(.failure)
            return
        }
        saved(from: start)
    }

    private func saved(from start: Date) {
        saveFailed = false
        pendingStart = nil
        WKInterfaceDevice.current().play(.click)
        let end = start.addingTimeInterval(minutes * 60)
        Task { await HealthService.shared.saveMindfulSession(start: start, end: end) }
        dismiss()
    }
}

#if DEBUG
extension WatchSessionModel {
    /// Screenshot mode: the summary after `seconds` of the session.
    func debugFinish(after seconds: TimeInterval) {
        guard !isFinished else { return }
        countdown = nil
        running = false
        startedAt = Date().addingTimeInterval(-seconds)
        elapsed = seconds
        // The simulator measures nothing: a made-up calm curve, so the pulse page has its "74→63".
        heart.debugFill(seconds: seconds, from: 74, to: 63)
        finish(completed: true)
    }

    /// Screenshot mode: a pulse while it runs (the pulse page).
    func debugPulse(first: Int, now: Int) {
        firstPulse = first
        pulse = now
    }
}
#endif
