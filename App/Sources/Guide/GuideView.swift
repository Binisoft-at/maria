import SwiftUI
import MariaCore

struct GuideView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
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
                    Text("Extras – and why they’re here")
                } footer: {
                    Text("Features added on top of your brief, each with the reason.")
                }
            }
            .navigationTitle("Guide")
            .navigationDestination(for: GuideArticle.self) { article in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Image(systemName: article.symbol)
                            .font(.system(size: 40, weight: .light))
                            .foregroundStyle(Palette.stillwater.middle)
                        Text(article.title).font(.largeTitle.weight(.bold))
                        Text(LocalizedStringKey(article.body))
                            .font(.body)
                            .lineSpacing(4)
                    }
                    .padding(24)
                    .frame(maxWidth: 700, alignment: .leading)
                }
                .navigationTitle(article.title)
                .inlineNavigationTitle()
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

struct OnboardingView: View {
    let onFinish: () -> Void
    @State private var page = 0

    private struct Page {
        let palette: Palette
        let symbol: String
        let title: String
        let text: String
    }

    private let pages: [Page] = [
        Page(palette: .dusk, symbol: "sparkles", title: "Welcome to Maria", text: "Meditation, breathing, breaks, prayers and quick rescues – all in one calm place, synced across iPhone, Mac and Apple Watch."),
        Page(palette: .stillwater, symbol: "cup.and.saucer", title: "Ultra-Rest, guided", text: "Your break protocol is ready: short after 50 minutes of work, long after 100. Start a focus block and Maria calls you when it’s time."),
        Page(palette: .ocean, symbol: "waveform", title: "Your voice, your tone", text: "Add an ElevenLabs key and Dallin speaks every instruction – calm, meditative or motivational. Without a key, Apple’s voice steps in."),
        Page(palette: .lavender, symbol: "wand.and.stars", title: "Anything, from any AI", text: "Describe what you need, copy the prompt into your AI, paste the CSV back. Maria builds the session, timing and voice for you."),
    ]

    var body: some View {
        let current = pages[page]
        ZStack {
            MariaBackdrop(palette: current.palette)
                .animation(.easeInOut(duration: 0.8), value: page)
            VStack(spacing: 24) {
                Spacer()
                Image(systemName: current.symbol)
                    .font(.system(size: 64, weight: .light))
                    .contentTransition(.symbolEffect(.replace))
                Text(current.title)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)
                Text(current.text)
                    .font(.title3)
                    .multilineTextAlignment(.center)
                    .opacity(0.9)
                    .frame(maxWidth: 460)
                Spacer()
                HStack(spacing: 8) {
                    ForEach(pages.indices, id: \.self) { i in
                        Capsule().fill(.white.opacity(i == page ? 0.95 : 0.35)).frame(width: i == page ? 22 : 8, height: 8)
                    }
                }
                Button {
                    if page < pages.count - 1 {
                        withAnimation(.snappy) { page += 1 }
                    } else {
                        onFinish()
                    }
                } label: {
                    Text(page < pages.count - 1 ? "Continue" : "Begin")
                        .font(.headline)
                        .frame(maxWidth: 280)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .tint(current.palette.middle)
                .keyboardShortcut(.defaultAction)
                Button("Skip") { onFinish() }
                    .font(.subheadline)
                    .opacity(page < pages.count - 1 ? 0.8 : 0)
            }
            .foregroundStyle(current.palette.ink)
            .padding(32)
        }
        .gesture(DragGesture(minimumDistance: 40).onEnded { value in
            if value.translation.width < -40, page < pages.count - 1 { withAnimation(.snappy) { page += 1 } }
            if value.translation.width > 40, page > 0 { withAnimation(.snappy) { page -= 1 } }
        })
    }
}
