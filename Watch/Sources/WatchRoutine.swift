import SwiftUI
import SwiftData
import WatchKit
import Observation
import MariaCore

/// The morning routine on the wrist: one step after another – tick off, timer (cold shower with water lock), the plank
/// challenge, Wim Hof breathing, prayer and incantations. Date-based clocks and a timer (0.1 s where haptics follow the
/// beat, slower otherwise), so nothing drifts while the wrist is down; a workout session (pulse) or the mindfulness
/// runtime session keeps Maria running meanwhile. Every step clearly begins (a start haptic, its title, light moving
/// in from the frame) and ends (a "done" moment), and can be reached again: Undo right after it, Back at any time,
/// or a tap on it in the sequence – its time comes back with it.
@MainActor
@Observable
final class WatchRoutineModel: Identifiable {
    enum StepState: Equatable {
        case ready
        /// 3 … 2 … 1 before a timer, the plank or the breathing.
        case countdown(Int)
        case running
    }

    /// One of the dots at the top.
    enum Dot: Equatable {
        case done, skipped, current, upcoming
    }

    /// Something the incantations step plays: one of your recordings or an affirmation.
    enum AudioItem: Equatable {
        case file(title: String, url: URL)
        case line(String)
    }

    /// The clear end of a step: "Water ✓ 1:10" for a moment before the next step takes the screen.
    struct StepMoment: Equatable, Identifiable {
        let id: Int
        let title: String
        let symbol: String
        let isDone: Bool
        let seconds: TimeInterval
        let until: Date
    }

    /// "Undo · Water" right after a step was finished or skipped – back to it with its time.
    struct UndoOffer: Equatable, Identifiable {
        let id: Int
        /// The step to go back to.
        let stepIndex: Int
        let title: String
        let until: Date
    }

    /// A moment the frame marks with a band of light moving inward.
    struct Flash: Equatable {
        enum Kind: Equatable { case begin, done, skipped, back }
        let kind: Kind
        let at: Date
    }

    let id = UUID()
    let routine: Routine
    let steps: [RoutineStep]
    /// Your records before this run (shown before a step, compared after the routine).
    let bests: RoutineBests
    /// How long each step usually takes you (median of your last runs on this watch) – what the frame expects.
    let usual: [String: TimeInterval]

    private(set) var index = 0
    private(set) var state: StepState = .ready
    private(set) var isPaused = false
    private(set) var isFinished = false
    /// Active seconds of the current step.
    private(set) var elapsed: TimeInterval = 0
    /// The goal of the current timer (the quick choice) or challenge, in seconds; 0 before it starts.
    private(set) var target = 0
    /// What Maria said last, or the prayer part / affirmation on screen.
    private(set) var line = ""
    /// The latest pulse while measuring.
    private(set) var pulse: Int?
    /// The first pulse of this run – the pulse page shows how far it has come since.
    private(set) var firstPulse: Int?
    private(set) var isWaterLocked = false
    /// One per finished step, in order.
    private(set) var results: [RoutineStepResult] = []

    // Wim Hof
    private(set) var plan: WimHofPlan?
    private(set) var blockIndex = 0
    private(set) var blockElapsed: TimeInterval = 0
    private(set) var breath: WimHofBreath?

    // Prayer and incantations
    private(set) var partIndex = 0
    private(set) var audioItems: [AudioItem] = []
    private(set) var audioIndex = 0

    // After the routine
    private(set) var run: RoutineRun?
    /// Pulse at the start and end, average and curve – only on the watch, never stored.
    private(set) var heartRate: HeartRateSummary?
    private(set) var peaks: [RoutinePeak] = []
    private(set) var hardFacts: [RoutineFact] = []
    private(set) var softFacts: [RoutineFact] = []
    private(set) var streak = 0
    /// Mood picked on the summary (0 = none yet).
    private(set) var moodAfter = 0
    /// The run went into the journal (at least one step done), so mood and note can be added.
    private(set) var hasLog = false
    private(set) var endedEarly = false
    /// Maria's voice is muted for this run (controls page) – haptics, bowls and your recordings go on.
    private(set) var isVoiceMuted = false

    // Step lifecycle
    /// When the current step's clock read 0 – while it runs (nil before it starts and while paused). The frame and the
    /// Always-On clock count from it; the screen itself only observes whole seconds.
    private(set) var runAnchor: Date?
    /// When the current breathing block began (nil while paused).
    private(set) var blockAnchor: Date?
    /// The end of the 3 … 2 … 1 before a step.
    private(set) var countdownUntil: Date?
    /// The step that just ended, for a moment.
    private(set) var moment: StepMoment?
    /// Undo for the step that just ended (a few seconds).
    private(set) var undoOffer: UndoOffer?
    /// The last begin, end or return – the frame sends a band of light inward.
    private(set) var flash: Flash?
    /// The result the step had before you went back to it: its time is back on the clock (paused), or – for breathing,
    /// prayer and incantations – "Keep" takes it as it was.
    private(set) var restored: RoutineStepResult?
    /// All steps are done (the last one by a tap): a few seconds to take it back before the summary.
    private(set) var wrapUpUntil: Date?
    /// What the steps after one you went back to had – each comes back with its step (Keep, or its time on the
    /// clock), and counts if the routine ends before it, so going back never loses a step you did.
    private(set) var parked: [Int: RoutineStepResult] = [:]

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let audio = WatchAudio()
    @ObservationIgnored private let heart = HeartRateMonitor()
    @ObservationIgnored private let runtime = RuntimeSession()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var startedAt = Date()
    /// The whole routine without pauses.
    @ObservationIgnored private var routineClock = RoutineClock()
    @ObservationIgnored private var stepClock = RoutineClock()
    /// The current block of a breathing step.
    @ObservationIgnored private var blockClock = RoutineClock()
    /// Seconds since the routine started when the current step began to run (for the pulse per step).
    @ObservationIgnored private var stepStart: TimeInterval = 0
    @ObservationIgnored private var cues: [RoutineCue] = []
    @ObservationIgnored private var nextCue = 0
    @ObservationIgnored private var blockCues: [RoutineCue] = []
    @ObservationIgnored private var nextBlockCue = 0
    @ObservationIgnored private var holds: [TimeInterval] = []
    /// Breaths of the finished rounds and of the round running now.
    @ObservationIgnored private var breathsBefore = 0
    @ObservationIgnored private var roundBreaths = 0
    /// Step seconds at which the current prayer part or audio item is over; nil while a line or recording plays.
    @ObservationIgnored private var deadline: TimeInterval?
    /// Invalidates late callbacks (speech, recordings) of a step that is over.
    @ObservationIgnored private var stepToken = 0
    @ObservationIgnored private var speechToken = 0
    @ObservationIgnored private var log: SessionLog?
    @ObservationIgnored private var lastLockCheck = Date.distantPast
    /// A chosen prayer or incantation starts right away – you just tapped it.
    @ObservationIgnored private let autoBegin: Bool
    /// Cue haptics wait until the start haptic has played out (they would run into each other).
    @ObservationIgnored private var hapticQuietUntil = Date.distantPast
    /// The seconds before a timer's or challenge's goal (`GoalCountdown`).
    @ObservationIgnored private var countdownCues: [GoalCountdownCue] = []
    @ObservationIgnored private var nextCountdown = 0
    @ObservationIgnored private var momentCount = 0
    /// When a step's end was last felt (its haptic) – the routine's own end adds no second one right after it.
    @ObservationIgnored private var lastStepEndHaptic = Date.distantPast
    /// What the last step says when the wrap-up is over.
    @ObservationIgnored private var wrapUpLines: [String] = []
    /// How long the done moment, the undo offer and the wrap-up stay (screenshots hold them longer).
    @ObservationIgnored var momentSeconds: TimeInterval = 1.8
    @ObservationIgnored var undoSeconds: TimeInterval = 6
    @ObservationIgnored var wrapUpSeconds: TimeInterval = 5

