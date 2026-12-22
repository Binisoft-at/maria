import SwiftUI
import MariaCore

/// The steps of a running routine: the finished ones (tap to go back – their time comes along), the current one,
/// and the ones still ahead in an order you can change by dragging – for this run, and if you like for next time.
struct RoutineOverviewSheet: View {
    let model: RoutineRunModel
    @Environment(\.dismiss) private var dismiss
    @State private var keepOrder = false
    #if os(iOS)
    @State private var editMode: EditMode = .active
    #endif

    var body: some View {
        NavigationStack {
            List {
                let finished = model.steps.indices.filter { $0 != model.index && model.result(at: $0) != nil }
                if !finished.isEmpty {
                    Section {
                        ForEach(finished, id: \.self) { i in
                            finishedRow(i)
                        }
                    } header: {
                        Text(verbatim: tr("Done", "Erledigt"))
                    } footer: {
                        Text(verbatim: tr("Go back to a step to continue it or do it again – its time comes along.",
                                          "Geh zu einem Schritt zurück, um ihn fortzusetzen oder neu zu machen – seine Zeit kommt mit."))
                    }
                }
                if let current = model.currentStep {
                    Section {
                        row(current, detail: Self.stateText(model), tint: true)
                    } header: {
                        Text(verbatim: tr("Now", "Jetzt"))
                    }
                }
                let upcoming = model.upcomingSteps
                if !upcoming.isEmpty {
                    Section {
                        ForEach(upcoming, id: \.id) { step in
                            row(step, detail: Self.plan(step), tint: false)
                                .contextMenu {
                                    if upcoming.first?.id != step.id {
                                        Button { model.doNext(step.id) } label: {
                                            Label { Text(verbatim: tr("Do next", "Als Nächstes")) } icon: { Image(systemName: "arrow.up.to.line") }
                                        }
                                    }
                                }
                        }
                        .onMove { source, destination in
                            model.moveUpcoming(from: source, to: destination)
                        }
                    } header: {
                        Text(verbatim: tr("Up next", "Als Nächstes"))
                    } footer: {
                        Text(verbatim: tr("Drag to change the order of the steps still ahead.", "Zieh, um die Reihenfolge der kommenden Schritte zu ändern."))
                    }
                }
                if model.orderChanged {
                    Section {
                        Toggle(isOn: $keepOrder) {
                            Label { Text(verbatim: tr("Use this order next time", "Diese Reihenfolge auch nächstes Mal")) } icon: {
                                Image(systemName: "arrow.up.arrow.down")
                            }
                        }
                    }
                }
            }
            #if os(iOS)
            .environment(\.editMode, $editMode)
            #endif
            .navigationTitle(Text(verbatim: tr("Steps", "Schritte")))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Text(verbatim: tr("Done", "Fertig")) }
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.primary)
        #if os(iOS)
        .presentationDetents([.medium, .large])
        .presentationBackground(.regularMaterial)
        #else
        .frame(minWidth: 420, minHeight: 460)
        #endif
        .onDisappear {
            if keepOrder && model.orderChanged { model.saveOrderForNextTime() }
        }
    }

    private func finishedRow(_ i: Int) -> some View {
        let step = model.steps[i]
        let result = model.result(at: i)
        let detail: String
        if let result {
            detail = result.isDone ? tr("Done · \(TimeCode.clock(result.seconds))", "Erledigt · \(TimeCode.clock(result.seconds))")
                : tr("Skipped", "Übersprungen")
        } else {
            detail = tr("Left half-way", "Halb gemacht")
        }
        return HStack(spacing: 12) {
            row(step, detail: detail, tint: result?.isDone == true)
            Button {
                dismiss()
                model.jump(to: i)
            } label: {
                Label { Text(verbatim: tr("Go back", "Zurück")) } icon: { Image(systemName: "arrow.uturn.backward") }
                    .font(.footnote.weight(.semibold))
            }
            .buttonStyle(.borderless)
            .disabled(!model.canJump(to: i))
        }
    }

    private func row(_ step: RoutineStep, detail: String, tint: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: step.symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(tint ? AnyShapeStyle(step.vividPalette.ribbon) : AnyShapeStyle(Color.secondary))
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: step.displayTitle)
                    .font(.body.weight(.medium))
                if !detail.isEmpty {
                    Text(verbatim: detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    /// What the current step is doing.
    static func stateText(_ model: RoutineRunModel) -> String {
        switch model.stepState {
        case .ready: return model.resumePoint != nil ? tr("Waiting to continue", "Wartet aufs Fortsetzen") : tr("Ready", "Bereit")
        case .countdown: return tr("Starting", "Startet")
        case .running: return model.isPaused ? tr("Paused", "Pausiert") : tr("Running · \(TimeCode.clock(model.stepElapsed))", "Läuft · \(TimeCode.clock(model.stepElapsed))")
        case .done: return tr("Done", "Erledigt")
        }
    }

    /// "2 min", "3 rounds" – how long a step ahead takes.
    static func plan(_ step: RoutineStep) -> String {
        switch step.kind {
        case .breathing:
            return tr("\(step.breathing.rounds) rounds", "\(step.breathing.rounds) Runden")
        case .check:
            return ""
        default:
            let seconds = step.estimatedSeconds
            return seconds >= 1 ? TimeCode.short(seconds) : ""
        }
    }
}
