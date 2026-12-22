#if DEBUG && os(iOS)
import SwiftUI
import SwiftData
import WidgetKit
import MariaCore

/// Debug only: the widgets, Lock Screen accessories, Live Activities and the Dynamic Island at their real sizes,
/// drawn by the same views the widget extension uses, from the demo journal – so the screenshot pipeline can show
/// them (`-MariaScreenshot widgets` and `widgets-live`). Never part of TestFlight builds.
struct WidgetGalleryScreen: View {
    /// "widgets" (Home and Lock Screen) or "widgets-live" (Live Activities, Dynamic Island, Controls).
    let pageName: String
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var snapshot: WidgetSnapshot?
    @State private var now = Date()

    init(pageName: String) {
        self.pageName = pageName
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                Group {
                    if pageName == "widgets-live" {
                        LiveGalleryPage(now: now, morning: RoutineStore.shared.morning)
                    } else if let snapshot {
                        HomeGalleryPage(snapshot: snapshot, date: now)
                    } else {
                        ProgressView().padding(40)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Tone.background.ignoresSafeArea())
            .navigationTitle(Text(verbatim: pageName == "widgets-live" ? tr("Live Activities", "Live-Aktivitäten") : tr("Widgets", "Widgets")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Text(verbatim: tr("Done", "Fertig")) }
                }
            }
        }
        .task {
            now = Date()
            snapshot = WidgetSnapshotWriter.makeSnapshot(context: context, input: WidgetSnapshotWriter.input(), now: now) ?? .preview(now: now)
        }
    }
}

// MARK: - Home and Lock Screen

private struct HomeGalleryPage: View {
    let snapshot: WidgetSnapshot
    let date: Date

    let small: CGFloat = 158
    let medium: CGFloat = 338

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            GalleryCaption(text: tr("Home Screen · open, no routine yet, done", "Home-Bildschirm · offen, ohne Routine, erledigt"))
            HStack(spacing: 12) {
                GalleryTile(width: small, height: small) {
                    RitualWidgetView(snapshot: variant(done: false), date: date, family: .systemSmall)
                } surface: {
                    WidgetSunrise()
                }
                // No morning routine yet: Maria invites to a breath on the calm surface.
                GalleryTile(width: small, height: small) {
                    RitualWidgetView(snapshot: idle, date: date, family: .systemSmall)
                } surface: {
                    WidgetCalmSurface()
                }
            }
            GalleryTile(width: medium, height: small) {
                RitualWidgetView(snapshot: variant(done: true), date: date, family: .systemMedium)
            } surface: {
                WidgetSunrise()
            }
            HStack(alignment: .top, spacing: 12) {
                GalleryTile(width: small, height: small) {
                    RhythmWidgetView(snapshot: snapshot, date: date, family: .systemSmall)
                } surface: {
                    WidgetPaletteSurface(palette: .stillwater)
                }
                LockScreenPanel(snapshot: variant(done: false), date: date)
                    .frame(width: small, height: small)
            }
            GalleryCaption(text: tr("Lock Screen", "Sperrbildschirm"))
            LockScreenRow(snapshot: variant(done: true), date: date)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Without a morning routine: the breathing invitation.
    private var idle: WidgetSnapshot {
        var copy = snapshot
        copy.morning = nil
        return copy
    }

    /// The demo morning as still open (done until yesterday) or as done today.
    private func variant(done: Bool) -> WidgetSnapshot {
        var copy = snapshot
        guard var morning = copy.morning else { return copy }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: date)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let count = max(1, morning.streak.count)
        morning.streak = WidgetSnapshot.DayStreak(count: count, lastDay: done ? today : yesterday)
        copy.morning = morning
        return copy
    }
}

/// Lock Screen accessories on a night wallpaper: circular ones and the inline line.
private struct LockScreenPanel: View {
    let snapshot: WidgetSnapshot
    let date: Date