    init(routine: Routine, context: ModelContext, autoBegin: Bool = false) {
        self.routine = routine
        self.steps = routine.activeSteps
        self.context = context
        let history = RoutineHistory.load().filter { $0.routineID == routine.id }
        self.bests = RoutineBests.from(history)
        self.usual = RoutineTimeRing.usualSeconds(history)
        self.autoBegin = autoBegin
    }

    // MARK: What the screen shows

    var step: RoutineStep? { steps.indices.contains(index) ? steps[index] : nil }

    /// How the current step runs here: prayers and incantations with nothing to play are just ticked off.
    var mode: RoutineStepKind {
        guard let step else { return .check }
        switch step.kind {
        case .prayer: return step.prayer.parts.isEmpty ? .check : .prayer
        case .audio: return audioItems.isEmpty ? .check : .audio
        case .check, .timer, .challenge, .breathing: return step.kind
        }
    }

    /// Why a prayer or incantations step is only ticked off.
    var emptyHint: String? {
        guard let step else { return nil }
        switch step.kind {
        case .prayer where step.prayer.parts.isEmpty:
            return tr("Add it on the iPhone", "Auf dem iPhone hinzufügen")
        case .audio where step.affirmations.isEmpty && step.music.source == .library:
            return tr("Play “\(step.music.displayTitle)” in the Music app – then tap done.",
                      "Spiel „\(step.music.displayTitle)“ in der Musik-App – danach Fertig.")
        case .audio where step.affirmations.isEmpty:
            return tr("Add it on the iPhone", "Auf dem iPhone hinzufügen")
        case .audio where audioItems.isEmpty:
            return WatchSound.enabled
                ? tr("Your recordings aren’t on the watch yet – open Maria on the iPhone.", "Deine Aufnahmen sind noch nicht auf der Uhr – öffne Maria auf dem iPhone.")
                : tr("Sound is off on the watch.", "Der Ton ist auf der Uhr aus.")
        default:
            return nil
        }
    }

    func dot(_ i: Int) -> Dot {
        if i < results.count { return results[i].isDone ? .done : .skipped }
        if i == index && !isFinished { return .current }
        // Done before you went back to an earlier step – it comes back with its result.
        if let earlier = parked[i] { return earlier.isDone ? .done : .skipped }
        return .upcoming
    }

    /// Timer: the goals offered before it starts (1 and 2 minutes for the cold shower).
    var choices: [Int] {
        guard let step, step.kind == .timer else { return [] }
        let quick = Set(step.quickSeconds.filter { $0 > 0 }).sorted()
        return quick.isEmpty ? [max(1, step.seconds)] : quick
    }

    /// The goal picked last time, else the step's own.
    var preferredChoice: Int {
        guard let step else { return 60 }
        let saved = UserDefaults.standard.integer(forKey: Self.targetKey(step.id))
        if choices.contains(saved) { return saved }
        if choices.contains(step.seconds) { return step.seconds }
        return choices.last ?? max(1, step.seconds)
    }

    private static func targetKey(_ stepID: String) -> String { "watch.routine.target.\(stepID)" }

    var isOvertime: Bool {
        (mode == .timer || mode == .challenge) && state == .running && target > 0 && elapsed >= Double(target)
    }

    /// 0 … 1 towards the goal.
    var progress: Double {
        guard target > 0 else { return 0 }
        return min(1, elapsed / Double(target))
    }

    /// Whole seconds left to the goal of a running timer or challenge (nil past it or without one).
    var secondsLeft: Int? {
        guard (mode == .timer || mode == .challenge), state == .running, target > 0, !isOvertime else { return nil }
        return max(0, Int((Double(target) - elapsed).rounded(.up)))
    }

    /// What the frame measures the running step against: its goal (should) – or what it is expected to take: your usual
    /// time, else the estimate; a prayer or incantation part by part; a Wim Hof block by its length. nil before the
    /// step runs and while you hold your breath (no goal for that).
    var timeMeasure: RoutineTimeRing.Measure? {
        guard let step, state == .running else { return nil }
        let expected = RoutineTimeRing.Measure.expected(usual[step.id] ?? step.estimatedSeconds)
        switch mode {
        case .timer, .challenge:
            return target > 0 ? .goal(Double(target), record: best) : expected
        case .check:
            return expected
        case .breathing:
            guard let plan, let block, let length = plan.duration(of: block) else { return nil }
            return .expected(length)
        case .prayer:
            let parts = step.prayer.parts.map(\.seconds)
            return parts.isEmpty ? expected : .parts(parts, current: partIndex)
        case .audio:
            let lengths = audioLengths(step)
            return lengths.isEmpty ? expected : .parts(lengths, current: audioIndex)
        }
    }

    /// The seconds each incantation item takes: a recording its length, an affirmation its reading time and the pause.
    private func audioLengths(_ step: RoutineStep) -> [TimeInterval] {
        let gap = max(0, step.affirmations.gap)
        return audioItems.map { item in
            switch item {
            case .file(_, let url):
                let seconds = step.affirmations.files.first { RoutineAudio.url($0.id) == url }?.seconds ?? 0
                return seconds > 0 ? seconds : 60
            case .line(let text):
                return PrayerText.estimatedSeconds(text) + gap
            }
        }
    }

    /// The seconds the frame counts from: the step's clock – or the block's, in Wim Hof breathing.
    var ringElapsed: TimeInterval { mode == .breathing ? blockElapsed : elapsed }
    /// When that clock read 0 (nil while paused or before it runs).
    var ringAnchor: Date? { mode == .breathing ? blockAnchor : runAnchor }

    /// The last ten seconds before the goal: the look turns warm, the frame flares in once a second.
    var isFinalSeconds: Bool { (secondsLeft ?? 99) <= 10 }

    /// When the running timer or challenge reaches its goal (nil while paused).
    var goalDate: Date? {
        guard let runAnchor, target > 0, mode == .timer || mode == .challenge else { return nil }
        return runAnchor.addingTimeInterval(Double(target))
    }

    /// The last step is done; the summary follows in a moment unless you take it back.
    var isWrappingUp: Bool { wrapUpUntil != nil && !isFinished }

    /// The big clock: time left to the goal, "+0:12" past it, counting up for steps without a goal.
    var clockText: String {
        switch mode {
        case .timer, .challenge:
            guard target > 0 else { return TimeCode.clock(Double(step?.seconds ?? 0)) }
            if elapsed >= Double(target) { return "+" + TimeCode.clock((elapsed - Double(target)).rounded(.down)) }
            return TimeCode.clock((Double(target) - elapsed).rounded(.up))
        case .check, .breathing, .prayer, .audio:
            return TimeCode.clock(elapsed.rounded(.down))
        }
    }

