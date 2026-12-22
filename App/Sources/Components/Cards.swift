import SwiftUI
import MariaCore

/// Compact list row.
struct PracticeRow: View {
    let practice: Practice

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                PracticeArt(seed: practice.artSeed, palette: practice.palette, motif: practice.artMotif)
                Image(systemName: practice.symbol)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.35), radius: 3)
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(practice.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Tone.textPrimary)
                        .lineLimit(2)
                    if practice.isPinned {
                        Image(systemName: "pin.fill").font(.caption2).foregroundStyle(Tone.textSecondary)
                    }
                    if practice.isFavorite {
                        Image(systemName: "heart.fill").font(.caption2).foregroundStyle(.pink)
                    }
                }
                HStack(spacing: 6) {
                    Text(practice.durationText)
                    Text("·")
                    Text(practice.kind.title)
                    if let planned = practice.plannedAt {
                        Text("·")
                        // Overdue keeps its calendar symbol and the relative date – the colour only adds to it.
                        Label(planned.formatted(.relative(presentation: .named)), systemImage: "calendar")
                            .labelStyle(.titleAndIcon)
                            .foregroundStyle(practice.isOverdue ? Tone.warningText : Tone.textSecondary)
                    }
                }
                .font(.caption)
                .foregroundStyle(Tone.textSecondary)
                .lineLimit(1)
            }
            Spacer(minLength: 0)
            if practice.priority > 0 {
                PriorityDots(priority: practice.priority, color: practice.palette.tint)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct PriorityDots: View {
    let priority: Int
    var color: Color = .accentColor

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .fill(color.opacity(i < priority ? 0.95 : 0.25))
                    .frame(width: 5, height: 5)
            }
        }
        .accessibilityLabel("Priority \(priority) of 3")
    }
}

/// A filter chip. On a page it is a calm capsule: on = the action colour (with a check mark when it has no symbol of
/// its own), off = the subtle surface; VoiceOver hears "selected" – the state never rests on colour alone.
/// `vivid: true` keeps the glass chip tinted with `tint` for the colour worlds of the run screens.
struct FilterChip: View {
    let title: String
    var symbol: String?
    var isOn: Bool
    /// Used by `vivid` chips only; calm chips take their colours from the tokens.
    var tint: Color = .accentColor
    /// Run screens (vivid colour worlds): the glass chip tinted with `tint`.
    var vivid = false
    let action: () -> Void

    var body: some View {
        if vivid {
            Button(action: action) {
                label
                    .foregroundStyle(isOn ? Color.white : Color.primary)
            }
            .buttonStyle(.plain)
            .glassEffect(isOn ? .regular.tint(tint).interactive() : .regular.interactive(), in: .capsule)
            .accessibilityAddTraits(isOn ? .isSelected : [])
        } else {
            Button(action: action) {
                label
                    .foregroundStyle(isOn ? Tone.actionForeground : Tone.onSubtle)
                    .background(Capsule().fill(isOn ? Tone.actionFill : Tone.subtleSurface))
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .animation(Pace.fastUI, value: isOn)
            .accessibilityAddTraits(isOn ? .isSelected : [])
        }
    }

    private var label: some View {
        HStack(spacing: 6) {
            if let symbol {
                Image(systemName: symbol)
            } else if isOn && !vivid {
                Image(systemName: "checkmark").font(.caption.weight(.bold))
            }
            Text(title)
        }
        .font(.subheadline.weight(isOn ? .semibold : .regular))
        .padding(.horizontal, 14)
        .padding(.vertical, Gap.xs)
        .frame(minHeight: 44)
    }
}

struct MoodPicker: View {
    @Binding var mood: Int
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 6 : 10) {
            ForEach(Mood.allCases) { m in
                Button {
                    mood = mood == m.rawValue ? 0 : m.rawValue
                    Haptics.play(.selection)
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: m.symbol)
                            .font(compact ? .body : .title2)
                            .symbolVariant(mood == m.rawValue ? .fill : .none)
                            .frame(width: compact ? 34 : 48, height: compact ? 34 : 48)
                            .background(Circle().fill(m.color.opacity(mood == m.rawValue ? 0.35 : 0.1)))
                        if !compact {
                            Text(m.title).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .foregroundStyle(mood == m.rawValue ? m.color : .secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(m.title)
                .accessibilityAddTraits(mood == m.rawValue ? .isSelected : [])
            }
        }
    }
}

/// Proportional coloured bar of a practice's segments.
struct TimelineBar: View {
    let segments: [Segment]
    var palette: Palette
    var currentIndex: Int? = nil
    var progress: Double? = nil
    var height: CGFloat = 8
    var onTap: ((Int) -> Void)? = nil

    var body: some View {
        GeometryReader { geo in
            let total = max(1, segments.reduce(0) { $0 + $1.duration })
            let spacing: CGFloat = 3
            let available = max(0, geo.size.width - spacing * CGFloat(max(0, segments.count - 1)))
            HStack(spacing: spacing) {
                ForEach(Array(segments.enumerated()), id: \.element.id) { index, segment in
                    let width = max(4, available * CGFloat(segment.duration / total))
                    Capsule()
                        .fill(color(for: segment, index: index))
                        .frame(width: width, height: height)
                        .overlay(alignment: .leading) {
                            if index == currentIndex, let progress {
                                Capsule().fill(.white.opacity(0.9))
                                    .frame(width: width * CGFloat(progress), height: height)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { onTap?(index) }
                        .accessibilityLabel("\(segment.title), \(TimeCode.short(segment.duration))")
                }
            }
        }
        .frame(height: height)
    }

    private func color(for segment: Segment, index: Int) -> Color {
        let base: Color
        switch segment.kind {
        case .activity: base = Color(hex: 0xC8743A)
        case .breathe: base = palette.colors[2]
        case .rest, .timer: base = palette.colors[1].opacity(0.7)
        default: base = palette.colors[1]
        }
        if let currentIndex, index < currentIndex { return base.opacity(0.45) }
        if let currentIndex, index == currentIndex { return base.opacity(0.6) }
        return base
    }
}

/// Nothing here yet, without the figure (for screens whose buddy is already elsewhere, or that need no buddy): a calm
/// card with a symbol, a plain title, one sentence and one action. Screens with a buddy moment use `BuddyEmptyState`.
struct EmptyHint: View {
    let symbol: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    var actionTitle: LocalizedStringKey?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: Gap.s) {
            Image(systemName: symbol)
                .font(.title2.weight(.semibold))
                .foregroundStyle(Tone.accentText)
                .frame(width: 48, height: 48)
                .background(Circle().fill(Tone.subtleSurface))
                .accessibilityHidden(true)
            VStack(spacing: Gap.xxs) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Tone.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(message)
                    .font(.callout)
                    .foregroundStyle(Tone.textSecondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                }
                .buttonStyle(.primaryAction)
                .padding(.top, Gap.xxs)
            }
        }
        .frame(maxWidth: .infinity)
        .surfaceCard()
    }
}
