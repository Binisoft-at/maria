import Foundation
import AVFoundation
import MediaPlayer
import Observation
import SwiftData
import MariaCore

/// Runs the morning routine on iPhone and Mac: one step after another with its own clock – the time left spoken,
/// ticks and counted last seconds for timers and the plank, Wim Hof rounds, prayer parts, recordings and affirmations
/// over music – and at the end the run for the summary (local records, one journal session for the streak).
///
/// Every step clearly begins (ready, a short countdown for timed steps), clearly ends (a short done moment with its
/// result, a bell and a word) and stays reachable: Back, "Undo" right after going on, and a tap on a finished step
/// bring it back with its time, so it can go on from there or start over. The steps still ahead can be reordered.
@MainActor
@Observable
final class RoutineRunModel: Identifiable {
    enum StepState: Equatable {
        case ready
        case countdown(Int)
        case running
        /// The step just ended: a short, clear moment with its result before the next step is ready.
        case done
    }

    enum Phase: Equatable {
        case running
        case finished
    }

    /// The big button of the current moment.
    enum PrimaryAction: Equatable {
        case start
        /// Back at a step that was left half-way: on from where it was.
        case resume
        /// During the countdown: start right away.
        case startNow
        case done
        case breathe
        /// A prayer shown as text: the next part.
        case next(isLast: Bool)
        /// The done moment: on to the next step now (or to the summary after the last one).
        case advance(isLast: Bool)
        case none

        var title: String {
            switch self {
            case .start: return tr("Start", "Starten")
            case .resume: return tr("Continue", "Weitermachen")
            case .startNow: return tr("Start now", "Jetzt starten")
            case .done: return tr("Done", "Erledigt")
            case .breathe: return tr("Breathe", "Atmen")
            case .next(let isLast): return isLast ? tr("Finish", "Fertig") : tr("Next", "Weiter")
            case .advance(let isLast): return isLast ? tr("Finish", "Abschließen") : tr("Next step", "Nächster Schritt")
            case .none: return ""
            }
        }

        var symbol: String {
            switch self {
            case .start, .startNow, .resume: return "play.fill"
            case .done: return "checkmark"
            case .breathe: return "wind"
            case .next(let isLast): return isLast ? "checkmark" : "arrow.right"
            case .advance(let isLast): return isLast ? "flag.checkered" : "arrow.right"
            case .none: return "circle"
            }
        }
    }

    /// Where an audio step (incantations) is.
    enum AudioStage: Equatable {
        case idle
        case file(Int)
        case line(index: Int, round: Int)
        case gap(index: Int, round: Int, until: TimeInterval)
        case finished
    }

    /// Where a prayer part is.
    enum PartStage: Equatable {
        /// Read aloud; ends when the voice has finished.
        case speaking
        /// A short breath after the spoken text.
        case settling(until: TimeInterval)
        /// Marked by a sound, timed by the part's seconds.
        case timed
        /// Text on screen – you go on with "Next".
        case manual
    }

    /// The short moment after a step ended: what you did, and what comes next.
    struct DoneMoment: Equatable, Identifiable {
        let id = UUID()
        let stepID: String
        let title: String
        let seconds: TimeInterval
        /// "New record!", "3 rounds · longest hold 1:32" – may be empty.
        let line: String
        let nextTitle: String?
        let at: Date
    }

    /// "On to “Teeth” · Undo" – for a few seconds after going on with a tap.
    struct UndoOffer: Equatable, Identifiable {
        let id = UUID()
        let stepID: String
        let text: String
    }

    /// Where a step was left – going back continues there.
    struct Resume: Equatable {
        var elapsed: TimeInterval
        /// Seconds since the routine started when the step began.
        var start: TimeInterval
        /// A timer's length at the time.
        var target: Int
        var part: Int
        var round: Int
        var holds: [TimeInterval]
        var breaths: Int
        /// It ran to its natural end (all parts, all rounds, the timer's goal).
        var complete: Bool
    }

    /// How the routine goes on after a step: after a tap an undo is offered for a few seconds.
    private enum Advance {
        case auto
        case done
        case skipped
    }

    /// Seconds the done moment stays before the next step is ready.
    static let doneMomentSeconds: TimeInterval = 2.6
    /// Seconds "Undo" stays after going on.
    static let undoSeconds: TimeInterval = 6

    let id = UUID()
    let routine: Routine
    /// The steps that run: the routine's active steps that have something to play – the ones still ahead can be
    /// reordered for this run.
    private(set) var steps: [RoutineStep]
    /// Active steps with nothing to play yet (a prayer without text, incantations without lines or audio): left out
    /// of this run with a quiet note and an "Add". Filled in while the routine runs, they join the steps still ahead.
    private(set) var leftOut: [RoutineStep]

    private(set) var phase: Phase = .running
    private(set) var index = 0
    private(set) var stepState: StepState = .ready
    private(set) var isPaused = false
    private(set) var hasStarted = false
    private(set) var startedAt = Date()
    private(set) var endedAt: Date?
    /// Active seconds of the whole routine (without pauses).
    private(set) var totalElapsed: TimeInterval = 0
    /// Active seconds of the current step since it started running, in whole seconds: the screen redraws once a
    /// second. The edge glow and breaths that move smoothly read `stepSeconds(at:)` inside their own TimelineView.
    private(set) var stepElapsed: TimeInterval = 0
    /// Results per step (done or skipped), by step id – `results` has them in the steps' order.
    private(set) var stepResults: [String: RoutineStepResult] = [:]
    /// Where steps were left (finished, or left half-way to look at an earlier one) – going back continues there.
    private(set) var resumes: [String: Resume] = [:]
    /// The current step can go on from here (after going back): "Continue" instead of "Start".
    private(set) var resumePoint: TimeInterval?
    /// The result the current step had before you came back to it – kept unless the step is finished again.
    private(set) var earlierResult: RoutineStepResult?
    /// The step just ended (shown for a moment).
    private(set) var doneMoment: DoneMoment?
    /// "Undo" right after going on.
    private(set) var undoOffer: UndoOffer?
    /// The overview of the steps (and their order) is open.
    var isOverviewShown = false
    /// The order of the steps ahead was changed in this run.
    private(set) var orderChanged = false
    /// Timer: the length picked before the start (one of the quick choices).
    private(set) var chosenTarget: Int = 0
    /// The last spoken line of guidance.
    private(set) var caption = ""

    // Breathing
    private(set) var plan: WimHofPlan?
    private(set) var blockIndex = 0
    /// Seconds of the current breathing block, whole seconds (the glow reads `blockSeconds(at:)` / `wimHofBreath(at:)`).
    private(set) var blockElapsed: TimeInterval = 0
    /// The breath the engine last acted on – not observed, it changes all the time.
    @ObservationIgnored private(set) var breath: WimHofBreath?
    private(set) var holds: [TimeInterval] = []
    private(set) var breathsTaken = 0

    // Prayer
    private(set) var partIndex = 0
    private(set) var partStage: PartStage = .manual
    /// Seconds of the current prayer part, whole seconds.
    private(set) var partElapsed: TimeInterval = 0

    // Audio
    private(set) var audioStage: AudioStage = .idle
    /// The recording or affirmation playing now.
    private(set) var audioLine = ""

    /// Bests of earlier runs on this device (the plank shows its record while you hold).
    private(set) var records = RoutineBests()
    /// How long each step usually takes you (median of your last runs on this device) – what the frame expects.
    private(set) var usual: [String: TimeInterval] = [:]

    // Summary
    private(set) var run: RoutineRun?
    private(set) var previousBest = RoutineBests()
    private(set) var streak = 0
    private(set) var didLog = false
    var moodAfter = 0 {
        didSet {
            updateLog()
            if moodAfter != oldValue { saveMoodToHealth() }
        }
    }
    var note = "" { didSet { updateLog(debounced: true) } }
    #if DEBUG
    /// Screenshot mode: a made-up pulse curve (never real Health data).
    var debugHeartSamples: [HeartRateSample]?
    #endif

    @ObservationIgnored let voice: VoiceService
    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let bells = BellPlayer()
    @ObservationIgnored private let music = RoutineMusicPlayer()
    @ObservationIgnored private var filePlayer: AVAudioPlayer?
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var routineClock = RoutineClock()
    @ObservationIgnored private var stepClock = RoutineClock()
    /// Seconds since the routine started (wall clock) when the current step began to run – matches pulse readings.
    @ObservationIgnored private var stepStartOffset: TimeInterval = 0
    @ObservationIgnored private var countdownEnd: Date?
    /// Timers and challenges: the time left, ticks, the counted last seconds, the goal and what comes after it.
    @ObservationIgnored private var timeCues: [RoutineTimeCue] = []
    /// The precise clocks the engine works with (`stepElapsed`, `blockElapsed`, `partElapsed` are their whole seconds).
    @ObservationIgnored private var stepNow: TimeInterval = 0
    @ObservationIgnored private var blockNow: TimeInterval = 0
    @ObservationIgnored private var partNow: TimeInterval = 0
    /// A prayer or recording starts by itself once its title has been spoken.
    @ObservationIgnored private var autoStartPending = false
    @ObservationIgnored private var nextCue = 0
    @ObservationIgnored private var blockStart: TimeInterval = 0
    @ObservationIgnored private var blockCues: [RoutineCue] = []
    @ObservationIgnored private var nextBlockCue = 0
    @ObservationIgnored private var partStart: TimeInterval = 0
    @ObservationIgnored private var audioStageStart: TimeInterval = 0
    @ObservationIgnored private var audioFiles: [RoutineAudioFile] = []
    @ObservationIgnored private var speechToken = 0
    /// A prayer part or affirmation is being read (not a title or time cue) – it ends with its step.
    @ObservationIgnored private var contentSpeaking = false
    @ObservationIgnored private var guidanceQueue: [SpeechItem] = []
    @ObservationIgnored private var doneUntil: Date?
    @ObservationIgnored private var undoUntil: Date?
    @ObservationIgnored private var pendingAdvance: Advance = .auto
    @ObservationIgnored private var log: SessionLog?
    @ObservationIgnored private var logSaveTask: Task<Void, Never>?
    @ObservationIgnored private let remote = RoutineRemote()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var pausedByInterruption = false
    /// Screenshot runs stay silent.
    @ObservationIgnored private var muted = false
    /// The run rang a bell or chime of its own – only then does an early end ring one.
    @ObservationIgnored private var rangBell = false