    /// The plank's look right now.
    var stage: ChallengeStage {
        let goal = Double(target > 0 ? target : max(1, step?.seconds ?? 60))
        return ChallengeStage.at(state == .running ? elapsed : 0, target: goal)
    }

    var block: WimHofBlock? {
        guard let plan, plan.blocks.indices.contains(blockIndex) else { return nil }
        return plan.blocks[blockIndex]
    }

    /// Breathing out and holding until you tap "Breathe".
    var isHolding: Bool {
        guard state == .running, case .retention? = block else { return false }
        return true
    }

    /// Rounds for this run, changed on the watch before the breathing starts (nil = as set on the iPhone).
    var roundsOverride: Int?

    var rounds: Int { max(1, roundsOverride ?? step?.breathing.rounds ?? 1) }

    /// One round more or less – only before the breathing starts.
    func changeRounds(by delta: Int) {
        guard state == .ready, step?.kind == .breathing else { return }
        let next = min(10, max(1, rounds + delta))
        guard next != rounds else { return }
        roundsOverride = next
        WKInterfaceDevice.current().play(.click)
    }

    /// Rounds from the crown (its own detents are the haptic).
    func setRounds(_ value: Int) {
        guard state == .ready, step?.kind == .breathing else { return }
        let next = min(10, max(1, value))
        guard next != rounds else { return }
        roundsOverride = next
    }
    var breathsPerRound: Int { max(1, step?.breathing.breaths ?? 1) }

    /// How full the lungs are `t` seconds into a breathing block: 0.55 after breathing out, 1 after breathing in. The
    /// frame's light reaches in with it – worked out per frame from the dates, so the screen isn't redrawn ten times a
    /// second for it.
    nonisolated static func breathScale(plan: WimHofPlan?, block: WimHofBlock?, at t: TimeInterval) -> Double {
        guard let plan, let block else { return 0.7 }
        switch block {
        case .breaths:
            return plan.breath(at: t)?.scale ?? 0.6
        case .retention:
            return 0.55
        case .recovery:
            let total = plan.duration(of: block) ?? 20
            let breathe = WimHofPlan.recoveryBreath
            if t < breathe { return 0.55 + 0.45 * max(0, t) / breathe }
            if t > total - breathe { return 1 - 0.45 * min(1, (t - (total - breathe)) / breathe) }
            return 1
        case .rest:
            return 0.72 + 0.06 * sin(t * 2 * .pi / 5)
        }
    }

    /// Seconds left in the current breathing block (nil while holding until you tap).
    var blockRemaining: TimeInterval? {
        guard let plan, let block, let duration = plan.duration(of: block) else { return nil }
        return max(0, duration - blockElapsed)
    }

    var part: PrayerPart? {
        guard let parts = step?.prayer.parts, parts.indices.contains(partIndex) else { return nil }
        return parts[partIndex]
    }

    var partCount: Int { step?.prayer.parts.count ?? 0 }

    var audioItem: AudioItem? { audioItems.indices.contains(audioIndex) ? audioItems[audioIndex] : nil }

    /// Your record for this step (plank, cold), 0 when there is none yet. Breath holds have no record to beat.
    var best: TimeInterval {
        switch step?.effect {
        case .plank?: return bests.plank
        case .cold?: return bests.cold
        default: return 0
        }
    }

    /// Voice for prayers and affirmations (the watch's own settings, unless muted for this run).
    private var canSpeak: Bool { audio.isEnabled && WatchSound.voice && !isVoiceMuted }

    /// The voice can be muted (sound and voice are on in the watch's settings).
    var hasVoice: Bool { audio.isEnabled && WatchSound.voice }

    /// Sound is on: the crown and − / + set Maria's volume (voice, bowls, your recordings).
    var hasSound: Bool { audio.isEnabled }

    /// Maria's volume (0.1 … 1), kept for the next runs and sessions too.
    var volume: Double { Double(audio.volume) }

    func setVolume(_ value: Double) {
        audio.setVolume(Float(value))
    }

    /// A workout session keeps the routine running – only then can the screen be locked against water (unlocking
    /// needs the crown, and the app must stay in front).
    var canLockWater: Bool { heart.isRunning && !isWaterLocked }

    /// A record beaten in this run (not the first time) – from the numbers, not from a fact's text.
    func isRecord(_ fact: RoutineFact) -> Bool {
        guard let run else { return false }
        switch fact.id {
        case "cold": return bests.cold > 0 && (run.done(.cold)?.seconds ?? 0) > bests.cold
        case "plank": return bests.plank > 0 && (run.done(.plank)?.seconds ?? 0) > bests.plank
        // The longest breath hold is a plain value, never a record to beat (safety).
        case "hold": return false
        default: return false
        }
    }

    // MARK: Start

    func start() {
        // onAppear can fire again (e.g. after the wrist is raised) – start only once.
        guard !started else { return }
        started = true
        startedAt = Date()
        routineClock.start(startedAt)
        // Reminders wait in the list while the routine runs; its own wake-up call isn't shown at all.
        WatchRunState.began(id, routineID: routine.id)
        // Measuring the pulse runs a workout session, which keeps the routine going with the wrist down (and allows
        // the water lock); without it the mindfulness runtime session does that.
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
        heart.markStart(startedAt)
        audio.prepareRoutine()
        audio.start()
        scheduleTick(0.1)
        guard !steps.isEmpty else {
            finishRoutine(endedEarly: true)
            return
        }
        if autoBegin && steps.count == 1 {
            // A prayer or incantation you just tapped: no greeting, no title read out – it begins.
            enter(0, autoStart: true, saying: [], speaksTitle: false)
            if emptyHint == nil { begin() }
        } else {
            enter(0, autoStart: true, saying: RoutineSpeech.opening(routine).map { [$0] } ?? [])
        }
    }

    // MARK: Actions

    /// Start in the ready state – a timer with the chosen goal (seconds).
    func begin(target chosen: Int? = nil) {
        guard !isFinished, state == .ready, let step else { return }
        restored = nil
        switch mode {
        case .timer:
            let goal = max(1, chosen ?? preferredChoice)
            target = goal
            UserDefaults.standard.set(goal, forKey: Self.targetKey(step.id))
            startCountdown()
        case .challenge:
            target = max(1, step.seconds)
            startCountdown()
        case .breathing:
            startCountdown()
        case .check, .prayer, .audio:
            beginRunning(Date())
        }
    }

    func togglePause() {
        guard !isFinished, state == .running else { return }
        let now = Date()
        if isPaused {
            isPaused = false
            stepClock.start(now)
            if plan != nil { blockClock.start(now) }
            routineClock.start(now)
            runAnchor = now.addingTimeInterval(-stepClock.elapsed(now))
            if plan != nil { blockAnchor = now.addingTimeInterval(-blockClock.elapsed(now)) }
            audio.resume()
            // A timer or challenge needs the screen in front again (the system may have ended the session meanwhile).
            if mode == .timer || mode == .challenge { keepAlive() }
        } else {
            isPaused = true
            stepClock.pause(now)
            blockClock.pause(now)
            routineClock.pause(now)
            runAnchor = nil
            blockAnchor = nil
            elapsed = stepClock.elapsed(now)
            audio.pause()
        }
        WKInterfaceDevice.current().play(.click)
        adjustTickRate()
    }

