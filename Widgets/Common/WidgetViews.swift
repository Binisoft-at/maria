#if os(iOS)
import SwiftUI
import WidgetKit
import MariaCore

// The widgets' content – compiled into the widget extension and the app (the debug widget gallery draws them at
// their real sizes). The family comes in as a parameter: the gallery can't set `widgetFamily`. `accented`: the Lock
// Screen and the tinted/clear Home Screen draw in one tint – plain primary ink instead of white on the sunrise.

// MARK: - Ritual (the morning routine)

/// The morning routine: the seal once it's done, the streak, how long – on the medium size your prayers
/// (or incantations) beside it. Without a morning routine it invites to a breath instead.
struct RitualWidgetView: View {
    let snapshot: WidgetSnapshot
    let date: Date
    let family: WidgetFamily
    var accented = false

    private var morning: WidgetSnapshot.Ritual? { snapshot.morning }
    private var done: Bool { snapshot.morningDone(on: date) }
    private var streak: Int { morning?.streak.current(on: date) ?? 0 }
    private var ink: Color { accented ? .primary : .white }

    /// Where a tap on the whole widget goes: a done morning opens Today – never "start again".
    static func url(for snapshot: WidgetSnapshot, on date: Date) -> URL {
        guard snapshot.morning != nil else { return MariaDeepLink.breathe }
        return snapshot.morningDone(on: date) ? MariaDeepLink.today : MariaDeepLink.routine
    }

    var body: some View {
        if let morning {
            switch family {
            case .systemMedium: medium(morning)
            case .accessoryCircular: circular
            case .accessoryRectangular: rectangular(morning)
            case .accessoryInline: inline(morning)
            default: small(morning)
            }
        } else {
            BreatheInviteView(family: family, accented: accented)
        }
    }

    // MARK: Home Screen