    init(routine: Routine, voice: VoiceService, context: ModelContext) {
        self.routine = routine
        self.steps = routine.activeSteps.filter { !$0.isEmpty }
        self.leftOut = routine.activeSteps.filter { $0.isEmpty }
        self.voice = voice
        self.context = context
        if let first = steps.first {
            chosenTarget = Self.rememberedTarget(for: first)
        }
        let history = RoutineHistory.load().filter { $0.routineID == routine.id }
        records = RoutineBests.from(history)
        usual = RoutineTimeRing.usualSeconds(history)
    }

    // MARK: Derived

    var currentStep: RoutineStep? { steps.indices.contains(index) ? steps[index] : nil }
    var isActive: Bool { hasStarted && phase == .running }
    var isEmptyRoutine: Bool { steps.isEmpty }
    /// Recordings of the current audio step that are on this device.
    var audioFileCount: Int { audioFiles.count }

    /// The results so far, in the order of the steps.
    var results: [RoutineStepResult] { steps.compactMap { stepResults[$0.id] } }

    /// Back is possible: from the done moment (the step just finished), right after going on (undo), or to the step
    /// before.
    var canGoBack: Bool {
        guard isActive else { return false }
        return stepState == .done || undoOffer != nil || index > 0
    }

    /// A finished step (or one left half-way) can be gone back to with a tap.
    func canJump(to i: Int) -> Bool {
        guard isActive, steps.indices.contains(i), i != index else { return false }
        let id = steps[i].id
        return stepResults[id] != nil || resumes[id] != nil
    }

    /// Back at a finished step: Skip keeps its earlier result ("Keep as it was").
    var isRevisit: Bool { earlierResult != nil }

    private var finishedFlags: [Bool] { steps.map { stepResults[$0.id] != nil } }

    /// The step that comes after this one (the next without a result).
    private var nextIndex: Int? { RoutineFlow.nextPending(after: index, finished: finishedFlags) }
    var nextStep: RoutineStep? { nextIndex.map { steps[$0] } }

    /// The steps still ahead (after this one, without a result) – their order can change for this run.
    var upcomingIndices: [Int] { RoutineFlow.upcoming(current: index, finished: finishedFlags) }
    var upcomingSteps: [RoutineStep] { upcomingIndices.map { steps[$0] } }

    /// A step's result – for the current step after going back, the one it had before.
    func result(at i: Int) -> RoutineStepResult? {
        guard steps.indices.contains(i) else { return nil }
        return stepResults[steps[i].id] ?? (i == index ? earlierResult : nil)
    }

    /// Timer: the picked length; challenge: the step's target.
    var target: Int {
        guard let step = currentStep else { return 0 }
        return step.kind == .timer ? max(1, chosenTarget) : max(1, step.seconds)
    }

    var remaining: TimeInterval { max(0, Double(target) - stepElapsed) }
    var isOvertime: Bool { stepState == .running && stepElapsed >= Double(target) }

    /// The last ten seconds of a timer or challenge (the edge flares once a second, the digits warm up).
    var isFinalStretch: Bool {
        guard stepState == .running, let step = currentStep, step.hasTarget else { return false }
        let left = Double(target) - stepElapsed
        return left > 0 && left <= Double(RoutineCountdown.finalStretch)
    }

    /// Active seconds of the routine at this moment – read once (the end dialog), without redrawing every second.
    var activeSecondsNow: TimeInterval {
        phase == .running ? routineClock.elapsed(Date()) : totalElapsed
    }

    var currentBlock: WimHofBlock? {
        guard let plan, plan.blocks.indices.contains(blockIndex) else { return nil }
        return plan.blocks[blockIndex]
    }

    /// Seconds of the current breathing block; nil while holding (until you tap).
    var blockDuration: TimeInterval? { currentBlock.flatMap { plan?.duration(of: $0) } }

    var currentPart: PrayerPart? {
        guard let step = currentStep, step.kind == .prayer, step.prayer.parts.indices.contains(partIndex) else { return nil }
        return step.prayer.parts[partIndex]
    }

    /// The position changed with this part (or the prayer starts with one).
    var postureChanged: Bool {
        guard let step = currentStep, let part = currentPart, !part.posture.isEmpty else { return false }
        guard partIndex > 0 else { return true }
        return step.prayer.parts[partIndex - 1].posture != part.posture
    }

    func status(of stepIndex: Int) -> RoutineStepResult.Status? {
        steps.indices.contains(stepIndex) ? stepResults[steps[stepIndex].id]?.status : nil
    }

    /// 0 … 1 inside the current step (for the progress strip); nil when there is no measure.
    var stepProgress: Double? {
        guard let step = currentStep else { return 0 }
        if stepState == .done { return 1 }
        guard stepState == .running else {
            guard let resumePoint, step.hasTarget else { return 0 }
            return min(1, resumePoint / Double(max(1, target)))
        }
        if step.isEmpty { return nil }
        switch step.kind {
        case .check: return nil
        case .timer, .challenge: return min(1, stepElapsed / Double(max(1, target)))
        case .breathing:
            guard let plan, !plan.blocks.isEmpty else { return 0 }
            let within = blockDuration.map { min(1, blockElapsed / max(1, $0)) } ?? 0.5
            return min(1, (Double(blockIndex) + within) / Double(plan.blocks.count))
        case .prayer:
            let count = max(1, step.prayer.parts.count)
            let seconds = currentPart?.seconds ?? 1
            return min(1, (Double(partIndex) + min(1, partElapsed / max(1, seconds))) / Double(count))
        case .audio:
            let lines = step.affirmations.lines
            let rounds = max(1, step.affirmations.repeats)
            let total = Double(audioFiles.count + lines.count * rounds)
            guard total > 0 else { return nil }
            switch audioStage {
            case .idle: return 0
            case .file(let i): return Double(i) / total
            case .line(let i, let round), .gap(let i, let round, _): return Double(audioFiles.count + round * lines.count + i) / total
            case .finished: return 1
            }
        }
    }

    var primaryAction: PrimaryAction {
        guard phase == .running, let step = currentStep else { return .none }
        switch stepState {
        case .ready: return resumePoint != nil ? .resume : .start
        case .countdown: return .startNow
        case .done: return .advance(isLast: nextIndex == nil)
        case .running:
            if step.isEmpty { return .done }
            switch step.kind {
            case .breathing:
                if case .retention = currentBlock { return .breathe }
                return .done
            case .prayer:
                if step.prayer.mode == .text { return .next(isLast: partIndex + 1 >= step.prayer.parts.count) }
                return .done
            default:
                return .done
            }
        }
    }

    // MARK: Voice before the start

    /// 0 … 1 while the voice is being made before the first line; nil otherwise.
    private(set) var voiceProgress: Double?
    /// Lines that couldn't be made (and why) – shown under the routine, the Apple voice speaks them.
    private(set) var voiceNote: String?
    @ObservationIgnored private var voiceTask: Task<Void, Never>?

    /// Every line this routine can say, in the order it says them.
    private var voiceItems: [SpeechItem] { RoutinePhrases.items(for: routine) }