    /// "Done": the step counts. In the ready state only a check step can be ticked off without timing it.
    func complete() {
        guard !isFinished, step != nil else { return }
        switch state {
        case .running:
            stepEndHaptic()
            finishStep(.done, automatic: false)
        case .ready where mode == .check:
            stepEndHaptic()
            finishStep(.done, automatic: false)
        case .ready, .countdown:
            return
        }
    }

    func skip() {
        guard !isFinished, step != nil else { return }
        WKInterfaceDevice.current().play(.click)
        finishStep(.skipped, automatic: false)
    }

    /// Ends the routine now; the steps left count as skipped.
    func end() {
        guard !isFinished else { return }
        finishRoutine(endedEarly: true)
    }

    /// Ends the breath hold ("Breathe").
    func breathe() {
        guard !isFinished, !isPaused, isHolding else { return }
        let now = Date()
        holds.append(blockClock.elapsed(now))
        // A quiet acknowledgement – the end of a hold is no success to celebrate.
        WKInterfaceDevice.current().play(.click)
        nextBlock(now)
    }

    /// The next prayer part or affirmation ("Next"); after the last one ("Done") the step is done.
    func next() {
        guard !isFinished, !isPaused, state == .running, mode == .prayer || mode == .audio else { return }
        audio.interruptSpeech()
        audio.stopTrack()
        WKInterfaceDevice.current().play(.click)
        stepToken += 1
        advanceContent(byTap: true)
    }

    /// The last prayer part or affirmation is on screen – "Next" would end the step.
    var isLastPart: Bool {
        switch mode {
        case .prayer: return partIndex + 1 >= partCount
        case .audio: return audioIndex + 1 >= audioItems.count
        case .check, .timer, .challenge, .breathing: return true
        }
    }

    /// Mutes or unmutes Maria's voice for this run. A part that was being read aloud stays on screen for about as
    /// long as reading it takes, then the next one follows.
    func toggleVoice() {
        isVoiceMuted.toggle()
        audio.voiceMuted = isVoiceMuted
        WKInterfaceDevice.current().play(.click)
        guard isVoiceMuted else { return }
        // A guidance line in progress stops (its follow-up is dropped).
        speechToken += 1
        var reading: String?
        if state == .running, deadline == nil {
            switch mode {
            case .prayer:
                if let step, step.prayer.mode == .audio, let part, part.spoken { reading = part.text }
            case .audio:
                if case .line(let text)? = audioItem { reading = text }
            case .check, .timer, .challenge, .breathing:
                break
            }
        }
        audio.interruptSpeech()
        guard let reading else { return }
        // The line's own "done" never comes now – time it instead.
        stepToken += 1
        let gap = mode == .audio ? max(0, step?.affirmations.gap ?? 0) : 1.5
        deadline = stepClock.elapsed() + max(2, PrayerText.estimatedSeconds(reading)) + gap
    }

    /// Locks the screen against water now (controls page) – the crown unlocks it.
    func lockWaterNow() {
        guard canLockWater else { return }
        lockWater()
        WKInterfaceDevice.current().play(.click)
    }

    /// The summary was closed.
    func close() {
        WatchRunState.ended(id)
        audio.stop()
    }

    /// A step's end, felt: the success haptic – or, where the bowl marks the end with sound on, a quiet click, so no
    /// success tone stacks on the bowl. Remembered, so the routine's own end doesn't add a second one right after.
    private func stepEndHaptic(afterBowl: Bool = false) {
        WKInterfaceDevice.current().play(afterBowl && audio.isEnabled ? .click : .success)
        lastStepEndHaptic = Date()
    }

    // MARK: Going back

    /// Back is possible: a step before this one (or, in a prayer or incantation on its own, a part before this one).
    var canGoBack: Bool {
        guard !isFinished else { return false }
        if steps.count > 1 { return !results.isEmpty }
        return state == .running && !isPaused && currentPart > 0
    }

    /// The prayer part or audio item on screen.
    var currentPart: Int { mode == .prayer ? partIndex : audioIndex }

    /// Back one step – or, in a prayer or incantation on its own, one part.
    func back() {
        guard canGoBack else { return }
        if steps.count > 1 {
            goBack(to: results.count - 1)
        } else {
            goToPart(currentPart - 1)
        }
    }

    /// Takes back the step that just ended (the undo offer, or the last one during the wrap-up).
    func undo() {
        if isWrappingUp {
            goBack(to: steps.count - 1)
        } else if let offer = undoOffer {
            goBack(to: offer.stepIndex)
        }
    }

    /// Back to a finished or skipped step: the steps from there on are open again, and the step gets its time back –
    /// paused on the clock (Resume goes on, Restart redoes it), or for breathing, prayer and incantations ready to
    /// start again with "Keep" for the result it had. What the step on screen did so far is dropped; it comes again.
    func goBack(to stepIndex: Int) {
        guard !isFinished, stepIndex >= 0, stepIndex < results.count, stepIndex < steps.count else { return }
        let old = results[stepIndex]
        let now = Date()
        for i in (stepIndex + 1)..<results.count { parked[i] = results[i] }
        // The step on screen had come back with a result itself: that one waits too.
        if let kept = restored, step != nil, results.count == index, index > stepIndex { parked[index] = kept }
        parked[stepIndex] = nil
        if step != nil, results.count == index { leaveStep() }
        // A line still being said belongs to the step you leave.
        audio.interruptSpeech()
        results.removeSubrange(stepIndex...)
        wrapUpUntil = nil
        wrapUpLines = []
        undoOffer = nil
        moment = nil
        routineClock.start(now)
        flash = Flash(kind: .back, at: now)
        WKInterfaceDevice.current().play(.directionDown)
        enter(stepIndex, autoStart: false, saying: [])
        restore(old)
        adjustTickRate()
    }

    /// The prayer part or audio item `i` (the sequence page, Back) – read or played from its start.
    func goToPart(_ i: Int) {
        guard !isFinished, !isPaused, state == .running, i >= 0 else { return }
        switch mode {
        case .prayer:
            guard i < partCount else { return }
        case .audio:
            guard i < audioItems.count else { return }
        case .check, .timer, .challenge, .breathing:
            return
        }
        audio.interruptSpeech()
        audio.stopTrack()
        stepToken += 1
        deadline = nil
        flash = Flash(kind: .back, at: Date())
        WKInterfaceDevice.current().play(.directionDown)
        if mode == .prayer { startPart(i) } else { startAudioItem(i) }
    }

    /// Starts the step on screen over – from its ready state (a check step starts right away).
    func restart() {
        guard !isFinished, step != nil, state != .ready || restored != nil else { return }
        leaveStep()
        WKInterfaceDevice.current().play(.click)
        enter(index, autoStart: true, saying: [], speaksTitle: false)
    }

    /// Keeps the result a step had before you went back to it, and goes on.
    func keepRestored() {
        guard !isFinished, state == .ready, let old = restored, old.isDone, step != nil, results.count == index else { return }
        stepEndHaptic()
        results.append(old)
        leaveStep()
        advance(from: index, result: old, automatic: false, saying: [])
    }

    /// A tap on the done moment: the next step right away.
    func dismissMoment() {
        moment = nil
        adjustTickRate()
    }

    /// The wrap-up's "Finish": the summary now.
    func finishNow() {
        guard isWrappingUp else { return }
        finishRoutine(endedEarly: false, saying: wrapUpLines)
    }

