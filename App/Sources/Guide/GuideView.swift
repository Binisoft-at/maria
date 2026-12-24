import SwiftUI
import MariaCore
import BinisoftKit

struct GuideView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            GuideList()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
    }
}

/// The guide's articles – in its own sheet, or pushed inside Settings.
struct GuideList: View {
    var body: some View {
        List {
            Section("Tutorial") {
                ForEach(GuideContent.basics) { article in
                    NavigationLink(value: article) { Label(article.title, systemImage: article.symbol) }
                }
            }
            Section {
                ForEach(GuideContent.extras) { article in
                    NavigationLink(value: article) { Label(article.title, systemImage: article.symbol) }
                }
            } header: {
                Text(verbatim: tr("More to discover", "Mehr zu entdecken"))
            } footer: {
                Text(verbatim: tr("Features beyond the basics – each with the reason it’s here.",
                                  "Funktionen über die Grundlagen hinaus – jeweils mit dem Grund, warum es sie gibt."))
            }
        }
        .scrollContentBackground(.hidden)
        .pageBackground()
        .navigationTitle("Guide")
        .navigationDestination(for: GuideArticle.self) { article in
            ScrollView {
                VStack(alignment: .leading, spacing: Gap.m) {
                    Image(systemName: article.symbol)
                        .font(.system(size: 40, weight: .light))
                        .foregroundStyle(Tone.brand)
                        .accessibilityHidden(true)
                    Text(article.title)
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(Tone.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(LocalizedStringKey(article.body))
                        .font(.body)
                        .foregroundStyle(Tone.textPrimary)
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(Gap.xl)
                .frame(maxWidth: 700, alignment: .leading)
            }
            .pageBackground()
            .navigationTitle(article.title)
            .inlineNavigationTitle()
        }
    }
}

/// The welcome: a few calm pages on the page background. The first one is Maria's – her figure, who she is, what she
/// does; the others show a small piece of artwork above their words. Skip and Continue stay at the bottom.
struct OnboardingView: View {
    let onFinish: () -> Void
    /// "Set up the voice" on the voice page: the welcome ends and Settings opens on Voice.
    var onSetUpVoice: (() -> Void)?
    @State private var page = 0
    @State private var goals: Set<UserGoal> = Set(UserGoal.saved)

    private struct Page {
        let palette: Palette
        let motif: ArtMotif
        let eyebrow: LocalizedStringKey
        let title: LocalizedStringKey
        let text: LocalizedStringKey
        /// A second, smaller line under the text.
        var detail: LocalizedStringKey?
        /// The voice page offers to set the voice up right away.
        var isVoice = false
    }

    private let pages: [Page] = [
        Page(palette: .dusk, motif: .hills,
             eyebrow: LocalizedStringKey(tr("Your meditation buddy", "Dein Meditations-Buddy")),
             title: "Maria",
             text: LocalizedStringKey(tr("Makes a mindful moment easy to reach and keeps you company in it – calmly, and always your choice.",
                                         "Macht einen achtsamen Moment leicht erreichbar und begleitet dich darin – ruhig, und immer nach deiner Wahl.")),
             detail: LocalizedStringKey("Meditation, breathing, breaks and prayer – in one calm place, on your iPhone, Mac and Apple Watch.")),
        Page(palette: .dawn, motif: .rays, eyebrow: "Make it yours", title: "What brings you here?",
             text: LocalizedStringKey(tr("Choose what matters. Today suggests a practice that may fit the moment.",
                                         "Wähl, was dir wichtig ist. „Heute“ schlägt dir eine Übung vor, die zum Moment passen könnte."))),
        Page(palette: .stillwater, motif: .waves, eyebrow: "Ultra-Rest", title: "Breaks that restore.", text: "Short after 50 minutes of work, long after 100. Start a focus block and Maria calls you when it’s time."),
        Page(palette: .sand, motif: .rays,
             eyebrow: LocalizedStringKey(tr("Your rituals", "Deine Rituale")),
             title: LocalizedStringKey(tr("Mornings you keep.", "Morgen, die bleiben.")),
             text: LocalizedStringKey(tr("A morning routine, your prayers and your own words – on the Rituals tab, one tap to start, each with its own streak.",
                                         "Eine Morgenroutine, deine Gebete und deine eigenen Worte – im Tab Rituale, mit einem Tippen gestartet, jedes mit eigener Serie."))),
        Page(palette: .ocean, motif: .rings, eyebrow: "Your voice", title: "Spoken the way you like.", text: "Add an ElevenLabs key and Dallin guides you – calm, meditative or motivating. Without a key, Apple’s voice steps in.", isVoice: true),
        Page(palette: .lavender, motif: .night, eyebrow: "Anything, from any AI", title: "Describe it. Maria builds it.", text: "Copy the prompt into your AI, paste its answer back – sessions, timing and voice are ready."),
    ]

    private var isLast: Bool { page == pages.count - 1 }

    var body: some View {
        let current = pages[page]
        VStack(spacing: 0) {
            GeometryReader { proxy in
                ScrollView {
                    pageContent(current)
                        .id(page)
                        .transition(.opacity)
                        .padding(.horizontal, Gap.xl)
                        .padding(.vertical, Gap.xl)
                        .frame(maxWidth: 560)
                        .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: page == 0 ? .center : .bottom)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            footer
        }
        .pageBackground()
        // A sideways swipe turns the page (alongside the vertical scrolling of a long page).
        .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { value in
            guard abs(value.translation.width) > abs(value.translation.height) else { return }
            if value.translation.width < -40, page < pages.count - 1 { withAnimation(Pace.ui) { page += 1 } }
            if value.translation.width > 40, page > 0 { withAnimation(Pace.ui) { page -= 1 } }
        })
    }

    @ViewBuilder
    private func pageContent(_ current: Page) -> some View {
        if page == 0 {
            // Maria introduces herself: full presence on the welcome, always (the figure breathes slowly; static
            // under Reduce Motion).
            VStack(spacing: Gap.l) {
                BuddyFigure(pose: .idle, size: 140, halo: true, breathing: true)
                VStack(spacing: Gap.s) {
                    Text(current.eyebrow).eyebrowStyle().foregroundStyle(Tone.accentText)
                    Text(current.title)
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(Tone.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text(current.text)
                        .font(.title3)
                        .foregroundStyle(Tone.textSecondary)
                    if let detail = current.detail {
                        Text(detail)
                            .font(.callout)
                            .foregroundStyle(Tone.textSecondary)
                            .padding(.top, Gap.xxs)
                    }
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
        } else {
            VStack(alignment: .leading, spacing: Gap.m) {
                // A piece of artwork as the page's illustration (no figure here – Maria was on the first page).
                PracticeArt(seed: "onboarding-\(page)", palette: current.palette, motif: current.motif)
                    .frame(maxWidth: .infinity)
                    .frame(height: page == 1 ? 160 : 260)
                    .clipShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
                    .accessibilityHidden(true)
                    .padding(.bottom, Gap.xs)
                Text(current.eyebrow).eyebrowStyle().foregroundStyle(Tone.accentText)
                Text(current.title)
                    .font(.title.weight(.bold))
                    .foregroundStyle(Tone.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(current.text)
                    .font(.body)
                    .foregroundStyle(Tone.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if page == 1 {
                    goalPicker
                }
                if current.isVoice, let onSetUpVoice {
                    Button {
                        UserGoal.save(goals)
                        onSetUpVoice()
                    } label: {
                        Label { Text(verbatim: tr("Set up the voice", "Stimme einrichten")) } icon: { Image(systemName: "waveform") }
                    }
                    .buttonStyle(.secondaryAction)
                }
            }
        }
    }

    /// Page dots, then Skip and Continue – always in the same place.
    private var footer: some View {
        VStack(spacing: Gap.m) {
            HStack(spacing: 7) {
                ForEach(pages.indices, id: \.self) { i in
                    Capsule()
                        .fill(i == page ? Tone.brand : Tone.divider)
                        .frame(width: i == page ? 22 : 7, height: 7)
                }
            }
            .animation(Pace.ui, value: page)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: tr("Page", "Seite")))
            .accessibilityValue(Text(verbatim: tr("\(page + 1) of \(pages.count)", "\(page + 1) von \(pages.count)")))
            HStack(spacing: Gap.s) {
                Button("Skip") { finish() }
                    .buttonStyle(.plain)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Tone.accentText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
                    .opacity(isLast ? 0 : 1)
                    .disabled(isLast)
                    .accessibilityHidden(isLast)
                Spacer(minLength: Gap.xs)
                Button {
                    if !isLast {
                        withAnimation(Pace.ui) { page += 1 }
                    } else {
                        finish()
                    }
                } label: {
                    Text(verbatim: isLast ? tr("Get started", "Los geht’s") : tr("Continue", "Weiter"))
                        .padding(.horizontal, Gap.xs)
                }
                .buttonStyle(.primaryAction)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, Gap.xl)
        .padding(.top, Gap.s)
        .padding(.bottom, Gap.l)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }

    private var goalPicker: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: Gap.xs)], spacing: Gap.xs) {
            ForEach(UserGoal.allCases) { goal in
                let on = goals.contains(goal)
                Button {
                    if on { goals.remove(goal) } else { goals.insert(goal) }
                    Haptics.play(.selection)
                } label: {
                    // Chosen: the action colour and a check mark (never colour alone).
                    HStack(spacing: Gap.xs) {
                        Image(systemName: on ? "checkmark.circle.fill" : goal.symbol)
                            .accessibilityHidden(true)
                        Text(goal.title)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(on ? Tone.actionForeground : Tone.onSubtle)
                    .padding(.horizontal, 14)
                    .padding(.vertical, Gap.s)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Corner.button, style: .continuous).fill(on ? Tone.actionFill : Tone.subtleSurface))
                    .contentShape(RoundedRectangle(cornerRadius: Corner.button, style: .continuous))
                }
                .buttonStyle(.plain)
                .animation(Pace.fastUI, value: on)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.top, Gap.xxs)
    }

    private func finish() {
        UserGoal.save(goals)
        onFinish()
    }
}