    /// Starts – after making the voice when lines are missing (a prayer read for the first time, a line you
    /// edited), so the routine speaks in one voice from the first word. Made once, kept for good, sent to the watch.
    func prepareAndStart() {
        // Nothing to play (the screen offers "Add" instead): nothing to start.
        guard !hasStarted, voiceTask == nil, !steps.isEmpty else { return }
        let items = voiceItems
        guard routine.voice, let voiceID, voice.usesElevenLabs, !voice.missingClips(items, voiceID: voiceID).isEmpty else {
            start()
            return
        }
        voiceProgress = 0
        voiceTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let result = await self.voice.prepare(items, voiceID: voiceID) { [weak self] value in
                self?.voiceProgress = value
            }
            guard !Task.isCancelled else { return }
            self.voiceTask = nil
            self.voiceProgress = nil
            if result.failed > 0 {
                self.voiceNote = (result.failed == 1 ? tr("1 line uses the Apple voice.", "1 Satz spricht die Apple-Stimme.")
                                  : tr("\(result.failed) lines use the Apple voice.", "\(result.failed) Sätze spricht die Apple-Stimme."))
                    + " " + (result.error ?? "")
            }
            self.start()
        }
    }

    /// "Start now" while the voice is still being made: lines not ready yet use the Apple voice, the rest is
    /// finished in the background for next time.
    func startWithoutWaiting() {
        guard voiceTask != nil else { return }
        voiceTask?.cancel()
        voiceTask = nil
        voiceProgress = nil
        start()
    }

    // MARK: Left-out steps

    /// A left-out step got its text or recordings while the routine ran (via "Add"): it joins the steps still
    /// ahead, in the routine's order. Called when the routine screen comes back and when a routine is saved.
    func adoptAddedContent() {
        guard phase == .running, !leftOut.isEmpty,
              let stored = RoutineStore.shared.routine(routine.id) else { return }
        let resolved = RoutineStore.shared.resolved(stored)
        let fresh = resolved.activeSteps
        let filled = leftOut.compactMap { old in fresh.first { $0.id == old.id && !$0.isEmpty } }
        guard !filled.isEmpty else { return }
        leftOut.removeAll { old in filled.contains { $0.id == old.id } }
        let order = fresh.map(\.id)
        func rank(_ id: String) -> Int { order.firstIndex(of: id) ?? Int.max }
        // Never before the step running now (or one already done).
        let firstAhead = hasStarted ? min(steps.count, index + 1) : 0
        for step in filled {
            var position = steps.count
            if firstAhead < steps.count {
                for i in firstAhead..<steps.count where rank(steps[i].id) > rank(step.id) {
                    position = i
                    break
                }
            }
            steps.insert(step, at: position)
        }
        // The new lines are made in the background (what exists already is kept); until then the Apple voice reads them.
        if routine.voice { voice.ensureInBackground(RoutinePhrases.items(for: resolved), voiceID: voiceID) }
        Haptics.play(.success)
        // It had nothing to play at all (its "Add" screen was open) and now has: it starts like any other start.
        if !hasStarted {
            if let first = steps.first { chosenTarget = Self.rememberedTarget(for: first) }
            prepareAndStart()
        }
    }

    // MARK: Lifecycle

    func start() {
        guard !hasStarted, !steps.isEmpty else { return }
        hasStarted = true
        // Whatever is still missing (started without waiting, a line that failed) is made in the background.
        if routine.voice { voice.ensureInBackground(voiceItems, voiceID: voiceID) }
        startedAt = Date()
        routineClock = RoutineClock()
        routineClock.start(startedAt)
        bells.volume = Float(Prefs.double(Prefs.bellVolume))
        BellPlayer.warmUp()
        AudioSessionManager.activate()
        // The screen stays on for the whole run – also paused, also in a cold shower with wet hands.
        ScreenAwake.keepAwake(true)
        observeAudioSession()
        startTicker()
        // AirPods, lock screen, Control Center: pause and resume, "next" is the big button (in a prayer the next
        // part), "previous" goes back.
        remote.activate(.init(
            play: { [weak self] in self?.resume() },
            pause: { [weak self] in self?.pause() },
            toggle: { [weak self] in self?.togglePause() },
            next: { [weak self] in self?.remoteNext() },
            previous: { [weak self] in self?.previousStep() }
        ))
        if let opening = RoutineSpeech.opening(routine) { speakGuidance(opening) }
        enterStep(0)
        // Starting is instant: the first step begins at once – timers with their short countdown, a prayer or a
        // recording right after its title.
        autoStartCurrent()
    }

    /// Starts the current step without a tap: timed steps count down now, spoken ones wait for the voice to finish.
    private func autoStartCurrent() {
        guard phase == .running, stepState == .ready, let step = currentStep else { return }
        switch step.kind {
        case .prayer, .audio:
            if voice.isSpeaking || !guidanceQueue.isEmpty {
                autoStartPending = true
            } else {
                startStep()
            }
        case .timer, .challenge, .breathing:
            startStep()
        case .check:
            break
        }
    }

    private func startTicker() {
        ticker?.invalidate()
        // The timer runs on the main run loop, so the tick can run right here (no task per tick).
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    /// A step begins: ready (its name is said), or – water, teeth – running at once. Back at a step, it waits for
    /// "Continue" or "Start over".
    private func enterStep(_ i: Int, announce: Bool = true) {
        guard steps.indices.contains(i) else { return }
        index = i
        let step = steps[i]
        // Back at a finished step: its result waits aside – kept unless the step is finished again.
        if let result = stepResults[step.id] {
            earlierResult = result
            stepResults[step.id] = nil
        } else {
            earlierResult = nil
        }
        stepState = .ready
        autoStartPending = false
        stepNow = 0
        stepElapsed = 0
        countdownEnd = nil
        timeCues = []
        nextCue = 0
        plan = nil
        blockIndex = 0
        blockNow = 0
        blockElapsed = 0
        breath = nil
        holds = []
        breathsTaken = 0
        partIndex = 0
        partNow = 0
        partElapsed = 0
        partStage = .manual
        audioStage = .idle
        audioLine = ""
        caption = ""
        doneMoment = nil
        doneUntil = nil
        chosenTarget = Self.rememberedTarget(for: step)
        let resume = resumes[step.id]
        if let resume, step.kind == .timer { chosenTarget = max(1, resume.target) }
        resumePoint = resume.flatMap { canContinue(step, from: $0) ? $0.elapsed : nil }
        if let resumePoint {
            stepNow = resumePoint
            stepElapsed = resumePoint.rounded(.down)
        }
        guidanceQueue.removeAll()
        if announce { speakGuidance(step.displayTitle, queued: true) }
        updateNowPlaying()
        Haptics.play(.soft)
        ScreenAwake.keepAwake(true)
        // Water and teeth (and steps with nothing to play yet) simply run until you tick them off.
        if (step.kind == .check || step.isEmpty) && earlierResult == nil && resume == nil { beginRunning() }
    }

    /// A step that was left can go on from where it was – not a recording (it starts again) and not a timer that
    /// already ended itself at its goal.
    private func canContinue(_ step: RoutineStep, from resume: Resume) -> Bool {
        guard resume.elapsed >= 1 else { return false }
        switch step.kind {
        case .check, .challenge: return true
        case .timer: return !(step.autoFinish && resume.complete)
        case .breathing, .prayer: return !resume.complete
        case .audio: return false
        }
    }

    /// The step runs – from the start, or on from where it was left.
    private func beginRunning(from resume: Resume? = nil) {
        guard let step = currentStep else { return }
        countdownEnd = nil
        stepState = .running
        let now = Date()
        let from = resume?.elapsed ?? 0
        stepClock = RoutineClock()
        stepClock.start(now.addingTimeInterval(-from))
        if isPaused { stepClock.pause(now) }
        autoStartPending = false
        resumePoint = nil
        stepNow = from
        stepElapsed = from.rounded(.down)
        stepStartOffset = resume?.start ?? now.timeIntervalSince(startedAt)
        publishLiveActivity()
        if step.music.isOn { music.play(step.music) }
        guard !step.isEmpty else { return }
        switch step.kind {
        case .timer, .challenge:
            timeCues = RoutineCountdown.cues(for: step, target: target)
            nextCue = timeCues.firstIndex { $0.at > from + 0.001 } ?? timeCues.count
            if step.kind == .timer { UserDefaults.standard.set(chosenTarget, forKey: Self.targetKey(step.id)) }
        case .breathing:
            let plan = WimHofPlan(step.breathing)
            self.plan = plan
            let round = max(1, resume?.round ?? 1)
            let first = plan.blocks.firstIndex(of: .breaths(round: round)) ?? 0
            holds = Array((resume?.holds ?? []).prefix(max(0, round - 1)))
            breathsTaken = min(resume?.breaths ?? 0, (round - 1) * max(1, step.breathing.breaths))
            startBlock(first)
        case .prayer:
            let last = max(0, step.prayer.parts.count - 1)
            startPart(min(resume?.part ?? 0, last))
        case .audio:
            startAudio()
        case .check:
            break
        }
    }

    // MARK: Tick

    private func tick() {
        guard phase == .running, hasStarted, !isPaused else { return }
        let now = Date()
        // The routine's clock shows whole seconds – no need to redraw the screen ten times a second for it.
        let total = routineClock.elapsed(now)
        if Int(total) != Int(totalElapsed) { totalElapsed = total }
        if let until = undoUntil, now >= until {
            undoUntil = nil
            undoOffer = nil
        }
        switch stepState {
        case .ready:
            // A prayer or recording waits for its title to be spoken, then starts by itself.
            if autoStartPending, !voice.isSpeaking, guidanceQueue.isEmpty {
                autoStartPending = false
                startStep()
            }
            return
        case .countdown(let shown):
            let left = Int(ceil((countdownEnd ?? now).timeIntervalSince(now)))
            if left <= 0 {
                countdownBeat(go: true)
                beginRunning()
            } else if left != shown {
                stepState = .countdown(left)
                countdownBeat(go: false)
            }
            return
        case .done:
            if let until = doneUntil, now >= until { advance() }
            return
        case .running:
            break
        }
        guard let step = currentStep else { return }
        stepNow = stepClock.elapsed(now)
        // Views get whole seconds; the glow and breaths that move smoothly have their own TimelineView.
        publishStepClock()
        music.duck(voice.isSpeaking || (filePlayer?.isPlaying ?? false))
        guard step.kind != .check, !step.isEmpty else { return }
        switch step.kind {
        case .check:
            break
        case .timer, .challenge:
            let due = playDueTime(from: nextCue, at: stepNow)
            nextCue = due.next
            if due.finishes {
                completeStep(.done, seconds: Double(target), natural: true)
            }
        case .breathing:
            tickBreathing()
        case .prayer:
            tickPrayer()
        case .audio:
            tickAudio()
        }
    }

    private func publishStepClock() {
        let whole = stepNow.rounded(.down)
        if whole != stepElapsed { stepElapsed = whole }
    }

    // MARK: The frame as the step's clock

    /// What the edge glow measures the running step against: its goal (should) – or what it is expected to take:
    /// your usual time, else the estimate; a prayer or incantation part by part; a Wim Hof block by its length. nil
    /// before the step runs and while you hold your breath (no goal for that).
    var timeMeasure: RoutineTimeRing.Measure? {
        guard phase == .running, stepState == .running, let step = currentStep, !step.isEmpty else { return nil }
        let expected = RoutineTimeRing.Measure.expected(usual[step.id] ?? step.estimatedSeconds)
        switch step.kind {
        case .timer, .challenge:
            return .goal(Double(target), record: record(for: step))
        case .check:
            return expected
        case .breathing:
            guard let length = blockDuration else { return nil }
            return .expected(length)
        case .prayer:
            let parts = step.prayer.parts.map(\.seconds)
            return parts.isEmpty ? expected : .parts(parts, current: partIndex)
        case .audio:
            let lengths = audioLengths(step)
            guard !lengths.isEmpty else { return expected }
            return .parts(lengths, current: audioItemIndex(lines: step.affirmations.lines.count, total: lengths.count))
        }
    }

    /// The seconds the frame counts at `date`: the step's clock – or the block's, in Wim Hof breathing.
    func ringSeconds(at date: Date, smooth: Bool) -> TimeInterval {
        guard currentStep?.kind == .breathing else { return smooth ? stepSeconds(at: date) : stepElapsed }
        return smooth ? blockSeconds(at: date) : blockElapsed
    }

    /// Your record for this step (plank, cold shower), 0 without one.
    private func record(for step: RoutineStep) -> TimeInterval {
        switch step.effect {
        case .plank: return records.plank
        case .cold: return records.cold
        default: return 0
        }
    }

    /// The seconds of each item an incantation plays: recordings their length, affirmations their reading time and
    /// the pause, in every round.
    private func audioLengths(_ step: RoutineStep) -> [TimeInterval] {
        let files = step.affirmations.files.filter { RoutineAudio.exists($0.id) }.map { $0.seconds > 0 ? $0.seconds : 60 }
        let gap = max(0, step.affirmations.gap)
        let lines = step.affirmations.lines.map { PrayerText.estimatedSeconds($0) + gap }
        let rounds = lines.isEmpty ? 0 : max(1, step.affirmations.repeats)
        return files + Array(repeating: lines, count: rounds).flatMap { $0 }
    }

    /// Which of those items plays now.
    private func audioItemIndex(lines: Int, total: Int) -> Int {
        switch audioStage {
        case .idle: return 0
        case .file(let i): return i
        case .line(let i, let round), .gap(let i, let round, _): return min(total - 1, audioFiles.count + round * lines + i)
        case .finished: return total - 1
        }
    }

    // MARK: Smooth values for views (read inside a TimelineView)

    /// The step's seconds at `date` – for the glow that glides between the once-a-second updates.
    func stepSeconds(at date: Date) -> TimeInterval {
        stepState == .running ? stepClock.elapsed(date) : stepNow
    }

    /// The routine's active seconds at `date` – turns the glow's colours (still while paused).
    func routineSeconds(at date: Date) -> TimeInterval {
        phase == .running ? routineClock.elapsed(date) : totalElapsed
    }

    /// Seconds left of the 3-2-1 before a timed step; nil outside it.
    func countdownLeft(at date: Date) -> TimeInterval? {
        guard case .countdown = stepState, let end = countdownEnd else { return nil }
        return max(0, end.timeIntervalSince(date))
    }

    /// The breathing block's seconds at `date`.
    func blockSeconds(at date: Date) -> TimeInterval {
        guard stepState == .running, plan != nil else { return blockNow }
        return max(0, stepClock.elapsed(date) - blockStart)
    }

    /// The Wim Hof breath at `date` (nil outside a block of breaths) – the glow's reach and the breath count.
    func wimHofBreath(at date: Date) -> WimHofBreath? {
        guard let plan, let block = currentBlock, case .breaths = block else { return nil }
        return plan.breath(at: blockSeconds(at: date))
    }

    /// Plays the breathing cues that are due; returns the next index and whether one of them ends the step.
    /// After the app was in the background, cues more than 2.5 s late are skipped (a finishing cue still finishes),
    /// and of several due lines only the latest is spoken.
    private func playDue(_ list: [RoutineCue], from start: Int, at elapsed: TimeInterval) -> (next: Int, finishes: Bool) {
        var i = start
        var finishes = false
        var spoken: String?
        var haptic: RoutineCue.Haptic?
        while i < list.count, list[i].at <= elapsed + 0.001 {
            let cue = list[i]
            i += 1
            if cue.finishes { finishes = true }
            if elapsed - cue.at > 2.5 { continue }
            haptic = cue.haptic
            if let text = cue.text { spoken = text }
        }
        if let haptic { play(haptic) }
        if let spoken { speakGuidance(spoken) }
        return (i, finishes)
    }

    /// The time cues of a timer or challenge that are due – late ones (after the background) are passed silently,
    /// a finishing one still finishes.
    private func playDueTime(from start: Int, at elapsed: TimeInterval) -> (next: Int, finishes: Bool) {
        var i = start
        var finishes = false
        var latest: RoutineTimeCue?
        while i < timeCues.count, timeCues[i].at <= elapsed + 0.001 {
            let cue = timeCues[i]
            i += 1
            if cue.finishes { finishes = true }
            if elapsed - cue.at > 2.5 { continue }
            latest = cue
        }
        if let latest { signal(latest) }
        return (i, finishes)
    }

    /// The time left without looking: the voice says it; without the voice the ticks, a brighter chime for the
    /// last seconds and the final bell carry it – and the phone taps along.
    private func signal(_ cue: RoutineTimeCue) {
        // Screenshot runs stay silent.
        guard !muted else { return }
        let speaks = routine.voice
        switch cue.signal {
        case .tick:
            Haptics.play(.selection)
            chime(.hold)
        case .announce:
            Haptics.play(.medium)
            if let text = cue.text { speakGuidance(text) }
            if !speaks { chime(.hold) }
        case .count:
            Haptics.play(.medium)
            if speaks, let text = cue.text {
                speakCount(text)
            } else {
                chime(.inhale)
            }
        case .finish:
            Haptics.play(.success)
            ring(.strike)
            if let text = cue.text { speakGuidance(text) }
        case .beyond:
            Haptics.play(.medium)
            if let text = cue.text { speakGuidance(text) }
        case .fire:
            Haptics.play(.warning)
            if let text = cue.text { speakGuidance(text) }
        }
    }

    private func play(_ haptic: RoutineCue.Haptic) {
        let chimes = !routine.voice && Prefs.bool(Prefs.breathChimes)
        switch haptic {
        case .tick:
            Haptics.play(.selection)
            chime(.hold)
        case .inhale:
            Haptics.play(.soft)
            if chimes { chime(.inhale) }
        case .exhale:
            Haptics.play(.light)
            if chimes { chime(.exhale) }
        case .hold:
            Haptics.play(.selection)
        case .milestone:
            Haptics.play(.medium)
        case .success:
            Haptics.play(.success)
            ring(.strike)
        case .fire:
            Haptics.play(.warning)
        }
    }

    // MARK: Controls

    func primary() {
        switch primaryAction {
        case .start: startStep()
        case .resume: resumeStep()
        case .startNow: skipCountdown()
        case .done: markDone()
        case .breathe: breatheNow()
        case .next: nextPart()
        case .advance: advanceNow()
        case .none: break
        }
    }

    /// Start: a 3-second countdown for timers, the plank and breathing; prayer and audio start at once.
    func startStep() {
        guard phase == .running, stepState == .ready, let step = currentStep else { return }
        autoStartPending = false
        resumeIfPaused()
        // From the beginning: a point to continue from no longer applies.
        resumePoint = nil
        resumes[step.id] = nil
        stepNow = 0
        stepElapsed = 0
        switch step.kind {
        case .timer, .challenge, .breathing:
            countdownEnd = Date().addingTimeInterval(3)
            stepState = .countdown(3)
            countdownBeat(go: false)
        default:
            beginRunning()
        }
    }

    /// Back at a step that was left half-way: it goes on from there, without a countdown.
    func resumeStep() {
        guard phase == .running, stepState == .ready, resumePoint != nil,
              let step = currentStep, let resume = resumes[step.id] else { return }
        resumeIfPaused()
        Haptics.play(.medium)
        beginRunning(from: resume)
    }

    /// "Start over": the step from the beginning – an earlier result stays until it is finished again.
    func restartStep() {
        guard isActive, stepState != .done, let step = currentStep else { return }
        resumeIfPaused()
        stopStepSounds()
        stopContentSpeech()
        stepClock.pause()
        resumes[step.id] = nil
        let kept = earlierResult
        enterStep(index, announce: false)
        earlierResult = kept
        if stepState == .ready { startStep() }
        Haptics.play(.light)
    }

    /// The countdown: a tap starts the step at once.
    func skipCountdown() {
        guard phase == .running, case .countdown = stepState else { return }
        countdownBeat(go: true)
        beginRunning()
    }

    /// 3 · 2 · 1 out loud – a soft chime with each number and a brighter one on "go": a timed step clearly begins,
    /// also without looking (in the shower, in the plank).
    private func countdownBeat(go: Bool) {
        Haptics.play(go ? .medium : .selection)
        guard !muted else { return }
        chime(go ? .inhale : .hold)
    }

    /// Timer length – before the start and during the countdown.
    func selectTarget(_ seconds: Int) {
        guard seconds > 0 else { return }
        switch stepState {
        case .ready, .countdown: break
        case .running, .done: return
        }
        chosenTarget = seconds
        Haptics.play(.selection)
    }

    func markDone() {
        guard phase == .running, stepState == .running else { return }
        resumeIfPaused()
        completeStep(.done, byUser: true)
    }

    /// Skip – or, back at a finished step, keep it as it was. From the done moment: on at once.
    func skip() {
        guard phase == .running, currentStep != nil else { return }
        resumeIfPaused()
        if stepState == .done {
            advanceNow()
            return
        }
        Haptics.play(.light)
        if earlierResult != nil {
            // Came back to look: it stays as it was.
            leaveCurrentStep()
            pendingAdvance = .auto
            advance()
            return
        }
        completeStep(.skipped, byUser: true)
    }

    /// Wim Hof: let go of the hold – the hold time is recorded.
    func breatheNow() {
        guard case .retention = currentBlock else { return }
        resumeIfPaused()
        Haptics.play(.success)
        endBlock()
    }

    func togglePause() {
        guard isActive else { return }
        if isPaused { resume() } else { pause() }
    }

    func pause() {
        guard isActive, !isPaused else { return }
        if case .countdown = stepState {
            stepState = .ready
            countdownEnd = nil
        }
        isPaused = true
        let now = Date()
        totalElapsed = routineClock.elapsed(now)
        routineClock.pause(now)
        stepClock.pause(now)
        voice.pause()
        music.pause()
        filePlayer?.pause()
        bells.pauseAll()
        updateNowPlaying()
        Haptics.play(.light)
    }

    func resume() {
        guard isActive, isPaused else { return }
        isPaused = false
        let now = Date()
        routineClock.start(now)
        if stepState == .running { stepClock.start(now) }
        // A done moment or an undo that waited through the pause gets a little time again.
        if stepState == .done { doneUntil = now.addingTimeInterval(1.5) }
        if undoOffer != nil { undoUntil = now.addingTimeInterval(4) }
        AudioSessionManager.activate()
        ScreenAwake.keepAwake(true)
        voice.resume()
        music.resume()
        filePlayer?.play()
        bells.resumeAll()
        updateNowPlaying()
        Haptics.play(.light)
    }

    private func resumeIfPaused() {
        if isPaused { resume() }
    }

    /// "Next" from AirPods or the lock screen: a running prayer goes on by one part (a double press shouldn't end
    /// the whole prayer); everything else gets the big button.
    private func remoteNext() {
        if let step = currentStep, step.kind == .prayer, stepState == .running, !step.isEmpty {
            nextPart()
        } else {
            primary()
        }
    }

    // MARK: Back, undo, any earlier step

    /// Back: from the done moment the step just finished goes on (a "Done" by mistake), right after going on it is
    /// the undo, otherwise the step before.
    func previousStep() {
        guard isActive else { return }
        if stepState == .done {
            jump(to: index, continuing: true)
            return
        }
        if undoOffer != nil {
            undo()
            return
        }
        guard index > 0 else { return }
        jump(to: index - 1)
    }

    /// "Undo" right after going on: back to that step – it goes on where it was.
    func undo() {
        guard let offer = undoOffer, let target = steps.firstIndex(where: { $0.id == offer.stepID }) else { return }
        // The step it went on to by mistake had only just begun (water and teeth start by themselves): it starts
        // fresh later instead of offering "Continue" for a few seconds it never really did.
        let leaving = currentStep?.id
        let leavingHadResume = leaving.map { resumes[$0] != nil } ?? true
        undoOffer = nil
        undoUntil = nil
        jump(to: target, continuing: true)
        if let leaving, !leavingHadResume, leaving != offer.stepID, stepResults[leaving] == nil {
            resumes[leaving] = nil
        }
    }

    func dismissUndo() {
        undoOffer = nil
        undoUntil = nil
    }

    /// Back to a step – a finished one (strip, overview), the one before, the one just finished. Its result waits
    /// aside until it is finished again; it goes on from where it was (`continuing`, or "Continue") or starts over.
    /// The step left behind remembers where it was.
    func jump(to target: Int, continuing: Bool = false) {
        guard isActive, steps.indices.contains(target), target != index || stepState == .done else { return }
        resumeIfPaused()
        let from = steps[index]
        let reopening = target == index
        if reopening {
            stepClock.pause()
            doneMoment = nil
            doneUntil = nil
        } else {
            leaveCurrentStep()
            keepOrStopMusic(from: from, to: steps[target])
        }
        undoOffer = nil
        undoUntil = nil
        pendingAdvance = .auto
        Haptics.play(.light)
        enterStep(target)
        if continuing, resumePoint != nil { resumeStep() }
    }

    /// Leaves the current step without finishing it: half-way it remembers where it was; a step you came back to
    /// keeps its earlier result.
    private func leaveCurrentStep() {
        guard let step = currentStep else { return }
        let now = Date()
        if stepState == .running {
            stepNow = stepClock.elapsed(now)
            if stepResults[step.id] == nil && earlierResult == nil {
                resumes[step.id] = snapshot(of: step, complete: false)
            }
        }
        stepClock.pause(now)
        if stepResults[step.id] == nil, let kept = earlierResult {
            stepResults[step.id] = kept
        }
        earlierResult = nil
        countdownEnd = nil
        doneMoment = nil
        doneUntil = nil
        autoStartPending = false
        stopStepSounds()
        stopContentSpeech()
    }

    /// Where the current step is right now.
    private func snapshot(of step: RoutineStep, complete: Bool) -> Resume {
        let round = currentBlock?.round ?? max(1, holds.count + 1)
        return Resume(elapsed: stepNow, start: stepStartOffset, target: target, part: partIndex, round: round,
                      holds: holds, breaths: breathsTaken, complete: complete)
    }

    // MARK: Order of the steps ahead

    /// Drag in the overview: the steps ahead in a new order for this run (finished steps keep their places).
    func moveUpcoming(from source: IndexSet, to destination: Int) {
        guard phase == .running else { return }
        let moved = RoutineFlow.movingUpcoming(steps, current: index, finished: finishedFlags, from: source, to: destination)
        guard moved.map(\.id) != steps.map(\.id) else { return }
        steps = moved
        orderChanged = true
        Haptics.play(.selection)
    }

    /// "Do next": a step ahead comes right after this one.
    func doNext(_ stepID: String) {
        guard let offset = upcomingSteps.firstIndex(where: { $0.id == stepID }), offset > 0 else { return }
        moveUpcoming(from: IndexSet(integer: offset), to: 0)
    }

    /// "Also next time": the routine keeps this order (steps that are off or left out keep their places).
    func saveOrderForNextTime() {
        guard let stored = RoutineStore.shared.routine(routine.id) else { return }
        let updated = stored.applyingOrder(steps.map(\.id))
        guard updated != stored else { return }
        RoutineStore.shared.save(updated)
    }

    // MARK: Steps

    /// A step ends. Done: a short, clear moment with its result, a bell and "Done!" – then the next step is ready.
    /// Skipped: straight on. After a tap an undo is offered on the next step for a few seconds.
    private func completeStep(_ status: RoutineStepResult.Status, seconds: TimeInterval? = nil, natural: Bool = false, byUser: Bool = false) {
        guard phase == .running, let step = currentStep, stepState != .done else { return }
        let now = Date()
        let ran = stepState == .running
        // An earlier "Undo" no longer applies once this step ends (a new one may follow).
        undoOffer = nil
        undoUntil = nil
        if ran {
            stepNow = stepClock.elapsed(now)
            publishStepClock()
            resumes[step.id] = snapshot(of: step, complete: natural)
        }
        stepClock.pause(now)
        countdownEnd = nil
        autoStartPending = false
        if step.kind == .breathing && ran { collectBreaths() }
        // Skipped while waiting to continue: the time it had still counts.
        let parked = ran ? nil : resumes[step.id]
        let elapsed = ran ? (seconds ?? stepNow) : (parked?.elapsed ?? 0)
        let breathing = step.kind == .breathing
        let result = RoutineStepResult(
            stepID: step.id,
            kind: step.kind,
            effect: step.effect,
            title: step.displayTitle,
            start: ran ? stepStartOffset : (parked?.start ?? now.timeIntervalSince(startedAt)),
            seconds: elapsed,
            target: step.hasTarget ? Double(target) : nil,
            status: status,
            breaths: breathing ? (ran ? breathsTaken : (parked?.breaths ?? 0)) : 0,
            holds: breathing ? (ran ? holds : (parked?.holds ?? [])) : []
        )
        stepResults[step.id] = result
        earlierResult = nil
        stopStepSounds()
        // "Done" or skip in the middle of a prayer part or affirmation: the reading stops with its step
        // (otherwise it ran on under the next step and its title waited behind it).
        stopContentSpeech()
        guard status == .done else {
            pendingAdvance = byUser ? .skipped : .auto
            advance()
            return
        }
        pendingAdvance = byUser ? .done : .auto
        stepState = .done
        doneMoment = DoneMoment(stepID: step.id, title: step.displayTitle, seconds: elapsed,
                                line: doneLine(step, result: result), nextTitle: nextStep?.displayTitle, at: now)
        doneUntil = now.addingTimeInterval(Self.doneMomentSeconds)
        Haptics.play(.success)
        // A timer or challenge that reached its goal by itself already rang its bell and said it.
        if !(natural && step.hasTarget) && !muted {
            ring(.soft)
            if step.kind != .prayer && step.kind != .audio {
                guidanceQueue.removeAll()
                speakGuidance(RoutineSpeech.done)
            }
        }
        updateNowPlaying()
    }

    /// One line under "Done!": a record, the time past the goal, the rounds.
    private func doneLine(_ step: RoutineStep, result: RoutineStepResult) -> String {
        switch step.kind {
        case .challenge:
            if step.effect == .plank, records.plank > 0, result.seconds > records.plank {
                return tr("New record!", "Neuer Rekord!")
            }
            let over = result.seconds - Double(target)
            if over >= 1 { return tr("+\(TimeCode.clock(over)) past your goal", "+\(TimeCode.clock(over)) über dem Ziel") }
            return tr("Goal \(TimeCode.clock(Double(target)))", "Ziel \(TimeCode.clock(Double(target)))")
        case .timer:
            if step.effect == .cold, records.cold > 0, result.seconds > records.cold {
                return tr("Your longest so far!", "So lange wie noch nie!")
            }
            return result.seconds + 0.5 >= Double(target)
                ? tr("Goal reached", "Ziel erreicht")
                : tr("of \(TimeCode.clock(Double(target)))", "von \(TimeCode.clock(Double(target)))")
        case .breathing:
            let rounds = result.holds.count
            if let best = result.holds.max(), rounds > 0 {
                return tr("\(rounds) rounds · longest hold \(TimeCode.clock(best))", "\(rounds) Runden · längstes Halten \(TimeCode.clock(best))")
            }
            return tr("\(result.breaths) breaths", "\(result.breaths) Atemzüge")
        case .prayer:
            let parts = step.prayer.parts.count
            return parts == 1 ? tr("1 part", "1 Teil") : tr("\(parts) parts", "\(parts) Teile")
        case .check, .audio:
            return ""
        }
    }

    /// On to the next step without a result – or to the summary when every step has one.
    private func advance() {
        guard phase == .running, let from = currentStep else { return }
        let reason = pendingAdvance
        pendingAdvance = .auto
        doneMoment = nil
        doneUntil = nil
        guard let next = nextIndex else {
            finish(save: true)
            return
        }
        let upcoming = steps[next]
        keepOrStopMusic(from: from, to: upcoming)
        enterStep(next)
        switch reason {
        case .auto:
            break
        case .done:
            offerUndo(stepID: from.id, text: tr("On to “\(upcoming.displayTitle)”", "Weiter mit „\(upcoming.displayTitle)“"))
        case .skipped:
            offerUndo(stepID: from.id, text: tr("“\(from.displayTitle)” skipped", "„\(from.displayTitle)“ übersprungen"))
        }
    }

    /// The done moment: on at once.
    func advanceNow() {
        guard phase == .running, stepState == .done else { return }
        resumeIfPaused()
        advance()
    }

    private func offerUndo(stepID: String, text: String) {
        undoOffer = UndoOffer(stepID: stepID, text: text)
        undoUntil = Date().addingTimeInterval(Self.undoSeconds)
    }

    /// The same music under the next step plays on; otherwise it fades out.
    private func keepOrStopMusic(from: RoutineStep, to next: RoutineStep) {
        let music = next.music
        if !(music.isOn && music.source == from.music.source && music.value == from.music.value) {
            self.music.stop()
        }
    }

    private func stopStepSounds() {
        filePlayer?.stop()
        filePlayer = nil
    }

    private func stopContentSpeech() {
        guard contentSpeaking else { return }
        contentSpeaking = false
        speechToken += 1
        voice.stop()
    }

    /// Ends the routine. With `save`, the run goes to the local records and the journal (when at least one step
    /// was done or half a minute passed); steps not reached count as skipped – with the time they had, if any.
    func finish(save: Bool) {
        guard phase == .running else { return }
        let now = Date()
        autoStartPending = false
        if stepState == .running {
            stepNow = stepClock.elapsed(now)
            publishStepClock()
        }
        // A step you came back to keeps its earlier result – ending while looking at it still completes the morning.
        if let step = currentStep, stepResults[step.id] == nil, let kept = earlierResult {
            stepResults[step.id] = kept
        }
        earlierResult = nil
        let reachedEnd = steps.allSatisfy { stepResults[$0.id] != nil }
        for (i, step) in steps.enumerated() where stepResults[step.id] == nil {
            let isCurrent = i == index && stepState == .running
            if isCurrent && step.kind == .breathing { collectBreaths() }
            let parked = isCurrent ? nil : resumes[step.id]
            let breathing = step.kind == .breathing
            let goal = isCurrent && step.kind == .timer ? target : (parked?.target ?? step.seconds)
            stepResults[step.id] = RoutineStepResult(
                stepID: step.id, kind: step.kind, effect: step.effect, title: step.displayTitle,
                start: isCurrent ? stepStartOffset : (parked?.start ?? now.timeIntervalSince(startedAt)),
                seconds: isCurrent ? stepNow : (parked?.elapsed ?? 0),
                target: step.hasTarget ? Double(goal) : nil,
                status: .skipped,
                breaths: breathing ? (isCurrent ? breathsTaken : (parked?.breaths ?? 0)) : 0,
                holds: breathing ? (isCurrent ? holds : (parked?.holds ?? [])) : []
            )
        }
        totalElapsed = routineClock.elapsed(now)
        routineClock.pause(now)
        stepClock.pause(now)
        endedAt = now
        ticker?.invalidate()
        ticker = nil
        doneMoment = nil
        doneUntil = nil
        undoOffer = nil
        undoUntil = nil
        isOverviewShown = false
        stopStepSounds()
        music.stop()
        ScreenAwake.keepAwake(false)
        removeObservers()
        remote.deactivate()
        #if os(iOS)
        LiveActivityController.shared.finishRoutine(completed: reachedEnd)
        #endif
        let finishedRun = RoutineRun(routineID: routine.id, startedAt: startedAt, seconds: totalElapsed, steps: results, device: DeviceInfo.name)
        // Records before this run, so the summary can say "New record!".
        previousBest = RoutineHistory.bests(for: routine.id)
        if save && (finishedRun.doneCount > 0 || finishedRun.seconds >= 30) {
            RoutineHistory.append(finishedRun)
            log = LibraryService.logRoutine(finishedRun, routine: routine, moodAfter: moodAfter, note: note, source: .maria, in: context)
            didLog = true
        }
        streak = LibraryService.routineStreak(routine.id, in: context)
        run = finishedRun
        isPaused = false
        phase = .finished
        if reachedEnd {
            ring(.closing)
            guidanceQueue.removeAll()
            speakGuidance(RoutineSpeech.closing(routine))
        } else {
            contentSpeaking = false
            voice.stop()
            // Ended early: a soft bell only when the run had bells or chimes of its own – otherwise the silence
            // stays (the summary already shows that it ended).
            if rangBell { ring(.soft) }
        }
    }

    /// Every bell of the run goes through here, so an early end knows whether the run had any.
    private func ring(_ sound: BellSound) {
        rangBell = true
        bells.ring(sound)
    }

    /// Every chime of the run (ticks, counts, breath chimes) goes through here as well.
    private func chime(_ sound: BellPlayer.Chime) {
        rangBell = true
        bells.chime(sound)
    }

    /// Closing the routine: everything stops at once.
    func tearDown() {
        // Closed while the voice was being made: it keeps going in the background, ready for next time.
        if voiceTask != nil, routine.voice { voice.ensureInBackground(voiceItems, voiceID: voiceID) }
        voiceTask?.cancel()
        voiceTask = nil
        voiceProgress = nil
        ticker?.invalidate()
        ticker = nil
        speechToken += 1
        contentSpeaking = false
        guidanceQueue.removeAll()
        voice.stop()
        bells.stopAll()
        stopStepSounds()
        music.stop(fade: false)
        removeObservers()
        remote.deactivate()
        #if os(iOS)
        LiveActivityController.shared.endRoutine()
        #endif
        ScreenAwake.keepAwake(false)
        AudioSessionManager.deactivate()
        // A note typed just before closing is saved now.
        if let pending = logSaveTask {
            pending.cancel()
            logSaveTask = nil
            try? context.save()
        }
    }

    /// The mood after the run as State of Mind in Apple Health (only with the switch in Settings on) – one sample per
    /// run, replaced when the mood is changed. A prayer counts as spirituality.
    private func saveMoodToHealth() {
        #if os(iOS)
        guard let log, (1...5).contains(moodAfter) else { return }
        let mood = moodAfter
        let syncID = "maria.mood.\(log.uuid.uuidString).after"
        let spiritual = routine.isPrayer
        Task { await HealthService.shared.saveMood(mood, date: Date(), syncID: syncID, spiritual: spiritual) }
        #endif
    }

    /// Mood and note go to the journal entry; typing a note saves once it rests, not on every letter.
    private func updateLog(debounced: Bool = false) {
        guard let log else { return }
        log.moodAfter = moodAfter
        log.note = note
        logSaveTask?.cancel()
        logSaveTask = nil
        guard debounced else {
            try? context.save()
            return
        }
        logSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled, let self else { return }
            self.logSaveTask = nil
            try? self.context.save()
        }
    }

    // MARK: Breathing

    private func startBlock(_ i: Int) {
        guard let plan, plan.blocks.indices.contains(i) else { return }
        blockIndex = i
        blockStart = stepNow
        blockNow = 0
        blockElapsed = 0
        blockCues = plan.cues(for: plan.blocks[i])
        nextBlockCue = 0
        breath = nil
    }

    private func tickBreathing() {
        guard let plan, let block = currentBlock else { return }
        blockNow = max(0, stepNow - blockStart)
        let whole = blockNow.rounded(.down)
        if whole != blockElapsed { blockElapsed = whole }
        let due = playDue(blockCues, from: nextBlockCue, at: blockNow)
        nextBlockCue = due.next
        if case .breaths = block {
            breath = plan.breath(at: blockNow)
        } else if breath != nil {
            breath = nil
        }
        if let duration = plan.duration(of: block), blockNow >= duration {
            endBlock()
        }
    }

    private func endBlock() {
        guard let plan, let block = currentBlock else { return }
        switch block {
        case .breaths:
            breathsTaken += breathsIn(block, plan: plan)
        case .retention:
            holds.append(blockNow)
        case .recovery, .rest:
            break
        }
        if blockIndex + 1 < plan.blocks.count {
            startBlock(blockIndex + 1)
        } else {
            // Marks the block as counted, so finishing doesn't count it again.
            blockIndex = plan.blocks.count
            completeStep(.done, natural: true)
        }
    }

    /// Breaths of a block of breaths at the current moment.
    private func breathsIn(_ block: WimHofBlock, plan: WimHofPlan) -> Int {
        if let duration = plan.duration(of: block), blockNow >= duration { return max(1, plan.options.breaths) }
        if let current = plan.breath(at: blockNow) { return current.number }
        return blockNow > WimHofPlan.leadIn ? max(1, plan.options.breaths) : 0
    }

    /// Ending the step in the middle of a round: the breaths so far still count.
    private func collectBreaths() {
        guard let plan, let block = currentBlock, case .breaths = block else { return }
        breathsTaken += breathsIn(block, plan: plan)
        blockIndex = plan.blocks.count
    }

    // MARK: Prayer

    private func startPart(_ i: Int) {
        guard let step = currentStep, step.prayer.parts.indices.contains(i) else { return }
        partIndex = i
        partStart = stepNow
        partNow = 0
        partElapsed = 0
        let part = step.prayer.parts[i]
        switch step.prayer.mode {
        case .audio:
            if part.spoken && !part.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                guidanceQueue.removeAll()
                speak(RoutinePhrases.prayerItem(part), volume: Float(Prefs.double(Prefs.voiceVolume)), isGuidance: false)
                partStage = muted ? .timed : .speaking
            } else {
                // Learned by heart: a bell marks it, then it's your turn.
                ring(.strike)
                Haptics.play(.medium)
                partStage = .timed
            }
        case .text:
            if postureChanged { ring(.soft) }
            Haptics.play(.light)
            partStage = .manual
        case .sounds:
            ring(postureChanged || i == 0 ? .strike : .soft)
            Haptics.play(.medium)
            partStage = .timed
        }
    }

    private func tickPrayer() {
        guard let part = currentPart else { return }
        partNow = max(0, stepNow - partStart)
        let whole = partNow.rounded(.down)
        if whole != partElapsed { partElapsed = whole }
        switch partStage {
        case .speaking:
            if !voice.isSpeaking && partNow > 0.6 {
                partStage = .settling(until: part.hasOwnTime ? max(partNow + 1.5, part.seconds) : partNow + 1.5)
            }
        case .settling(let until):
            if partNow >= until { advancePart() }
        case .timed:
            if partNow >= max(2, part.seconds) { advancePart() }
        case .manual:
            break
        }
    }

    /// Text mode: "Next" – after the last part the prayer is done.
    func nextPart() {
        guard let step = currentStep, step.kind == .prayer, stepState == .running else { return }
        resumeIfPaused()
        advancePart(byUser: true)
    }

    private func advancePart(byUser: Bool = false) {
        guard let step = currentStep else { return }
        // On to the next part before the reading has finished: it stops here.
        stopContentSpeech()
        if partIndex + 1 < step.prayer.parts.count {
            startPart(partIndex + 1)
        } else {
            // The done moment rings the soft bell.
            completeStep(.done, natural: true, byUser: byUser)
        }
    }

    // MARK: Audio (incantations)

    private func startAudio() {
        guard let step = currentStep else { return }
        audioFiles = step.affirmations.files.filter { RoutineAudio.exists($0.id) }
        if !audioFiles.isEmpty {
            playFile(0)
        } else if step.affirmations.lines.isEmpty && step.music.isOn {
            // Only music (e.g. a playlist from the Music app): it plays until you tap done.
            audioStage = .idle
            audioLine = step.music.displayTitle
        } else {
            startLine(index: 0, round: 0)
        }
    }

    private func playFile(_ i: Int) {
        guard audioFiles.indices.contains(i), let step = currentStep else {
            startLine(index: 0, round: 0)
            return
        }
        audioStage = .file(i)
        audioStageStart = stepNow
        audioLine = audioFiles[i].title
        filePlayer?.stop()
        filePlayer = nil
        guard !muted, let player = try? AVAudioPlayer(contentsOf: RoutineAudio.url(audioFiles[i].id)) else { return }
        AudioSessionManager.activate()
        player.volume = Float(max(0, min(1, step.affirmations.voiceVolume)))
        player.prepareToPlay()
        player.play()
        filePlayer = player
    }

    private func startLine(index i: Int, round: Int) {
        guard let step = currentStep else { return }
        let lines = step.affirmations.lines
        guard !lines.isEmpty, round < max(1, step.affirmations.repeats), lines.indices.contains(i) else {
            audioStage = .finished
            audioLine = ""
            completeStep(.done, natural: true)
            return
        }
        audioStage = .line(index: i, round: round)
        audioStageStart = stepNow
        audioLine = lines[i]
        guidanceQueue.removeAll()
        speak(RoutineSpeech.item(lines[i]), volume: Float(max(0, min(1, step.affirmations.voiceVolume))), isGuidance: false)
    }

    private func tickAudio() {
        guard let step = currentStep else { return }
        let inStage = stepNow - audioStageStart
        switch audioStage {
        case .idle, .finished:
            break
        case .file(let i):
            // A recording ended (or couldn't be played): the next one.
            if inStage > 0.5 && !(filePlayer?.isPlaying ?? false) {
                filePlayer = nil
                if i + 1 < audioFiles.count { playFile(i + 1) } else { startLine(index: 0, round: 0) }
            }
        case .line(let i, let round):
            let estimate = muted ? PrayerText.estimatedSeconds(audioLine) : 0
            if inStage > max(0.6, estimate) && !voice.isSpeaking {
                audioStage = .gap(index: i, round: round, until: stepNow + max(0, step.affirmations.gap))
            }
        case .gap(let i, let round, let until):
            if stepNow >= until {
                let count = step.affirmations.lines.count
                if i + 1 < count { startLine(index: i + 1, round: round) } else { startLine(index: 0, round: round + 1) }
            }
        }
    }

    // MARK: Voice

    private var voiceID: String? { voice.setup.voiceID(forPracticeVoice: "") }

    /// Titles queue up behind a line that is still being spoken; time cues are said at once.
    private func speakGuidance(_ text: String, queued: Bool = false) {
        caption = text
        guard routine.voice, !muted else { return }
        let item = RoutineSpeech.item(text)
        if queued && voice.isSpeaking {
            guidanceQueue.append(item)
            return
        }
        speak(item, volume: Float(Prefs.double(Prefs.voiceVolume)), isGuidance: true)
    }

    /// One of the last seconds – said at once, without a caption (the clock shows the number).
    private func speakCount(_ text: String) {
        guard routine.voice, !muted else { return }
        speak(RoutineSpeech.item(text), volume: Float(Prefs.double(Prefs.voiceVolume)), isGuidance: true)
    }

    private func speak(_ item: SpeechItem, volume: Float, isGuidance: Bool) {
        guard !muted else { return }
        speechToken += 1
        let token = speechToken
        contentSpeaking = !isGuidance
        music.duck(true)
        voice.speak(item, voiceID: voiceID, volume: volume) { [weak self] in
            guard let self, self.speechToken == token else { return }
            self.contentSpeaking = false
            if !self.guidanceQueue.isEmpty {
                let next = self.guidanceQueue.removeFirst()
                self.caption = next.text
                self.speak(next, volume: Float(Prefs.double(Prefs.voiceVolume)), isGuidance: true)
            }
        }
    }

    // MARK: Remembered timer length

    private static func targetKey(_ stepID: String) -> String { "routine.target.\(stepID)" }

    /// The length you picked last time, if it is still one of the step's choices.
    static func rememberedTarget(for step: RoutineStep) -> Int {
        guard step.kind == .timer else { return step.seconds }
        let saved = UserDefaults.standard.integer(forKey: targetKey(step.id))
        if saved > 0, saved == step.seconds || step.quickSeconds.contains(saved) { return saved }
        return max(1, step.seconds)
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
        #endif
    }

    #if os(iOS)
    private func handleInterruption(typeRaw: UInt?, optionsRaw: UInt) {
        guard let typeRaw, let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
        switch type {
        case .began:
            pausedByInterruption = isActive && !isPaused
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

    /// The step on the lock screen and in Control Center.
    private func updateNowPlaying() {
        guard isActive, let step = currentStep else { return }
        remote.update(title: step.displayTitle, subtitle: routine.displayTitle, playing: !isPaused)
        publishLiveActivity()
    }

    /// The Live Activity follows the step (iPhone): a new step, its start, pause and resume. Its clock runs by itself.
    private func publishLiveActivity() {
        #if os(iOS)
        guard isActive, let step = currentStep else { return }
        let running = stepState == .running
        LiveActivityController.shared.updateRoutine(routine, step: step, stepIndex: index, stepCount: steps.count,
                                                    elapsed: running ? stepClock.elapsed(Date()) : nil,
                                                    target: running && step.hasTarget ? Double(target) : nil,
                                                    paused: isPaused)
        #endif
    }

    // MARK: Screenshots

    #if DEBUG
    /// Screenshot mode: the routine at a step, `elapsed` seconds in; the steps before it done.
    func debugJump(to stepID: String, elapsed: TimeInterval) {
        muted = true
        voice.stop()
        guard let target = steps.firstIndex(where: { $0.id == stepID }) else { return }
        stepResults = [:]
        resumes = [:]
        undoOffer = nil
        var offset: TimeInterval = 0
        for i in 0..<target {
            let step = steps[i]
            let seconds = step.kind == .breathing ? 420 : min(step.estimatedSeconds, 300)
            stepResults[step.id] = RoutineStepResult(stepID: step.id, kind: step.kind, effect: step.effect, title: step.displayTitle,
                                                     start: offset, seconds: seconds, target: step.hasTarget ? Double(step.seconds) : nil,
                                                     status: .done, breaths: step.kind == .breathing ? 90 : 0)
            offset += seconds + 20
        }
        let now = Date()
        startedAt = now.addingTimeInterval(-(offset + elapsed))
        routineClock = RoutineClock()
        routineClock.start(startedAt)
        enterStep(target, announce: false)
        if stepState != .running { beginRunning() }
        stepClock = RoutineClock()
        stepClock.start(now.addingTimeInterval(-elapsed))
        stepStartOffset = offset
        stepNow = elapsed
        publishStepClock()
        nextCue = timeCues.firstIndex { $0.at > elapsed } ?? timeCues.count
        caption = ""
    }

    /// Screenshot mode: holds the clocks still – the last seconds, the done moment and the undo stay on screen.
    func debugFreeze() {
        ticker?.invalidate()
        ticker = nil
        let now = Date()
        stepClock.pause(now)
        routineClock.pause(now)
    }

    /// Screenshot mode: a step just finished with a tap – its done moment, held.
    func debugShowDone(stepID: String, elapsed: TimeInterval) {
        debugJump(to: stepID, elapsed: elapsed)
        completeStep(.done, seconds: elapsed, byUser: true)
        debugFreeze()
    }

    /// Screenshot mode: just went on from `stepID` with a tap – "Undo" on the next step.
    func debugShowUndo(from stepID: String, elapsed: TimeInterval) {
        debugJump(to: stepID, elapsed: elapsed)
        completeStep(.done, seconds: elapsed, byUser: true)
        advance()
        debugFreeze()
    }

    /// Screenshot mode: Wim Hof in round `round`, `at` seconds into its breaths, earlier holds done.
    func debugBreathing(round: Int, at seconds: TimeInterval, holds earlier: [TimeInterval]) {
        guard let step = steps.first(where: { $0.kind == .breathing }) else { return }
        let plan = WimHofPlan(step.breathing)
        guard let blockIndex = plan.blocks.firstIndex(of: .breaths(round: round)) else { return }
        var before: TimeInterval = 0
        for (i, block) in plan.blocks.prefix(blockIndex).enumerated() {
            if case .retention = block {
                before += earlier.indices.contains(i / 3) ? earlier[i / 3] : 60
            } else {
                before += plan.duration(of: block) ?? 60
            }
        }
        debugJump(to: step.id, elapsed: before + seconds)
        startBlock(blockIndex)
        blockStart = before
        blockNow = seconds
        blockElapsed = seconds.rounded(.down)
        holds = earlier
        breathsTaken = (round - 1) * max(1, step.breathing.breaths)
        nextBlockCue = blockCues.firstIndex { $0.at > seconds } ?? blockCues.count
        breath = plan.breath(at: seconds)
    }

    /// Screenshot mode: the summary of a full morning, with a made-up pulse curve.
    func debugShowSummary() {
        muted = true
        voice.stop()
        let now = Date()
        let total: TimeInterval = 1_492
        startedAt = now.addingTimeInterval(-total - 60)
        routineClock = RoutineClock()
        routineClock.start(startedAt)
        routineClock.pause(startedAt.addingTimeInterval(total))
        let plan: [(String, TimeInterval, TimeInterval, Int, [TimeInterval])] = [
            ("water", 0, 38, 0, []), ("cold-shower", 70, 120, 0, []), ("teeth", 230, 125, 0, []),
            ("plank", 400, 342, 0, []), ("breathing", 780, 470, 90, [64, 81, 97]), ("prayer", 1_270, 140, 0, []),
            ("incantations", 1_420, 72, 0, []),
        ]
        stepResults = [:]
        for step in steps {
            let entry = plan.first { $0.0 == step.id }
            stepResults[step.id] = RoutineStepResult(stepID: step.id, kind: step.kind, effect: step.effect, title: step.displayTitle,
                                                     start: entry?.1 ?? 0, seconds: entry?.2 ?? 60,
                                                     target: step.hasTarget ? Double(step.seconds) : nil, status: .done,
                                                     breaths: entry?.3 ?? 0, holds: entry?.4 ?? [])
        }
        index = max(0, steps.count - 1)
        stepState = .ready
        earlierResult = nil
        if RoutineHistory.bests(for: routine.id).plank == 0 {
            RoutineHistory.append(RoutineRun(routineID: routine.id, startedAt: startedAt.addingTimeInterval(-86_400), seconds: 1_380, steps: [
                RoutineStepResult(stepID: "cold-shower", kind: .timer, effect: .cold, title: "", start: 60, seconds: 120, target: 120, status: .done),
                RoutineStepResult(stepID: "plank", kind: .challenge, effect: .plank, title: "", start: 300, seconds: 305, target: 300, status: .done),
                RoutineStepResult(stepID: "breathing", kind: .breathing, effect: .wimHof, title: "", start: 700, seconds: 450, status: .done, breaths: 90, holds: [58, 76, 102]),
            ]))
        }
        // A pulse that rises in the cold and the plank and settles with the breathing.
        var samples: [HeartRateSample] = []
        var t: TimeInterval = 0
        while t <= total {
            let base: Double
            switch t {
            case ..<70: base = 64
            case ..<190: base = 64 + (t - 70) / 120 * 44
            case ..<400: base = 96 - (t - 190) / 210 * 22
            case ..<742: base = 76 + (t - 400) / 342 * 46
            case ..<1_250: base = 112 - (t - 742) / 508 * 50
            default: base = 62
            }
            samples.append(HeartRateSample(t: t, bpm: base + 3 * sin(t / 23)))
            t += 12
        }
        debugHeartSamples = samples
        finish(save: true)
        moodAfter = Mood.bright.rawValue
    }
    #endif
}

/// Lock screen, Control Center and AirPods controls while a routine runs.
@MainActor
private final class RoutineRemote {
    struct Actions {
        var play: () -> Void
        var pause: () -> Void
        var toggle: () -> Void
        var next: () -> Void
        var previous: () -> Void
    }

    private var targets: [(MPRemoteCommand, Any)] = []

    func activate(_ actions: Actions) {
        deactivate()
        let center = MPRemoteCommandCenter.shared()
        func add(_ command: MPRemoteCommand, _ action: @escaping () -> Void) {
            command.isEnabled = true
            let token = command.addTarget { _ in
                Task { @MainActor in action() }
                return .success
            }
            targets.append((command, token))
        }
        add(center.playCommand, actions.play)
        add(center.pauseCommand, actions.pause)
        add(center.togglePlayPauseCommand, actions.toggle)
        add(center.nextTrackCommand, actions.next)
        add(center.previousTrackCommand, actions.previous)
        // A routine has no time line to scrub through.
        center.changePlaybackPositionCommand.isEnabled = false
    }

    func update(title: String, subtitle: String, playing: Bool) {
        guard !targets.isEmpty else { return }
        let info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: subtitle,
            MPMediaItemPropertyAlbumTitle: "Maria",
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
        ]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = playing ? .playing : .paused
    }

    func deactivate() {
        guard !targets.isEmpty else { return }
        for (command, token) in targets { command.removeTarget(token) }
        targets.removeAll()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }
}

