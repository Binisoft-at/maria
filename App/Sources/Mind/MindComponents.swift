import SwiftUI
import MariaCore

// Small pieces the Mind screens share: texts and formats, the score ring, sharing labels, the entry row, the 1…5
// scale and the writing field. (No BinisoftKit import in this file, so `Clipboard` is always Maria's own.)

/// Texts, formats and checks of the Mind screens.
enum MindUI {
    /// The colour of a side's marks (rings, chart lines, bars) – never used for text.
    static func tint(_ side: MindSide) -> Color {
        switch side {
        case .mind: return Tone.brand
        case .soul: return Color.teal
        }
    }

    static var notEnoughData: String { tr("Not enough data yet", "Noch zu wenig Daten") }

    static var estimateNote: String { tr("An estimate, not a diagnosis.", "Ein Schätzwert, keine Diagnose.") }

    // MARK: Trend

    /// "+4", "−3", "±0".
    static func signed(_ trend: Int) -> String {
        if trend > 0 { return "+\(trend)" }
        if trend < 0 { return "−\(-trend)" }
        return "±0"
    }

    static func trendSymbol(_ trend: Int) -> String {
        if trend > 0 { return "arrow.up.right" }
        if trend < 0 { return "arrow.down.right" }
        return "arrow.right"
    }

    /// "4 more than last week".
    static func trendSentence(_ trend: Int) -> String {
        if trend > 0 { return tr("\(trend) more than last week", "\(trend) mehr als letzte Woche") }
        if trend < 0 { return tr("\(-trend) less than last week", "\(-trend) weniger als letzte Woche") }
        return tr("the same as last week", "gleich wie letzte Woche")
    }

    /// VoiceOver: "Mind 62 of 100, 4 more than last week" or "Mind, not enough data yet".
    static func scoreLabel(side: MindSide, value: Int?, trend: Int?) -> String {
        guard let value else { return tr("\(side.title), not enough data yet", "\(side.title), noch zu wenig Daten") }
        var text = tr("\(side.title) \(value) of 100", "\(side.title) \(value) von 100")
        if let trend { text += ", " + trendSentence(trend) }
        return text
    }

    // MARK: Score parts

    /// "Based on 5 of 7 areas".
    static func coverageText(_ score: MindScore) -> String {
        let total = score.components.count
        let withData = score.components.filter { $0.value != nil }.count
        guard total > 0 else { return tr("No areas with data yet", "Noch keine Bereiche mit Daten") }
        return tr("Based on \(withData) of \(total) areas", "Basiert auf \(withData) von \(total) Bereichen")
    }

    /// "counts 25 %".
    static func weightText(_ weight: Double) -> String {
        let percent = Int((max(0, weight) * 100).rounded())
        return tr("counts \(percent) %", "zählt \(percent) %")
    }

    /// The hints of the sides without a number, without repeats.
    static func missingHints(_ report: MindScoreReport?) -> [String] {
        guard let report else { return [] }
        var hints: [String] = []
        for side in MindSide.allCases where report[side].value == nil {
            if let hint = report[side].missingHint?.trimmed, !hint.isEmpty, !hints.contains(hint) { hints.append(hint) }
        }
        return hints
    }

    // MARK: Dates

