import Foundation
import AVFoundation
import Observation
import SwiftData
import MariaCore
#if os(iOS)
import UIKit
#endif

/// Runs one session: clock, timeline events, voice, bells, ambience, breathing state, logging.
@MainActor
@Observable
final class PlayerModel: Identifiable {
    enum Phase: Equatable {
        case ready
        case preparing
        case countdown(Int)
        case playing
        case paused
        case finished
    }

    let id = UUID()
    let baseSpec: PracticeSpec
    private(set) var timeline: Timeline
    let practice: Practice?
    let contextTitle: String?

    var phase: Phase = .ready
    var prepareProgress: Double = 0
    var prepareNote: String?
    /// Seconds into the session in whole seconds – views that show the clock redraw once a second, not on every
    /// tick. The engine works with `position`; the orb reads `breathState(at:)` inside a TimelineView.
    private(set) var elapsed: TimeInterval = 0
    private(set) var segmentIndex: Int = 0
    private(set) var currentLine: String = ""
    /// The breathing state the engine last acted on (haptics, chimes, cues). Not observed – it changes all the time.
    @ObservationIgnored private(set) var breath: BreathState?
    private(set) var styleOverride: VoiceStyle?
    private(set) var voiceChoice: VoiceChoice
    private(set) var soundscape: Soundscape
    var moodBefore: Int = 0
    var moodAfter: Int = 0 {
        didSet {
            updateLog()
            if moodAfter != oldValue { saveMoodToHealth() }
        }
    }
    var note: String = "" { didSet { updateLog() } }
    var eyesClosed = false
    /// "Show spoken words" in the player menu is remembered like the switch in Settings.
    var captionsOn: Bool { didSet { UserDefaults.standard.set(captionsOn, forKey: Prefs.captions) } }
    private(set) var startedAt: Date?
    private(set) var completed = false
    /// True once the finished session is really saved in the journal (the save was confirmed).
    private(set) var didLog = false
    /// The journal entry could not be saved: it stays in the store with mood and note, "Save again" retries.
    private(set) var saveFailed = false
    /// How long the finished session really took – what the journal and Health get.
    private(set) var sessionTime: TimeInterval = 0

    @ObservationIgnored let voice: VoiceService
    @ObservationIgnored private let context: ModelContext
    /// Made when the session starts playing, not on the tap that opens the player (audio engine set-up).
    @ObservationIgnored private var ambientEngine: AmbientEngine?
    @ObservationIgnored private let bells = BellPlayer()
    @ObservationIgnored private let nowPlaying = NowPlaying()
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var clockStart: Date?
    @ObservationIgnored private var accumulated: TimeInterval = 0
    /// The precise position – what the engine works with (`elapsed` is its whole seconds).
    @ObservationIgnored private var position: TimeInterval = 0
    /// "Dim after 25 s" – read once per session, not on every tick.
    @ObservationIgnored private var autoDim = false
    /// The app is in the background (screen locked): the clock needs no ticks, only the next event does.
    @ObservationIgnored private var inBackground = false
    @ObservationIgnored private var nextEventIndex = 0
    @ObservationIgnored private var lastBreathPhase: BreathPhase?
    @ObservationIgnored private var lastBreathKey = ""
    @ObservationIgnored private var runTask: Task<Void, Never>?
    @ObservationIgnored private var lastInteraction = Date()
    @ObservationIgnored private let explicitVoiceID: String?
    @ObservationIgnored private var log: SessionLog?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var pausedByInterruption = false
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    /// Time spent playing – pauses and skipped parts don't count, parts heard twice do.
    @ObservationIgnored private var listenedBefore: TimeInterval = 0
    @ObservationIgnored private var listeningSince: Date?

    init(spec: PracticeSpec, practice: Practice?, voice: VoiceService, context: ModelContext, styleOverride: VoiceStyle? = nil, contextTitle: String? = nil) {
        self.baseSpec = spec
        self.practice = practice
        self.voice = voice
        self.context = context
        self.contextTitle = contextTitle
        self.styleOverride = styleOverride
        self.soundscape = spec.soundscape
        let resolved = voice.resolve(spec.voice)
        let defaultChoice = VoiceChoice(rawValue: Prefs.string(Prefs.defaultVoiceChoice)) ?? .primary
        self.voiceChoice = spec.voice.isEmpty ? defaultChoice : resolved.choice
        self.explicitVoiceID = resolved.explicitID
        self.captionsOn = UserDefaults.standard.object(forKey: Prefs.captions) as? Bool ?? true
        self.timeline = Timeline(spec: PlayerModel.effectiveSpec(spec, style: styleOverride))
    }

