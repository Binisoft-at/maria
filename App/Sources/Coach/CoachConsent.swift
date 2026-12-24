import Foundation
import MariaCore

/// What the coach sends to Anthropic and what never leaves the device – the lists of the consent sheet, the chat
/// setup and Settings → Maria coach. They must stay true to what `CoachChatModel` sends (the person's text, the
/// context lines of `MindCoachPrompt`) and to what the read tools of `MindCoachTools` answer. Raise `version` whenever
/// the app starts sending something new: the kit then asks for consent again.
enum CoachConsent {
    static let version = 1

    /// Shown under "What is sent".
    static var sent: [String] {
        [
            tr("Your messages in the chat", "Deine Nachrichten im Chat"),
            tr("Date, time and time zone of each message, and the coach style you chose",
               "Datum, Uhrzeit und Zeitzone jeder Nachricht und der Coach-Stil, den du gewählt hast"),
            tr("Your Mind and Soul numbers, check-ins and weekly checks",
               "Deine Mind- und Soul-Werte, Check-ins und Wochen-Checks"),
            tr("Your practice: sessions with title, minutes and mood, the goals you picked in Maria, rituals only as counts",
               "Deine Übung: Sitzungen mit Titel, Minuten und Stimmung, die Ziele, die du in Maria gewählt hast, Rituale nur als Anzahl"),
            tr("Journal entries you share: their mood and only the parts you allowed Maria to read",
               "Tagebuch-Einträge, die du teilst: ihre Stimmung und nur die Teile, die Maria lesen darf"),
            tr("Your base if you allow it, your goals and the notes you confirmed",
               "Deine Basis, wenn du es erlaubst, deine Ziele und die Notizen, die du bestätigt hast"),
            tr("What you did with Maria's suggestions, and a short summary of earlier messages when a long chat starts over",
               "Was du mit Marias Vorschlägen gemacht hast, und eine kurze Zusammenfassung früherer Nachrichten, wenn ein langer Chat neu beginnt"),
            retention,
        ]
    }

    /// Shown under "Never sent".
    static var notSent: [String] {
        [
            tr("Journal parts you keep private", "Tagebuch-Teile, die privat bleiben"),
            tr("Your notes on sessions", "Deine Notizen zu Sitzungen"),
            tr("The texts of your prayers and incantations", "Die Texte deiner Gebete und Incantations"),
            tr("Apple Health values such as your heart rate", "Werte aus Apple Health wie deine Herzfrequenz"),
            tr("Your name, e-mail address and phone numbers – Maria never adds them herself and removes e-mail addresses and phone numbers from what you write",
               "Dein Name, deine E-Mail-Adresse und Telefonnummern – Maria fügt sie nie von sich aus hinzu und entfernt E-Mail-Adressen und Telefonnummern aus dem, was du schreibst"),
            tr("Photos", "Fotos"),
        ]
    }

    /// Where it goes and how long it may stay there. No model names: the person picks the model in Settings.
    static var retention: String {
        tr("All of this goes to Anthropic (USA) with your own key. Anthropic doesn't use it for training. Depending on the model it can keep a conversation up to 30 days, flagged content longer.",
           "Das alles geht mit deinem eigenen Schlüssel an Anthropic (USA). Anthropic nutzt es nicht zum Training. Je nach Modell kann ein Gespräch bis zu 30 Tage gespeichert bleiben, markierte Inhalte länger.")
    }
}
