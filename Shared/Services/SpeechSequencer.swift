import Foundation
import MariaCore

/// Plays spoken guidance step by step (see `SpeechScript.steps`): each sentence, then the style's pause,
/// counts on their beat ("one" … "two" … one per second), pauses as silence.
/// The caller supplies how one line is spoken (ElevenLabs clip or Apple voice) and pauses/resumes
/// its own player together with the sequencer. Used on iPhone, Mac and Apple Watch.
@MainActor
final class SpeechSequencer {
    /// Speaks one line and calls `done` once it has finished playing (never after `cancel`).
    typealias Speak = (_ text: String, _ done: @escaping () -> Void) -> Void

    private var steps: [SpeechStep] = []
    private var index = 0
    private var speak: Speak?
    private var onFinish: (() -> Void)?
    /// Invalidates callbacks and timers of an earlier run.
    private var token = 0
    /// Time spent in the current step before the last pause.
    private var stepElapsed: TimeInterval = 0
    private var runningSince: Date?
    private var waitTask: Task<Void, Never>?
    private var waitDeadline: Date?
    /// The rest of a wait that was interrupted by `pause`.
    private var waitRemaining: TimeInterval?
    private(set) var isPaused = false

    /// Something is being spoken or a pause/beat inside the guidance is running.
    var isActive: Bool { speak != nil }

    func run(_ steps: [SpeechStep], speak: @escaping Speak, onFinish: @escaping () -> Void) {
        cancel()
        guard !steps.isEmpty else {
            onFinish()
            return
        }
        self.steps = steps
        self.speak = speak
        self.onFinish = onFinish
        index = 0
        startStep()
    }

    /// Stops without calling `onFinish`.
    func cancel() {
        token += 1
        waitTask?.cancel()
        waitTask = nil
        waitDeadline = nil
        waitRemaining = nil
        speak = nil
        onFinish = nil
        steps = []
        index = 0
        isPaused = false
        runningSince = nil
        stepElapsed = 0
    }

    func pause() {
        guard isActive, !isPaused else { return }
        isPaused = true
        if let since = runningSince { stepElapsed += Date().timeIntervalSince(since) }
        runningSince = nil
        if let task = waitTask {
            task.cancel()
            waitTask = nil
            waitRemaining = max(0, (waitDeadline ?? Date()).timeIntervalSinceNow)
            waitDeadline = nil
        }
    }

    func resume() {
        guard isActive, isPaused else { return }
        isPaused = false
        runningSince = Date()
        if let remaining = waitRemaining {
            waitRemaining = nil
            wait(remaining)
        }
    }

    // MARK: Steps

    private var elapsed: TimeInterval {
        stepElapsed + (runningSince.map { Date().timeIntervalSince($0) } ?? 0)
    }

    private func startStep() {
        guard isActive else { return }
        guard index < steps.count else {
            complete()
            return
        }
        stepElapsed = 0
        runningSince = isPaused ? nil : Date()
        let step = steps[index]
        if let text = step.text, !text.trimmed.isEmpty, let speak {
            let current = token
            speak(text) { [weak self] in
                guard let self, self.token == current else { return }
                self.lineFinished()
            }
        } else {
            lineFinished()
        }
    }

    private func lineFinished() {
        guard isActive, index < steps.count else { return }
        let step = steps[index]
        let rest = max(0, step.minimum - elapsed) + step.gapAfter
        if isPaused {
            waitRemaining = rest
        } else {
            wait(rest)
        }
    }

    private func wait(_ seconds: TimeInterval) {
        guard seconds > 0.02 else {
            next()
            return
        }
        let current = token
        waitDeadline = Date().addingTimeInterval(seconds)
        waitTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, let self, self.token == current, !self.isPaused else { return }
            self.waitTask = nil
            self.waitDeadline = nil
            self.next()
        }
    }

    private func next() {
        index += 1
        startStep()
    }

    private func complete() {
        let handler = onFinish
        cancel()
        handler?()
    }
}