    // MARK: Derived

    var spec: PracticeSpec { timeline.spec }
    var duration: TimeInterval { timeline.duration }
    var remaining: TimeInterval { max(0, duration - elapsed) }
    /// Whole seconds into the session – changes once a second (the mini player and clocks read this or `remaining`).
    var second: Int { Int(elapsed) }
    var progress: Double { duration > 0 ? min(1, elapsed / duration) : 0 }
    var currentSegment: Segment? { spec.segments.indices.contains(segmentIndex) ? spec.segments[segmentIndex] : nil }
    var segmentRemaining: TimeInterval { timeline.segmentRemaining(at: elapsed) }
    var segmentProgress: Double { timeline.segmentProgress(at: elapsed) }
    var effectiveStyle: VoiceStyle { styleOverride ?? baseSpec.style }
    var isActive: Bool { phase == .playing || phase == .paused }
    var hasBreathing: Bool { spec.segments.contains { $0.kind == .breathe } }
    /// A breathing practice (its kind, or a breathing part) – the end dialog adds what to do when dizzy.
    var isBreathingPractice: Bool { baseSpec.kind == .breathing || hasBreathing }
    /// Fast exhales or long holds (kapalabhati, Wim Hof-like breathing): the arrival shows a safety line above Start.
    var needsSafetyLine: Bool { Self.safetyLineNeeded(for: baseSpec) }
    /// The practice's own safety notes (who should skip it) – "Read safety notes" on the arrival opens them.
    var safetyNotes: [PracticeNote] { baseSpec.notes.filter { Self.isSafetyNote($0) } }

    /// A note titled "Safety" / "Sicherheit" (also "Safety and research").
    static func isSafetyNote(_ note: PracticeNote) -> Bool {
        let title = note.title.lowercased()
        return title.contains("safety") || title.contains("sicherheit")
    }

    /// A breathing practice with a safety note ("Safety" / "Sicherheit" – the seed gives kapalabhati one), or a breath
    /// pattern with long holds (15 s or more) or very fast breaths (a whole cycle under 2.5 s).
    static func safetyLineNeeded(for spec: PracticeSpec) -> Bool {
        let breathe = spec.segments.filter { $0.kind == .breathe }
        guard spec.kind == .breathing || !breathe.isEmpty else { return false }
        if spec.notes.contains(where: { isSafetyNote($0) }) { return true }
        return breathe.contains { segment in
            guard let pattern = segment.breath else { return false }
            let longHold = max(pattern.holdIn, pattern.holdOut) >= 15
            let fast = pattern.cycleDuration > 0 && pattern.cycleDuration < 2.5
            return longHold || fast
        }
    }

    /// The session rings bells of its own (start, end or interval bells) – only then does an early end ring one.
    private var hasBells: Bool {
        timeline.events.contains { event in
            if case .bell = event.kind { return true }
            return false
        }
    }
    /// The breathing orb and activity countdowns are meant to be watched – the screen stays on for them.
    private var keepsScreenOn: Bool { spec.segments.contains { $0.kind == .breathe || $0.kind == .activity } }

    /// Time actually spent in the session so far (see `listenedBefore`).
    var listenedTime: TimeInterval { listenedBefore + (listeningSince.map { Date().timeIntervalSince($0) } ?? 0) }

    /// The precise position at `date` – for views that animate inside a TimelineView (the breathing orb).
    func playhead(at date: Date) -> TimeInterval {
        guard let clockStart else { return position }
        return min(duration, accumulated + max(0, date.timeIntervalSince(clockStart)))
    }

    /// The breathing state at `date` (nil outside breathing) – the orb's size, phase and count.
    func breathState(at date: Date) -> BreathState? {
        timeline.breath(at: playhead(at: date)).map { $0.pattern.state(at: $0.elapsed) }
    }

