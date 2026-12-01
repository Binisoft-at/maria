import SwiftUI
import MariaCore

/// Large gradient card used in carousels and grids.
struct PracticeCard: View {
    let practice: Practice
    var height: CGFloat = 170
    var showsPlay = true
    var onPlay: (() -> Void)?

    var body: some View {
        let palette = practice.palette
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(palette.gradient)
            Image(systemName: practice.symbol)
                .font(.system(size: height * 0.42, weight: .ultraLight))
                .foregroundStyle(palette.ink.opacity(0.22))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(14)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(practice.kind.title.uppercased())
                        .font(.caption2.weight(.semibold))
                        .tracking(1.2)
                    if practice.priority > 0 {
                        PriorityDots(priority: practice.priority, color: palette.ink)
                    }
                    if practice.isFavorite {
                        Image(systemName: "heart.fill").font(.caption2)
                    }
                }
                .foregroundStyle(palette.secondaryInk)
                Text(practice.title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(palette.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(practice.subtitle.isEmpty ? practice.durationText : practice.subtitle)
                    .font(.footnote)
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            if showsPlay, let onPlay {
                Button(action: onPlay) {
                    Image(systemName: "play.fill")
                        .font(.headline)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .frame(maxWidth: .infinity, alignment: .bottomTrailing)
                .padding(14)
                .accessibilityLabel("Play \(practice.title)")
            }
        }
        .frame(height: height)
        .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: palette.middle.opacity(0.25), radius: 14, y: 8)
    }
}

/// Compact list row.
struct PracticeRow: View {
    let practice: Practice

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(practice.palette.gradient)
                Image(systemName: practice.symbol)
                    .font(.title3)
                    .foregroundStyle(practice.palette.ink)
            }
            .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(practice.title)
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                    if practice.isPinned {
                        Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.secondary)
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
                        Label(planned.formatted(.relative(presentation: .named)), systemImage: "calendar")
                            .labelStyle(.titleAndIcon)
                            .foregroundStyle(practice.isOverdue ? Color.orange : Color.secondary)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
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

/// Section header with optional trailing action.
struct SectionHeader: View {
    let title: String
    var subtitle: String?
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.weight(.bold))
                if let subtitle {
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.subheadline.weight(.semibold))
            }
        }
    }
}

/// Glass capsule chip for filters.
struct FilterChip: View {
    let title: String
    var symbol: String?
    var isOn: Bool
    var tint: Color = .accentColor
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.subheadline.weight(isOn ? .semibold : .regular))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .foregroundStyle(isOn ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
        .glassEffect(isOn ? .regular.tint(tint).interactive() : .regular.interactive(), in: .capsule)
        .accessibilityAddTraits(isOn ? .isSelected : [])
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

struct EmptyHint: View {
    let symbol: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(message)
        } actions: {
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.glassProminent)
            }
        }
    }
}
