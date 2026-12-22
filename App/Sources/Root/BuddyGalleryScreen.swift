#if DEBUG
import SwiftUI
import MariaCore

/// Debug only: every piece of the buddy design v1.0 on the calm page background – the figure in each pose and size,
/// the components in each presence, the colour tokens – so the screenshot pipeline can check light and dark
/// (`-MariaScreenshot buddy-gallery`, `buddy-components`, `buddy-tokens`). Never part of TestFlight builds.
struct BuddyGalleryScreen: View {
    /// "buddy-gallery" (figure and avatar), "buddy-components" (cards and buttons) or "buddy-tokens" (colours, states).
    let pageName: String
    @Environment(\.dismiss) private var dismiss
    @State private var nods = 0

    init(pageName: String) {
        self.pageName = pageName
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Gap.xl) {
                    switch pageName {
                    case "buddy-components": componentsPage
                    case "buddy-tokens": tokensPage
                    default: figurePage
                    }
                }
                .padding(.horizontal, Gap.page)
                .padding(.vertical, Gap.m)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .pageBackground()
            .navigationTitle(Text(verbatim: "Buddy design v1.0"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Text(verbatim: tr("Done", "Fertig")) }
                }
            }
        }
    }

    // MARK: Figure

    @ViewBuilder private var figurePage: some View {
        label("Poses · 120 / 88 / 64 / 32 pt")
        ForEach(BuddyPose.allCases, id: \.self) { pose in
            VStack(alignment: .leading, spacing: Gap.xxs) {
                HStack(alignment: .bottom, spacing: Gap.xs) {
                    ForEach([CGFloat(120), 88, 64, 32], id: \.self) { side in
                        BuddyFigure(pose: pose, size: side)
                    }
                }
                Text(verbatim: pose.rawValue).font(.caption).foregroundStyle(Tone.textSecondary)
            }
        }
        label("Halo on / off · breathing (static under Reduce Motion)")
        HStack(alignment: .bottom, spacing: Gap.m) {
            BuddyFigure(size: 96, halo: true)
            BuddyFigure(size: 96, halo: false)
            BuddyFigure(size: 96, breathing: true)
                .buddyNod(trigger: nods)
                .onTapGesture { nods += 1 }
        }
        label("Avatar · 24 / 32 / 48 pt")
        HStack(alignment: .center, spacing: Gap.m) {
            BuddyAvatar(size: 24)
            BuddyAvatar(size: 32)
            BuddyAvatar(size: 48)
        }
        .padding(Gap.s)
        .background(RoundedRectangle(cornerRadius: Corner.small, style: .continuous).fill(Tone.surfaceRaised))
        HStack(spacing: Gap.m) {
            BuddyFigure(size: 64)
                .padding(Gap.xs)
                .background(RoundedRectangle(cornerRadius: Corner.small, style: .continuous).fill(Tone.surface))
            BuddyFigure(size: 64)
                .padding(Gap.xs)
                .background(RoundedRectangle(cornerRadius: Corner.small, style: .continuous).fill(Color(hex: 0x111727)))
            BuddyFigure(size: 64)
                .padding(Gap.xs)
                .background(RoundedRectangle(cornerRadius: Corner.small, style: .continuous).fill(Tone.brand))
        }
    }

    // MARK: Components

    @ViewBuilder private var componentsPage: some View {
        label("BuddyCard · full")
        BuddyCard(eyebrow: tr("Today", "Heute"),
                  title: tr("Choose a session that fits today.", "Wähle eine Sitzung, die heute zu dir passt."),
                  message: tr("Would you rather have silence, a guided session or a short pause today?",
                              "Möchtest du heute eher Stille, eine geführte Sitzung oder eine kurze Pause?"),
                  pose: .explaining, presence: .full) {
            Button { } label: { Text(verbatim: tr("Choose a session", "Sitzung auswählen")) }
                .buttonStyle(.primaryAction)
            Button { } label: { Text(verbatim: tr("Not now", "Später")) }
                .buttonStyle(.secondaryAction)
        }
        label("BuddyCard · compact")
        BuddyCard(title: tr("You can start with a short moment.", "Du kannst mit einem kurzen Moment beginnen."),
                  message: tr("Two minutes are enough.", "Zwei Minuten reichen."),
                  pose: .idle, presence: .compact)
        label("BuddyCard · quiet")
        BuddyCard(title: tr("Your session is saved.", "Deine Sitzung ist erfasst."),
                  message: tr("You can still add a note.", "Du kannst noch eine Notiz ergänzen."),
                  pose: .happy, presence: .quiet)
        label("Actions")
        VStack(spacing: Gap.xs) {
            Button { } label: {
                Text(verbatim: tr("Choose a session", "Sitzung auswählen")).frame(maxWidth: .infinity)
            }
            .buttonStyle(.primaryAction)
            Button { } label: {
                Text(verbatim: tr("Add a reflection", "Reflexion ergänzen")).frame(maxWidth: .infinity)
            }
            .buttonStyle(.secondaryAction)
            Button { } label: {
                Text(verbatim: tr("Disabled", "Deaktiviert")).frame(maxWidth: .infinity)
            }
            .buttonStyle(.primaryAction)
            .disabled(true)
        }
    }

    // MARK: Tokens and states

    @ViewBuilder private var tokensPage: some View {
        label("Tone")
        LazyVGrid(columns: [GridItem(.flexible(), spacing: Gap.xs), GridItem(.flexible(), spacing: Gap.xs)],
                  alignment: .leading, spacing: Gap.xs) {
            ForEach(Self.swatches, id: \.name) { swatch in
                HStack(spacing: Gap.xs) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(swatch.color)
                        .frame(width: 22, height: 22)
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Tone.divider, lineWidth: 1))
                    Text(verbatim: swatch.name)
                        .font(.caption)
                        .foregroundStyle(Tone.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        }
        .surfaceCard(padding: Gap.m)
        label("Empty state · completion")
        BuddyEmptyState(title: tr("Nothing here yet", "Noch nichts hier"),
                        message: tr("Choose a session that fits today.", "Wähle eine Sitzung, die heute zu dir passt.")) {
            Button { } label: { Text(verbatim: tr("Choose a session", "Sitzung auswählen")) }
                .buttonStyle(.primaryAction)
        }
        .surfaceCard(padding: 0)
        CompletionNote(title: tr("Your session is saved.", "Deine Sitzung ist erfasst."),
                       message: tr("You can still add a note.", "Du kannst noch eine Notiz ergänzen."))
            .surfaceCard(padding: Gap.m)
        Text(verbatim: tr("Text on surface · secondary text", "Text auf Fläche · Sekundärtext"))
            .font(.body)
            .foregroundStyle(Tone.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surfaceCard()
    }

    private func label(_ text: String) -> some View {
        Text(verbatim: text)
            .eyebrowStyle()
            .foregroundStyle(Tone.textSecondary)
            .padding(.bottom, -Gap.s)
    }

    private struct Swatch {
        let name: String
        let color: Color
    }

    private static let swatches: [Swatch] = [
        Swatch(name: "background", color: Tone.background),
        Swatch(name: "surface", color: Tone.surface),
        Swatch(name: "surfaceRaised", color: Tone.surfaceRaised),
        Swatch(name: "subtleSurface", color: Tone.subtleSurface),
        Swatch(name: "textPrimary", color: Tone.textPrimary),
        Swatch(name: "textSecondary", color: Tone.textSecondary),
        Swatch(name: "divider", color: Tone.divider),
        Swatch(name: "controlBorder", color: Tone.controlBorder),
        Swatch(name: "focus", color: Tone.focus),
        Swatch(name: "brand", color: Tone.brand),
        Swatch(name: "accentText", color: Tone.accentText),
        Swatch(name: "actionFill", color: Tone.actionFill),
        Swatch(name: "actionForeground", color: Tone.actionForeground),
        Swatch(name: "onSubtle", color: Tone.onSubtle),
        Swatch(name: "successText", color: Tone.successText),
        Swatch(name: "warningText", color: Tone.warningText),
        Swatch(name: "errorText", color: Tone.errorText),
        Swatch(name: "buddyBody", color: Tone.buddyBody),
        Swatch(name: "buddyHighlight", color: Tone.buddyHighlight),
        Swatch(name: "buddyShadow", color: Tone.buddyShadow),
        Swatch(name: "buddyFace", color: Tone.buddyFace),
    ]
}
#endif
