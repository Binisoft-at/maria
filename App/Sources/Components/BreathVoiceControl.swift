import SwiftUI
import MariaCore

/// How far the voice guides breathing: through every breath, or the first few (0 = only chimes, haptics and the orb).
/// One setting for every breathing practice – shown in Settings, in the breathing options of a practice and in
/// quick breathing.
struct BreathVoiceControl: View {
    var font: Font = .body
    @AppStorage(Prefs.breathVoiceAll) private var everyBreath = false
    @AppStorage(Prefs.breathVoiceCycles) private var cycles = 3

    var body: some View {
        Toggle(isOn: $everyBreath.animation(.snappy)) {
            Text(verbatim: tr("Voice through every breath", "Stimme durch alle Atemzüge"))
                .font(font)
        }
        if !everyBreath {
            Stepper(value: $cycles, in: 0...20) {
                Text(verbatim: cycles == 0
                     ? tr("No spoken breath cues", "Keine gesprochenen Atemhinweise")
                     : tr("The voice guides the first \(cycles) breaths", "Die Stimme führt die ersten \(cycles) Atemzüge"))
                    .font(font)
            }
        }
    }
}
