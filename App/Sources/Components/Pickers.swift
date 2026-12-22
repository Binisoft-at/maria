import SwiftUI
import MariaCore

struct PaletteSwatchPicker: View {
    @Binding var palette: Palette

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Palette.allCases) { p in
                    Button {
                        palette = p
                        Haptics.play(.selection)
                    } label: {
                        // The chosen one: a focus ring and a check mark (not only a colour change).
                        Circle()
                            .fill(p.gradient)
                            .frame(width: 36, height: 36)
                            .overlay {
                                if palette == p {
                                    Image(systemName: "checkmark")
                                        .font(.footnote.weight(.bold))
                                        .foregroundStyle(.white)
                                        .shadow(color: .black.opacity(0.45), radius: 2)
                                }
                            }
                            .overlay(Circle().strokeBorder(Tone.focus.opacity(palette == p ? 1 : 0), lineWidth: 2).padding(-4))
                            .padding(4)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(p.title)
                    .accessibilityAddTraits(palette == p ? .isSelected : [])
                }
            }
            .padding(.vertical, 4)
        }
    }
}

struct SymbolPicker: View {
    @Binding var symbol: String
    static let symbols = [
        "sparkles", "figure.mind.and.body", "wind", "leaf", "moon.stars", "moon.zzz", "sun.max", "sunrise", "sunset",
        "cup.and.saucer", "cup.and.saucer.fill", "heart", "heart.circle", "hands.sparkles", "flame", "drop", "water.waves",
        "cloud.rain", "mountain.2", "tree", "figure.walk", "figure.run", "figure.cooldown", "figure.stand", "bed.double",
        "timer", "hourglass", "bell", "lifepreserver", "tray.full", "bolt.heart", "battery.25", "battery.75", "brain.head.profile",
        "bubble.left.and.bubble.right", "hand.raised", "eye", "ear", "book", "music.note", "scope", "square", "circle.dotted",
    ]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 8)], spacing: 8) {
            ForEach(Self.symbols, id: \.self) { name in
                Button {
                    symbol = name
                    Haptics.play(.selection)
                } label: {
                    Image(systemName: name)
                        .font(.title3)
                        .foregroundStyle(symbol == name ? Tone.actionForeground : Tone.onSubtle)
                        .frame(width: 44, height: 44)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(symbol == name ? Tone.actionFill : Tone.subtleSurface))
                }
                .buttonStyle(.plain)
                // "cup.and.saucer.fill" → "cup and saucer": what VoiceOver says instead of the raw symbol name.
                .accessibilityLabel(Text(verbatim: Self.spoken(name)))
                .accessibilityAddTraits(symbol == name ? .isSelected : [])
            }
        }
    }
}

extension SymbolPicker {
    static func spoken(_ name: String) -> String {
        let skipped: Set<String> = ["fill", "circle", "2", "25", "75"]
        return name.split(separator: ".").map(String.init)
            .filter { !skipped.contains($0) }
            .joined(separator: " ")
    }
}

struct DurationPicker: View {
    @Binding var seconds: TimeInterval
    var range: ClosedRange<Int> = 0...180

    var body: some View {
        let minutes = Binding<Int>(
            get: { Int(seconds) / 60 },
            set: { seconds = TimeInterval($0 * 60 + Int(seconds) % 60) }
        )
        let secs = Binding<Int>(
            get: { Int(seconds) % 60 },
            set: { seconds = TimeInterval((Int(seconds) / 60) * 60 + $0) }
        )
        HStack {
            Stepper(value: minutes, in: range) {
                Text("\(minutes.wrappedValue) min")
                    .monospacedDigit()
            }
            Picker("Seconds", selection: secs) {
                ForEach([0, 5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55], id: \.self) { s in
                    Text("\(s) s").tag(s)
                }
            }
            .labelsHidden()
            // As wide as its label needs (a fixed width cut "55 s" at big text sizes).
            .fixedSize()
        }
    }
}
