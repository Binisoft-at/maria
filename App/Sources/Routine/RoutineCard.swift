import SwiftUI
import SwiftData
import MariaCore

/// The morning routine on the Rituals tab: streak, done-today seal, the steps at a glance, what still needs
/// content, Start and Edit. Done-today and the streak come from the journal digest (no query of its own).
struct RoutineCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context

    var body: some View {
        let routine = RoutineStore.shared.morning
        // As it will run: a prayer step linked to your prayer list carries that prayer's text only here.
        let resolved = RoutineStore.shared.resolved(routine)
        let steps = resolved.activeSteps
        let digest = JournalStats.shared.digest
        let streak = digest.routineStreak(routine.logID)
        let doneToday = digest.isDoneToday(routine.logID)
        let running = app.routine?.routine.id == routine.id && app.routine?.isActive == true
        let missing = resolved.stepsNeedingContent

        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: routine.displayTitle)
                        .eyebrowStyle()
                        .opacity(0.8)
                    Text(verbatim: headline(doneToday: doneToday, running: running))
                        .font(.title2.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: subtitle(steps: steps, routine: resolved))
                        .font(.subheadline)
                        .opacity(0.8)
                    if routine.reminder.isEnabled, let time = reminderTime(routine.reminder) {
                        Label { Text(verbatim: tr("Wake-up at \(time)", "Wecken um \(time)")) } icon: {
                            Image(systemName: "alarm")
                        }
                        .font(.caption.weight(.medium))
                        .opacity(0.75)
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 8) {
                    if doneToday {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 30))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(Color(hex: 0x5B1A2E), Color(hex: 0xFFD27A))
                            .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
                            .accessibilityLabel(Text(verbatim: tr("Done today", "Heute erledigt")))
                    }
                    if streak > 0 {
                        StreakBadge(streak: streak)
                    }
                }
            }
            if !steps.isEmpty {
                HStack(spacing: 6) {
                    ForEach(steps.prefix(9)) { step in
                        Image(systemName: step.symbol)
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(.white.opacity(step.isEmpty ? 0.06 : 0.16)))
                            .opacity(step.isEmpty ? 0.5 : 1)
                            .accessibilityHidden(true)
                    }
                    if steps.count > 9 {
                        Text(verbatim: "+\(steps.count - 9)")
                            .font(.caption.weight(.semibold))
                            .opacity(0.8)
                    }
                }
            }
            if !missing.isEmpty {
                // A switched-on step with nothing to play (a prayer without text, incantations without audio):
                // one tap to the editor instead of a silent tick during the run.
                Button { app.sheet = .routineEditor } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: Self.missingText(missing))
                                .fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 4) {
                                Text(verbatim: tr("Add details", "Angaben ergänzen")).fontWeight(.semibold)
                                Image(systemName: "chevron.right").font(.caption.weight(.bold))
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .font(.footnote)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: Corner.small, style: .continuous).fill(.black.opacity(0.25)))
                    .contentShape(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            // Side by side; stacked when big text doesn't fit.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Gap.s) {
                    actions(steps: steps, doneToday: doneToday, running: running)
                }
                VStack(alignment: .leading, spacing: Gap.xs) {
                    actions(steps: steps, doneToday: doneToday, running: running)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .background { SunriseSurface() }
        .clipShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        .background {
            RoundedRectangle(cornerRadius: Corner.card, style: .continuous)
                .fill(Color(hex: 0xC8553D))
                .shadow(color: Color(hex: 0xC8553D).opacity(0.25), radius: 18, y: 10)
        }
        // The art stays dark in both appearances, so the action tokens resolve to their dark values on it.
        .environment(\.colorScheme, .dark)
    }

    /// Start (or Continue / Again) and Edit.
    @ViewBuilder
    private func actions(steps: [RoutineStep], doneToday: Bool, running: Bool) -> some View {
        Button {
            app.startRoutine(context: context)
        } label: {
            Label { Text(verbatim: startTitle(doneToday: doneToday, running: running)) } icon: {
                Image(systemName: running ? "arrow.up.forward" : "play.fill")
            }
        }
        .buttonStyle(.primaryAction)
        .disabled(steps.isEmpty)
        Button {
            app.sheet = .routineEditor
        } label: {
            Label { Text(verbatim: tr("Edit", "Bearbeiten")) } icon: { Image(systemName: "slider.horizontal.3") }
        }
        .buttonStyle(.secondaryAction)
    }

    /// What still needs content: a recording for incantations, a text for a prayer.
    private static func missingText(_ missing: [RoutineStep]) -> String {
        guard missing.count == 1, let step = missing.first else {
            return tr("\(missing.count) steps have nothing to play yet", "\(missing.count) Schritte haben noch keinen Inhalt")
        }
        switch step.kind {
        case .audio:
            return tr("“\(step.displayTitle)”: there is no complete audio for this content yet.",
                      "„\(step.displayTitle)“: Für diesen Inhalt liegt noch kein vollständiges Audio vor.")
        case .prayer:
            return tr("“\(step.displayTitle)” has no text yet", "„\(step.displayTitle)“ hat noch keinen Text")
        default:
            return tr("“\(step.displayTitle)” has nothing to play yet", "„\(step.displayTitle)“ hat noch keinen Inhalt")
        }
    }

    private func headline(doneToday: Bool, running: Bool) -> String {
        if running { return tr("In progress", "Läuft gerade") }
        if doneToday { return tr("Morning done.", "Morgen erledigt.") }
        return tr("Ready when you are.", "Bereit, wenn du es bist.")
    }

    private func subtitle(steps: [RoutineStep], routine: Routine) -> String {
        guard !steps.isEmpty else {
            return routine.steps.isEmpty
                ? tr("No steps yet – add some in the editor.", "Noch keine Schritte – füg im Editor welche hinzu.")
                : tr("All steps are switched off – turn some on in the editor.", "Alle Schritte sind ausgeschaltet – schalte im Editor welche ein.")
        }
        let count = steps.count == 1 ? tr("1 step", "1 Schritt") : tr("\(steps.count) steps", "\(steps.count) Schritte")
        // `routine` is already resolved: a prayer step linked to your prayer list counts with that prayer's length.
        return count + " · ≈ " + TimeCode.minutes(routine.estimatedSeconds)
    }

    private func startTitle(doneToday: Bool, running: Bool) -> String {
        if running { return tr("Continue", "Weiter") }
        return doneToday ? tr("Again", "Nochmal") : tr("Start", "Starten")
    }

    private func reminderTime(_ reminder: RoutineReminder) -> String? {
        Calendar.current.date(bySettingHour: reminder.hour, minute: reminder.minute, second: 0, of: Date())?
            .formatted(date: .omitted, time: .shortened)
    }
}