    /// The old time back on the clock, or the step ready again – see `goBack`.
    private func restore(_ old: RoutineStepResult) {
        restored = old
        guard let step, old.seconds >= 1 else { return }
        switch mode {
        case .timer, .challenge:
            let goal = max(1, Int((old.target ?? Double(step.seconds)).rounded()))
            // A timer that ended itself at its goal was complete: "Keep" or "Again", not a clock stuck at the goal.
            if mode == .timer, step.autoFinish, old.seconds >= Double(goal) - 0.5 { return }
            target = goal
            resumeRunning(at: old.seconds)
        case .check:
            resumeRunning(at: old.seconds)
        case .breathing, .prayer, .audio:
            break
        }
    }

    /// The step at a time it had reached before, paused: Resume goes on from there.
    private func resumeRunning(at seconds: TimeInterval) {
        let now = Date()
        beginRunning(now.addingTimeInterval(-seconds), resumed: true)
        isPaused = true
        stepClock.pause(now)
        routineClock.pause(now)
        runAnchor = nil
        elapsed = seconds
        audio.pause()
    }

    // MARK: Steps

    private func enter(_ i: Int, autoStart: Bool, saying lines: [String], speaksTitle: Bool = true) {
        index = i
        state = .ready
        isPaused = false
        elapsed = 0
        target = 0
        line = ""
        plan = nil
        blockIndex = 0
        blockElapsed = 0
        breath = nil
        holds = []
        breathsBefore = 0
        roundBreaths = 0
        partIndex = 0
        audioIndex = 0
        deadline = nil
        roundsOverride = nil
        runAnchor = nil
        blockAnchor = nil
        countdownUntil = nil
        restored = nil
        countdownCues = []
        nextCountdown = 0
        let step = steps[i]
        audioItems = step.kind == .audio ? Self.makeAudioItems(for: step) : []
        say(lines + (speaksTitle ? [step.displayTitle] : []))
        // Check steps start right away when you came here with a tap; after a step that ended itself (water lock)
        // the next one waits until you are ready.
        if autoStart, mode == .check { beginRunning(Date()) }
    }

    private func startCountdown() {
        countdownUntil = Date().addingTimeInterval(3)
        state = .countdown(3)
        WKInterfaceDevice.current().play(.click)
        adjustTickRate()
    }

    /// The step runs from `start` on (now, or earlier when it gets back a time it had reached). `resumed`: no start
    /// haptic, no water lock, and the cues already past stay quiet.
    private func beginRunning(_ start: Date, resumed: Bool = false) {
        guard let step else { return }
        let now = Date()
        let already = max(0, now.timeIntervalSince(start))
        state = .running
        isPaused = false
        stepClock = RoutineClock()
        stepClock.start(start)
        stepStart = max(0, start.timeIntervalSince(startedAt))
        elapsed = already
        runAnchor = start
        countdownUntil = nil
        cues = []
        nextCue = 0
        countdownCues = []
        nextCountdown = 0
        deadline = nil
        if !resumed {
            WKInterfaceDevice.current().play(.start)
            // The first cue (an inhale, a tick) follows a moment later instead of running into the start.
            hapticQuietUntil = now.addingTimeInterval(0.4)
            flash = Flash(kind: .begin, at: now)
        }
        switch mode {
        case .check:
            break
        case .timer, .challenge:
            // Before the goal the watch's countdown speaks the time left; the goal and the time past it come from the
            // routine's cues.
            cues = RoutineCues.cues(for: step, target: target).filter { $0.at >= Double(target) }
            countdownCues = GoalCountdown.cues(target: target, every: step.cueEvery)
            nextCue = cues.firstIndex { $0.at > already } ?? cues.count
            nextCountdown = countdownCues.firstIndex { $0.at > already } ?? countdownCues.count
            if mode == .timer, step.waterLock, !resumed { lockWater() }
            keepAlive()
        case .breathing:
            var options = step.breathing
            options.rounds = rounds
            plan = WimHofPlan(options)
            holds = []
            breathsBefore = 0
            roundBreaths = 0
            startBlock(0, at: start)
        case .prayer:
            startPart(0)
        case .audio:
            startAudioItem(0)
        }
    }

    /// A timed step must not lose the screen: when the workout session isn't there (or the system ended it), the
    /// mindfulness session keeps Maria in front – the wrist raised shows the run, not the watch face.
    private func keepAlive() {
        if !heart.isRunning { runtime.start() }
    }

