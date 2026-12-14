import Foundation

public enum BellSound: String, Codable, Sendable, CaseIterable {
    /// Single bowl strike (segment start / interval).
    case strike
    /// Softer, higher bell (segment end).
    case soft
    /// Closing bell at the end of a practice.
    case closing
}

/// Something the voice will say.
public struct SpeechItem: Hashable, Sendable, Identifiable {
    public var id: String
    public var text: String
    public var style: VoiceStyle

    public init(id: String, text: String, style: VoiceStyle) {
        self.id = id
        self.text = text
        self.style = style
    }
}

public enum TimelineEventKind: Hashable, Sendable {
    case segmentStart(Int)
    case speak(SpeechItem)
    case bell(BellSound)
    case end
}

public struct TimelineEvent: Hashable, Sendable {
    public var time: TimeInterval
    public var kind: TimelineEventKind
    /// Tie-breaker for events at the same time.
    public var order: Int
}

/// The compiled, playable schedule of a practice.
public struct Timeline: Sendable {
    public let spec: PracticeSpec
    public let starts: [TimeInterval]
    public let duration: TimeInterval
    public let events: [TimelineEvent]

    /// Gap between a start bell and the voice so they don't collide.
    public static let bellToVoiceGap: TimeInterval = 2.5

    /// Interval bells per segment at most (every 5 s for almost 14 hours).
    static let maxIntervalBells = 10_000

    public init(spec: PracticeSpec) {
        self.spec = spec
        let starts = spec.segmentStarts
        self.starts = starts
        let total = spec.duration
        self.duration = total

        var events: [TimelineEvent] = []
        var order = 0
        func add(_ time: TimeInterval, _ kind: TimelineEventKind) {
            events.append(TimelineEvent(time: time, kind: kind, order: order))
            order += 1
        }

        for (index, segment) in spec.segments.enumerated() {
            let start = starts[index]
            let end = start + segment.duration
            add(start, .segmentStart(index))
            if segment.bell.atStart { add(start, .bell(.strike)) }
            if !SpeechScript.plainText(segment.text).isEmpty {
                let delay = segment.bell.atStart ? Timeline.bellToVoiceGap : 0
                let style = segment.style ?? spec.style
                add(min(start + delay, max(start, end - 0.5)), .speak(SpeechItem(id: "segment-\(segment.id.uuidString)", text: segment.text, style: style)))
            }
            if let interval = segment.bell.interval, interval >= 5 {
                var t = start + interval
                var count = 0
                // Capped, so a garbage duration from an import can't build millions of bells.
                while t < end - 1 && count < Timeline.maxIntervalBells {
                    add(t, .bell(.strike))
                    t += interval
                    count += 1
                }
            }
            if segment.bell.atEnd && index < spec.segments.count - 1 {
                add(max(start, end - 0.05), .bell(.soft))
            }
        }

        for cue in spec.cues where cue.at < total {
            let index = Timeline.segmentIndex(at: cue.at, starts: starts, segments: spec.segments)
            let style = index.flatMap { spec.segments[$0].style } ?? spec.style
            add(cue.at, .speak(SpeechItem(id: "cue-\(cue.id.uuidString)", text: cue.text, style: style)))
        }

        if total > 0 {
            add(total, .bell(.closing))
            add(total, .end)
        }

        self.events = events.sorted { a, b in
            if a.time != b.time { return a.time < b.time }
            return a.order < b.order
        }
    }

    fileprivate static func segmentIndex(at time: TimeInterval, starts: [TimeInterval], segments: [Segment]) -> Int? {
        guard !segments.isEmpty else { return nil }
        var result = 0
        for (i, start) in starts.enumerated() where start <= time {
            result = i
        }
        return result
    }

    public func segmentIndex(at time: TimeInterval) -> Int? {
        Timeline.segmentIndex(at: time, starts: starts, segments: spec.segments)
    }

    public func segmentElapsed(at time: TimeInterval) -> TimeInterval {
        guard let i = segmentIndex(at: time) else { return 0 }
        return max(0, time - starts[i])
    }

    public func segmentRemaining(at time: TimeInterval) -> TimeInterval {
        guard let i = segmentIndex(at: time) else { return 0 }
        return max(0, starts[i] + spec.segments[i].duration - time)
    }

    public func segmentProgress(at time: TimeInterval) -> Double {
        guard let i = segmentIndex(at: time) else { return 0 }
        let d = spec.segments[i].duration
        return d > 0 ? min(1, max(0, (time - starts[i]) / d)) : 1
    }

    /// Index of the first event at or after `time`.
    public func firstEventIndex(atOrAfter time: TimeInterval) -> Int {
        events.firstIndex(where: { $0.time >= time - 0.0001 }) ?? events.count
    }

    public func nextSegmentStart(after time: TimeInterval) -> TimeInterval? {
        starts.first(where: { $0 > time + 0.01 })
    }

    /// Jumps to the start of the current segment, or the previous one when we're in its first seconds.
    public func previousSegmentStart(before time: TimeInterval, grace: TimeInterval = 3) -> TimeInterval {
        guard let i = segmentIndex(at: time) else { return 0 }
        if time - starts[i] > grace || i == 0 { return starts[i] }
        return starts[i - 1]
    }

    /// Every speech item in time order (deduplicated by id).
    public var speechItems: [SpeechItem] {
        var seen = Set<String>()
        var items: [SpeechItem] = []
        for event in events {
            if case .speak(let item) = event.kind, !seen.contains(item.id) {
                seen.insert(item.id)
                items.append(item)
            }
        }
        return items
    }