/// The morning routine as one line (Today, when the big card shows something else): sunrise glyph, status,
/// streak, Start.
struct RoutineRow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    let routine: Routine

    var body: some View {
        let digest = JournalStats.shared.digest
        let doneToday = digest.isDoneToday(routine.logID)
        let streak = digest.routineStreak(routine.logID)
        let running = app.routine?.routine.id == routine.id && app.routine?.isActive == true
        let count = routine.activeSteps.count
        let length = TimeCode.minutes(RoutineStore.shared.resolved(routine).estimatedSeconds)
        let status: String
        if running {
            status = tr("In progress", "Läuft gerade")
        } else if doneToday {
            status = tr("Done today", "Heute erledigt")
        } else {
            status = count == 1 ? tr("1 step · ≈ \(length)", "1 Schritt · ≈ \(length)")
                                : tr("\(count) steps · ≈ \(length)", "\(count) Schritte · ≈ \(length)")
        }
        return HStack(spacing: 14) {
            Button { app.openRituals() } label: {
                HStack(spacing: 14) {
                    ZStack {
                        SunriseSurface()
                        Image(systemName: doneToday ? "checkmark" : "sunrise.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 48, height: 48)
                    .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: routine.displayTitle)
                            .font(.headline)
                            .foregroundStyle(Tone.textPrimary)
                        Text(verbatim: status)
                            .font(.caption)
                            .foregroundStyle(Tone.textSecondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    if streak > 0 {
                        Label { Text(verbatim: "\(streak)").monospacedDigit() } icon: { Image(systemName: "flame.fill").foregroundStyle(.orange) }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Tone.textPrimary)
                            .accessibilityLabel(Text(verbatim: streak == 1 ? tr("Streak: 1 day", "Serie: 1 Tag") : tr("Streak: \(streak) days", "Serie: \(streak) Tage")))
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text(verbatim: tr("Opens your rituals", "Öffnet deine Rituale")))
            Button {
                app.startRoutine(context: context)
            } label: {
                Image(systemName: running ? "arrow.up.forward" : (doneToday ? "arrow.counterclockwise" : "play.fill"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Tone.actionForeground)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Tone.actionFill))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: running ? tr("Continue the routine", "Routine fortsetzen")
                                     : doneToday ? tr("Start the routine again", "Routine nochmal starten")
                                     : tr("Start the routine", "Routine starten")))
        }
        .surfaceCard(padding: Gap.m)
    }
}