    /// Ten ticks a second for the countdown and the breathing (haptics on the beat), four for timers and reading
    /// (clocks show whole seconds, every cue is timed by the date, so nothing drifts), one for a check step and two
    /// while a step waits for you or is paused.
    private var tickInterval: TimeInterval {
        switch state {
        case .ready: return 0.5
        case .countdown: return 0.1
        case .running:
            if isPaused { return 0.5 }
            switch mode {
            case .breathing: return 0.1
            case .check: return moment == nil ? 1 : 0.5
            case .timer, .challenge, .prayer, .audio: return 0.25
            }
        }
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

    private func tick() {
        guard !isFinished else { return }
        let now = Date()
        if let moment, now >= moment.until { self.moment = nil }
        if let undoOffer, now >= undoOffer.until { self.undoOffer = nil }
        if let wrapUpUntil {
            if now >= wrapUpUntil { finishRoutine(endedEarly: false, saying: wrapUpLines) }
            return
        }
        checkWaterLock(now)
        switch state {
        case .ready:
            return
        case .countdown(let shown):
            let left = Int((countdownUntil ?? now).timeIntervalSince(now).rounded(.up))
            if left <= 0 {
                beginRunning(now)
            } else if left != shown {
                state = .countdown(left)
                WKInterfaceDevice.current().play(.click)
            }
        case .running:
            guard !isPaused else { return }
            // The screen shows whole seconds: publish only when the second changes, so the views don't redraw four
            // (or ten) times a second for nothing – the frame's motion works from the dates.
            let e = stepClock.elapsed(now)
            if Int(e) != Int(elapsed) { elapsed = e }
            switch mode {
            case .check:
                break
            case .timer, .challenge:
                fireCountdown(at: e)
                fireStepCues(at: e)
            case .breathing:
                tickBreathing(now)
            case .prayer, .audio:
                if let deadline, e >= deadline { advanceContent() }
            }
        }
    }

    /// Plays a haptic – a moment later if the start haptic is still playing.
    private func cueHaptic(_ play: @escaping @MainActor () -> Void) {
        let wait = hapticQuietUntil.timeIntervalSinceNow
        guard wait > 0 else {
            play()
            return
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            play()
        }
    }

    private func cueHaptic(_ haptic: RoutineCue.Haptic) {
        cueHaptic { RoutineHaptics.play(haptic) }
    }

    /// Timer and challenge: the goal ("Done!" or "Goal reached"), the time past it, fire – and the end, when the timer
    /// ends itself.
    private func fireStepCues(at elapsed: TimeInterval) {
        while nextCue < cues.count, cues[nextCue].at <= elapsed {
            let cue = cues[nextCue]
            nextCue += 1
            if let text = cue.text { line = text }
            let isGoal = target > 0 && cue.at == Double(target)
            if cue.finishes {
                // Ends even after the watch was asleep – your hands are wet. A bowl you hear with the voice off too,
                // and a full haptic you feel under the shower: a step that ends by itself must never be missed.
                audio.ring(.soft)
                stepEndHaptic()
                finishStep(.done, seconds: TimeInterval(target), automatic: true, saying: cue.text.map { [$0] } ?? [])
                return
            }
            // After the watch was asleep, don't fire every missed line at once.
            guard elapsed - cue.at <= 2.5 else { continue }
            if isGoal { audio.ring(.soft) }
            // The bowl marks the goal with sound on – a tap then, no success tone on top of it.
            cueHaptic(isGoal && audio.isEnabled && cue.haptic == .success ? .tick : cue.haptic)
            if let text = cue.text { say([text]) }
        }
    }

    /// The seconds before the goal: a tick every 10 seconds, the time left, "10", then 5 – 4 – 3 – 2 – 1 – spoken, or as
    /// beeps with the voice off; the haptics always. So you know where you are with the screen dark or the wrist down.
    private func fireCountdown(at elapsed: TimeInterval) {
        while nextCountdown < countdownCues.count, countdownCues[nextCountdown].at <= elapsed {
            let cue = countdownCues[nextCountdown]
            nextCountdown += 1
            // After the watch was asleep, what is past stays quiet.
            guard elapsed - cue.at <= 1.5 else { continue }
            let haptic = cue.haptic
            cueHaptic { CountdownHaptics.play(haptic) }
            if cue.ticks { audio.tick(.soft) }
            guard let text = cue.text else { continue }
            // Spoken in the routine's own voice – a count in a second voice (the phone's clip not here yet) beeps.
            if routine.voice && canSpeak && audio.speaksInOwnVoice(RoutineSpeech.item(text)) {
                say([text])
            } else if cue.left <= 10 {
                audio.tick(.count)
            }
        }
    }

    /// Records the current step.
    private func record(_ status: RoutineStepResult.Status, seconds: TimeInterval? = nil) {
        guard let step, results.count == index else { return }
        let now = Date()
        let running = state == .running
        var active = running ? stepClock.elapsed(now) : 0
        var heldNow = holds
        let isBreathing = mode == .breathing
        // A hold that is still running when you finish the step counts.
        if running, isBreathing, isHolding, status == .done {
            let hold = blockClock.elapsed(now)
            if hold >= 1 { heldNow.append(hold) }
        }
        if let seconds { active = seconds }
        results.append(RoutineStepResult(
            stepID: step.id,
            kind: step.kind,
            effect: step.effect,
            title: step.displayTitle,
            start: running ? stepStart : max(0, now.timeIntervalSince(startedAt)),
            seconds: active,
            target: step.hasTarget && target > 0 ? TimeInterval(target) : nil,
            status: status,
            breaths: isBreathing ? breathsBefore + roundBreaths : 0,
            holds: isBreathing ? heldNow : []
        ))
    }

    private func finishStep(_ status: RoutineStepResult.Status, seconds: TimeInterval? = nil, automatic: Bool, saying lines: [String] = []) {
        guard !isFinished, step != nil else { return }
        let from = index
        record(status, seconds: seconds)
        guard let result = results.last, results.count == from + 1 else { return }
        leaveStep()
        advance(from: from, result: result, automatic: automatic, saying: lines)
    }

    /// After a step: its done moment, Undo, and the next step – or the end. The last step finished by a tap gets a few
    /// seconds to take it back before the summary (a whole routine shouldn't end on an accidental double tap).
    private func advance(from: Int, result: RoutineStepResult, automatic: Bool, saying lines: [String]) {
        let step = steps[from]
        let now = Date()
        momentCount += 1
        moment = StepMoment(id: momentCount, title: step.displayTitle, symbol: step.symbol, isDone: result.isDone,
                            seconds: result.seconds, until: now.addingTimeInterval(momentSeconds))
        flash = Flash(kind: result.isDone ? .done : .skipped, at: now)
        let next = from + 1
        if next < steps.count {
            undoOffer = UndoOffer(id: momentCount, stepIndex: from, title: step.displayTitle, until: now.addingTimeInterval(undoSeconds))
            if let earlier = parked.removeValue(forKey: next) {
                // A step done before you went back: it comes with what it had.
                enter(next, autoStart: false, saying: lines)
                restore(earlier)
            } else {
                enter(next, autoStart: !automatic, saying: lines)
            }
        } else if automatic || steps.count == 1 {
            undoOffer = nil
            finishRoutine(endedEarly: false, saying: lines)
        } else {
            undoOffer = nil
            index = next
            state = .ready
            runAnchor = nil
            blockAnchor = nil
            routineClock.pause(now)
            wrapUpLines = lines
            wrapUpUntil = now.addingTimeInterval(wrapUpSeconds)
        }
        adjustTickRate()
    }

    /// Stops what the step still plays.
    private func leaveStep() {
        stepToken += 1
        deadline = nil
        cues = []
        nextCue = 0
        countdownCues = []
        nextCountdown = 0
        blockCues = []
        nextBlockCue = 0
        if mode == .prayer || mode == .audio {
            audio.interruptSpeech()
            audio.stopTrack()
        }
        if isPaused {
            isPaused = false
            routineClock.start()
            audio.resume()
        }
    }

    // MARK: Wim Hof

    private func startBlock(_ i: Int, at start: Date) {
        guard let plan, plan.blocks.indices.contains(i) else { return }
        blockIndex = i
        blockClock = RoutineClock()
        blockClock.start(start)
        blockAnchor = start
        blockElapsed = max(0, Date().timeIntervalSince(start))
        blockCues = plan.cues(for: plan.blocks[i])
        nextBlockCue = 0
        breath = nil
    }

    private func tickBreathing(_ now: Date) {
        guard let plan, let block else { return }
        let t = blockClock.elapsed(now)
        // Whole seconds on screen (hold time, recovery); the frame follows the breath from the dates.
        if Int(t) != Int(blockElapsed) { blockElapsed = t }
        while nextBlockCue < blockCues.count, blockCues[nextBlockCue].at <= t {
            let cue = blockCues[nextBlockCue]
            nextBlockCue += 1
            if let text = cue.text { line = text }
            guard t - cue.at <= 2.5 else { continue }
            cueHaptic(cue.haptic)
            if let text = cue.text { say([text]) }
        }
        if case .breaths = block {
            let current = plan.breath(at: t)
            // A new breath or phase, not every tenth of a second.
            if current?.number != breath?.number || current?.phase != breath?.phase { breath = current }
            if let number = current?.number, number > roundBreaths { roundBreaths = number }
        }
        if let duration = plan.duration(of: block), t >= duration {
            if case .breaths = block { roundBreaths = breathsPerRound }
            nextBlock(now)
        }
    }

    private func nextBlock(_ now: Date) {
        guard let plan else { return }
        if case .breaths? = block {
            breathsBefore += roundBreaths
            roundBreaths = 0
        }
        let next = blockIndex + 1
        guard next < plan.blocks.count else {
            breath = nil
            stepEndHaptic()
            finishStep(.done, automatic: true, saying: [RoutineSpeech.done])
            return
        }
        startBlock(next, at: now)
    }

    // MARK: Prayer

    private func startPart(_ i: Int) {
        guard let step, step.prayer.parts.indices.contains(i) else { return }
        let part = step.prayer.parts[i]
        partIndex = i
        line = part.text
        let token = stepToken
        switch step.prayer.mode {
        case .audio:
            if part.spoken, !part.text.isEmpty, canSpeak {
                // Read aloud, then a breath before the next part.
                deadline = nil
                if i > 0 { WKInterfaceDevice.current().play(.click) }
                let started = stepClock.elapsed()
                audio.speak(RoutinePhrases.prayerItem(part)) { [weak self] in
                    guard let self, self.stepToken == token, self.partIndex == i else { return }
                    let now = self.stepClock.elapsed()
                    // A part with its own, longer time (e.g. preparation) waits until that time is up.
                    self.deadline = part.hasOwnTime ? max(now + 1.5, started + part.seconds) : now + 1.5
                }
            } else {
                // Learned by heart (or the voice is off): only the bowl, then time to say it yourself.
                markPart()
                deadline = stepClock.elapsed() + max(2, part.seconds)
            }
        case .text:
            // On screen until you tap "Next".
            deadline = nil
            if i > 0 { WKInterfaceDevice.current().play(.click) }
        case .sounds:
            markPart()
            deadline = stepClock.elapsed() + max(2, part.seconds)
        }
    }

    private func markPart() {
        audio.ring(.soft)
        WKInterfaceDevice.current().play(.notification)
    }

    // MARK: Incantations

    private static func makeAudioItems(for step: RoutineStep) -> [AudioItem] {
        var items: [AudioItem] = []
        if WatchSound.enabled {
            for file in step.affirmations.files where RoutineAudio.isValidName(file.id) && RoutineAudio.exists(file.id) {
                items.append(.file(title: file.title, url: RoutineAudio.url(file.id)))
            }
        }
        let lines = step.affirmations.lines
        for _ in 0..<min(20, max(1, step.affirmations.repeats)) {
            items += lines.map { AudioItem.line($0) }
        }
        return items
    }

    private func startAudioItem(_ i: Int) {
        guard let step, audioItems.indices.contains(i) else { return }
        audioIndex = i
        let token = stepToken
        switch audioItems[i] {
        case .file(let title, let url):
            line = title
            deadline = nil
            let playing = audio.playTrack(url) { [weak self] in
                guard let self, self.stepToken == token, self.audioIndex == i else { return }
                self.deadline = self.stepClock.elapsed() + 1
            }
            if !playing { deadline = stepClock.elapsed() }
        case .line(let text):
            line = text
            let gap = max(0, step.affirmations.gap)
            if canSpeak {
                deadline = nil
                audio.speak(RoutineSpeech.item(text)) { [weak self] in
                    guard let self, self.stepToken == token, self.audioIndex == i else { return }
                    // Time to say it yourself.
                    self.deadline = self.stepClock.elapsed() + gap
                }
            } else {
                deadline = stepClock.elapsed() + PrayerText.estimatedSeconds(text) + gap
            }
        }
    }

    /// The next prayer part or audio item – or the end of the step (tapped "Done": the next check step starts
    /// right away, as after any tap).
    private func advanceContent(byTap: Bool = false) {
        deadline = nil
        switch mode {
        case .prayer:
            if partIndex + 1 < partCount {
                startPart(partIndex + 1)
            } else {
                // The bowl ends the prayer; with sound off the haptic does.
                audio.ring(.strike)
                stepEndHaptic(afterBowl: true)
                finishStep(.done, automatic: !byTap)
            }
        case .audio:
            if audioIndex + 1 < audioItems.count {
                startAudioItem(audioIndex + 1)
            } else {
                stepEndHaptic()
                finishStep(.done, automatic: !byTap)
            }
        case .check, .timer, .challenge, .breathing:
            break
        }
    }

    // MARK: Voice and water lock

    /// Guidance (step titles, time, breathing cues) – one line after another; a newer call takes over.
    /// Off when the routine's voice is off; haptics always play.
    private func say(_ lines: [String], then: (() -> Void)? = nil) {
        speechToken += 1
        let token = speechToken
        guard routine.voice, !isVoiceMuted, let first = lines.first else {
            then?()
            return
        }
        let rest = Array(lines.dropFirst())
        audio.speak(RoutineSpeech.item(first)) { [weak self] in
            guard let self, self.speechToken == token else { return }
            if rest.isEmpty {
                then?()
            } else {
                self.say(rest, then: then)
            }
        }
    }

    /// The cold shower: the screen ignores water drops; turning the crown unlocks it (and pushes the water out).
    private func lockWater() {
        let device = WKInterfaceDevice.current()
        guard !device.isWaterLockEnabled else { return }
        device.enableWaterLock()
        isWaterLocked = device.isWaterLockEnabled
    }

    private func checkWaterLock(_ now: Date) {
        guard now.timeIntervalSince(lastLockCheck) >= 0.5 else { return }
        lastLockCheck = now
        let locked = WKInterfaceDevice.current().isWaterLockEnabled
        if locked != isWaterLocked { isWaterLocked = locked }
    }

    // MARK: End

    private func finishRoutine(endedEarly: Bool, saying lines: [String] = []) {
        guard !isFinished else { return }
        if endedEarly, step != nil, results.count == index {
            if let old = restored, old.isDone {
                // A step you came back to keeps what it had – or its time on the clock, if you went on with it.
                if state == .running, mode == .timer || mode == .challenge || mode == .check {
                    record(.done)
                } else {
                    results.append(old)
                }
            } else {
                record(.skipped)
            }
            leaveStep()
        }
        // Steps you didn't get to count as skipped – unless you had done them before going back.
        let now = Date()
        for i in results.count..<steps.count {
            if let earlier = parked[i] {
                results.append(earlier)
                continue
            }
            let step = steps[i]
            results.append(RoutineStepResult(stepID: step.id, kind: step.kind, effect: step.effect, title: step.displayTitle,
                                             start: max(0, now.timeIntervalSince(startedAt)), seconds: 0, status: .skipped))
        }
        parked = [:]
        isFinished = true
        WatchRunState.ended(id)
        self.endedEarly = endedEarly
        timer?.invalidate()
        timer = nil
        routineClock.pause(now)
        state = .ready
        let run = RoutineRun(routineID: routine.id, startedAt: startedAt, seconds: routineClock.elapsed(now),
                             steps: results, device: DeviceInfo.name)

        runtime.stop()
        heart.stop()
        let readings = heart.readings
        heartRate = HeartRateSummary.make(readings, duration: now.timeIntervalSince(startedAt))
        let pulses = RoutineReport.pulses(readings, run: run)
        peaks = Self.findPeaks(readings, pulses: pulses, run: run, steps: steps)
        pulse = nil

        if run.doneCount > 0 {
            RoutineHistory.append(run)
            log = LibraryService.logRoutine(run, routine: routine, source: .watch, in: context)
            hasLog = true
        }
        streak = LibraryService.routineStreak(routine.id, in: context)
        hardFacts = RoutineReport.hardFacts(run, streak: streak, previousBest: bests, heart: heartRate)
        softFacts = RoutineReport.softFacts(run, streak: streak, previousBest: bests, heart: heartRate, pulses: pulses)
        self.run = run

        if endedEarly || run.doneCount == 0 {
            WKInterfaceDevice.current().play(.stop)
            audio.stop()
        } else {
            // One clear end: the last step that just ended had its own haptic (and bowl) – no second one on top.
            if now.timeIntervalSince(lastStepEndHaptic) > 2 { WKInterfaceDevice.current().play(.success) }
            // The last words play out and the last bowl (the prayer's strike) fades, then the speaker is released.
            let sound = audio
            say(lines + [RoutineSpeech.closing(routine)]) {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                    sound.stop()
                }
            }
        }
    }