    var body: some View {
        VStack(spacing: 10) {
            RitualWidgetView(snapshot: snapshot, date: date, family: .accessoryInline, accented: true)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
            HStack(spacing: 10) {
                RitualWidgetView(snapshot: snapshot, date: date, family: .accessoryCircular, accented: true)
                    .frame(width: 58, height: 58)
                RhythmWidgetView(snapshot: snapshot, date: date, family: .accessoryCircular, accented: true)
                    .frame(width: 58, height: 58)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(.white)
        .background(GalleryWallpaper.gradient, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .environment(\.colorScheme, .dark)
    }
}

/// Lock Screen rectangular accessories side by side.
private struct LockScreenRow: View {
    let snapshot: WidgetSnapshot
    let date: Date

    var body: some View {
        HStack(spacing: 12) {
            RitualWidgetView(snapshot: snapshot, date: date, family: .accessoryRectangular, accented: true)
                .frame(width: 155, height: 66)
            RhythmWidgetView(snapshot: snapshot, date: date, family: .accessoryRectangular, accented: true)
                .frame(width: 155, height: 66)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .foregroundStyle(.white)
        .background(GalleryWallpaper.gradient, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Live Activities

private struct LiveGalleryPage: View {
    let now: Date
    let morning: Routine

    private var routine: MariaActivityAttributes {
        MariaActivityAttributes(kind: "routine", title: morning.displayTitle, routineID: morning.id,
                                symbol: "sunrise.fill", palette: Palette.dawn.rawValue)
    }

    /// A timed step of the demo routine, 40 s into its two minutes.
    private var running: MariaActivityAttributes.ContentState {
        let steps = morning.activeSteps
        let index = steps.firstIndex(where: { $0.hasTarget }) ?? 0
        let step = steps.indices.contains(index) ? steps[index] : nil
        let target = step.map { Double(max(60, $0.seconds)) } ?? 120
        return .routineStep(title: step?.displayTitle ?? tr("Plank", "Unterarmstütz"), symbol: step?.symbol ?? "timer",
                            index: index, count: max(1, steps.count), elapsed: 40, target: target, paused: false, now: now)
    }

    private var finished: MariaActivityAttributes.ContentState {
        var state = running
        state.finished = true
        state.stepIndex = max(0, state.stepCount - 1)
        return state
    }

    private var practice: MariaActivityAttributes {
        MariaActivityAttributes(kind: "practice", title: tr("Box breathing", "Box-Atmung"), routineID: "box-breathing",
                                symbol: "wind", palette: Palette.ocean.rawValue)
    }

    private var practiceState: MariaActivityAttributes.ContentState {
        .session(segmentTitle: tr("Breathe in fours", "Im Viertakt atmen"), index: 1, count: 3, elapsed: 95, duration: 300,
                 paused: false, now: now)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            GalleryCaption(text: tr("Lock Screen", "Sperrbildschirm"))
            lockScreen(routine, running)
            lockScreen(practice, practiceState)
            GalleryCaption(text: tr("Dynamic Island", "Dynamic Island"))
            expandedIsland(routine, running)
            HStack(spacing: 10) {
                compactIsland(routine, running)
                minimalIsland(practice, practiceState)
            }
            GalleryCaption(text: tr("Finished · Apple Watch Smart Stack", "Fertig · Apple Watch Smart Stack"))
            HStack(alignment: .top, spacing: 10) {
                LiveActivityContentView(attributes: routine, state: finished, compact: true)
                    .frame(width: 168)
                    .background(WidgetInk.activityBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                LiveActivityContentView(attributes: practice, state: practiceState, compact: true)
                    .frame(width: 168)
                    .background(WidgetInk.activityBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            GalleryCaption(text: tr("Controls", "Steuerelemente"))
            HStack(spacing: 18) {
                GalleryControl(symbol: "sunrise.fill", title: tr("Morning Routine", "Morgenroutine"))
                GalleryControl(symbol: "wind", title: tr("Breathe", "Atmen"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func lockScreen(_ attributes: MariaActivityAttributes, _ state: MariaActivityAttributes.ContentState) -> some View {
        LiveActivityContentView(attributes: attributes, state: state)
            .background(WidgetInk.activityBackground)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func expandedIsland(_ attributes: MariaActivityAttributes, _ state: MariaActivityAttributes.ContentState) -> some View {
        VStack(spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                LiveActivityIslandLeading(attributes: attributes, state: state)
                LiveActivityIslandCenter(attributes: attributes, state: state)
                LiveActivityIslandTrailing(state: state)
            }
            LiveActivityIslandBottom(attributes: attributes, state: state)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 42, style: .continuous))
    }

    private func compactIsland(_ attributes: MariaActivityAttributes, _ state: MariaActivityAttributes.ContentState) -> some View {
        let colors = LiveActivityText.colors(attributes)
        return HStack(spacing: 0) {
            Image(systemName: LiveActivityText.symbol(attributes, state))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(colors[1])
            Spacer(minLength: 0)
            LiveActivityCompactTimer(state: state, tint: colors[2])
        }
        .padding(.horizontal, 14)
        .frame(width: 236, height: 37)
        .background(Color.black, in: Capsule())
    }

    private func minimalIsland(_ attributes: MariaActivityAttributes, _ state: MariaActivityAttributes.ContentState) -> some View {
        Image(systemName: LiveActivityText.symbol(attributes, state))
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(LiveActivityText.colors(attributes)[1])
            .frame(width: 37, height: 37)
            .background(Color.black, in: Circle())
    }
}

// MARK: - Pieces

private struct GalleryCaption: View {
    let text: String

    var body: some View {
        Text(verbatim: text.uppercased())
            .font(.caption.weight(.semibold))
            .tracking(1)
            .foregroundStyle(.secondary)
            .padding(.top, 6)
    }
}

/// A widget at its size with its own surface and the Home Screen's corner radius.
private struct GalleryTile<Content: View, Surface: View>: View {
    let width: CGFloat
    let height: CGFloat
    let content: Content
    let surface: Surface

    init(width: CGFloat, height: CGFloat, @ViewBuilder content: () -> Content, @ViewBuilder surface: () -> Surface) {
        self.width = width
        self.height = height
        self.content = content()
        self.surface = surface()
    }

    var body: some View {
        content
            .padding(16)
            .frame(width: width, height: height)
            .background { surface }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
    }
}

/// A Control Center button.
private struct GalleryControl: View {
    let symbol: String
    let title: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 62, height: 62)
                .background(WidgetInk.ember, in: Circle())
            Text(verbatim: title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }
}

/// A night Lock Screen wallpaper behind the accessories.
private enum GalleryWallpaper {
    static var gradient: LinearGradient {
        LinearGradient(colors: [WidgetInk.color(0x1F2A5A), WidgetInk.color(0x4A2350), WidgetInk.color(0x7A2A3A)],
                       startPoint: .top, endPoint: .bottom)
    }
}
#endif