    private func small(_ morning: WidgetSnapshot.Ritual) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 4) {
                seal(size: 26)
                Spacer(minLength: 4)
                if streak > 0 { WidgetStreakPill(count: streak, accented: accented) }
            }
            Spacer(minLength: 6)
            Text(verbatim: eyebrow(morning).uppercased())
                .font(WidgetFont.eyebrow)
                .tracking(1.2)
                .lineLimit(1)
                .opacity(0.8)
            Text(verbatim: headline(morning))
                .font(WidgetFont.display(21))
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .padding(.top, 2)
            Text(verbatim: detail(morning))
                .font(.caption)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .opacity(0.85)
                .padding(.top, 3)
        }
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func medium(_ morning: WidgetSnapshot.Ritual) -> some View {
        HStack(spacing: 12) {
            small(morning)
            side
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// Prayers first, then incantations; without either the minutes ring.
    @ViewBuilder private var side: some View {
        let isPrayer = !snapshot.prayers.isEmpty
        let list = isPrayer ? snapshot.prayers : snapshot.incantations
        if list.isEmpty {
            VStack(spacing: 6) {
                let goal = max(1, snapshot.goalMinutes)
                let minutes = snapshot.minutes(on: date)
                WidgetRing(fraction: Double(minutes) / Double(goal), accented: accented, lineWidth: 7) {
                    VStack(spacing: -2) {
                        Text(verbatim: "\(minutes)").font(WidgetFont.digits(24, weight: .bold))
                        Text(verbatim: tr("of \(goal) min", "von \(goal) Min.")).font(.system(size: 10, weight: .semibold)).opacity(0.8)
                    }
                }
                .frame(width: 82, height: 82)
                Text(verbatim: tr("Mindful today", "Achtsam heute")).font(.caption2.weight(.semibold)).opacity(0.8)
            }
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 7) {
                Text(verbatim: (isPrayer ? tr("Prayers", "Gebete") : tr("Incantations", "Incantations")).uppercased())
                    .font(WidgetFont.eyebrow)
                    .tracking(1.2)
                    .opacity(0.75)
                ForEach(Self.window(list, on: date)) { ritual in
                    Link(destination: MariaDeepLink.ritual(ritual, isPrayer: isPrayer, on: date)) {
                        WidgetRitualRow(ritual: ritual, date: date, accented: accented)
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(ink)
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black.opacity(accented ? 0 : 0.2)))
        }
    }

    /// Three of the list around the next open one (with the one done before it), so evening prayers show up in the
    /// evening and a list of five never hides its end.
    static func window(_ list: [WidgetSnapshot.Ritual], on date: Date, size: Int = 3) -> [WidgetSnapshot.Ritual] {
        guard list.count > size else { return list }
        let next = list.firstIndex { !$0.streak.isDone(on: date) } ?? list.count - 1
        let start = min(max(0, next - 1), list.count - size)
        return Array(list[start..<(start + size)])
    }

    @ViewBuilder private func seal(size: CGFloat) -> some View {
        if done {
            if accented {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: size))
                    .widgetAccentable()
            } else {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: size))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(WidgetInk.sealDeep, WidgetInk.sealGold)
                    .shadow(color: .black.opacity(0.25), radius: 4, y: 1)
            }
        } else {
            Image(systemName: "sunrise.fill")
                .font(.system(size: size))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(ink)
                .widgetAccentable()
        }
    }

    /// Open: "This morning" over the routine's name. Done: the name over "Morning done." – no win, no loss.
    private func eyebrow(_ morning: WidgetSnapshot.Ritual) -> String {
        done ? morning.title : tr("This morning", "Heute Morgen")
    }

    private func headline(_ morning: WidgetSnapshot.Ritual) -> String {
        done ? tr("Morning done.", "Morgen erledigt.") : morning.title
    }

    private func detail(_ morning: WidgetSnapshot.Ritual) -> String {
        if done {
            if let next = snapshot.reminder?.next(after: date) {
                return WidgetText.dayAndTime(next, from: date, locale: snapshot.locale)
            }
            return streak > 1 ? WidgetText.days(streak) + " " + tr("in a row", "in Folge") : tr("Done today", "Heute erledigt")
        }
        return WidgetText.steps(morning.stepCount) + " · " + WidgetText.about(morning.seconds)
    }

    // MARK: Lock Screen

    /// The symbol and the days in a row – after a pause just the symbol, never a "0".
    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: done ? "checkmark.seal.fill" : "sunrise.fill")
                    .font(.system(size: streak > 0 ? 17 : 22, weight: .semibold))
                    .widgetAccentable()
                if streak > 0 {
                    Text(verbatim: "\(streak)")
                        .font(WidgetFont.digits(15, weight: .bold))
                        .minimumScaleFactor(0.6)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: (done ? tr("Morning done", "Morgen erledigt") : tr("Morning routine open", "Morgenroutine offen"))
                                 + (streak > 0 ? ", " + WidgetText.days(streak) : "")))
    }

    private func rectangular(_ morning: WidgetSnapshot.Ritual) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Image(systemName: done ? "checkmark.seal.fill" : "sunrise.fill")
                    .widgetAccentable()
                Text(verbatim: morning.title)
                    .lineLimit(1)
            }
            .font(.headline)
            Text(verbatim: compactDetail(morning))
                .font(.caption)
                .lineLimit(1)
            if let next = snapshot.nextPrayer(on: date) {
                Text(verbatim: tr("Next: ", "Als Nächstes: ") + next.title)
                    .font(.caption)
                    .lineLimit(1)
                    .privacySensitive()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func inline(_ morning: WidgetSnapshot.Ritual) -> some View {
        Label {
            Text(verbatim: inlineText(morning))
        } icon: {
            Image(systemName: done ? "checkmark.seal.fill" : "sunrise.fill")
        }
    }

    /// "Done · 12 days" or "≈ 25 min · 7 steps".
    private func compactDetail(_ morning: WidgetSnapshot.Ritual) -> String {
        if done {
            let label = tr("Done", "Erledigt")
            return streak > 0 ? label + " · " + WidgetText.days(streak) : label
        }
        return WidgetText.about(morning.seconds) + " · " + WidgetText.steps(morning.stepCount)
    }

    private func inlineText(_ morning: WidgetSnapshot.Ritual) -> String {
        if done {
            let label = tr("Morning done", "Morgen erledigt")
            return streak > 0 ? label + " · \(streak)" : label
        }
        return morning.title + " · " + TimeCode.minutes(morning.seconds)
    }
}

/// A prayer or incantation in the medium widget: open or done, and its streak.
struct WidgetRitualRow: View {
    let ritual: WidgetSnapshot.Ritual
    let date: Date
    var accented = false

    var body: some View {
        let done = ritual.streak.isDone(on: date)
        let streak = ritual.streak.current(on: date)
        HStack(spacing: 6) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(accented ? Color.primary : (done ? WidgetInk.sealGold : Color.white.opacity(0.7)))
                .widgetAccentable()
            Text(verbatim: ritual.title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .opacity(done ? 0.75 : 1)
            Spacer(minLength: 2)
            if streak > 1 {
                Text(verbatim: "\(streak)")
                    .font(WidgetFont.digits(11))
                    .opacity(0.7)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: ritual.title + ", " + (done ? tr("done today", "heute erledigt") : tr("open", "offen"))))
    }
}