    /// The highest pulse of each step, where it was measured.
    private static func findPeaks(_ readings: [HeartRateSample], pulses: [String: StepPulse], run: RoutineRun, steps: [RoutineStep]) -> [RoutinePeak] {
        var peaks: [RoutinePeak] = []
        for (offset, result) in run.steps.enumerated() {
            guard let pulse = pulses[result.stepID] else { continue }
            let end = result.start + result.seconds
            let inside = readings.filter { $0.t >= result.start && $0.t <= end && $0.bpm >= 25 && $0.bpm <= 250 }
            guard let top = inside.max(by: { $0.bpm < $1.bpm }) else { continue }
            let symbol = steps.first(where: { $0.id == result.stepID })?.symbol ?? result.kind.symbol
            peaks.append(RoutinePeak(id: "\(offset)-\(result.stepID)", symbol: symbol, title: result.title, t: top.t,
                                     bpm: pulse.peak, average: pulse.average))
        }
        return peaks
    }
}

extension WatchRoutineModel {
    /// The soft facts worth reading first on the small screen: your records and the strongest effects.
    var rankedSoftFacts: [RoutineFact] {
        let order = ["soft-cold", "soft-plank", "soft-breathing", "soft-heart", "soft-habit", "soft-prayer", "soft-water", "soft-teeth", "soft-affirmation"]
        return softFacts.sorted { (order.firstIndex(of: $0.id) ?? order.count) < (order.firstIndex(of: $1.id) ?? order.count) }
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

/// The highest pulse during one step (watch only).
struct RoutinePeak: Identifiable, Equatable {
    let id: String
    let symbol: String
    let title: String
    /// Seconds since the routine started.
    let t: TimeInterval
    let bpm: Int
    let average: Int
}

/// The routine's haptics – they play even with the voice off (the watch may be in the shower with you).
@MainActor
enum RoutineHaptics {
    static func play(_ haptic: RoutineCue.Haptic) {
        let device = WKInterfaceDevice.current()
        switch haptic {
        case .tick: device.play(.click)
        case .inhale: device.play(.directionUp)
        case .exhale: device.play(.directionDown)
        case .hold: device.play(.click)
        case .milestone: device.play(.notification)
        case .success: device.play(.success)
        case .fire:
            // Past the goal: a short rising burst – felt, without a success tone over the voice.
            device.play(.directionUp)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 250_000_000)
                WKInterfaceDevice.current().play(.directionUp)
                try? await Task.sleep(nanoseconds: 250_000_000)
                WKInterfaceDevice.current().play(.directionUp)
            }
        }
    }
}

