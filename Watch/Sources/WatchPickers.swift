import SwiftUI
import WatchKit
import MariaCore

/// Every breathing; each opens its setup.
struct WatchBreathePicker: View {
    var body: some View {
        List {
            ForEach(BreathPattern.presets) { preset in
                NavigationLink(value: WatchRoute.setup(preset.id)) {
                    VStack(alignment: .leading) {
                        Label(preset.name, systemImage: preset.symbol)
                        Text(preset.pattern.summary).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Breathe")
    }
}

/// Minutes with the crown or − / +, then Start (always in view, double tap works too): no intro – a 3-second
/// countdown and straight into the first inhale.
struct WatchBreatheSetup: View {
    static let everyCycleKey = "watch.breathe.everyCycle"

    /// Spoken breath cues: every cycle (the default) or just the first two.
    static var cueCycles: Int { WatchSound.bool(everyCycleKey, default: true) ? Int.max : 2 }

    let preset: NamedBreathPattern
    let onStart: (PracticeSpec) -> Void
    @State private var minutes = 5.0
    @FocusState private var crownOnMinutes: Bool
    @AppStorage(WatchBreatheSetup.everyCycleKey) private var everyCycle = true
    @AppStorage(WatchSound.enabledKey) private var soundOn = true
    @AppStorage(WatchSound.voiceKey) private var voiceOn = true

    private static func minutesKey(_ preset: NamedBreathPattern) -> String { "watch.breathe.minutes.\(preset.id)" }

    /// The minutes chosen last for this breathing – worked out from the cycles older versions saved, or the
    /// breathing's suggestion.
    static func savedMinutes(for preset: NamedBreathPattern) -> Int {
        let defaults = UserDefaults.standard
        let saved = defaults.integer(forKey: minutesKey(preset))
        if saved > 0 { return min(30, saved) }
        let oldCycles = defaults.integer(forKey: "watch.breathe.cycles.\(preset.id)")
        let cycles = oldCycles > 0 ? oldCycles : preset.pattern.suggestedCycles
        return min(30, max(1, Int((Double(cycles) * preset.pattern.cycleDuration / 60).rounded())))
    }

    /// Whole breaths that fill the minutes.
    static func cycles(for preset: NamedBreathPattern, minutes: Int) -> Int {
        max(1, Int((Double(minutes) * 60 / max(1, preset.pattern.cycleDuration)).rounded()))
    }

    private var cycles: Int { Self.cycles(for: preset, minutes: Int(minutes)) }

    private func setMinutes(_ value: Int) {
        let clamped = Double(min(30, max(1, value)))
        guard clamped != minutes else { return }
        withAnimation(.snappy) { minutes = clamped }
        WKInterfaceDevice.current().play(.click)
    }

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Button { setMinutes(Int(minutes) - 1) } label: { Image(systemName: "minus").font(.headline) }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.circle)
                    .frame(width: 38, height: 38)
                    .disabled(minutes <= 1)
                    .accessibilityLabel(Text(verbatim: tr("One minute less", "Eine Minute weniger")))
                // The crown turns the number (tap it if the crown has moved on).
                Text(verbatim: "\(Int(minutes))")
                    .font(.system(size: 52, weight: .light, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
                    .frame(minWidth: 60)
                    .padding(.horizontal, 2)
                    .background(RoundedRectangle(cornerRadius: 12).strokeBorder(crownOnMinutes ? Color.green : Color.clear, lineWidth: 1.5))
                    .focusable()
                    .focused($crownOnMinutes)
                    .digitalCrownRotation($minutes, from: 1, through: 30, by: 1, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
                    .onTapGesture { crownOnMinutes = true }
                    .accessibilityLabel(Text(verbatim: tr("\(Int(minutes)) minutes", "\(Int(minutes)) Minuten")))
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: setMinutes(Int(minutes) + 1)
                        case .decrement: setMinutes(Int(minutes) - 1)
                        @unknown default: break
                        }
                    }
                Button { setMinutes(Int(minutes) + 1) } label: { Image(systemName: "plus").font(.headline) }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.circle)
                    .frame(width: 38, height: 38)
                    .disabled(minutes >= 30)
                    .accessibilityLabel(Text(verbatim: tr("One minute more", "Eine Minute mehr")))
            }
            Text(verbatim: tr("min · \(cycles) breaths", "Min. · \(cycles) Atemzüge"))
                .font(.caption2)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(preset.pattern.summary)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom) {
            Button {
                UserDefaults.standard.set(Int(minutes), forKey: Self.minutesKey(preset))
                onStart(Self.spec(for: preset, cycles: cycles))
            } label: {
                Label {
                    Text(verbatim: tr("Start", "Starten"))
                } icon: {
                    Image(systemName: "play.fill")
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(Palette.ocean.tint)
            .handGestureShortcut(.primaryAction)
        }
        .containerBackground(WatchHues.gradient(WatchHues.palette(.ocean)), for: .navigation)
        .navigationTitle(preset.name)
        .toolbar {
            if soundOn && voiceOn {
                ToolbarItem(placement: .topBarTrailing) {
                    // The voice on every breath – or only on the first two.
                    Button {
                        everyCycle.toggle()
                        WKInterfaceDevice.current().play(.click)
                    } label: {
                        Image(systemName: everyCycle ? "speaker.wave.2.fill" : "speaker.wave.1")
                    }
                    .accessibilityLabel(Text(verbatim: tr("Voice on every breath", "Stimme bei jedem Atemzug")))
                    .accessibilityValue(Text(verbatim: everyCycle ? tr("On", "Ein") : tr("Off", "Aus")))
                }
            }
        }
        .onAppear {
            minutes = Double(Self.savedMinutes(for: preset))
            crownOnMinutes = true
        }
    }

    /// Only the breathing itself – no intro, no closing words; a bowl marks the end.
    static func spec(for preset: NamedBreathPattern, cycles: Int) -> PracticeSpec {
        var spec = PracticeSpec.breathing(preset.pattern, name: preset.name, cycles: cycles, quick: true, soundscape: .silence, symbol: preset.symbol)
        spec.segments = spec.segments.filter { $0.kind == .breathe }
        if !spec.segments.isEmpty {
            spec.segments[0].text = ""
            spec.segments[0].bell = BellPlan(atStart: false, atEnd: true)
        }
        return spec
    }
}

struct WatchTimerPicker: View {
    /// The last minutes and interval bell – the timer starts where you left it.
    static let minutesKey = "watch.timer.minutes"
    static let intervalKey = "watch.timer.interval"

    let onStart: (PracticeSpec) -> Void
    @State private var minutes = 10.0
    @State private var interval = 5
    @FocusState private var crownOnMinutes: Bool

    var body: some View {
        // Start stays in view at the bottom; on 40 / 41 mm the bell scrolls above it, the crown stays on the number.
        ScrollView {
            VStack(spacing: 6) {
                Text("\(Int(minutes))")
                    .font(.system(size: 48, weight: .light, design: .rounded))
                    .monospacedDigit()
                    .frame(minWidth: 72)
                    .background(RoundedRectangle(cornerRadius: 12).strokeBorder(crownOnMinutes ? Color.green : Color.clear, lineWidth: 1.5))
                    .focusable()
                    .focused($crownOnMinutes)
                    .digitalCrownRotation($minutes, from: 1, through: 60, by: 1, sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
                    .onTapGesture { crownOnMinutes = true }
                Text("minutes · turn the crown (max 60)").font(.caption2).foregroundStyle(.secondary)
                Picker("Bell", selection: $interval) {
                    Text("No interval bell").tag(0)
                    ForEach([1, 2, 5, 10], id: \.self) { Text("Every \($0) min").tag($0) }
                }
                .frame(height: 44)
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                start()
            } label: {
                Label {
                    Text("Start")
                } icon: {
                    Image(systemName: "play.fill")
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .handGestureShortcut(.primaryAction)
        }
        .navigationTitle("Timer")
        .onAppear {
            let defaults = UserDefaults.standard
            let saved = defaults.integer(forKey: Self.minutesKey)
            if (1...60).contains(saved) { minutes = Double(saved) }
            if defaults.object(forKey: Self.intervalKey) != nil {
                let bell = defaults.integer(forKey: Self.intervalKey)
                if [0, 1, 2, 5, 10].contains(bell) { interval = bell }
            }
            crownOnMinutes = true
        }
    }

    private func start() {
        let defaults = UserDefaults.standard
        defaults.set(Int(minutes), forKey: Self.minutesKey)
        defaults.set(interval, forKey: Self.intervalKey)
        onStart(PracticeSpec(
            id: "timer-\(Int(minutes))",
            title: String(localized: "Silent Timer"),
            subtitle: String(localized: "\(Int(minutes)) min"),
            kind: .timer,
            segments: [Segment(kind: .timer, title: String(localized: "Sit"), duration: minutes * 60, bell: BellPlan(atStart: true, interval: interval > 0 ? TimeInterval(interval * 60) : nil))],
            palette: .sand,
            symbol: "timer"
        ))
    }
}

/// Every built-in practice, grouped by kind – straight from the seed, so it works before iCloud has synced.
struct WatchLibraryView: View {
    let onStart: (PracticeSpec) -> Void

    private var groups: [(PracticeKind, [PracticeSpec])] {
        let all = WatchLibrary.builtIns
        return PracticeKind.allCases.compactMap { kind in
            let items = all.filter { $0.kind == kind }
            return items.isEmpty ? nil : (kind, items)
        }
    }

    var body: some View {
        List {
            ForEach(groups, id: \.0) { kind, items in
                Section(kind.pluralTitle) {
                    ForEach(items, id: \.id) { spec in
                        Button { onStart(spec) } label: {
                            HStack {
                                Image(systemName: spec.symbol).foregroundStyle(spec.palette.tint)
                                VStack(alignment: .leading) {
                                    Text(spec.title).lineLimit(2)
                                    Text(TimeCode.minutes(spec.duration)).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Library")
    }
}