    /// The soundscape engine, made on first use.
    private var ambient: AmbientEngine {
        if let engine = ambientEngine { return engine }
        let engine = AmbientEngine()
        ambientEngine = engine
        return engine
    }

    var resolvedVoiceID: String? {
        if voiceChoice == .primary, let explicit = explicitVoiceID, voice.usesElevenLabs { return explicit }
        return voice.voiceID(for: voiceChoice)
    }

    private static func effectiveSpec(_ spec: PracticeSpec, style: VoiceStyle?) -> PracticeSpec {
        guard let style else { return spec }
        var copy = spec
        copy.style = style
        copy.segments = spec.segments.map { var s = $0; s.style = nil; return s }
        return copy
    }

    private var breathCueItems: [SpeechItem] { PlayerModel.breathCueItems(spec, style: effectiveStyle) }

    /// What a session of `timeline` speaks: its lines plus the spoken breathing cues – the items the player prepares.
    static func speechItems(_ timeline: Timeline, style: VoiceStyle) -> [SpeechItem] {
        timeline.speechItems + breathCueItems(timeline.spec, style: style)
    }

    static func breathCueItems(_ spec: PracticeSpec, style: VoiceStyle) -> [SpeechItem] {
        guard spec.segments.contains(where: { $0.kind == .breathe }), Prefs.breathCueCycles > 0 else { return [] }
        var phases = Set<BreathPhase>()
        for segment in spec.segments where segment.kind == .breathe {
            for p in (segment.breath ?? .coherent).phases { phases.insert(p.phase) }
        }
        return BreathPhase.allCases.filter { phases.contains($0) }.map { VoiceSetup.breathCue($0, practiceStyle: style) }
    }

    /// The ElevenLabs voice a session of `spec` starts with: the practice's own voice, else the default choice.
    static func startVoiceID(for spec: PracticeSpec, voice: VoiceService) -> String? {
        let resolved = voice.resolve(spec.voice)
        let defaultChoice = VoiceChoice(rawValue: Prefs.string(Prefs.defaultVoiceChoice)) ?? .primary
        let choice = spec.voice.isEmpty ? defaultChoice : resolved.choice
        if choice == .primary, let explicit = resolved.explicitID, voice.usesElevenLabs { return explicit }
        return voice.voiceID(for: choice)
    }

    private func breathItem(for phase: BreathPhase) -> SpeechItem {
        VoiceSetup.breathCue(phase, practiceStyle: effectiveStyle)
    }

    var allSpeechItems: [SpeechItem] { timeline.speechItems + breathCueItems }

    var needsVoicePreparation: Bool {
        !voice.missingClips(allSpeechItems, voiceID: resolvedVoiceID).isEmpty
    }

    // MARK: Lifecycle

    /// Starts at once: prepares voice clips (only the first time, with "Start now"), counts down and plays.
    /// The countdown is the arrival moment – the mood before is asked there, never as a gate.
    /// During the countdown it means "start now".
    func begin() {
        if case .countdown = phase {
            skipCountdown()
            return
        }
        guard phase == .ready || phase == .finished else { return }
        runTask?.cancel()
        runTask = nil
        let needsVoice = needsVoicePreparation
        let count = countdownLength
        if needsVoice {
            phase = .preparing
            prepareProgress = 0
            prepareNote = nil
        } else if count > 0 {
            phase = .countdown(count)
        } else {
            startPlayback()
            return
        }
        runTask = Task { @MainActor [weak self] in
            guard let self else { return }
            if needsVoice { await self.prepareVoice() }
            if Task.isCancelled { return }
            await self.countDownAndStart()
        }
    }

    /// "Again" after a finished session: a fresh start right away.
    func again() {
        prepareAgain()
        begin()
    }

    /// Seconds of the countdown: the setting – at least five while the arrival mood is asked on it, and before fast
    /// exhales or long holds (the safety line needs a moment to be read). Switched off stays off: the owner's choice.
    private var countdownLength: Int {
        let setting = max(0, Prefs.int(Prefs.countdown))
        guard setting > 0 else { return 0 }
        if needsSafetyLine { return max(setting, 5) }
        return Prefs.bool(Prefs.moodCheckIn) ? max(setting, 5) : setting
    }