/// No morning routine set up: one quiet minute of breath instead. On the Home Screen in full colour Maria invites
/// (her tile, still – buddy design v1.0) on the calm surface; tinted, clear and Lock Screen keep the wind symbol, which
/// takes the tint.
struct BreatheInviteView: View {
    let family: WidgetFamily
    var accented = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "wind").font(.system(size: 20, weight: .semibold)).widgetAccentable()
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label { Text(verbatim: tr("Breathe", "Atmen")) } icon: { Image(systemName: "wind") }
                    .font(.headline)
                    .widgetAccentable()
                Text(verbatim: tr("One quiet minute", "Eine ruhige Minute")).font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .accessoryInline:
            Label { Text(verbatim: tr("Breathe · 1 min", "Atmen · 1 Min.")) } icon: { Image(systemName: "wind") }
        default:
            VStack(alignment: .leading, spacing: 0) {
                if accented {
                    Image(systemName: "wind")
                        .font(.system(size: 26))
                        .widgetAccentable()
                } else {
                    Image("MariaBuddyTile")
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(1, contentMode: .fit)
                        .frame(width: 34, height: 34)
                        .clipShape(RoundedRectangle(cornerRadius: 34 * 0.225, style: .continuous))
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 6)
                Text(verbatim: tr("Breathe", "Atmen").uppercased())
                    .font(WidgetFont.eyebrow)
                    .tracking(1.2)
                    .opacity(0.8)
                Text(verbatim: tr("One quiet minute", "Eine ruhige Minute"))
                    .font(WidgetFont.display(20))
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                    .padding(.top, 2)
                Text(verbatim: tr("Tap to begin", "Tippen zum Beginnen"))
                    .font(.caption)
                    .foregroundStyle(accented ? Color.primary.opacity(0.85) : WidgetInk.calmInkSecondary(colorScheme))
                    .padding(.top, 3)
            }
            .foregroundStyle(accented ? Color.primary : WidgetInk.calmInk(colorScheme))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

// MARK: - Rhythm (mindful minutes)

/// Today's mindful minutes against your goal, the days in a row and what you did last.
struct RhythmWidgetView: View {
    let snapshot: WidgetSnapshot
    let date: Date
    let family: WidgetFamily
    var accented = false

    private var minutes: Int { snapshot.minutes(on: date) }
    private var goal: Int { max(1, snapshot.goalMinutes) }
    private var streak: Int { snapshot.practice.current(on: date) }
    private var fraction: Double { min(1, Double(minutes) / Double(goal)) }
    private var ink: Color { accented ? .primary : .white }

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .accessoryInline: inline
        default: small
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 4) {
                WidgetRing(fraction: fraction, accented: accented, lineWidth: 6) {
                    if minutes >= goal {
                        Image(systemName: "checkmark")
                            .font(.system(size: 18, weight: .bold))
                            .widgetAccentable()
                    } else {
                        Text(verbatim: "\(minutes)")
                            .font(WidgetFont.digits(19, weight: .bold))
                            .minimumScaleFactor(0.6)
                    }
                }
                .frame(width: 56, height: 56)
                Spacer(minLength: 4)
                if streak > 0 { WidgetStreakPill(count: streak, accented: accented) }
            }
            Spacer(minLength: 6)
            Text(verbatim: tr("Today", "Heute").uppercased())
                .font(WidgetFont.eyebrow)
                .tracking(1.2)
                .opacity(0.8)
            Text(verbatim: minutes >= goal ? tr("Goal reached", "Ziel erreicht") : WidgetText.minutesOfGoal(minutes, goal))
                .font(WidgetFont.display(19))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.top, 2)
            Text(verbatim: lastLine)
                .font(.caption)
                .lineLimit(1)
                .opacity(0.85)
                .padding(.top, 3)
        }
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var lastLine: String {
        if let last = snapshot.last, let at = snapshot.lastAt, Calendar.current.isDate(at, inSameDayAs: date) {
            return tr("Last: ", "Zuletzt: ") + last.title
        }
        return streak > 0 ? WidgetText.days(streak) + " " + tr("in a row", "in Folge") : tr("A minute counts.", "Eine Minute zählt.")
    }

    private var circular: some View {
        Gauge(value: Double(min(minutes, goal)), in: 0...Double(goal)) {
            Image(systemName: "leaf.fill")
        } currentValueLabel: {
            // The days in a row with their flame – after a pause today's minutes instead (no flame with a 0).
            if streak > 0 {
                VStack(spacing: -1) {
                    Image(systemName: "flame.fill").font(.system(size: 10, weight: .bold))
                    Text(verbatim: "\(streak)").font(WidgetFont.digits(15, weight: .bold)).minimumScaleFactor(0.6)
                }
            } else {
                Text(verbatim: "\(minutes)").font(WidgetFont.digits(17, weight: .bold)).minimumScaleFactor(0.6)
            }
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetAccentable()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: WidgetText.minutesOfGoal(minutes, goal) + (streak > 0 ? ", " + WidgetText.days(streak) : "")))
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: "leaf.fill").widgetAccentable()
                Text(verbatim: tr("Mindful today", "Achtsam heute")).lineLimit(1)
            }
            .font(.headline)
            Gauge(value: Double(min(minutes, goal)), in: 0...Double(goal)) {
                EmptyView()
            }
            .gaugeStyle(.accessoryLinearCapacity)
            .widgetAccentable()
            Text(verbatim: WidgetText.minutesOfGoal(minutes, goal) + (streak > 0 ? " · " + WidgetText.days(streak) : ""))
                .font(.caption)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var inline: some View {
        Label {
            Text(verbatim: "\(minutes)/\(goal) " + tr("min", "Min.") + (streak > 0 ? " · \(streak)" : ""))
        } icon: {
            Image(systemName: streak > 0 ? "flame.fill" : "leaf.fill")
        }
    }
}
#endif