    /// "yyyy-MM-dd" → local midnight of that day.
    static func date(fromDay day: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    private static var locale: Locale { AppLanguage.current.locale }

    /// "Monday, 3 December".
    static func dayTitle(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale))
    }

    /// "Mon, 3 Dec".
    static func shortDate(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale))
    }

    /// "December 2026".
    static func monthTitle(_ date: Date) -> String {
        date.formatted(.dateTime.month(.wide).year().locale(locale))
    }

    static func time(_ date: Date) -> String {
        date.formatted(.dateTime.hour().minute().locale(locale))
    }

    // MARK: Journal

    /// The five steps of "How meaningful did the day feel?".
    static var meaningLabels: [String] {
        [tr("Hardly", "Kaum"), tr("A little", "Wenig"), tr("Partly", "Teils"), tr("Quite", "Ziemlich"), tr("Very", "Sehr")]
    }

    /// The title above a part: its question, or "Free writing".
    static func heading(of part: MindJournalPart) -> String {
        if let id = part.promptID, let question = MindPrompts.question(for: id) { return question }
        let heading = MindJournalBook.heading(of: part).trimmed
        return heading.isEmpty ? tr("Free writing", "Freies Schreiben") : heading
    }

    enum EntrySharing {
        case allPrivate, allShared, mixed
    }

    /// Who may read an entry's parts with text (undecided counts as private).
    static func sharing(of entry: MindJournalEntry) -> EntrySharing {
        let written = entry.parts.filter { !$0.text.trimmed.isEmpty }
        let shared = written.filter(\.isShared).count
        if shared == 0 { return .allPrivate }
        return shared == written.count ? .allShared : .mixed
    }

    /// Safety words in what was written: the most serious notice (crisis before emergency), or softer signs of a hard
    /// time. Medication questions are a chat matter and don't show the help card in the journal.
    static func care(in texts: [String]) -> MindCare? {
        var emergency = false
        var soft = false
        for text in texts where !text.trimmed.isEmpty {
            switch SafetyCheck.notice(for: text) {
            case .crisis?: return MindCare(notice: .crisis)
            case .emergency?: emergency = true
            case .medication?, nil: break
            }
            if SafetyCheck.mayNeedCare(text) { soft = true }
        }
        if emergency { return MindCare(notice: .emergency) }
        return soft ? MindCare(notice: nil) : nil
    }

    static func copy(_ text: String) {
        Clipboard.copy(text)
    }
}

/// The help card should show (`notice` nil: softer signs, no fixed notice).
struct MindCare: Equatable {
    var notice: SafetyNotice?
}

// MARK: - Score ring

/// One side as a ring: the value inside (or "–"), the side's name and the change against last week below.
struct MindScoreRing: View {
    let side: MindSide
    let value: Int?
    var trend: Int?
    var diameter: CGFloat = 108
    var showsCaption = true