/// Music under a routine step: one of Maria's soundscapes or an audio file, looped and ducked while the voice speaks.
@MainActor
final class RoutineMusicPlayer {
    /// Made when a step first plays a soundscape – not for every routine start.
    private lazy var ambient = AmbientEngine()
    private var file: AVAudioPlayer?
    private(set) var current: RoutineMusic?
    private var ducked = false
    private var generation = 0
    /// The soundscape engine runs (also while it fades out after `stop`).
    private var ambientOn = false

    private var level: Float {
        Float(max(0, min(1, current?.volume ?? 0))) * (ducked ? 0.4 : 1)
    }

    func play(_ music: RoutineMusic) {
        guard music.isOn else {
            stop()
            return
        }
        if let current, current.source == music.source, current.value == music.value {
            self.current = music
            applyVolume()
            return
        }
        stop(fade: false)
        generation += 1
        current = music
        switch music.source {
        case .soundscape:
            guard let soundscape = music.soundscape, soundscape != .silence else {
                current = nil
                return
            }
            ambient.volume = Float(max(0, min(1, music.volume)))
            ambient.duck(ducked)
            ambient.start(soundscape)
            ambientOn = true
        case .file:
            guard RoutineAudio.exists(music.value),
                  let player = try? AVAudioPlayer(contentsOf: RoutineAudio.url(music.value)) else {
                current = nil
                return
            }
            AudioSessionManager.activate()
            player.numberOfLoops = -1
            player.volume = 0
            player.prepareToPlay()
            player.play()
            player.setVolume(level, fadeDuration: 1.5)
            file = player
        case .library:
            #if os(iOS)
            if !MusicLibrary.play(music) { current = nil }
            #else
            current = nil
            #endif
        case .none:
            current = nil
        }
    }

