import SwiftUI
import SwiftData
import MariaCore
import BinisoftKit

/// The last check-in and the recent ones (the history shows them) live on this device only – UserDefaults, no
/// iCloud schema involved.
enum CheckInStore {
    static let key = "checkin.last"
    /// The last check-ins, newest first.
    static let historyKey = "checkin.history"
    static let historyLimit = 60

    static func load(from data: Data) -> CheckInRecord? {
        guard !data.isEmpty else { return nil }
        return try? decoder.decode(CheckInRecord.self, from: data)
    }

    static func save(_ record: CheckInRecord) {
        if let data = try? encoder.encode(record) {
            UserDefaults.standard.set(data, forKey: key)
        }
        var list = history(from: UserDefaults.standard.data(forKey: historyKey) ?? Data())
        // Answering again within a few minutes (a changed answer, a restored library) replaces that check-in.
        if let last = list.first, abs(record.date.timeIntervalSince(last.date)) < 10 * 60 {
            list.removeFirst()
        }
        list.insert(record, at: 0)
        if list.count > historyLimit { list.removeLast(list.count - historyLimit) }
        if let data = try? encoder.encode(list) {
            UserDefaults.standard.set(data, forKey: historyKey)
        }
    }

    static func history(from data: Data) -> [CheckInRecord] {
        guard !data.isEmpty else { return [] }
        return (try? decoder.decode([CheckInRecord].self, from: data)) ?? []
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    /// What the check-in may recommend (the check-in screen, Today and the Siri mood intent): every practice you
    /// still have – faith practices only when you chose them (the prayer goal, a favourite, one you played, pinned,
    /// planned or made yourself; `SuggestionRule`). The candidate list in MariaCore stays as it is.
    @MainActor
    static func catalog(_ practices: [Practice]) -> [String: TimeInterval] {
        var map: [String: TimeInterval] = [:]
        for p in practices where !p.isArchived && !p.externalID.isEmpty && map[p.externalID] == nil && SuggestionRule.mayPropose(p) {
            map[p.externalID] = p.durationSeconds
        }
        return map
    }
}

extension CheckInQuadrant {
    var examples: String {
        switch self {
        case .stressed: return String(localized: "Stressed, anxious, on edge")
        case .energized: return String(localized: "Excited, motivated, upbeat")
        case .drained: return String(localized: "Tired, low, flat")
        case .calm: return String(localized: "Calm, content, at ease")
        case .steady: return String(localized: "Okay, neutral, in between")
        }
    }
}

/// A few quick questions about body and mind, then one practice and its length.
struct CheckInView: View {
    enum Step: Int, CaseIterable {
        case feeling, mind, body, need, time, result
    }

    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Practice> { !$0.isArchived }) private var practices: [Practice]

    @State private var step: Step
    @State private var point = CGPoint(x: 0.5, y: 0.5)
    @State private var touchedPad = false
    @State private var mind: Set<MindState> = []
    @State private var bodyStates: Set<BodyState> = []
    @State private var need: CheckInNeed?
    @State private var minutes = 10
    @State private var result: CheckInResult?
    @State private var forward = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(preset: CheckInAnswers? = nil) {
        if let preset {
            _point = State(initialValue: CGPoint(x: Double(preset.pleasantness - 1) / 4, y: Double(preset.energy - 1) / 4))
            _touchedPad = State(initialValue: true)
            _mind = State(initialValue: preset.mind)
            _bodyStates = State(initialValue: preset.body)
            _need = State(initialValue: preset.need)
            _minutes = State(initialValue: preset.minutes)
            _step = State(initialValue: .result)
        } else {
            _step = State(initialValue: .feeling)
        }
    }

    private var answers: CheckInAnswers {
        CheckInAnswers(
            energy: 1 + Int((point.y * 4).rounded()),
            pleasantness: 1 + Int((point.x * 4).rounded()),
            mind: mind,
            body: bodyStates,
            need: need ?? .calm,
            minutes: minutes
        )
    }