/// Days in a row as a small flame capsule (on dark surfaces).
struct StreakBadge: View {
    let streak: Int

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "flame.fill")
                .foregroundStyle(LinearGradient(colors: [Color(hex: 0xFFE29A), Color(hex: 0xFF7A3D)], startPoint: .top, endPoint: .bottom))
            Text(verbatim: "\(streak)")
                .timerFont(17, weight: .semibold)
                // A new day in the streak counts up instead of jumping.
                .contentTransition(.numericText(value: Double(streak)))
                .animation(.snappy, value: streak)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(.black.opacity(0.22)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: streak == 1 ? tr("Streak: 1 day", "Serie: 1 Tag") : tr("Streak: \(streak) days", "Serie: \(streak) Tage")))
    }
}

/// A still sunrise: deep blue night giving way to ember and gold, with a soft sun low on the right.
struct SunriseSurface: View {
    private static let points: [SIMD2<Float>] = [
        SIMD2<Float>(0, 0), SIMD2<Float>(0.5, 0), SIMD2<Float>(1, 0),
        SIMD2<Float>(0, 0.5), SIMD2<Float>(0.55, 0.45), SIMD2<Float>(1, 0.5),
        SIMD2<Float>(0, 1), SIMD2<Float>(0.5, 1), SIMD2<Float>(1, 1),
    ]
    private static let hexes: [UInt32] = [0x1F2A5A, 0x3B2C6B, 0x6A4C93, 0x4A2350, 0x9A3D52, 0xD8664A, 0x7A2A3A, 0xD06A3E, 0xF6AE2D]
    private static let colors: [Color] = hexes.map { Color(hex: $0) }

    var body: some View {
        ZStack {
            MeshGradient(width: 3, height: 3, points: Self.points, colors: Self.colors)
            GeometryReader { geo in
                Circle()
                    .fill(RadialGradient(colors: [Color(hex: 0xFFE7A8).opacity(0.85), Color(hex: 0xF6AE2D).opacity(0)],
                                         center: .center, startRadius: 0, endRadius: geo.size.width * 0.32))
                    .frame(width: geo.size.width * 0.64, height: geo.size.width * 0.64)
                    .position(x: geo.size.width * 0.92, y: geo.size.height * 1.02)
                    .blendMode(.plusLighter)
            }
            LinearGradient(colors: [.black.opacity(0.18), .clear], startPoint: .topLeading, endPoint: .center)
        }
    }
}