    func duck(_ on: Bool) {
        guard on != ducked else { return }
        ducked = on
        if ambientOn { ambient.duck(on) }
        file?.setVolume(level, fadeDuration: 0.4)
    }

    private func applyVolume() {
        guard let current else { return }
        if current.source == .soundscape {
            guard ambientOn else { return }
            ambient.volume = Float(max(0, min(1, current.volume)))
        } else {
            file?.setVolume(level, fadeDuration: 0.4)
        }
    }

    func pause() {
        if current?.source == .soundscape, ambientOn { ambient.pause() }
        file?.pause()
        #if os(iOS)
        if current?.source == .library { MusicLibrary.pause() }
        #endif
    }

    func resume() {
        if current?.source == .soundscape, ambientOn { ambient.resume() }
        file?.play()
        #if os(iOS)
        if current?.source == .library { MusicLibrary.resume() }
        #endif
    }

    /// Fades out (or stops at once).
    func stop(fade: Bool = true) {
        generation += 1
        let stopping = generation
        let oldFile = file
        // Also a soundscape still fading out from an earlier stop – a second stop (end of the last step, then the
        // end of the routine) used to cancel that fade's stop and left the engine running silently.
        let hadAmbient = ambientOn
        #if os(iOS)
        if current?.source == .library {
            MusicLibrary.stop()
            AudioSessionManager.activate()
        }
        #endif
        file = nil
        current = nil
        guard fade else {
            oldFile?.stop()
            if hadAmbient {
                ambient.stop()
                ambientOn = false
            }
            return
        }
        oldFile?.setVolume(0, fadeDuration: 1.2)
        if hadAmbient { ambient.volume = 0 }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_300_000_000)
            oldFile?.stop()
            if hadAmbient, let self, self.generation == stopping {
                self.ambient.stop()
                self.ambientOn = false
            }
        }
    }
}
