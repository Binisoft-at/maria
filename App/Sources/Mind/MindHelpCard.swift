import SwiftUI
import MariaCore

/// A calm card with the help lines of this region (crisis line and emergency number as call links). Shown after a
/// journal entry whose words point to a hard time. No alarm colours: plain words, the numbers, one tap to call.
struct MindHelpCard: View {
    /// The fixed notice that matched, if any (crisis or emergency); nil for softer signs.
    var notice: SafetyNotice?

    var body: some View {
        let region = Locale.current.region?.identifier
        let numbers = HelpNumbers(region: region)
        VStack(alignment: .leading, spacing: Gap.s) {
            HStack(alignment: .firstTextBaseline, spacing: Gap.xs) {
                Image(systemName: "phone")
                    .foregroundStyle(Tone.accentText)
                    .accessibilityHidden(true)
                Text(verbatim: tr("If things are hard right now", "Wenn es gerade schwer ist"))
                    .font(.headline)
                    .foregroundStyle(Tone.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            Text(verbatim: message(region: region))
                .font(.callout)
                .foregroundStyle(Tone.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: Gap.xs) {
                if let crisis = numbers.crisis {
                    numberRow(tr("Talk to someone, day and night", "Mit jemandem reden, Tag und Nacht"), number: crisis)
                }
                numberRow(tr("Emergency", "Notruf"), number: numbers.emergency)
            }
            Text(verbatim: tr("Maria is an app and can’t help in an emergency.",
                              "Maria ist eine App und kann in einem Notfall nicht helfen."))
                .font(.footnote)
                .foregroundStyle(Tone.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard()
        .accessibilityElement(children: .contain)
    }

    private func message(region: String?) -> String {
        if let notice {
            let text = notice.text(region: region).trimmed
            if !text.isEmpty { return text }
        }
        return tr("You don’t have to stay alone with it. Here you can reach people who listen, any time.",
                  "Du musst damit nicht allein bleiben. Hier erreichst du jederzeit Menschen, die zuhören.")
    }

    @ViewBuilder
    private func numberRow(_ title: String, number: String) -> some View {
        let content = HStack(alignment: .center, spacing: Gap.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.subheadline)
                    .foregroundStyle(Tone.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: number)
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(Tone.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Gap.xs)
            Image(systemName: "phone.fill")
                .foregroundStyle(Tone.accentText)
                .accessibilityHidden(true)
        }
        .padding(Gap.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Corner.small, style: .continuous).fill(Tone.subtleSurface))
        if let url = Self.phoneURL(number) {
            Link(destination: url) { content }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: tr("Call \(number), \(title)", "\(number) anrufen, \(title)")))
        } else {
            content
                .accessibilityElement(children: .combine)
        }
    }

    /// "116 123" → tel:116123; "112 or your local emergency number" → tel:112. Nil without digits.
    static func phoneURL(_ number: String) -> URL? {
        var digits = ""
        for character in number {
            if character.isASCII, character.isNumber {
                digits.append(character)
            } else if character == " ", !digits.isEmpty {
                continue
            } else if !digits.isEmpty {
                break
            }
        }
        guard !digits.isEmpty else { return nil }
        return URL(string: "tel:" + digits)
    }
}