    /// While the voice is still being generated: start right away. Lines that aren't ready yet use the Apple voice;
    /// the rest keeps downloading and is used as soon as it arrives.
    func startWithoutWaiting() {
        guard phase == .preparing else { return }
        runTask?.cancel()
        prefetchInBackground()
        runTask = Task { @MainActor [weak self] in
            await self?.countDownAndStart()
        }
    }

    /// Tapping the countdown starts right away.
    func skipCountdown() {
        guard case .countdown = phase else { return }
        runTask?.cancel()
        runTask = nil
        startPlayback()
    }

    private func countDownAndStart() async {
        // Closed before this ran: never start a session behind a closed player.
        if Task.isCancelled { return }
        let countdown = countdownLength
        if countdown > 0 {
            for n in stride(from: countdown, through: 1, by: -1) {
                phase = .countdown(n)
                Haptics.play(.selection)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
            }
        }
        startPlayback()
    }

    private func prepareVoice() async {
        let items = allSpeechItems
        guard let voiceID = resolvedVoiceID, !voice.missingClips(items, voiceID: voiceID).isEmpty else { return }
        phase = .preparing
        prepareProgress = 0
        prepareNote = nil
        let result = await voice.prepare(items, voiceID: voiceID) { [weak self] value in
            self?.prepareProgress = value
        }
        // Closed, or started without waiting: the lines still missing are not worth a note.
        if Task.isCancelled { return }
        if result.failed > 0 {
            // ElevenLabs was busy for a few lines: they're asked for again while you listen and used once ready.
            if !result.stopped { prefetchInBackground() }
            prepareNote = (result.failed == 1 ? String(localized: "1 line will use the Apple voice.") : String(localized: "\(result.failed) lines will use the Apple voice.")) + " \(result.error ?? "")"
        }
    }

    private func startPlayback() {
        generation += 1
        log = nil
        didLog = false
        saveFailed = false
        startedAt = Date()
        accumulated = 0
        clockStart = Date()
        listenedBefore = 0
        listeningSince = Date()
        sessionTime = 0
        position = 0
        elapsed = 0
        nextEventIndex = 0
        completed = false
        lastInteraction = Date()
        autoDim = Prefs.bool(Prefs.autoDim)
        // The flag is only kept up to date while the observers run: a run that ended while locked must not leave
        // "Again" ticking for events only (the clock would stand still on screen).
        #if os(iOS)
        inBackground = UIApplication.shared.applicationState == .background
        #else
        inBackground = false
        #endif
        // A second run ("Again") starts with fresh breathing cues.
        lastBreathKey = ""
        pausedByInterruption = false
        ambient.volume = Float(Prefs.double(Prefs.ambientVolume))
        ambient.duck(false)
        bells.volume = Float(Prefs.double(Prefs.bellVolume))
        ambient.start(soundscape)
        observeAudioSession()
        BellPlayer.warmUp()
        phase = .playing
        ScreenAwake.keepAwake(keepsScreenOn)
        nowPlaying.activate(.init(
            play: { [weak self] in self?.resume() },
            pause: { [weak self] in self?.pause() },
            toggle: { [weak self] in
                guard let self else { return }
                if self.phase == .playing { self.pause() } else { self.resume() }
            },
            next: { [weak self] in self?.skipForward() },
            previous: { [weak self] in self?.skipBack() },
            seek: { [weak self] time in
                guard let self, self.isActive else { return }
                self.seek(to: time)
            }
        ))
        tick()
        updateNowPlaying()
    }

    private var clockElapsed: TimeInterval {
        guard let clockStart else { return accumulated }
        return accumulated + Date().timeIntervalSince(clockStart)
    }

    /// Moves the session on to now and plans the next moment something happens.
    private func tick() {
        advance()
        scheduleTick()
    }

