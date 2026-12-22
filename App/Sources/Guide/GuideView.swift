import SwiftUI
import MariaCore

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
        .navigationTitle("Guide")
        .navigationDestination(for: GuideArticle.self) { article in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Image(systemName: article.symbol)
                        .font(.system(size: 40, weight: .light))
                        .foregroundStyle(Palette.stillwater.middle)
                        .accessibilityHidden(true)
                    Text(article.title)
                        .displayFont(34)
                        .accessibilityAddTraits(.isHeader)
                    Text(LocalizedStringKey(article.body))
                        .font(.system(.body, design: .serif))
                        .lineSpacing(5)
                }
                .padding(24)
                .frame(maxWidth: 700, alignment: .leading)
            }
            .navigationTitle(article.title)
            .inlineNavigationTitle()
        }
    }
}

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
        /// The voice page offers to set the voice up right away.
        var isVoice = false
    }

    private let pages: [Page] = [
        Page(palette: .dusk, motif: .hills, eyebrow: "Welcome", title: "Maria", text: "Meditation, breathing, breaks and prayer – in one calm place, on your iPhone, Mac and Apple Watch."),
        Page(palette: .dawn, motif: .rays, eyebrow: "Make it yours", title: "What brings you here?", text: "Choose what matters. Today will suggest the right practice for the moment."),
        Page(palette: .stillwater, motif: .waves, eyebrow: "Ultra-Rest", title: "Breaks that restore.", text: "Short after 50 minutes of work, long after 100. Start a focus block and Maria calls you when it’s time."),
        Page(palette: .sand, motif: .rays,
             eyebrow: LocalizedStringKey(tr("Your rituals", "Deine Rituale")),
             title: LocalizedStringKey(tr("Mornings you keep.", "Morgen, die bleiben.")),
             text: LocalizedStringKey(tr("A morning routine, your prayers and your own words – on the Rituals tab, one tap to start, each with its own streak.",
                                         "Eine Morgenroutine, deine Gebete und deine eigenen Worte – im Tab Rituale, ein Tipp zum Start, jedes mit eigener Serie."))),
        Page(palette: .ocean, motif: .rings, eyebrow: "Your voice", title: "Spoken the way you like.", text: "Add an ElevenLabs key and Dallin guides you – calm, meditative or motivating. Without a key, Apple’s voice steps in.", isVoice: true),
        Page(palette: .lavender, motif: .night, eyebrow: "Anything, from any AI", title: "Describe it. Maria builds it.", text: "Copy the prompt into your AI, paste its answer back – sessions, timing and voice are ready."),
    ]

    var body: some View {
        let current = pages[page]
        ZStack(alignment: .bottom) {
            PracticeArt(seed: "onboarding-\(page)", palette: current.palette, motif: current.motif, animated: true)
                .ignoresSafeArea()
                .id(page)
                .transition(.opacity)
            LinearGradient(colors: [.black.opacity(0), .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 18) {
                Text(current.eyebrow).eyebrowStyle().opacity(0.85)
                Text(current.title)
                    .displayFont(page == 0 ? 56 : 40)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(current.text)
                    .displayFont(20, weight: .regular)
                    .opacity(0.9)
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
                            .font(.subheadline.weight(.semibold))
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.glass)
                }
                HStack(spacing: 7) {
                    ForEach(pages.indices, id: \.self) { i in
                        Capsule().fill(.white.opacity(i == page ? 0.95 : 0.35)).frame(width: i == page ? 22 : 7, height: 7)
                    }
                }
                .padding(.top, 6)
                .accessibilityHidden(true)
                HStack {
                    Button("Skip") { finish() }
                        .font(.subheadline.weight(.medium))
                        .opacity(page < pages.count - 1 ? 0.85 : 0)
                        .disabled(page == pages.count - 1)
                    Spacer()
                    Button {
                        if page < pages.count - 1 {
                            withAnimation(.easeInOut(duration: 0.6)) { page += 1 }
                        } else {
                            finish()
                        }
                    } label: {
                        Text(verbatim: page < pages.count - 1 ? tr("Continue", "Weiter") : tr("Get started", "Los geht’s"))
                            .font(.headline)
                            .padding(.horizontal, 26)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(current.palette.middle)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 28)
            .padding(.bottom, 28)
            .frame(maxWidth: 560)
        }
        .environment(\.colorScheme, .dark)
        .gesture(DragGesture(minimumDistance: 40).onEnded { value in
            if value.translation.width < -40, page < pages.count - 1 { withAnimation(.easeInOut(duration: 0.6)) { page += 1 } }
            if value.translation.width > 40, page > 0 { withAnimation(.easeInOut(duration: 0.6)) { page -= 1 } }
        })
    }

    private var goalPicker: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
            ForEach(UserGoal.allCases) { goal in
                let on = goals.contains(goal)
                Button {
                    if on { goals.remove(goal) } else { goals.insert(goal) }
                    Haptics.play(.selection)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: on ? "checkmark.circle.fill" : goal.symbol)
                        Text(goal.title).lineLimit(1).minimumScaleFactor(0.85)
                        Spacer(minLength: 0)
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
                .buttonStyle(.plain)
                .glassEffect(on ? .regular.tint(.white.opacity(0.25)).interactive() : .clear.interactive(), in: .capsule)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.top, 4)
    }

    private func finish() {
        UserGoal.save(goals)
        onFinish()
    }
}