    /// Breathing pattern active at `time`, if the current segment is a breathing segment.
    public func breath(at time: TimeInterval) -> (pattern: BreathPattern, elapsed: TimeInterval)? {
        guard let i = segmentIndex(at: time) else { return nil }
        let segment = spec.segments[i]
        guard segment.kind == .breathe else { return nil }
        let pattern = segment.breath ?? .coherent
        return (pattern, max(0, time - starts[i]))
    }
}

// MARK: - Validation

public struct PracticeWarning: Hashable, Sendable {
    public var segmentIndex: Int?
    public var message: String

    public init(segmentIndex: Int? = nil, message: String) {
        self.segmentIndex = segmentIndex
        self.message = message
    }
}

public enum PracticeValidator {
    public static func warnings(for spec: PracticeSpec) -> [PracticeWarning] {
        var warnings: [PracticeWarning] = []
        if spec.title.trimmed.isEmpty { warnings.append(.init(message: tr("The practice has no title.", "Die Übung hat keinen Titel."))) }
        if spec.segments.isEmpty { warnings.append(.init(message: tr("The practice has no segments.", "Die Übung hat keine Abschnitte."))) }

        let starts = spec.segmentStarts
        // Track when the voice will be busy until, to detect overlapping speech.
        var speech: [(start: TimeInterval, end: TimeInterval, label: String)] = []

        for (i, segment) in spec.segments.enumerated() {
            let label = segment.title.isEmpty
                ? tr("Segment \(i + 1)", "Abschnitt \(i + 1)")
                : tr("“\(segment.title)”", "„\(segment.title)“")
            if segment.duration <= 0 {
                warnings.append(.init(segmentIndex: i, message: tr("\(label) has no duration.", "\(label) hat keine Dauer.")))
            }
            if segment.kind == .breathe && segment.breath == nil {
                warnings.append(.init(segmentIndex: i, message: tr("\(label) is a breathing segment without a pattern – Coherent 5.5 will be used.",
                                                                   "\(label) ist ein Atemabschnitt ohne Atemmuster – Kohärentes Atmen (5,5) wird verwendet.")))
            }
            let style = segment.style ?? spec.style
            let spoken = SpeechScript.estimatedDuration(segment.text, style: style)
            if spoken > 0 {
                let delay = segment.bell.atStart ? Timeline.bellToVoiceGap : 0
                let start = starts[i] + delay
                speech.append((start, start + spoken, label))
                if spoken + delay > segment.duration + 0.5 {
                    let seconds = Int(spoken.rounded())
                    let length = TimeCode.short(segment.duration)
                    warnings.append(.init(segmentIndex: i, message: tr("\(label): the spoken text (~\(seconds) s) is longer than the segment (\(length)).",
                                                                       "\(label): Der gesprochene Text (~\(seconds) Sek.) ist länger als der Abschnitt (\(length)).")))
                }
            }
        }

        for cue in spec.cues {
            let at = TimeCode.clock(cue.at)
            if cue.at >= spec.duration {
                warnings.append(.init(message: tr("A cue at \(at) is after the end of the practice.", "Ein Hinweis bei \(at) liegt nach dem Ende der Übung.")))
                continue
            }
            // The segment the cue falls into (without building the whole timeline for every cue).
            let index = Timeline.segmentIndex(at: cue.at, starts: starts, segments: spec.segments)
            let style = index.flatMap { spec.segments[$0].style } ?? spec.style
            let spoken = SpeechScript.estimatedDuration(cue.text, style: style)
            speech.append((cue.at, cue.at + spoken, tr("the cue at \(at)", "der Hinweis bei \(at)")))
        }

        let sorted = speech.sorted { $0.start < $1.start }
        if sorted.count > 1 {
            for i in 1..<sorted.count {
                let previous = sorted[i - 1]
                let current = sorted[i]
                if current.start < previous.end - 0.75 {
                    let seconds = Int((previous.end - current.start).rounded())
                    warnings.append(.init(message: tr("Voice overlap: \(current.label) starts while \(previous.label) is still speaking (~\(seconds) s).",
                                                      "Die Stimme überschneidet sich: \(current.label) beginnt, während \(previous.label) noch läuft (~\(seconds) Sek.).")))
                }
            }
        }
        return warnings
    }
}

extension PracticeSpec {
    /// Stretches segments whose spoken text would not fit (rounded up to whole 5 s) and moves later cues along,
    /// so the voice never runs into the next part. Imports go through this; the seed is built the same way.
    public func fittedToSpeech(language: AppLanguage = .current) -> PracticeSpec {
        var copy = self
        var added: TimeInterval = 0
        var ends: [(end: TimeInterval, added: TimeInterval)] = []
        var position: TimeInterval = 0
        for index in copy.segments.indices {
            let segment = copy.segments[index]
            let segmentStyle = segment.style ?? self.style
            let spoken = SpeechScript.estimatedDuration(segment.text, style: segmentStyle, language: language)
            let delay = segment.bell.atStart ? Timeline.bellToVoiceGap : 0
            let original = segment.duration
            if spoken > 0, spoken + delay > original {
                copy.segments[index].duration = ((spoken + delay + 0.5) / 5).rounded(.up) * 5
            }
            added += copy.segments[index].duration - original
            position += original
            ends.append((position, added))
        }
        guard added > 0 else { return self }
        copy.cues = cues.map { cue in
            var moved = cue
            moved.at += ends.last(where: { cue.at >= $0.end })?.added ?? 0
            return moved
        }
        return copy
    }
}
