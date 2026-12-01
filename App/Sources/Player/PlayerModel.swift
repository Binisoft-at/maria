import Foundation
import Observation
import SwiftData
import MariaCore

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
    private(set) var elapsed: TimeInterval = 0
    private(set) var segmentIndex: Int = 0
    private(set) var currentLine: String = ""
    private(set) var breath: BreathState?
    private(set) var styleOverride: VoiceStyle?
    private(set) var voiceChoice: VoiceChoice
    private(set) var soundscape: Soundscape
    var moodBefore: Int = 0
    var moodAfter: Int = 0 { didSet { updateLog() } }
    var note: String = "" { didSet { updateLog() } }
    var eyesClosed = false
    var captionsOn: Bool
    private(set) var startedAt: Date?
    private(set) var completed = false

    @ObservationIgnored let voice: VoiceService
    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let ambient = AmbientEngine()
    @ObservationIgnored private let bells = BellPlayer()
    @ObservationIgnored private let nowPlaying = NowPlaying()
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var clockStart: Date?
    @ObservationIgnored private var accumulated: TimeInterval = 0
    @ObservationIgnored private var nextEventIndex = 0
    @ObservationIgnored private var lastBreathPhase: BreathPhase?
    @ObservationIgnored private var lastBreathKey = ""
    @ObservationIgnored private var runTask: Task<Void, Never>?
    @ObservationIgnored private var backgroundPrepare: Task<Void, Never>?
    @ObservationIgnored private var lastInteraction = Date()
    @ObservationIgnored private let explicitVoiceID: String?
    @ObservationIgnored private var lastNowPlayingUpdate: TimeInterval = -10
    @ObservationIgnored private var log: SessionLog?
    @ObservationIgnored private var generation = 0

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
    var progress: Double { duration > 0 ? min(1, elapsed / duration) : 0 }
    var currentSegment: Segment? { spec.segments.indices.contains(segmentIndex) ? spec.segments[segmentIndex] : nil }
    var segmentRemaining: TimeInterval { timeline.segmentRemaining(at: elapsed) }
    var segmentProgress: Double { timeline.segmentProgress(at: elapsed) }
    var effectiveStyle: VoiceStyle { styleOverride ?? baseSpec.style }
    var isActive: Bool { phase == .playing || phase == .paused }
    var hasBreathing: Bool { spec.segments.contains { $0.kind == .breathe } }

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

    private var breathCueItems: [SpeechItem] {
        guard hasBreathing, Prefs.int(Prefs.breathVoiceCycles) > 0 else { return [] }
        var phases = Set<BreathPhase>()
        for segment in spec.segments where segment.kind == .breathe {
            for p in (segment.breath ?? .coherent).phases { phases.insert(p.phase) }
        }
        return BreathPhase.allCases.filter { phases.contains($0) }.map { breathItem(for: $0) }
    }

    private func breathItem(for phase: BreathPhase) -> SpeechItem {
        SpeechItem(id: "breath-\(phase.rawValue)", text: phase.spokenCue, style: effectiveStyle == .motivational ? .neutral : .calm)
    }

    var allSpeechItems: [SpeechItem] { timeline.speechItems + breathCueItems }

    var needsVoicePreparation: Bool {
        !voice.missingClips(allSpeechItems, voiceID: resolvedVoiceID).isEmpty
    }

    // MARK: Lifecycle

    /// Prepares voice clips (if needed), counts down and starts.
    func begin() {
        guard phase == .ready || phase == .finished else { return }
        runTask?.cancel()
        runTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.prepareVoice()
            if Task.isCancelled { return }
            let countdown = Prefs.int(Prefs.countdown)
            if countdown > 0 {
                for n in stride(from: countdown, through: 1, by: -1) {
                    self.phase = .countdown(n)
                    Haptics.play(.selection)
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    if Task.isCancelled { return }
                }
            }
            self.startPlayback()
        }
    }

    private func prepareVoice() async {
        let items = allSpeechItems
        guard let voiceID = resolvedVoiceID, !voice.missingClips(items, voiceID: voiceID).isEmpty else { return }
        phase = .preparing
        prepareProgress = 0
        let result = await voice.prepare(items, voiceID: voiceID) { [weak self] value in
            self?.prepareProgress = value
        }
        if result.failed > 0 {
            prepareNote = "\(result.failed) line\(result.failed == 1 ? "" : "s") will use the Apple voice. \(result.error ?? "")"
        }
    }

    private func startPlayback() {
        generation += 1
        log = nil
        startedAt = Date()
        accumulated = 0
        clockStart = Date()
        elapsed = 0
        nextEventIndex = 0
        completed = false
        lastInteraction = Date()
        ambient.volume = Float(Prefs.double(Prefs.ambientVolume))
        bells.volume = Float(Prefs.double(Prefs.bellVolume))
        ambient.start(soundscape)
        BellPlayer.warmUp()
        phase = .playing
        ScreenAwake.keepAwake(hasBreathing)
        nowPlaying.activate(.init(
            play: { [weak self] in self?.resume() },
            pause: { [weak self] in self?.pause() },
            next: { [weak self] in self?.skipForward() },
            previous: { [weak self] in self?.skipBack() }
        ))
        startTicker()
        tick()
    }

    private func startTicker() {
        ticker?.invalidate()
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private var clockElapsed: TimeInterval {
        guard let clockStart else { return accumulated }
        return accumulated + Date().timeIntervalSince(clockStart)
    }

    private func tick() {
        guard phase == .playing else { return }
        elapsed = min(clockElapsed, duration)
        let events = timeline.events
        while nextEventIndex < events.count, events[nextEventIndex].time <= elapsed + 0.001 {
            let event = events[nextEventIndex]
            nextEventIndex += 1
            // When catching up (e.g. after the app was suspended) only speak the latest line.
            if case .speak = event.kind,
               nextEventIndex < events.count,
               events[nextEventIndex...].contains(where: { e in
                   if case .speak = e.kind { return e.time <= self.elapsed } else { return false }
               }) {
                continue
            }
            handle(event)
            if phase != .playing { return }
        }
        if let index = timeline.segmentIndex(at: elapsed), index != segmentIndex {
            segmentIndex = index
        }
        updateBreath()
        if Prefs.bool(Prefs.autoDim), !eyesClosed, !hasBreathingNow, Date().timeIntervalSince(lastInteraction) > 25 {
            eyesClosed = true
        }
        if elapsed - lastNowPlayingUpdate > 5 {
            lastNowPlayingUpdate = elapsed
            nowPlaying.update(title: spec.title, subtitle: currentSegment?.title ?? "", duration: duration, elapsed: elapsed, playing: true)
        }
    }

    private var hasBreathingNow: Bool { currentSegment?.kind == .breathe }

    private func handle(_ event: TimelineEvent) {
        switch event.kind {
        case .segmentStart(let index):
            if index > 0 { Haptics.play(.soft) }
            segmentIndex = index
            currentLine = ""
            lastBreathPhase = nil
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
            self?.ambient.duck(false)
        }
    }

    private func updateBreath() {
        guard let current = timeline.breath(at: elapsed) else {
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
        // Voice cues for the first cycles of each breathing segment, unless the voice is busy.
        if state.cycle < Prefs.int(Prefs.breathVoiceCycles), !voice.isSpeaking, current.elapsed > 0.2 || state.cycle == 0 {
            if current.elapsed < 1 && state.cycle == 0 && state.phase == .inhale && !currentLine.isEmpty {
                // The segment intro is about to be spoken – don't talk over it.
                return
            }
            voice.speak(breathItem(for: state.phase), voiceID: resolvedVoiceID, volume: Float(Prefs.double(Prefs.voiceVolume)) * 0.85) { [weak self] in
                self?.ambient.duck(false)
            }
        }
    }

    // MARK: Controls

    func registerInteraction() {
        lastInteraction = Date()
        if eyesClosed { eyesClosed = false }
    }

    func togglePlay() {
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
        clockStart = nil
        phase = .paused
        voice.pause()
        ambient.pause()
        bells.pauseAll()
        nowPlaying.update(title: spec.title, subtitle: currentSegment?.title ?? "", duration: duration, elapsed: elapsed, playing: false)
    }

    func resume() {
        guard phase == .paused else { return }
        clockStart = Date()
        phase = .playing
        AudioSessionManager.activate()
        ambient.resume()
        voice.resume()
        bells.resumeAll()
        lastNowPlayingUpdate = -10
    }

    func seek(to time: TimeInterval) {
        let target = max(0, min(time, duration - 0.5))
        voice.stop()
        ambient.duck(false)
        accumulated = target
        if phase == .playing { clockStart = Date() }
        elapsed = target
        nextEventIndex = timeline.firstEventIndex(atOrAfter: target)
        segmentIndex = timeline.segmentIndex(at: target) ?? 0
        currentLine = ""
        lastBreathKey = ""
        lastNowPlayingUpdate = -10
        tick()
    }

    func skipForward() {
        registerInteraction()
        if let next = timeline.nextSegmentStart(after: elapsed) {
            seek(to: next)
        } else {
            finish(completed: true)
        }
    }

    func skipBack() {
        registerInteraction()
        seek(to: timeline.previousSegmentStart(before: elapsed))
    }

    func jump(to index: Int) {
        guard timeline.starts.indices.contains(index) else { return }
        registerInteraction()
        seek(to: timeline.starts[index])
    }

    func setStyle(_ style: VoiceStyle?) {
        styleOverride = style
        timeline = Timeline(spec: PlayerModel.effectiveSpec(baseSpec, style: style))
        nextEventIndex = timeline.firstEventIndex(atOrAfter: elapsed + 0.01)
        prefetchInBackground()
    }

    func setVoice(_ choice: VoiceChoice) {
        voiceChoice = choice
        prefetchInBackground()
    }

    func setSoundscape(_ kind: Soundscape) {
        soundscape = kind
        if isActive { ambient.start(kind) }
    }

    private func prefetchInBackground() {
        backgroundPrepare?.cancel()
        let items = allSpeechItems
        guard let voiceID = resolvedVoiceID else { return }
        backgroundPrepare = Task { @MainActor [weak self] in
            _ = await self?.voice.prepare(items, voiceID: voiceID) { _ in }
        }
    }

    /// Ends the session and writes the journal entry (and Apple Health mindful minutes).
    func finish(completed: Bool) {
        guard phase != .finished else { return }
        runTask?.cancel()
        ticker?.invalidate()
        ticker = nil
        if clockStart != nil { elapsed = min(clockElapsed, duration) }
        self.completed = completed
        let wasRunning = startedAt != nil
        phase = .finished
        voice.stop()
        if !completed { bells.ring(.soft) }
        let ambientRef = ambient
        let finishedGeneration = generation
        Task { @MainActor [weak self] in
            ambientRef.volume = 0
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if self?.generation == finishedGeneration { ambientRef.stop() }
        }
        ScreenAwake.keepAwake(false)
        nowPlaying.deactivate()
        if completed { Haptics.play(.success) }
        if wasRunning, elapsed >= 30, let startedAt {
            log = LibraryService.logSession(spec: baseSpec, practice: practice, startedAt: startedAt, duration: elapsed, completed: completed, moodBefore: moodBefore, moodAfter: moodAfter, note: note, source: .maria, in: context)
            #if os(iOS)
            let end = startedAt.addingTimeInterval(elapsed)
            Task { await HealthService.shared.saveMindfulSession(start: startedAt, end: end) }
            #endif
        }
    }

    /// Stops everything immediately (closing the player).
    func tearDown() {
        if phase == .playing || phase == .paused {
            finish(completed: false)
        }
        runTask?.cancel()
        backgroundPrepare?.cancel()
        ticker?.invalidate()
        voice.stop()
        bells.stopAll()
        ambient.stop()
        AudioSessionManager.deactivate()
    }

    private func updateLog() {
        guard let log else { return }
        log.moodAfter = moodAfter
        log.note = note
        try? context.save()
    }

    var loggedEntry: SessionLog? { log }
}
