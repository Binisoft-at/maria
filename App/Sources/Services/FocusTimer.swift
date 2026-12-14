import Foundation
import Observation
import MariaCore

/// Work-block timer that hands over to the right Ultra-Rest break (50 min → short, every 2nd → long).
@MainActor
@Observable
final class FocusTimer {
    enum State: Equatable {
        case idle
        case working(endsAt: Date, block: Int)
        case breakDue(block: Int)
    }

    private(set) var state: State = .idle
    private(set) var completedBlocksToday: Int = 0
    /// The day `completedBlocksToday` counts – the count starts again after midnight even if the app stays open.
    @ObservationIgnored private var countDay = FocusTimer.dayKey()

    init() {
        restore()
    }

    /// A new day: start counting blocks (and long breaks) from the first again.
    @discardableResult
    private func rollOverDay() -> Bool {
        let today = Self.dayKey()
        guard today != countDay else { return false }
        countDay = today
        completedBlocksToday = 0
        return true
    }

    var cycle: FocusCycle {
        FocusCycle(
            workMinutes: max(5, Prefs.int(Prefs.focusWorkMinutes)),
            blocksBeforeLongBreak: max(1, Prefs.int(Prefs.focusBlocks)),
            shortBreakPracticeID: Prefs.string(Prefs.focusShortID).isEmpty ? "ultra-rest-short" : Prefs.string(Prefs.focusShortID),
            longBreakPracticeID: Prefs.string(Prefs.focusLongID).isEmpty ? "ultra-rest-long" : Prefs.string(Prefs.focusLongID)
        )
    }

    var nextBlock: Int { completedBlocksToday + 1 }

    func start() {
        rollOverDay()
        // The next block straight away (break skipped): the finished one still counts.
        if case .breakDue = state { completedBlocksToday += 1 }
        let block = nextBlock
        let ends = Date().addingTimeInterval(TimeInterval(cycle.workMinutes * 60))
        state = .working(endsAt: ends, block: block)
        persist()
        let practiceID = cycle.breakPracticeID(afterBlock: block)
        let isLong = cycle.isLongBreak(afterBlock: block)
        Task { await NotificationService.shared.scheduleFocusEnd(at: ends, practiceID: practiceID, isLong: isLong) }
    }

    func stop() {
        state = .idle
        persist()
        NotificationService.shared.cancelFocus()
    }

    /// Called regularly by the UI; moves to `.breakDue` when the block is over.
    func refresh(now: Date = Date()) {
        if case .working(let ends, let block) = state, now >= ends {
            state = .breakDue(block: block)
            persist()
        } else if rollOverDay() {
            persist()
        }
    }

    /// The break was taken (or skipped): count the block and go idle.
    func completeBreak() {
        rollOverDay()
        if case .breakDue = state {
            completedBlocksToday += 1
        } else if case .working = state {
            completedBlocksToday += 1
        }
        state = .idle
        persist()
    }

    var dueBreakPracticeID: String? {
        switch state {
        case .breakDue(let block): return cycle.breakPracticeID(afterBlock: block)
        case .working(_, let block): return cycle.breakPracticeID(afterBlock: block)
        case .idle: return nil
        }
    }

    var dueBreakIsLong: Bool {
        switch state {
        case .breakDue(let block), .working(_, let block): return cycle.isLongBreak(afterBlock: block)
        case .idle: return false
        }
    }

    private func persist() {
        let d = UserDefaults.standard
        switch state {
        case .idle:
            d.removeObject(forKey: Prefs.focusEndsAt)
            d.set(0, forKey: Prefs.focusBlockIndex)
        case .working(let ends, let block):
            d.set(ends.timeIntervalSince1970, forKey: Prefs.focusEndsAt)
            d.set(block, forKey: Prefs.focusBlockIndex)
        case .breakDue(let block):
            d.set(Date.distantPast.timeIntervalSince1970, forKey: Prefs.focusEndsAt)
            d.set(block, forKey: Prefs.focusBlockIndex)
        }
        d.set("\(Self.dayKey()):\(completedBlocksToday)", forKey: Prefs.focusCompletedBlocks)
    }

    private func restore() {
        let d = UserDefaults.standard
        if let saved = d.string(forKey: Prefs.focusCompletedBlocks) {
            let parts = saved.split(separator: ":")
            if parts.count == 2, String(parts[0]) == Self.dayKey(), let n = Int(parts[1]) {
                completedBlocksToday = n
            }
        }
        let block = d.integer(forKey: Prefs.focusBlockIndex)
        let ends = d.double(forKey: Prefs.focusEndsAt)
        if block > 0 && ends != 0 {
            state = .working(endsAt: Date(timeIntervalSince1970: ends), block: block)
            refresh()
        }
    }

    nonisolated private static func dayKey() -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }
}
