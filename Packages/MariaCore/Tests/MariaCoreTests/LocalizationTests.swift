import XCTest
@testable import MariaCore

/// Texts that live in MariaCore follow the app language; keywords and ids don't.
final class LocalizationTests: XCTestCase {
    override func setUp() {
        super.setUp()
        AppLanguage.chosen = .de
    }

    override func tearDown() {
        AppLanguage.chosen = nil
        super.tearDown()
    }

    func testVocabularyInGerman() {
        XCTAssertEqual(PracticeKind.breathing.title, "Atmung")
        XCTAssertEqual(PracticeKind.custom.title, "Eigene Übung")
        XCTAssertEqual(PracticeKind.breathing.pluralTitle, "Atemübungen")
        XCTAssertEqual(SegmentKind.rest.title, "Ruhe")
        XCTAssertEqual(Soundscape.bowls.title, "Klangschalen")
        XCTAssertEqual(Mood.low.title, "Gedrückt")
        XCTAssertEqual(LogSource.imported.title, "Importiert")
        XCTAssertEqual(BreathingOptions.Mode.quick.title, "Schnell")
        XCTAssertEqual(PracticeKind.breathing.rawValue, "breathing", "raw values stay English")

        // Parsing still knows the English keywords and also understands German ones.
        XCTAssertEqual(PracticeKind.parse("breathing"), .breathing)
        XCTAssertEqual(PracticeKind.parse("Atmung"), .breathing)
        XCTAssertEqual(SegmentKind.parse("Stille"), .rest)
        XCTAssertEqual(Soundscape.parse("Klangschalen"), .bowls)
        XCTAssertEqual(ReminderSpec.parseWeekdays("Montag; Mittwoch"), [2, 4])
    }

    func testCheckInInGerman() {
        XCTAssertEqual(CheckInNeed.calm.title, "Runterkommen")
        XCTAssertEqual(MindState.selfCritical.title, "Streng mit mir")
        XCTAssertEqual(CheckInQuadrant.stressed.title, "Unter Strom")
        let answers = CheckInAnswers(energy: 5, pleasantness: 2, mind: [.racing, .worried], body: [.tense], need: .calm, minutes: 10)
        XCTAssertEqual(CheckIn.summary(for: answers, quadrant: .stressed), "Unter Strom · rasende Gedanken & Sorgen · angespannter Körper")

        let sigh = CheckIn.candidates.first { $0.id == "physiological-sigh" }
        XCTAssertTrue(sigh?.reason.hasPrefix("Zweimal durch die Nase") ?? false, "\(String(describing: sigh?.reason))")
        XCTAssertEqual(sigh?.evidence, "Balban et al., 2023", "study references stay unchanged")

        AppLanguage.chosen = .en
        XCTAssertEqual(CheckInNeed.calm.title, "Calm down", "a language switch takes effect right away")
    }

    func testTimesAndWarningsInGerman() {
        XCTAssertEqual(TimeCode.short(495), "8 Min. 15 Sek.")
        XCTAssertEqual(TimeCode.short(4200), "1 Std. 10 Min.")
        XCTAssertEqual(TimeCode.minutes(20), "<1 Min.")
        XCTAssertEqual(TimeCode.parse("8 Min. 15 Sek."), 495)
        XCTAssertEqual(TimeCode.parse("2 Minuten"), 120)
        XCTAssertEqual(TimeCode.parse("1.5m"), 90)

        let empty = PracticeSpec(id: "t", title: "")
        XCTAssertEqual(PracticeValidator.warnings(for: empty).map(\.message), ["Die Übung hat keinen Titel.", "Die Übung hat keine Abschnitte."])
        XCTAssertEqual(DayMoment.evening.greeting, "Guten Abend")
    }

    /// `tr()` keeps the language it worked out – a new choice (or a reload) is picked up at once.
    func testLanguageIsKeptUntilTheChoiceChanges() {
        XCTAssertEqual(AppLanguage.current, .de)
        XCTAssertEqual(tr("Calm", "Ruhig"), "Ruhig")

        AppLanguage.chosen = .en
        XCTAssertEqual(AppLanguage.current, .en)
        XCTAssertEqual(tr("Calm", "Ruhig"), "Calm")

        // Written behind `chosen`'s back: the kept value stays until reload().
        UserDefaults.standard.set("de", forKey: AppLanguage.overrideKey)
        XCTAssertEqual(AppLanguage.current, .en)
        AppLanguage.reload()
        XCTAssertEqual(AppLanguage.current, .de)

        AppLanguage.chosen = nil
        XCTAssertNil(AppLanguage.chosen)
        XCTAssertEqual(AppLanguage.current, AppLanguage.deviceDefault, "automatic follows the device again")

        AppLanguage.chosen = .de
        XCTAssertEqual(PracticeKind.breathing.title, "Atmung")
    }

    func testLanguageCacheIsSafeAcrossThreads() {
        AppLanguage.chosen = .de
        let answers = Answers()
        DispatchQueue.concurrentPerform(iterations: 64) { i in
            if i % 16 == 0 { AppLanguage.reload() }
            answers.append(tr("en", "de"))
        }
        XCTAssertEqual(answers.all.count, 64)
        XCTAssertEqual(Set(answers.all), ["de"])
    }

    /// Collects answers from many threads (a class, so the concurrent closure never mutates a captured var).
    private final class Answers: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [String] = []

        func append(_ text: String) {
            lock.lock()
            list.append(text)
            lock.unlock()
        }

        var all: [String] {
            lock.lock()
            defer { lock.unlock() }
            return list
        }
    }

    func testAIPromptAsksForGermanContentWithEnglishKeywords() {
        let german = AIPrompt.make(goal: "Eine kurze Atemübung", language: .de)
        XCTAssertTrue(german.contains("You are creating an import file"), "the prompt itself stays English")
        XCTAssertTrue(german.contains("in German"))
        XCTAssertTrue(german.contains(MariaCSV.header.joined(separator: ",")))
        XCTAssertTrue(german.contains("Eine kurze Atemübung"))

        let english = AIPrompt.make(goal: "A short breathing exercise", language: .en)
        XCTAssertFalse(english.contains("in German"))
        XCTAssertTrue(english.contains("Write the spoken text in English"))

        XCTAssertTrue(AIPrompt.Preset.breathing.goalTemplate.hasPrefix("Erstelle"))
    }
}