#if DEBUG
extension WatchRoutineModel {
    /// Screenshot mode: the routine at a step, the steps before it done; `running` starts it `seconds` in.
    func debugJump(to stepID: String, running: Bool, elapsed seconds: TimeInterval = 0) {
        guard !isFinished, let goal = steps.firstIndex(where: { $0.id == stepID }) else { return }
        results = steps.prefix(goal).enumerated().map { offset, step in
            RoutineStepResult(stepID: step.id, kind: step.kind, effect: step.effect, title: step.displayTitle,
                              start: Double(offset) * 90, seconds: 70,
                              target: step.hasTarget ? Double(step.seconds) : nil, status: .done)
        }
        enter(goal, autoStart: false, saying: [])
        guard running, let step else { return }
        if mode == .timer || mode == .challenge { target = max(1, target > 0 ? target : step.seconds) }
        beginRunning(Date().addingTimeInterval(-seconds), resumed: true)
        adjustTickRate()
    }

    /// Screenshot mode: the timer of a step with a goal of `goal` seconds, `left` seconds before it.
    func debugTimer(_ stepID: String, goal: Int, left: Int) {
        guard !isFinished, let i = steps.firstIndex(where: { $0.id == stepID }) else { return }
        results = steps.prefix(i).enumerated().map { offset, step in
            RoutineStepResult(stepID: step.id, kind: step.kind, effect: step.effect, title: step.displayTitle,
                              start: Double(offset) * 90, seconds: 70, status: .done)
        }
        enter(i, autoStart: false, saying: [])
        target = max(1, goal)
        beginRunning(Date().addingTimeInterval(-Double(max(0, goal - left))), resumed: true)
        adjustTickRate()
    }

    /// Screenshot mode: a step finished by a tap – its done moment and the undo offer stay `hold` seconds.
    func debugFinish(_ stepID: String, after seconds: TimeInterval, moment: Bool, hold: TimeInterval = 120) {
        momentSeconds = moment ? hold : 0.01
        undoSeconds = hold
        debugJump(to: stepID, running: true, elapsed: seconds)
        complete()
    }

    /// Screenshot mode: went on from `stepID` and came back to it – its time paused on the clock.
    func debugReturn(to stepID: String, after seconds: TimeInterval) {
        debugJump(to: stepID, running: true, elapsed: seconds)
        complete()
        if let i = steps.firstIndex(where: { $0.id == stepID }) { goBack(to: i) }
    }

    /// Screenshot mode: the last step done by a tap – the wrap-up before the summary stays `hold` seconds.
    func debugWrapUp(hold: TimeInterval = 120) {
        guard let last = steps.last else { return }
        wrapUpSeconds = hold
        momentSeconds = 0.01
        undoSeconds = hold
        debugJump(to: last.id, running: true, elapsed: 30)
        complete()
    }

    /// Screenshot mode: the summary of a full morning.
    func debugShowSummary() {
        guard !isFinished else { return }
        let total: TimeInterval = 1_490
        startedAt = Date().addingTimeInterval(-total)
        routineClock = RoutineClock()
        routineClock.start(startedAt)
        var offset: TimeInterval = 0
        results = steps.map { step in
            let seconds: TimeInterval = step.kind == .breathing ? 470 : step.hasTarget ? Double(step.seconds) + 25 : 75
            defer { offset += seconds + 20 }
            return RoutineStepResult(stepID: step.id, kind: step.kind, effect: step.effect, title: step.displayTitle,
                                     start: offset, seconds: seconds, target: step.hasTarget ? Double(step.seconds) : nil,
                                     status: .done, breaths: step.kind == .breathing ? 90 : 0,
                                     holds: step.kind == .breathing ? [64, 81, 97] : [])
        }
        index = steps.count
        // The simulator measures nothing: a made-up curve that climbs in the plank and the cold and settles after.
        let peaks: [(t: TimeInterval, bpm: Double)] = results.compactMap { result in
            switch result.effect {
            case .plank: return (result.start + result.seconds * 0.8, 38)
            case .cold: return (result.start + result.seconds * 0.4, 30)
            default: return nil
            }
        }
        heart.debugFill(seconds: total, from: 68, to: 61, peaks: peaks)
        finishRoutine(endedEarly: false)
    }

    /// Screenshot mode: a pulse while it runs (the pulse page).
    func debugPulse(first: Int, now: Int) {
        firstPulse = first
        pulse = now
    }
}
#endif
