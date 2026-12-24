import SwiftUI
import MariaCore
import BinisoftKit

/// "What Claude gets": the readable part of every chat request since the app started – the person's messages with
/// their context lines and the answers of Maria's tools. Never the key, never headers, never the fixed instructions.
/// Kept in memory only.
struct SentLogView: View {
    private var log: CoachSentLog { CoachSentLog.shared }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Gap.m) {
                VStack(alignment: .leading, spacing: Gap.xs) {
                    Text(verbatim: tr("Sent since the app started", "Seit dem App-Start gesendet"))
                        .eyebrowStyle()
                        .foregroundStyle(Tone.accentText)
                    Text(verbatim: tr("Exactly what went to Anthropic with each message: your text with the context lines and what Maria's tools answered. Maria's fixed instructions are the same every time and aren't listed. Kept only until you quit the app.",
                                      "Genau das ging mit jeder Nachricht an Anthropic: dein Text mit den Kontextzeilen und was Marias Werkzeuge geantwortet haben. Marias feste Anweisungen sind jedes Mal gleich und stehen nicht hier. Nur bis du die App beendest."))
                        .font(.callout)
                        .foregroundStyle(Tone.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if log.isEmpty {
                    empty
                } else {
                    Button {
                        Clipboard.copy(log.plainText)
                        Haptics.play(.light)
                    } label: {
                        Label(tr("Copy everything", "Alles kopieren"), systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.secondaryAction)

                    ForEach(log.entries.reversed()) { entry in
                        SentLogEntryCard(entry: entry)
                    }
                }
            }
            .frame(maxWidth: 760, alignment: .leading)
            .padding(.horizontal, Gap.page)
            .padding(.vertical, Gap.m)
            .frame(maxWidth: .infinity)
        }
        .pageBackground()
        .navigationTitle(Text(verbatim: tr("What Claude gets", "Was Claude bekommt")))
        .inlineNavigationTitle()
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: Gap.xs) {
            Image(systemName: "tray")
                .font(.title2)
                .foregroundStyle(Tone.textSecondary)
                .accessibilityHidden(true)
            Text(verbatim: tr("Nothing sent yet", "Noch nichts gesendet"))
                .font(.headline)
                .foregroundStyle(Tone.textPrimary)
            Text(verbatim: tr("Once you write to Maria, you see here what went out.",
                              "Sobald du Maria schreibst, siehst du hier, was rausgegangen ist."))
                .font(.callout)
                .foregroundStyle(Tone.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(padding: Gap.m)
    }
}

private struct SentLogEntryCard: View {
    let entry: SentLogEntry

    var body: some View {
        VStack(alignment: .leading, spacing: Gap.s) {
            Text(verbatim: entry.date.formatted(date: .abbreviated, time: .standard))
                .font(.caption.weight(.semibold))
                .foregroundStyle(Tone.textSecondary)
            ForEach(Array(entry.parts.enumerated()), id: \.offset) { _, part in
                VStack(alignment: .leading, spacing: Gap.xxs) {
                    if let label = CoachSentLog.label(for: part) {
                        Text(verbatim: label)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(part.isError ? Tone.warningText : Tone.accentText)
                    }
                    Text(verbatim: part.text)
                        .font(.footnote.monospaced())
                        .foregroundStyle(Tone.textPrimary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(padding: Gap.m)
        .contextMenu {
            Button {
                Clipboard.copy(entry.parts.map(\.text).joined(separator: "\n\n"))
            } label: {
                Label(tr("Copy", "Kopieren"), systemImage: "doc.on.doc")
            }
        }
    }
}
