import SwiftUI
import Charts
import MariaCore
#if os(iOS)
import HealthKit
#endif

/// After the routine: the celebration and Done first (Done stays in reach at the bottom), then what you did (hard
/// facts), how you feel and a note, your pulse if the watch measured it, and – folded away – the steps and what
/// research says about such steps (soft facts with their studies – averages, not a promise about you). Only mood and
/// note reach the journal (iCloud); the pulse is read from Apple Health for this screen and never stored.
struct RoutineSummaryView: View {
    @Bindable var model: RoutineRunModel
    let run: RoutineRun
    @Environment(AppModel.self) private var app
    @AppStorage(Prefs.moodCheckIn) private var moodCheckIn = true
    @State private var heart: HeartRateSummary?
    @State private var pulses: [String: StepPulse] = [:]
    @FocusState private var noteFocused: Bool

    var body: some View {
        let hard = RoutineReport.hardFacts(run, streak: model.streak, previousBest: model.previousBest, heart: heart)
        let soft = RoutineReport.softFacts(run, streak: model.streak, previousBest: model.previousBest, heart: heart, pulses: pulses)
        VStack(spacing: 0) {
            SessionTopBar(
                leadingSymbol: "xmark",
                leadingLabel: tr("Close", "Schließen"),
                leadingAction: { app.closeRoutine() },
                center: { SessionTitle(eyebrow: model.routine.displayTitle) },
                trailing: { EmptyView() }
            )
            .padding(.horizontal, 20)
            .padding(.top, 8)
            ScrollView {
                VStack(spacing: 24) {
                    hero
                    if !model.leftOut.isEmpty {
                        SessionNote(text: model.leftOutText, symbol: "text.badge.plus",
                                    actionTitle: tr("Add", "Hinzufügen"),
                                    action: { app.closeRoutine(then: model.leftOutRoute) })
                    }
                    factsGrid(hard)
                    if model.didLog {
                        reflectionCard
                    }
                    if let heart {
                        pulseCard(heart)
                    }
                    SessionDisclosure(title: tr("Steps", "Schritte"), detail: "\(run.doneCount)/\(run.steps.count)") {
                        stepsCard
                    }
                    if !soft.isEmpty {
                        SessionDisclosure(title: tr("What research says", "Was die Forschung dazu sagt")) {
                            VStack(spacing: 12) {
                                ForEach(soft) { fact in
                                    softCard(fact)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 12)
                .padding(.bottom, 24)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .safeAreaInset(edge: .bottom) {
            SessionActionBar {
                Button {
                    app.closeRoutine()
                } label: {
                    Text(verbatim: tr("Done", "Fertig"))
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.glassProminent)
                .tint(Palette.ember.middle)
                .keyboardShortcut(noteFocused ? nil : KeyboardShortcut.defaultAction)
            }
            .frame(maxWidth: 560)
        }
        .task { await loadHeartRate() }
    }

    // MARK: Hero

    private var hero: some View {
        let total = max(1, run.steps.count)
        return VStack(spacing: 10) {
            SessionCelebration(
                symbol: run.doneCount >= total ? "sun.max.fill" : "sunrise.fill",
                fill: Double(run.doneCount) / Double(total),
                title: Text(verbatim: RoutineReport.headline(run, isPrayer: model.routine.isPrayer, isIncantation: model.routine.isIncantation)),
                subtitle: Text(verbatim: tr("\(run.doneCount) of \(run.steps.count) steps · \(TimeCode.short(run.seconds))",
                                            "\(run.doneCount) von \(run.steps.count) Schritten · \(TimeCode.short(run.seconds))"))
            )
            if !model.didLog {
                Text(verbatim: tr("Not saved – no step done and under 30 seconds.", "Nicht gespeichert – kein Schritt erledigt und unter 30 Sekunden."))
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .opacity(0.7)
            }
        }
    }

    // MARK: Hard facts

    /// A new best, worked out from the numbers (not from the fact's wording). Plank and cold only – a breath hold is
    /// never a contest, it stays a plain value.
    private func isRecord(_ fact: RoutineFact) -> Bool {
        let best = model.previousBest
        switch fact.id {
        case "cold":
            guard let seconds = run.done(.cold)?.seconds else { return false }
            return best.cold > 0 && seconds > best.cold
        case "plank":
            guard let seconds = run.done(.plank)?.seconds else { return false }
            return best.plank > 0 && seconds > best.plank
        default:
            return false
        }
    }

    private func factsGrid(_ facts: [RoutineFact]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
            ForEach(facts) { fact in
                let newBest = isRecord(fact)
                VStack(alignment: .leading, spacing: 5) {
                    Image(systemName: fact.symbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(tint(for: fact.id))
                        .accessibilityHidden(true)
                    Text(verbatim: fact.value)
                        .sessionTimer(fact.id == "pulse" ? 19 : 26, relativeTo: .title2, weight: .semibold, maxScale: 1.4)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(verbatim: fact.title)
                        .font(.caption)
                        .opacity(0.75)
                    if !fact.detail.isEmpty {
                        if Self.hasTrophy(fact) {
                            Label { Text(verbatim: fact.detail) } icon: { Image(systemName: newBest ? "trophy.fill" : "trophy") }
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(newBest ? Color(hue: 0.13, saturation: 0.7, brightness: 1) : .white.opacity(0.7))
                                .labelStyle(.titleAndIcon)
                        } else {
                            // The breath hold (and anything else without a record): its detail as plain text.
                            Text(verbatim: fact.detail)
                                .font(.caption2.weight(.semibold))
                                .opacity(0.7)
                        }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
                .padding(14)
                .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// Records with a trophy: the plank and the cold shower – not the breath hold.
    private static func hasTrophy(_ fact: RoutineFact) -> Bool {
        fact.id == "plank" || fact.id == "cold"
    }

    private func tint(for id: String) -> Color {
        switch id {
        case "streak": return .orange
        case "cold": return Color(hex: 0x8FD3F4)
        case "plank": return Color(hex: 0xF6AE2D)
        case "breaths", "hold": return Color(hex: 0x8FD3F4)
        case "pulse": return Color(hex: 0xFF6B6B)
        default: return .white
        }
    }

    // MARK: Pulse

    private func pulseCard(_ heart: HeartRateSummary) -> some View {
        let started = run.steps.filter { $0.seconds > 0 }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "heart.fill").foregroundStyle(Color(hex: 0xFF6B6B))
                Text(verbatim: "\(heart.start) → \(heart.high) → \(heart.end)")
                    .font(.timer(24, weight: .semibold))
                Text(verbatim: tr("bpm", "S/min")).font(.caption).opacity(0.7)
                Spacer()
                Text(verbatim: tr("avg \(heart.average)", "Ø \(heart.average)"))
                    .font(.subheadline.weight(.medium))
                    .opacity(0.8)
            }
            Chart {
                // Two readings can share a moment (watch and another source) – identified by position.
                ForEach(Array(heart.samples.enumerated()), id: \.offset) { _, sample in
                    AreaMark(x: .value("t", sample.t / 60), yStart: .value("low", Double(heart.low - 4)), yEnd: .value("bpm", sample.bpm))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(LinearGradient(colors: [Color(hex: 0xFF6B6B).opacity(0.45), Color(hex: 0xFF6B6B).opacity(0.02)],
                                                        startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("t", sample.t / 60), y: .value("bpm", sample.bpm))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(Color(hex: 0xFF8A80))
                        .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                }
                ForEach(started) { step in
                    RuleMark(x: .value("step", step.start / 60))
                        .foregroundStyle(.white.opacity(0.22))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .annotation(position: .top, alignment: .leading, spacing: 2) {
                            Image(systemName: symbol(of: step))
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.7))
                        }
                }
            }
            .chartYScale(domain: Double(heart.low - 4)...Double(heart.high + 6))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { value in
                    AxisValueLabel {
                        Text(verbatim: "\(Int((value.as(Double.self) ?? 0).rounded())) \(tr("min", "Min."))")
                    }
                    .foregroundStyle(.white.opacity(0.6))
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine().foregroundStyle(.white.opacity(0.12))
                    AxisValueLabel().foregroundStyle(.white.opacity(0.6))
                }
            }
            .frame(height: 150)
            .accessibilityLabel(Text(verbatim: tr("Heart rate curve", "Pulskurve")))
            Text(verbatim: tr("Measured by your Apple Watch, read from Apple Health – only shown here, never stored by Maria.",
                              "Gemessen von deiner Apple Watch, gelesen aus Apple Health – nur hier gezeigt, nie von Maria gespeichert."))
                .font(.caption2)
                .opacity(0.55)
        }
        .padding(16)
        .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func symbol(of result: RoutineStepResult) -> String {
        model.steps.first { $0.id == result.stepID }?.symbol ?? result.kind.symbol
    }

    // MARK: Steps

    private var stepsCard: some View {
        VStack(spacing: 0) {
            ForEach(Array(run.steps.enumerated()), id: \.element.id) { i, result in
                HStack(spacing: 12) {
                    Image(systemName: symbol(of: result))
                        .font(.subheadline)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(.white.opacity(result.isDone ? 0.16 : 0.06)))
                        .opacity(result.isDone ? 1 : 0.5)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: result.title)
                            .font(.subheadline.weight(.semibold))
                            .opacity(result.isDone ? 1 : 0.55)
                        if let line = detail(of: result) {
                            Text(verbatim: line)
                                .font(.caption)
                                .opacity(0.65)
                        }
                    }
                    Spacer(minLength: 8)
                    if result.isDone {
                        Text(verbatim: TimeCode.clock(result.seconds))
                            .font(.timer(15, weight: .medium))
                            .opacity(0.85)
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Color(hex: 0x95D5B2))
                    } else {
                        Text(verbatim: tr("skipped", "übersprungen"))
                            .font(.caption)
                            .opacity(0.5)
                    }
                }
                .padding(.vertical, 9)
                .padding(.horizontal, 14)
                if i < run.steps.count - 1 {
                    Divider().overlay(.white.opacity(0.12)).padding(.leading, 60)
                }
            }
        }
        .padding(.vertical, 6)
        .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func detail(of result: RoutineStepResult) -> String? {
        var parts: [String] = []
        if result.isDone {
            if let target = result.target, target > 0, result.kind == .challenge || result.kind == .timer {
                parts.append(tr("goal \(TimeCode.clock(target))", "Ziel \(TimeCode.clock(target))"))
            }
            if result.kind == .breathing, result.breaths > 0 {
                parts.append(tr("\(result.breaths) breaths", "\(result.breaths) Atemzüge"))
                if !result.holds.isEmpty {
                    parts.append(result.holds.map { TimeCode.clock($0) }.joined(separator: " · "))
                }
            }
        }
        if let pulse = pulses[result.stepID] {
            parts.append(tr("pulse avg \(pulse.average) · max \(pulse.peak)", "Puls Ø \(pulse.average) · max. \(pulse.peak)"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: Soft facts

    private func softCard(_ fact: RoutineFact) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: fact.symbol)
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(.white.opacity(0.14)))
                Text(verbatim: fact.title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
            Text(verbatim: fact.detail)
                .font(.subheadline)
                .lineSpacing(2)
                .opacity(0.86)
                .fixedSize(horizontal: false, vertical: true)
            if !fact.source.isEmpty {
                Text(verbatim: tr("Source: \(fact.source)", "Quelle: \(fact.source)"))
                    .font(.caption2)
                    .opacity(0.55)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // MARK: Mood & note

    /// Mood after (only with the mood check-in on) and a note for the journal.
    private var reflectionCard: some View {
        VStack(spacing: 12) {
            if moodCheckIn {
                Text(verbatim: tr("How do you feel now?", "Wie fühlst du dich jetzt?"))
                    .font(.title3)
                MoodPicker(mood: $model.moodAfter)
            }
            TextField(text: $model.note, prompt: Text(verbatim: tr("A note on this session", "Eine Notiz zu dieser Sitzung")).foregroundStyle(.white.opacity(0.5)), axis: .vertical) {
                Text(verbatim: tr("Note", "Notiz"))
            }
            .textFieldStyle(.plain)
            .lineLimit(1...4)
            .focused($noteFocused)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.12)))
            Text(verbatim: moodCheckIn
                 ? tr("Mood and note go to your history – the pulse stays in Apple Health.",
                      "Stimmung und Notiz kommen in den Verlauf – der Puls bleibt in Apple Health.")
                 : tr("The note goes to your history – the pulse stays in Apple Health.",
                      "Die Notiz kommt in den Verlauf – der Puls bleibt in Apple Health."))
                .font(.caption2)
                .opacity(0.55)
        }
        .padding(18)
        .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    // MARK: Heart rate

    private func loadHeartRate() async {
        #if DEBUG
        if let samples = model.debugHeartSamples {
            apply(samples)
            return
        }
        #endif
        #if os(iOS)
        guard !MariaStore.isScreenshotRun else { return }
        let end = model.endedAt ?? Date()
        // The watch's readings can take a moment to reach the iPhone.
        for _ in 0..<4 {
            let samples = await RoutineHeartRate.samples(from: run.startedAt, to: end)
            if samples.count >= 2 {
                apply(samples)
                return
            }
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            if Task.isCancelled { return }
        }
        #endif
    }

    private func apply(_ samples: [HeartRateSample]) {
        let duration = (model.endedAt ?? Date()).timeIntervalSince(run.startedAt)
        withAnimation(.easeInOut(duration: 0.5)) {
            heart = HeartRateSummary.make(samples, duration: duration)
            pulses = RoutineReport.pulses(samples, run: run)
        }
    }
}

#if os(iOS)
/// The pulse during a routine, read from Apple Health (the watch writes it). Only held in memory for the summary –
/// Maria never stores heart-rate values (App Review 5.1.3).
@MainActor
enum RoutineHeartRate {
    private static let store = HKHealthStore()
    private static let askedKey = "routine.heartRateAsked"

    /// Readings between `start` and `end`, in seconds since `start`. Asks for read access once.
    static func samples(from start: Date, to end: Date) async -> [HeartRateSample] {
        guard HKHealthStore.isHealthDataAvailable() else { return [] }
        let type = HKQuantityType(.heartRate)
        if !UserDefaults.standard.bool(forKey: askedKey) {
            UserDefaults.standard.set(true, forKey: askedKey)
            do {
                try await store.requestAuthorization(toShare: Set<HKSampleType>(), read: Set<HKObjectType>([type]))
            } catch {
                return []
            }
        }
        let predicate = HKQuery.predicateForSamples(withStart: start.addingTimeInterval(-30), end: end.addingTimeInterval(30), options: [])
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)],
            limit: 4_000
        )
        guard let results = try? await descriptor.result(for: store) else { return [] }
        let unit = HKUnit.count().unitDivided(by: .minute())
        return results.map { HeartRateSample(t: $0.startDate.timeIntervalSince(start), bpm: $0.quantity.doubleValue(for: unit)) }
    }
}
#endif