    /// No polling: the next tick is due at the next event (a line, a bell, a part), the next breathing phase
    /// (haptic, chime, cue) or – while the screen can show it – the next whole second of the clock.
    /// A silent ten-minute timer wakes ~600 times with the screen on and almost never while locked.
    private func scheduleTick() {
        ticker?.invalidate()
        ticker = nil
        guard phase == .playing, duration > 0 else { return }
        let now = position
        var due = duration
        if !inBackground { due = min(due, now.rounded(.down) + 1) }
        let events = timeline.events
        if nextEventIndex < events.count { due = min(due, events[nextEventIndex].time) }
        if let breath { due = min(due, now + breath.remaining) }
        // A hair after the moment, so the event is due when the tick runs.
        let delay = max(0.02, due - now + 0.004)
        // Scheduled on the main run loop, so it fires on the main thread – no Task per tick.
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.005
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    /// Whole seconds for the views.
    private func publishClock() {
        let whole = position.rounded(.down)
        if whole != elapsed { elapsed = whole }
    }

    private func advance() {
        guard phase == .playing else { return }
        // Only segments of zero length (e.g. from an import): there is no end event – end instead of running forever.
        guard duration > 0 else {
            finish(completed: true)
            return
        }
        position = min(clockElapsed, duration)
        let now = position
        publishClock()
        let events = timeline.events
        while nextEventIndex < events.count, events[nextEventIndex].time <= now + 0.001 {
            let event = events[nextEventIndex]
            nextEventIndex += 1
            // Catching up after the app was suspended: skip bells and lines that are long past,
            // and of several due lines only speak the latest.
            let stale = now - event.time > 2.5
            switch event.kind {
            case .bell:
                if stale { continue }
            case .speak:
                if stale { continue }
                if nextEventIndex < events.count,
                   events[nextEventIndex...].contains(where: { e in
                       if case .speak = e.kind { return e.time <= now } else { return false }
                   }) {
                    continue
                }
            case .segmentStart, .end:
                break
            }
            handle(event)
            if phase != .playing { return }
        }
        if let index = timeline.segmentIndex(at: now), index != segmentIndex {
            segmentIndex = index
        }
        updateBreath()
        if autoDim, !inBackground, !eyesClosed, !hasBreathingNow, currentSegment?.kind != .activity,
           Date().timeIntervalSince(lastInteraction) > 25 {
            eyesClosed = true
        }
    }

    /// The lock screen and Control Center extrapolate the time themselves – they only hear about changes
    /// (start, a new part, pause, resume, a jump).
    private func updateNowPlaying() {
        guard isActive else { return }
        nowPlaying.update(title: spec.title, subtitle: currentSegment?.title ?? "", duration: duration, elapsed: position, playing: phase == .playing)
        publishLiveActivity(playing: phase == .playing)
    }

    /// The Live Activity follows the session (iPhone): start, a new part, pause, resume, a jump. Its clock runs by itself.
    private func publishLiveActivity(playing: Bool) {
        #if os(iOS)
        LiveActivityController.shared.updateSession(spec, segmentIndex: segmentIndex, segmentTitle: currentSegment?.title ?? "",
                                                    elapsed: position, duration: duration, paused: !playing)
        #endif
    }

    private var hasBreathingNow: Bool { currentSegment?.kind == .breathe }

    private func handle(_ event: TimelineEvent) {
        switch event.kind {
        case .segmentStart(let index):
            if index > 0 { Haptics.play(.soft) }
            segmentIndex = index
            currentLine = ""
            lastBreathPhase = nil
            updateNowPlaying()
            // Workouts and other activities show a countdown – wake the screen for them.
            if spec.segments.indices.contains(index), spec.segments[index].kind == .activity {
                registerInteraction()
            }
        case .speak(let item):
            say(item)
        case .bell(let sound):
            bells.ring(sound)
        case .end:
            finish(completed: true)
        }
    }

    private func say(_ item: SpeechItem) {
        currentLine = SpeechScript.plainText(item.text)
        ambient.duck(true)
        voice.speak(item, voiceID: resolvedVoiceID, volume: Float(Prefs.double(Prefs.voiceVolume))) { [weak self] in
            self?.ambientEngine?.duck(false)
        }
    }

    private func updateBreath() {
        guard let current = timeline.breath(at: position) else {
            if breath != nil { breath = nil }
            return
        }
        let state = current.pattern.state(at: current.elapsed)
        breath = state
        let key = "\(segmentIndex)-\(state.cycle)-\(state.phase.rawValue)"
        guard key != lastBreathKey else { return }
        lastBreathKey = key
        lastBreathPhase = state.phase
        switch state.phase {
        case .inhale, .topUp: Haptics.play(.soft)
        case .exhale: Haptics.play(.light)
        case .holdIn, .holdOut: Haptics.play(.selection)
        }
        if Prefs.bool(Prefs.breathChimes) {
            switch state.phase {
            case .inhale: bells.chime(.inhale)
            case .exhale: bells.chime(.exhale)
            case .holdIn, .holdOut: bells.chime(.hold)
            case .topUp: break
            }
        }
        // Voice cues for every breath or the first cycles of each breathing segment, unless the voice is busy.
        if state.cycle < Prefs.breathCueCycles, !voice.isSpeaking, current.elapsed > 0.2 || state.cycle == 0 {
            if current.elapsed < 1 && state.cycle == 0 && state.phase == .inhale && !currentLine.isEmpty {
                // The segment intro is about to be spoken – don't talk over it.
                return
            }
            voice.speak(breathItem(for: state.phase), voiceID: resolvedVoiceID, volume: Float(Prefs.double(Prefs.voiceVolume)) * 0.85) { [weak self] in
                self?.ambientEngine?.duck(false)
            }
        }
    }

    // MARK: Controls

    /// Increments on every tap/gesture – the player shows its controls again and restarts the fade-out timer.
    private(set) var interactionCount = 0

    func registerInteraction() {
        lastInteraction = Date()
        interactionCount += 1
        if eyesClosed { eyesClosed = false }
    }

    func togglePlay() {
        registerInteraction()
        switch phase {
        case .playing: pause()
        case .paused: resume()
        case .ready: begin()
        default: break
        }
    }

    func pause() {
        guard phase == .playing else { return }
        accumulated = clockElapsed
        position = min(accumulated, duration)
        clockStart = nil
        listenedBefore = listenedTime
        listeningSince = nil
        phase = .paused
        // Nothing to do while paused – the clock restarts on resume.
        ticker?.invalidate()
        ticker = nil
        voice.pause()
        ambientEngine?.pause()
        bells.pauseAll()
        nowPlaying.update(title: spec.title, subtitle: currentSegment?.title ?? "", duration: duration, elapsed: position, playing: false)
        publishLiveActivity(playing: false)
    }

    func resume() {
        guard phase == .paused else { return }
        clockStart = Date()
        listeningSince = Date()
        phase = .playing
        AudioSessionManager.activate()
        ambientEngine?.resume()
        voice.resume()
        bells.resumeAll()
        tick()
        updateNowPlaying()
    }

    func seek(to time: TimeInterval) {
        let target = max(0, min(time, duration - 0.5))
        voice.stop()
        ambientEngine?.duck(false)
        accumulated = target
        if phase == .playing { clockStart = Date() }
        position = target
        publishClock()
        nextEventIndex = timeline.firstEventIndex(atOrAfter: target)
        segmentIndex = timeline.segmentIndex(at: target) ?? 0
        currentLine = ""
        lastBreathKey = ""
        if phase == .paused {
            // tick() only runs while playing: show where the session now stands (cues and chimes wait for resume).
            breath = timeline.breath(at: target).map { $0.pattern.state(at: $0.elapsed) }
        }
        tick()
        updateNowPlaying()
    }

    func skipForward() {
        guard isActive else { return }
        registerInteraction()
        if let next = timeline.nextSegmentStart(after: position) {
            seek(to: next)
        } else {
            finish(completed: true)
        }
    }

    func skipBack() {
        guard isActive else { return }
        registerInteraction()
        seek(to: timeline.previousSegmentStart(before: position))
    }

    func jump(to index: Int) {
        guard isActive, timeline.starts.indices.contains(index) else { return }
        registerInteraction()
        seek(to: timeline.starts[index])
    }

    func setStyle(_ style: VoiceStyle?) {
        styleOverride = style
        // Only the voice style changes – event times and order stay identical, so the cursor stays put.
        timeline = Timeline(spec: PlayerModel.effectiveSpec(baseSpec, style: style))
        prefetchInBackground()
    }

    func setVoice(_ choice: VoiceChoice) {
        voiceChoice = choice
        prefetchInBackground()
    }

    func setSoundscape(_ kind: Soundscape) {
        soundscape = kind
        if phase == .playing {
            ambient.start(kind)
        } else if phase == .paused {
            ambientEngine?.setSoundscape(kind)
        }
    }

    /// The lines still missing are made in the background – and finished even after the session closes, so the
    /// next time (and on the watch) the whole practice speaks in this voice.
    private func prefetchInBackground() {
        voice.ensureInBackground(allSpeechItems, voiceID: resolvedVoiceID)
    }

    /// Ends the session and (unless `log` is false) writes the journal entry and Apple Health mindful minutes.
    func finish(completed: Bool, log shouldLog: Bool = true) {
        guard phase != .finished else { return }
        runTask?.cancel()
        ticker?.invalidate()
        ticker = nil
        if clockStart != nil {
            position = min(clockElapsed, duration)
            accumulated = position
            clockStart = nil
        }
        elapsed = position
        // Skipping ahead moves the position, not the clock: the journal and Health get the time really spent
        // (otherwise a Health entry could end in the future).
        let played = listenedTime
        listenedBefore = played
        listeningSince = nil
        sessionTime = played
        self.completed = completed
        let wasRunning = startedAt != nil
        phase = .finished
        voice.stop()
        // Ended early: a soft bell only when the session rings bells itself – otherwise the silence stays (the
        // screen already shows that it ended).
        if !completed && hasBells { bells.ring(.soft) }
        if let ambientRef = ambientEngine {
            let finishedGeneration = generation
            Task { @MainActor [weak self] in
                ambientRef.volume = 0
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                if self?.generation == finishedGeneration { ambientRef.stop() }
            }
        }
        ScreenAwake.keepAwake(false)
        nowPlaying.deactivate()
        #if os(iOS)
        LiveActivityController.shared.finishSession(completed: completed)
        #endif
        if completed { Haptics.play(.success) }
        removeObservers()
        if shouldLog, wasRunning, played >= 30, let startedAt {
            // "Saved" only after the save is confirmed. A failed save keeps the entry in the store (with what is
            // typed next) for "Save again".
            if let saved = LibraryService.recordSession(spec: baseSpec, practice: practice, startedAt: startedAt, duration: played, completed: completed, moodBefore: moodBefore, moodAfter: moodAfter, note: note, source: .maria, in: context) {
                log = saved
                didLog = true
            } else {
                log = pendingLog(startedAt: startedAt)
                saveFailed = true
            }
            #if os(iOS)
            let end = startedAt.addingTimeInterval(played)
            Task { await HealthService.shared.saveMindfulSession(start: startedAt, end: end) }
            #endif
        }
    }

    /// Stops everything immediately (closing the player). `log: false` discards a running session.
    func tearDown(log shouldLog: Bool = true) {
        if phase == .playing || phase == .paused {
            finish(completed: false, log: shouldLog)
        }
        #if os(iOS)
        LiveActivityController.shared.endSession()
        #endif
        removeObservers()
        runTask?.cancel()
        // Played (or started without waiting): what is still missing is made in the background.
        if generation > 0 { prefetchInBackground() }
        ticker?.invalidate()
        ticker = nil
        voice.stop()
        bells.stopAll()
        ambientEngine?.stop()
        AudioSessionManager.deactivate()
        saveLogNow()
    }

    private func updateLog() {
        guard let log else { return }
        log.moodAfter = moodAfter
        log.note = note
        // The note changes with every key: save (and sync to iCloud) once typing pauses, not per character.
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled, let self else { return }
            self.saveTask = nil
            if self.saveFailed {
                // Still waiting after a failed save: this save is a retry too – the screen follows when it works.
                self.retrySave()
            } else {
                try? self.context.save()
            }
        }
    }

