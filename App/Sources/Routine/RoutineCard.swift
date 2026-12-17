import SwiftUI
import SwiftData
import MariaCore

/// The morning routine on Today: streak, done-today seal, the steps at a glance, Start and Edit.
struct RoutineCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query private var logs: [SessionLog]

    init() {
        let id = Routine.logID(Routine.morningID)
        _logs = Query(filter: #Predicate<SessionLog> { $0.practiceExternalID == id && $0.completed },
                      sort: \SessionLog.startedAt, order: .reverse)
    }

    var body: some View {
        let routine = RoutineStore.shared.morning
        let steps = routine.activeSteps
        let streak = Insights.currentStreak(days: Set(logs.map(\.startedAt)))
        let doneToday = logs.first.map { Calendar.current.isDateInToday($0.startedAt) } ?? false
        let running = app.routine?.isActive == true

        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: routine.displayTitle)
                        .eyebrowStyle()
                        .opacity(0.8)
                    Text(verbatim: headline(doneToday: doneToday, running: running))
                        .font(.display(28))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: subtitle(steps: steps, routine: routine))
                        .font(.subheadline)
                        .opacity(0.8)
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
                        HStack(spacing: 4) {
                            Image(systemName: "flame.fill")
                                .foregroundStyle(LinearGradient(colors: [Color(hex: 0xFFE29A), Color(hex: 0xFF7A3D)], startPoint: .top, endPoint: .bottom))
                            Text(verbatim: "\(streak)")
                                .font(.timer(17, weight: .semibold))
                                .monospacedDigit()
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
            }
            if !steps.isEmpty {
                HStack(spacing: 6) {
                    ForEach(steps.prefix(9)) { step in
                        Image(systemName: step.symbol)
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(.white.opacity(0.16)))
                            .accessibilityHidden(true)
                    }
                    if steps.count > 9 {
                        Text(verbatim: "+\(steps.count - 9)")
                            .font(.caption.weight(.semibold))
                            .opacity(0.8)
                    }
                }
            }
            HStack(spacing: 10) {
                Button {
                    app.startRoutine(context: context)
                } label: {
                    Label { Text(verbatim: startTitle(doneToday: doneToday, running: running)) } icon: {
                        Image(systemName: running ? "arrow.uturn.forward" : "play.fill")
                    }
                    .font(.headline)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.glassProminent)
                .tint(Color(hex: 0xC8553D))
                Button {
                    app.sheet = .routineEditor
                } label: {
                    Label { Text(verbatim: tr("Edit", "Bearbeiten")) } icon: { Image(systemName: "slider.horizontal.3") }
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.glass)
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { SunriseSurface() }
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .shadow(color: Color(hex: 0xC8553D).opacity(0.25), radius: 18, y: 10)
        .environment(\.colorScheme, .dark)
    }

    private func headline(doneToday: Bool, running: Bool) -> String {
        if running { return tr("In progress", "Läuft gerade") }
        if doneToday { return tr("Morning won.", "Morgen gewonnen.") }
        return tr("Win the morning", "Gewinn den Morgen")
    }

    private func subtitle(steps: [RoutineStep], routine: Routine) -> String {
        guard !steps.isEmpty else {
            return routine.steps.isEmpty
                ? tr("No steps yet – add some in the editor.", "Noch keine Schritte – füg im Editor welche hinzu.")
                : tr("All steps are switched off – turn some on in the editor.", "Alle Schritte sind ausgeschaltet – schalte im Editor welche ein.")
        }
        let count = steps.count == 1 ? tr("1 step", "1 Schritt") : tr("\(steps.count) steps", "\(steps.count) Schritte")
        // A prayer step linked to your prayer list counts with that prayer's length.
        return count + " · ≈ " + TimeCode.minutes(RoutineStore.shared.resolved(routine).estimatedSeconds)
    }

    private func startTitle(doneToday: Bool, running: Bool) -> String {
        if running { return tr("Continue", "Weiter") }
        return doneToday ? tr("Again", "Nochmal") : tr("Start", "Starten")
    }
}

/// A still sunrise: deep blue night giving way to ember and gold, with a soft sun low on the right.
private struct SunriseSurface: View {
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