    var body: some View {
        let tint = MindUI.tint(side)
        let fraction = min(1, max(0, Double(value ?? 0) / 100))
        let lineWidth = max(6, diameter * 0.09)
        VStack(spacing: Gap.xs) {
            ZStack {
                Circle()
                    .stroke(tint.opacity(0.16), lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: value == nil ? 0 : fraction)
                    .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(Pace.ui, value: fraction)
                Text(verbatim: value.map { "\($0)" } ?? "–")
                    .timerFont(diameter * 0.3, weight: .semibold)
                    .foregroundStyle(value == nil ? Tone.textSecondary : Tone.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(lineWidth + 4)
                    .contentTransition(.numericText(value: Double(value ?? 0)))
            }
            .frame(width: diameter, height: diameter)
            if showsCaption {
                VStack(spacing: 2) {
                    Label { Text(verbatim: side.title) } icon: { Image(systemName: side.symbol) }
                        .font(.headline)
                        .foregroundStyle(Tone.textPrimary)
                    caption
                        .font(.caption)
                        .foregroundStyle(Tone.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: MindUI.scoreLabel(side: side, value: value, trend: trend)))
    }

    @ViewBuilder
    private var caption: some View {
        if value == nil {
            Text(verbatim: MindUI.notEnoughData)
        } else if let trend {
            Label {
                Text(verbatim: MindUI.signed(trend) + " " + tr("vs. last week", "zur Vorwoche"))
            } icon: {
                Image(systemName: MindUI.trendSymbol(trend))
            }
        } else {
            Text(verbatim: tr("No comparison yet", "Noch kein Vergleich"))
        }
    }
}

/// A 0…100 bar in the side's colour (empty when there is no value).
struct MindValueBar: View {
    let value: Int?
    let tint: Color

    var body: some View {
        let fraction = min(1, max(0, Double(value ?? 0) / 100))
        Capsule()
            .fill(tint.opacity(0.16))
            .frame(height: 6)
            .overlay(alignment: .leading) {
                GeometryReader { geometry in
                    Capsule()
                        .fill(tint)
                        .frame(width: value == nil ? 0 : max(6, geometry.size.width * fraction))
                }
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Sharing labels

/// "Private" with a lock or "Maria may read this" with an eye – the status is always in words, not only the symbol.
struct MindSharingLabel: View {
    let symbol: String
    let title: String

    init(entry: MindJournalEntry) {
        switch MindUI.sharing(of: entry) {
        case .allPrivate:
            symbol = "lock"
            title = tr("Private", "Privat")
        case .allShared:
            symbol = "eye"
            title = tr("Maria may read", "Maria darf lesen")
        case .mixed:
            symbol = "lock.open"
            title = tr("Partly shared", "Teils freigegeben")
        }
    }

    init(sharing: MindSharing) {
        switch sharing {
        case .shared:
            symbol = "eye"
            title = tr("Maria may read", "Maria darf lesen")
        case .keepPrivate:
            symbol = "lock"
            title = tr("Private", "Privat")
        case .undecided:
            symbol = "lock"
            title = tr("Private · not decided", "Privat · noch offen")
        }
    }

    var body: some View {
        Label { Text(verbatim: title) } icon: { Image(systemName: symbol) }
            .labelStyle(.titleAndIcon)
            .font(.caption.weight(.medium))
            .foregroundStyle(Tone.textSecondary)
    }
}

// MARK: - Entry row

/// One journal entry in a list: the day, who may read it, two lines of preview.
struct MindEntryRow: View {
    let entry: MindJournalEntry

    var body: some View {
        let preview = MindJournalBook.preview(of: entry, limit: 140).trimmed
        VStack(alignment: .leading, spacing: Gap.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: Gap.xs) {
                Text(verbatim: MindUI.shortDate(entry.createdAt))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Tone.textPrimary)
                Spacer(minLength: Gap.xs)
                MindSharingLabel(entry: entry)
            }
            Text(verbatim: preview.isEmpty ? fallbackPreview : preview)
                .font(.callout)
                .foregroundStyle(Tone.textSecondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var fallbackPreview: String {
        entry.parts.first { !$0.text.trimmed.isEmpty }.map { String($0.text.trimmed.prefix(140)) } ?? tr("No text", "Ohne Text")
    }
}

// MARK: - 1…5 scale

/// Five steps with their words at the ends (and the chosen one below). Tapping the chosen step again clears it, so
/// every answer can be skipped.
struct MindScalePicker: View {
    @Binding var value: Int
    /// Five labels for 1…5.
    let labels: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: Gap.xs) {
            HStack(spacing: Gap.xs) {
                ForEach(0..<labels.count, id: \.self) { index in
                    step(index + 1, label: labels[index])
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: Gap.xs) {
                Text(verbatim: labels.first ?? "")
                Spacer(minLength: Gap.xs)
                if value > 0, value <= labels.count {
                    Text(verbatim: labels[value - 1])
                        .fontWeight(.semibold)
                        .foregroundStyle(Tone.accentText)
                    Spacer(minLength: Gap.xs)
                }
                Text(verbatim: labels.last ?? "")
            }
            .font(.caption)
            .foregroundStyle(Tone.textSecondary)
            .accessibilityHidden(true)
        }
    }

    private func step(_ step: Int, label: String) -> some View {
        let isOn = value == step
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button {
            value = isOn ? 0 : step
            Haptics.play(.selection)
        } label: {
            Text(verbatim: "\(step)")
                .font(.body.weight(.semibold).monospacedDigit())
                .foregroundStyle(isOn ? Tone.actionForeground : Tone.onSubtle)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(shape.fill(isOn ? Tone.actionFill : Tone.subtleSurface))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(step), \(label)"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Writing field

/// A text area that grows with what you write. iPhone: a vertical text field (Return makes a new line); Mac: a text
/// editor, because Return would end a text field there.
struct MindTextArea: View {
    @Binding var text: String
    let placeholder: String
    var minLines = 5

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Corner.small, style: .continuous)
        #if os(iOS)
        TextField(placeholder, text: $text, axis: .vertical)
            .lineLimit(minLines...)
            .font(.body)
            .padding(Gap.s)
            .background(shape.fill(Tone.surfaceRaised))
        #else
        TextEditor(text: $text)
            .font(.body)
            .frame(minHeight: CGFloat(minLines) * 22)
            .scrollContentBackground(.hidden)
            .padding(Gap.xs)
            .background(shape.fill(Tone.surfaceRaised))
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(verbatim: placeholder)
                        .font(.body)
                        .foregroundStyle(Tone.textSecondary)
                        .padding(.horizontal, Gap.xs + 5)
                        .padding(.vertical, Gap.xs)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityLabel(Text(verbatim: placeholder))
        #endif
    }
}