    /// The mood after the session as State of Mind in Apple Health (only with the switch in Settings on) – one sample
    /// per session, replaced when the mood is changed.
    private func saveMoodToHealth() {
        #if os(iOS)
        guard let log, (1...5).contains(moodAfter) else { return }
        let mood = moodAfter
        let syncID = "maria.mood.\(log.uuid.uuidString).after"
        let spiritual = baseSpec.kind == .prayer
        Task { await HealthService.shared.saveMood(mood, date: Date(), syncID: syncID, spiritual: spiritual) }
        #endif
    }

    /// Writes a pending mood/note change right away (closing the player, "Again").
    private func saveLogNow() {
        guard saveTask != nil else { return }
        saveTask?.cancel()
        saveTask = nil
        try? context.save()
    }

    var loggedEntry: SessionLog? { log }

    /// "Save again" after a failed save. True once the journal entry (with mood and note) is really stored.
    @discardableResult
    func retrySave() -> Bool {
        guard saveFailed else { return didLog }
        saveTask?.cancel()
        saveTask = nil
        if let log {
            log.moodAfter = moodAfter
            log.note = note
        }
        guard LibraryService.retrySave(in: context) else { return false }
        if log == nil, let startedAt, let found = pendingLog(startedAt: startedAt) {
            // Found only now: what was chosen and typed in the meantime goes into it too.
            log = found
            if found.moodAfter != moodAfter || found.note != note {
                found.moodAfter = moodAfter
                found.note = note
                try? context.save()
            }
        }
        saveFailed = false
        didLog = true
        SharedSummary.update(context: context)
        return true
    }

