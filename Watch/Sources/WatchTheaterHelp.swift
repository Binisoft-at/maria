import SwiftUI
import MariaCore

/// Theater Mode and the routine: watchOS gives apps no way to switch it, so this page says how a Shortcut turns it
/// off and starts the routine in one go – and, plainly, that Maria can't turn it back on at the end.
struct WatchTheaterHelp: View {
    var body: some View {
        List {
            Section {
                Text(verbatim: tr("watchOS doesn't let apps switch Theater Mode. Maria can't turn it off when a run starts, and can't turn it back on when it ends.",
                                  "watchOS lässt Apps den Kinomodus nicht schalten. Maria kann ihn beim Start nicht ausschalten und am Ende nicht wieder einschalten."))
                    .font(.footnote)
            }
            Section {
                step(1, tr("On the iPhone, open Shortcuts and make a new shortcut.",
                           "Öffne auf dem iPhone die Kurzbefehle-App und erstelle einen neuen Kurzbefehl."))
                step(2, tr("Add “Set Theater Mode” and set it to Off.",
                           "Füge die Aktion für den Kinomodus hinzu und stelle sie auf „Aus“."))
                step(3, tr("Below it, add Maria's “Start Morning Routine”.",
                           "Füge darunter Marias „Morgenroutine starten“ hinzu."))
                step(4, tr("In the shortcut's details, switch on “Show on Apple Watch” – then start it from the Shortcuts app, a complication or the Smart Stack.",
                           "Schalte in den Details des Kurzbefehls „Auf Apple Watch anzeigen“ ein – dann startest du ihn aus der Kurzbefehle-App, einer Komplikation oder dem Smart Stack."))
            } header: {
                Text(verbatim: tr("Off and start with one tap", "Mit einem Tipp aus und los"))
            }
            Section {
                Text(verbatim: tr("Want it back on afterwards? Press the side button for Control Center and tap the masks.",
                                  "Danach wieder an? Drück die Seitentaste für das Kontrollzentrum und tipp auf die Masken."))
                    .font(.footnote)
            } header: {
                Text(verbatim: tr("At the end", "Am Ende"))
            }
            Section {
                Text(verbatim: tr("Even with a dark screen, the cold shower and the plank tap your wrist every 10 seconds and once a second in the last 5 – and a tap on the screen shows the seconds left. In Theater Mode, Silent Mode is on as well, so the taps count more than the sound.",
                                  "Auch bei dunklem Bildschirm tippen dir die kalte Dusche und die Planke alle 10 Sekunden aufs Handgelenk und in den letzten 5 jede Sekunde – ein Tipp auf den Bildschirm zeigt die restlichen Sekunden. Im Kinomodus ist auch der Stummmodus an, die Taps zählen dann mehr als der Ton."))
                    .font(.footnote)
            } header: {
                Text(verbatim: tr("With the screen dark", "Bei dunklem Bildschirm"))
            }
        }
        .navigationTitle(Text(verbatim: tr("Theater Mode", "Kinomodus")))
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: "\(number)")
                .font(.footnote.weight(.bold).monospacedDigit())
                .foregroundStyle(.orange)
            Text(verbatim: text)
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