    private var quadrant: CheckInQuadrant { CheckIn.quadrant(for: answers) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Group {
                        switch step {
                        case .feeling: feelingStep
                        case .mind: mindStep
                        case .body: bodyStep
                        case .need: needStep
                        case .time: timeStep
                        case .result: resultStep
                        }
                    }
                    .id(step)
                    .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.asymmetric(
                        insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                        removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)
                    ))
                }
                .padding(.horizontal, 22)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            // A calm page; the mood colour lives in the progress marks and the mood pad.
            .pageBackground()
            .safeAreaInset(edge: .bottom) { if step != .result { bottomBar } }
            .navigationTitle("Check-in")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                }
            }
            .onAppear {
                if step == .result && result == nil { computeResult() }
            }
        }
    }

    // MARK: Steps

    private func header(_ question: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(0..<5, id: \.self) { i in
                    Capsule()
                        .fill(i <= step.rawValue ? quadrant.palette.middle : Tone.divider)
                        .frame(width: i == step.rawValue ? 22 : 8, height: 6)
                }
            }
            .animation(Pace.ui, value: step)
            .padding(.bottom, 6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(step.rawValue + 1) of 5")
            Text(question)
                .font(.title.weight(.bold))
                .foregroundStyle(Tone.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)
            Text(detail)
                .font(.body)
                .foregroundStyle(Tone.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var feelingStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            header("How are you, really?", "Touch the spot that fits: up for more energy, right for more pleasant.")
            VStack(alignment: .leading, spacing: 2) {
                Text(touchedPad ? quadrant.title : String(localized: "Somewhere here"))
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Tone.textPrimary)
                    .contentTransition(.opacity)
                Text(touchedPad ? quadrant.examples : String(localized: "There is no wrong answer."))
                    .font(.subheadline)
                    .foregroundStyle(Tone.textSecondary)
            }
            .animation(Pace.ui, value: quadrant)
            MoodPad(point: $point, isPlaced: touchedPad) {
                if !touchedPad { touchedPad = true }
            }
            .frame(maxWidth: 420)
            .frame(maxWidth: .infinity)
        }
    }

    private var mindStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            header("What’s your mind doing?", "Pick everything that fits.")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                ForEach(MindState.allCases) { state in
                    ChoiceTile(title: state.title, symbol: state.symbol, isOn: mind.contains(state), tint: quadrant.palette.middle) {
                        toggle(state)
                    }
                }
            }
        }
    }

    private var bodyStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            header("And your body?", "Scan from jaw to belly for a second. Pick everything that fits.")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                ForEach(BodyState.allCases) { state in
                    ChoiceTile(title: state.title, symbol: state.symbol, isOn: bodyStates.contains(state), tint: quadrant.palette.middle) {
                        toggle(state)
                    }
                }
            }
        }
    }

    private var needStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            header("What would help most?", "One thing for the next few minutes.")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                ForEach(CheckInNeed.allCases) { item in
                    ChoiceTile(title: item.title, detail: item.detail, symbol: item.symbol, isOn: need == item, tint: quadrant.palette.middle) {
                        need = item
                        Haptics.play(.selection)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { go(to: .time) }
                    }
                }
            }
        }
    }

    private var timeStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            header("How much time do you have?", "Maria picks a practice that fits – and how long it takes.")
            VStack(spacing: 12) {
                ForEach(CheckInAnswers.timeChoices, id: \.self) { value in
                    ChoiceTile(title: String(localized: "\(value) min"), detail: timeDetail(value), symbol: timeSymbol(value), isOn: minutes == value, tint: quadrant.palette.middle) {
                        minutes = value
                        Haptics.play(.selection)
                        // The last question: a tap is the answer – straight on to the practice.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            guard step == .time, minutes == value else { return }
                            computeResult()
                            go(to: .result)
                        }
                    }
                }
            }
        }
    }

    private func timeDetail(_ value: Int) -> String {
        switch value {
        case ...2: return String(localized: "Just a breath")
        case ...5: return String(localized: "A short reset")
        case ...10: return String(localized: "A real session")
        default: return String(localized: "Deep practice")
        }
    }

    private func timeSymbol(_ value: Int) -> String {
        switch value {
        case ...2: return "clock"
        case ...5: return "clock.badge"
        case ...10: return "hourglass"
        default: return "hourglass.bottomhalf.filled"
        }
    }

    // MARK: Result

    @ViewBuilder
    private var resultStep: some View {
        if let result {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Your check-in", systemImage: result.quadrant.symbol)
                        .font(.eyebrow).tracking(1.4).textCase(.uppercase)
                        .foregroundStyle(Tone.textSecondary)
                    Text(result.summary)
                        .font(.title.weight(.semibold))
                        .foregroundStyle(Tone.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(result.insight)
                        .font(.body)
                        .foregroundStyle(Tone.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let pick = result.primary, let practice = findPractice(pick.practiceID) {
                    VStack(alignment: .leading, spacing: 14) {
                        ArtCard(practice: practice, size: .regular) {
                            HStack(spacing: 12) {
                                Button { begin(practice) } label: {
                                    Label { Text(verbatim: tr("Start · \(pick.minutes) min", "Starten · \(pick.minutes) Min.")) } icon: { Image(systemName: "play.fill") }
                                }
                                .buttonStyle(.primaryAction)
                                // On the art: the dark action tokens (light lilac on deep blue) read well on every palette.
                                .environment(\.colorScheme, .dark)
                                Spacer(minLength: 0)
                            }
                            .padding(.top, 14)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Why this").eyebrowStyle().foregroundStyle(Tone.textSecondary)
                            Text(pick.reason)
                                .font(.body)
                                .foregroundStyle(Tone.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                            if !pick.evidence.isEmpty {
                                Label(pick.evidence, systemImage: "books.vertical")
                                    .font(.caption)
                                    .foregroundStyle(Tone.textSecondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .surfaceCard()
                    }
                } else {
                    EmptyHint(symbol: "sparkles", title: "Nothing fitting in your library",
                              message: LocalizedStringKey(tr("Bring the built-in practices back – Maria picks again right away.",
                                                             "Hol die mitgelieferten Übungen zurück – Maria wählt sofort neu.")),
                              actionTitle: "Restore built-ins") {
                        for p in LibraryService.allPractices(in: context) where p.source == .builtIn {
                            p.isArchived = false
                        }
                        LibraryService.seedIfNeeded(context, force: true)
                        // Once the library query has the practices again.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { computeResult() }
                    }
                }
                let others = result.alternatives.filter { findPractice($0.practiceID) != nil }
                if !others.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Or try").eyebrowStyle().foregroundStyle(Tone.textSecondary)
                        ForEach(others) { pick in
                            if let practice = findPractice(pick.practiceID) {
                                AlternativeRow(pick: pick, practice: practice) { begin(practice) }
                            }
                        }
                    }
                }
                HStack {
                    Button {
                        restart()
                    } label: {
                        Label("Check in again", systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(.secondaryAction)
                    Spacer()
                }
                Text("Maria suggests practices for everyday ups and downs. It is not a diagnosis – if you feel unwell for longer, please talk to someone you trust or a professional.")
                    .font(.caption2)
                    .foregroundStyle(Tone.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func findPractice(_ id: String) -> Practice? {
        practices.first { $0.externalID == id }
    }

    private func begin(_ practice: Practice) {
        let mood = answers.mood.rawValue
        app.play(practice, context: context, contextTitle: String(localized: "From your check-in"))
        app.player?.moodBefore = mood
    }

    // MARK: Navigation

    private var bottomBar: some View {
        HStack(spacing: 12) {
            if step != .feeling {
                Button {
                    if let previous = Step(rawValue: step.rawValue - 1) { go(to: previous) }
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(.secondaryAction)
                .accessibilityLabel("Back")
            }
            Button {
                next()
            } label: {
                Text(nextTitle)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.primaryAction)
            .disabled(step == .need && need == nil)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 10)
        .background(Tone.background.ignoresSafeArea(edges: .bottom))
    }

    private var nextTitle: String {
        switch step {
        case .feeling: return touchedPad ? String(localized: "Next") : String(localized: "Skip")
        case .mind: return mind.isEmpty ? String(localized: "Skip") : String(localized: "Next")
        case .body: return bodyStates.isEmpty ? String(localized: "Skip") : String(localized: "Next")
        case .need: return String(localized: "Next")
        case .time: return String(localized: "Show my practice")
        case .result: return ""
        }
    }

    private func next() {
        Haptics.play(.light)
        switch step {
        case .time:
            computeResult()
            go(to: .result)
        default:
            if let following = Step(rawValue: step.rawValue + 1) { go(to: following) }
        }
    }

    private func go(to target: Step) {
        forward = target.rawValue > step.rawValue
        withAnimation(Pace.ui) { step = target }
    }

    private func computeResult() {
        let current = answers
        let made = CheckIn.recommend(current, catalog: CheckInStore.catalog(practices))
        result = made
        CheckInStore.save(CheckInRecord(date: Date(), answers: current, result: made))
        #if os(iOS)
        // As State of Mind in Apple Health – only with the switch in Settings on.
        Task { await HealthService.shared.saveCheckIn(current) }
        #endif
        Haptics.play(.success)
    }

    private func restart() {
        mind = []
        bodyStates = []
        need = nil
        touchedPad = false
        point = CGPoint(x: 0.5, y: 0.5)
        result = nil
        go(to: .feeling)
    }

    private func toggle(_ state: MindState) {
        Haptics.play(.selection)
        if mind.contains(state) {
            mind.remove(state)
        } else if state == .clear {
            mind = [.clear]
        } else {
            mind.remove(.clear)
            mind.insert(state)
        }
    }

    private func toggle(_ state: BodyState) {
        Haptics.play(.selection)
        if bodyStates.contains(state) {
            bodyStates.remove(state)
        } else if state == .relaxed {
            bodyStates = [.relaxed]
        } else {
            bodyStates.remove(.relaxed)
            bodyStates.insert(state)
        }
    }
}

// MARK: - Mood pad

/// Energy × pleasantness on one surface (the circumplex model of affect): drag or tap a point.
struct MoodPad: View {
    @Binding var point: CGPoint
    var isPlaced: Bool
    var onTouch: () -> Void
    @State private var dragging = false

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                MeshGradient(
                    width: 3, height: 3,
                    points: [
                        [0, 0], [0.5, 0], [1, 0],
                        [0, 0.5], [0.5, 0.5], [1, 0.5],
                        [0, 1], [0.5, 1], [1, 1],
                    ],
                    colors: [
                        Palette.ember.top, Palette.ember.middle.mix(with: Palette.dawn.middle, by: 0.5), Palette.dawn.middle,
                        Palette.ember.bottom.mix(with: Palette.lavender.top, by: 0.5), Palette.mist.middle, Palette.dawn.bottom.mix(with: Palette.sage.top, by: 0.5),
                        Palette.lavender.middle, Palette.lavender.bottom.mix(with: Palette.sage.middle, by: 0.5), Palette.sage.middle,
                    ]
                )
                Path { p in
                    p.move(to: CGPoint(x: size.width / 2, y: 14))
                    p.addLine(to: CGPoint(x: size.width / 2, y: size.height - 14))
                    p.move(to: CGPoint(x: 14, y: size.height / 2))
                    p.addLine(to: CGPoint(x: size.width - 14, y: size.height / 2))
                }
                .stroke(.white.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 5]))
                axisLabels(size)
                Circle()
                    .fill(.white)
                    .frame(width: 30, height: 30)
                    .overlay(Circle().strokeBorder(.white.opacity(0.6), lineWidth: 8).scaleEffect(dragging ? 2.1 : 1.6).opacity(dragging ? 0.6 : 0.35))
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
                    .opacity(isPlaced ? 1 : 0.55)
                    .scaleEffect(dragging ? 1.15 : 1)
                    .position(x: point.x * size.width, y: (1 - point.y) * size.height)
                    .animation(.spring(duration: 0.3), value: dragging)
                    .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !dragging { dragging = true; onTouch() }
                        let before = CheckIn.quadrant(for: answers(point))
                        point = CGPoint(
                            x: min(1, max(0, value.location.x / max(1, size.width))),
                            y: min(1, max(0, 1 - value.location.y / max(1, size.height)))
                        )
                        if CheckIn.quadrant(for: answers(point)) != before { Haptics.play(.selection) }
                    }
                    .onEnded { _ in dragging = false }
            )
        }
        .aspectRatio(1, contentMode: .fit)
        .shadow(color: .black.opacity(0.12), radius: 20, y: 10)
        .accessibilityElement()
        .accessibilityLabel("Mood")
        .accessibilityValue("Energy \(1 + Int((point.y * 4).rounded())) of 5, pleasantness \(1 + Int((point.x * 4).rounded())) of 5")
        .accessibilityAdjustableAction { direction in
            onTouch()
            switch direction {
            case .increment: point.x = min(1, point.x + 0.25)
            case .decrement: point.x = max(0, point.x - 0.25)
            @unknown default: break
            }
        }
        // Swiping up/down only changes pleasantness – energy gets its own actions.
        .accessibilityAction(named: Text(verbatim: tr("More energy", "Mehr Energie"))) {
            onTouch()
            point.y = min(1, point.y + 0.25)
        }
        .accessibilityAction(named: Text(verbatim: tr("Less energy", "Weniger Energie"))) {
            onTouch()
            point.y = max(0, point.y - 0.25)
        }
    }

    private func answers(_ p: CGPoint) -> CheckInAnswers {
        CheckInAnswers(energy: 1 + Int((p.y * 4).rounded()), pleasantness: 1 + Int((p.x * 4).rounded()))
    }

    private func axisLabels(_ size: CGSize) -> some View {
        ZStack {
            Text("More energy").position(x: size.width / 2, y: 20)
            Text("Less energy").position(x: size.width / 2, y: size.height - 20)
            Text("Unpleasant").rotationEffect(.degrees(-90)).position(x: 20, y: size.height / 2)
            Text("Pleasant").rotationEffect(.degrees(90)).position(x: size.width - 20, y: size.height / 2)
        }
        .font(.caption2.weight(.semibold))
        .textCase(.uppercase)
        .tracking(1)
        .foregroundStyle(.white.opacity(0.85))
        .shadow(color: .black.opacity(0.2), radius: 3)
        .allowsHitTesting(false)
    }
}

// MARK: - Pieces

struct ChoiceTile: View {
    let title: String
    var detail: String?
    let symbol: String
    var isOn: Bool
    /// Kept for callers; the tile uses the action tokens now (selected = action fill and a check mark).
    var tint: Color
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Corner.small, style: .continuous)
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.title3)
                    .symbolVariant(isOn ? .fill : .none)
                    .foregroundStyle(isOn ? Tone.actionForeground : Tone.accentText)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(isOn ? Tone.actionForeground : Tone.textPrimary)
                    if let detail {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(isOn ? Tone.actionForeground.opacity(0.85) : Tone.textSecondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Tone.actionForeground)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .background {
                shape.fill(isOn ? Tone.actionFill : Tone.surface)
            }
            .overlay {
                shape.strokeBorder(Tone.divider, lineWidth: 1)
                    .opacity(isOn ? 0 : 1)
                    .allowsHitTesting(false)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .animation(Pace.fastUI, value: isOn)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct AlternativeRow: View {
    let pick: CheckInPick
    let practice: Practice
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                PracticeArt(seed: practice.artSeed, palette: practice.palette, motif: practice.artMotif)
                    .frame(width: 54, height: 54)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(Image(systemName: practice.symbol).font(.footnote).foregroundStyle(.white))
                VStack(alignment: .leading, spacing: 3) {
                    Text(practice.title)
                        .font(.headline)
                        .foregroundStyle(Tone.textPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text("\(pick.minutes) min · \(firstSentence(pick.reason))")
                        .font(.caption)
                        .foregroundStyle(Tone.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "play.circle.fill")
                    .font(.title2)
                    .foregroundStyle(practice.palette.middle)
                    .accessibilityHidden(true)
            }
            .surfaceCard(padding: Gap.s)
            .contentShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func firstSentence(_ text: String) -> String {
        guard let end = text.firstIndex(where: { $0 == "." || $0 == "!" }) else { return text }
        return String(text[...end])
    }
}

// MARK: - Entry card (Today, Anchors)

/// "How are you, really?" – opens the check-in, or offers the last recommendation again.
struct CheckInCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @AppStorage(CheckInStore.key) private var lastData = Data()

    var body: some View {
        let last = CheckInStore.load(from: lastData)
        let recent = last.flatMap { $0.date.timeIntervalSinceNow > -3 * 3600 ? $0 : nil }
        // Looked up once per update, not once per use.
        let pickTitle = recent?.result.primary.map { title($0.practiceID) } ?? ""
        HStack(spacing: 14) {
            Button { app.sheet = .checkIn } label: {
                HStack(spacing: 14) {
                    MeshOrb()
                        .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(recent == nil ? "How are you, really?" : "Check in again")
                            .font(.headline)
                            .foregroundStyle(Tone.textPrimary)
                        if let recent, let pick = recent.result.primary {
                            Text("\(recent.result.quadrant.title) at \(recent.date.formatted(date: .omitted, time: .shortened)) · \(pickTitle) · \(pick.minutes) min")
                                .font(.caption)
                                .foregroundStyle(Tone.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text("A few quick questions – Maria picks the practice and how long.")
                                .font(.caption)
                                .foregroundStyle(Tone.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                    if recent == nil {
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Tone.textSecondary)
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let recent, let pick = recent.result.primary {
                Button {
                    app.startPractice(externalID: pick.practiceID, context: context)
                    // Only on the session just started (if the practice is gone, a running one stays untouched).
                    if let player = app.player, player.spec.id == pick.practiceID {
                        player.moodBefore = recent.answers.mood.rawValue
                    }
                } label: {
                    Image(systemName: "play.fill")
                        .font(.headline)
                        .foregroundStyle(Tone.actionForeground)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Tone.actionFill))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: tr("Start \(pickTitle)", "\(pickTitle) starten")))
            }
        }
        .surfaceCard(padding: Gap.m)
    }

    private func title(_ id: String) -> String {
        let full = LibraryService.practice(externalID: id, in: context)?.title ?? id
        // Titles like "Something · 5 min" already carry the length.
        if let range = full.range(of: " · "), full[range.upperBound...].hasSuffix("min") { return String(full[..<range.lowerBound]) }
        return full
    }
}

/// The mood pad's colours as a small round glyph.
struct MeshOrb: View {
    var body: some View {
        MeshGradient(
            width: 2, height: 2,
            points: [[0, 0], [1, 0], [0, 1], [1, 1]],
            colors: [Palette.ember.middle, Palette.dawn.middle, Palette.lavender.middle, Palette.sage.middle]
        )
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
        .overlay(Circle().fill(.white).frame(width: 10, height: 10).shadow(color: .black.opacity(0.2), radius: 2))
        .accessibilityHidden(true)
    }
}
