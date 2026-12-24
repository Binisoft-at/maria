import SwiftUI
import SwiftData
import MariaCore
import BinisoftKit

/// The weekly check (a sheet): eight statements about the last seven days, Mind first, then Soul, each on a five-step
/// scale – any of them can be skipped. After saving, the new Mind and Soul values.
struct MindWeeklyCheckView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var answers: [MindWeeklyItem: Int] = [:]
    @State private var isSaving = false
    @State private var isSaved = false
    @State private var confirmDiscard = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Gap.xxl) {
                    if isSaved {
                        result
                    } else {
                        intro
                        ForEach(MindSide.allCases) { side in
                            section(side)
                        }
                    }
                }
                .padding(.horizontal, Gap.page)
                .padding(.top, Gap.xs)
                .padding(.bottom, Gap.xl)
            }
            .scrollIndicators(.hidden)
            .pageBackground()
            .safeAreaInset(edge: .bottom) {
                if !isSaved { saveBar }
            }
            .navigationTitle(Text(verbatim: tr("Weekly check", "Wochen-Check")))
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if !isSaved {
                        Button {
                            if answers.isEmpty { dismiss() } else { confirmDiscard = true }
                        } label: {
                            Text(verbatim: tr("Cancel", "Abbrechen"))
                        }
                    }
                }
            }
            .confirmationDialog(Text(verbatim: tr("Discard your answers?", "Deine Antworten verwerfen?")),
                                isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button(role: .destructive) { dismiss() } label: {
                    Text(verbatim: tr("Discard", "Verwerfen"))
                }
                Button(role: .cancel) {} label: {
                    Text(verbatim: tr("Keep going", "Weitermachen"))
                }
            }
        }
        .interactiveDismissDisabled(!isSaved && !answers.isEmpty)
    }

    // MARK: Questions

    private var intro: some View {
        VStack(alignment: .leading, spacing: Gap.xs) {
            Text(verbatim: tr("How was your week?", "Wie war deine Woche?"))
                .font(.title.weight(.bold))
                .foregroundStyle(Tone.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: tr("Eight short statements about the last seven days. Skip what doesn’t fit – tap an answer again to clear it.",
                              "Acht kurze Aussagen über die letzten sieben Tage. Überspring, was nicht passt – tipp eine Antwort noch einmal an, um sie zu löschen."))
                .font(.body)
                .foregroundStyle(Tone.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func section(_ side: MindSide) -> some View {
        VStack(alignment: .leading, spacing: Gap.s) {
            SectionHeader(title: side.title, subtitle: side.subtitle)
            ForEach(MindWeeklyItem.allCases.filter { $0.side == side }) { item in
                VStack(alignment: .leading, spacing: Gap.s) {
                    Text(verbatim: item.statement)
                        .font(.headline)
                        .foregroundStyle(Tone.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    MindScalePicker(value: binding(item), labels: MindWeeklyItem.scaleLabels)
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel(Text(verbatim: item.statement))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .surfaceCard()
            }
        }
    }

    private func binding(_ item: MindWeeklyItem) -> Binding<Int> {
        Binding(get: { answers[item] ?? 0 }, set: { answers[item] = $0 == 0 ? nil : $0 })
    }

    private var saveBar: some View {
        VStack(spacing: Gap.xs) {
            Text(verbatim: tr("\(answers.count) of \(MindWeeklyItem.allCases.count) answered",
                              "\(answers.count) von \(MindWeeklyItem.allCases.count) beantwortet"))
                .font(.footnote)
                .foregroundStyle(Tone.textSecondary)
            Button { save() } label: {
                Group {
                    if isSaving {
                        ProgressView()
                    } else {
                        Text(verbatim: tr("Save", "Speichern"))
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.primaryAction)
            .disabled(answers.isEmpty || isSaving)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, Gap.page)
        .padding(.top, Gap.s)
        .padding(.bottom, Gap.xs)
        .background(Tone.background.ignoresSafeArea(edges: .bottom))
    }

    // MARK: Result

    private var result: some View {
        let store = MindStore.shared
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .center, spacing: Gap.l))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Gap.m))
        return VStack(alignment: .leading, spacing: Gap.xl) {
            CompletionNote(title: tr("Weekly check saved", "Wochen-Check gespeichert"),
                           message: tr("Your answers now count towards Mind and Soul.", "Deine Antworten zählen jetzt für Mind und Soul."))
                .surfaceCard()
            VStack(alignment: .leading, spacing: Gap.m) {
                layout {
                    ForEach(MindSide.allCases) { side in
                        MindScoreRing(side: side, value: store.today?[side].value,
                                      trend: MindScoreEngine.trend(store.history, side: side))
                            .frame(maxWidth: .infinity)
                    }
                }
                ForEach(MindUI.missingHints(store.today), id: \.self) { hint in
                    Text(verbatim: hint)
                        .font(.footnote)
                        .foregroundStyle(Tone.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(verbatim: MindUI.estimateNote)
                    .font(.caption)
                    .foregroundStyle(Tone.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .surfaceCard()
            Button { dismiss() } label: {
                Text(verbatim: tr("Done", "Fertig"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.primaryAction)
            .keyboardShortcut(.defaultAction)
        }
    }

    private func save() {
        guard !isSaving, !answers.isEmpty else { return }
        isSaving = true
        let now = Date()
        var values: [String: Int] = [:]
        for (item, value) in answers where (1...5).contains(value) {
            values[item.rawValue] = value
        }
        MindStore.shared.saveWeekly(MindWeeklyCheck(date: now, day: MindDays.day(now), answers: values))
        Haptics.play(.success)
        Task { @MainActor in
            await MindStore.shared.refresh(context: context)
            withAnimation(Pace.ui) {
                isSaving = false
                isSaved = true
            }
        }
    }
}
