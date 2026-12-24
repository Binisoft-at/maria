import SwiftUI
import SwiftData
import Charts
import MariaCore
import BinisoftKit

/// One side in detail: the number, how much data it rests on, the last 28 days, every part with its weight – and
/// an honest line about what it is (an estimate from what you record, not a diagnosis).
struct MindScoreView: View {
    let side: MindSide
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private struct Point: Identifiable {
        let date: Date
        let value: Int
        var id: Date { date }
    }

    var body: some View {
        let store = MindStore.shared
        let score = store.today?[side]
        let trend = MindScoreEngine.trend(store.history, side: side)
        ScrollView {
            VStack(alignment: .leading, spacing: Gap.xxl) {
                header(score, trend: trend)
                chartCard(store.history)
                components(score)
                footer
            }
            .padding(.horizontal, Gap.page)
            .padding(.top, 6)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .scrollRevealedTitle(side.title)
        .pageBackground()
        .navigationTitle(Text(verbatim: side.title))
        .inlineNavigationTitle()
        .task {
            MindStore.shared.load()
            if MindStore.shared.lastRefresh == nil { await MindStore.shared.refresh(context: context) }
        }
    }

    // MARK: Header

    private func header(_ score: MindScore?, trend: Int?) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Gap.m))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Gap.l))
        return VStack(alignment: .leading, spacing: Gap.m) {
            Text(verbatim: side.subtitle)
                .font(.subheadline)
                .foregroundStyle(Tone.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            layout {
                MindScoreRing(side: side, value: score?.value, trend: trend, diameter: 132, showsCaption: false)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Gap.xxs) {
                    Text(verbatim: side.title)
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(Tone.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    if let value = score?.value {
                        Text(verbatim: tr("\(value) of 100", "\(value) von 100"))
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Tone.textPrimary)
                        if let trend {
                            Label { Text(verbatim: MindUI.trendSentence(trend)) } icon: { Image(systemName: MindUI.trendSymbol(trend)) }
                                .font(.subheadline)
                                .foregroundStyle(Tone.textSecondary)
                        }
                    } else {
                        Text(verbatim: MindUI.notEnoughData)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Tone.textSecondary)
                    }
                    if let score {
                        Text(verbatim: MindUI.coverageText(score))
                            .font(.footnote)
                            .foregroundStyle(Tone.textSecondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if let score, score.value == nil, let hint = score.missingHint?.trimmed, !hint.isEmpty {
                Label { Text(verbatim: hint).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "lightbulb") }
                    .font(.callout)
                    .foregroundStyle(Tone.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .surfaceCard(padding: Gap.m)
            }
        }
        .redacted(reason: MindStore.shared.today == nil ? .placeholder : [])
    }

    // MARK: Chart

    private func chartCard(_ history: [MindScoreReport]) -> some View {
        let points: [Point] = history.compactMap { report in
            guard let value = report[side].value, let date = MindUI.date(fromDay: report.day) else { return nil }
            return Point(date: date, value: value)
        }
        let tint = MindUI.tint(side)
        return VStack(alignment: .leading, spacing: Gap.s) {
            Text(verbatim: tr("Last 28 days", "Letzte 28 Tage"))
                .font(.headline)
                .foregroundStyle(Tone.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if points.count >= 2 {
                Chart(points) { point in
                    LineMark(x: .value("Day", point.date, unit: .day), y: .value("Value", point.value))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(tint)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    PointMark(x: .value("Day", point.date, unit: .day), y: .value("Value", point.value))
                        .foregroundStyle(tint)
                        .symbolSize(20)
                }
                .chartYScale(domain: 0...100)
                .chartYAxis {
                    AxisMarks(values: [0, 50, 100])
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                    }
                }
                .frame(minHeight: 170)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: summary(points)))
            } else {
                Text(verbatim: tr("The curve appears once there are values on a few days.",
                                  "Die Kurve erscheint, sobald es an ein paar Tagen Werte gibt."))
                    .font(.callout)
                    .foregroundStyle(Tone.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard()
    }

    private func summary(_ points: [Point]) -> String {
        let values = points.map(\.value)
        guard let low = values.min(), let high = values.max(), let last = values.last else { return "" }
        return tr("Last 28 days: between \(low) and \(high), most recently \(last).",
                  "Letzte 28 Tage: zwischen \(low) und \(high), zuletzt \(last).")
    }

    // MARK: Components

    @ViewBuilder
    private func components(_ score: MindScore?) -> some View {
        if let score, !score.components.isEmpty {
            VStack(alignment: .leading, spacing: Gap.s) {
                SectionHeader(title: tr("What goes into it", "Was hineinzählt"), subtitle: MindUI.coverageText(score))
                VStack(spacing: 0) {
                    ForEach(score.components) { component in
                        componentRow(component)
                        if component.id != score.components.last?.id {
                            Divider()
                        }
                    }
                }
                .padding(.horizontal, Gap.m)
                .surfaceCard(padding: 0)
            }
        }
    }

    private func componentRow(_ component: MindComponent) -> some View {
        VStack(alignment: .leading, spacing: Gap.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Gap.xs) {
                Text(verbatim: component.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Tone.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Gap.xs)
                Text(verbatim: component.value.map { "\($0)" } ?? tr("no data", "keine Daten"))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(component.value == nil ? Tone.textSecondary : Tone.textPrimary)
            }
            MindValueBar(value: component.value, tint: MindUI.tint(side))
            if !component.detail.trimmed.isEmpty {
                Text(verbatim: component.detail)
                    .font(.footnote)
                    .foregroundStyle(Tone.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(verbatim: MindUI.weightText(component.weight))
                .font(.caption)
                .foregroundStyle(Tone.textSecondary)
        }
        .padding(.vertical, Gap.s)
        .accessibilityElement(children: .combine)
    }

    // MARK: Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: Gap.m) {
            VStack(alignment: .leading, spacing: Gap.xs) {
                Text(verbatim: tr("An estimate from what you record in Maria – not a diagnosis.",
                                  "Ein Schätzwert aus dem, was du in Maria festhältst – keine Diagnose."))
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Tone.textPrimary)
                Text(verbatim: tr("Maria looks at the last seven days. Where something is missing, the other areas count more; with too little data there is no number at all, never a zero. Health values like your heart rate don’t count.",
                                  "Maria schaut auf die letzten sieben Tage. Fehlt etwas, zählen die anderen Bereiche mehr. Bei zu wenig Daten gibt es keine Zahl – nie eine Null. Health-Werte wie die Herzfrequenz zählen nicht mit."))
                    .font(.footnote)
                    .foregroundStyle(Tone.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Button { app.openCoach() } label: {
                Label { Text(verbatim: tr("Talk with Maria about it", "Mit Maria darüber reden")) } icon: { Image(systemName: "bubble.left.and.bubble.right") }
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.primaryAction)
        }
    }
}