    /// The entry of this run, saved or still waiting in the context after a failed save.
    private func pendingLog(startedAt: Date) -> SessionLog? {
        let start = startedAt
        let externalID = baseSpec.id
        var descriptor = FetchDescriptor<SessionLog>(predicate: #Predicate<SessionLog> { $0.startedAt == start && $0.practiceExternalID == externalID })
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    #if DEBUG
    /// Screenshot mode only: show the completion screen of a full session.
    func debugShowCompletion() {
        startedAt = Date().addingTimeInterval(-baseSpec.duration)
        position = baseSpec.duration
        elapsed = baseSpec.duration
        listenedBefore = baseSpec.duration
        moodBefore = 2
        phase = .playing
        finish(completed: true)
        moodAfter = 4
    }

    /// Screenshot mode only: hold the arrival countdown still.
    func debugHoldCountdown(_ value: Int = 5) {
        runTask?.cancel()
        runTask = nil
        phase = .countdown(value)
    }
    #endif

    /// "Again" after a finished session: back to the start with a fresh check-in (`again()` starts right away).
    func prepareAgain() {
        guard phase == .finished else { return }
        saveLogNow()
        log = nil
        didLog = false
        saveFailed = false
        moodBefore = 0
        moodAfter = 0
        note = ""
        position = 0
        accumulated = 0
        clockStart = nil
        elapsed = 0
        segmentIndex = 0
        currentLine = ""
        breath = nil
        completed = false
        eyesClosed = false
        phase = .ready
    }

    // MARK: Audio session events (iOS)

    private func observeAudioSession() {
        guard observers.isEmpty else { return }
        #if os(iOS)
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let typeRaw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsRaw = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            MainActor.assumeIsolated { self?.handleInterruption(typeRaw: typeRaw, optionsRaw: optionsRaw) }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reasonRaw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            MainActor.assumeIsolated {
                // Headphones removed: pause instead of continuing out loud.
                if reasonRaw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                    self?.pause()
                }
            }
        })
        // Locked: ticks only for events (the clock isn't seen). Back in front: catch up and tick the clock again.
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.inBackground = true }
        })
        observers.append(center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.inBackground = false
                if self.phase == .playing { self.tick() }
            }
        })
        #endif
    }

    #if os(iOS)
    private func handleInterruption(typeRaw: UInt?, optionsRaw: UInt) {
        guard let typeRaw, let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
        switch type {
        case .began:
            pausedByInterruption = phase == .playing
            pause()
        case .ended:
            if pausedByInterruption, AVAudioSession.InterruptionOptions(rawValue: optionsRaw).contains(.shouldResume) {
                resume()
            }
            pausedByInterruption = false
        @unknown default:
            break
        }
    }
    #endif

    private func removeObservers() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
    }
}
