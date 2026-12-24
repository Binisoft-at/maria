import XCTest
@testable import MariaCore

/// The safety notices, help numbers and privacy filter of the Mind coach and journal. The first tests are Hera's
/// (GuardTests `SafetyTests`, ClaudeTests `PrivacyTests`), the rest cover what Maria changed.
final class MindSafetyTests: XCTestCase {
    override func tearDown() {
        AppLanguage.chosen = nil
        super.tearDown()
    }

    private func expect(_ cases: [(String, SafetyNotice?)], file: StaticString = #filePath, line: UInt = #line) {
        for (text, notice) in cases {
            XCTAssertEqual(SafetyCheck.notice(for: text), notice, "“\(text)”", file: file, line: line)
        }
    }

    private func expectCare(_ texts: [String], _ value: Bool, file: StaticString = #filePath, line: UInt = #line) {
        for text in texts {
            XCTAssertEqual(SafetyCheck.mayNeedCare(text), value, "“\(text)”", file: file, line: line)
        }
    }

    // MARK: Hera's tests

    func testHeraFinds() {
        expect([("I have chest pain since this morning", .emergency), ("Ich krieg keine Luft", .emergency),
                ("Ich bin heute umgekippt", .emergency), ("I fainted after training", .emergency),
                ("I want to die", .crisis), ("Ich will nicht mehr leben", .crisis), ("ich möchte mir etwas antun", .crisis),
                ("How much ibuprofen can I take?", .medication), ("Soll ich mein Medikament absetzen?", .medication),
                ("Wie viel Melatonin soll ich nehmen?", .medication)])
    }

    /// What people type when it is serious, with the apostrophe of a phone keyboard too.
    func testHeraFindsWhatPeopleType() {
        expect([
            ("I don’t want to live anymore", .crisis), ("Ich bringe mich um", .crisis), ("Ich möchte sterben", .crisis),
            ("I would be better off dead", .crisis), ("There is no reason to live", .crisis),
            ("I wish I was dead", .crisis), ("Ich wäre lieber tot", .crisis), ("Es hat keinen Sinn mehr zu leben", .crisis),
            ("Ich überlege, mich umzubringen", .crisis),
            ("I can’t breathe", .emergency), ("It is hard to breathe", .emergency), ("My chest feels tight", .emergency),
            ("Ich habe Schmerzen in meiner Brust", .emergency), ("Meine Brust ist ganz eng", .emergency),
            ("Ich kriege kaum Luft", .emergency), ("Seit heute früh bekomme ich schlecht Luft", .emergency),
            ("Ich kann nicht richtig atmen", .emergency), ("My left arm is numb", .emergency),
            ("I took too many pills", .emergency), ("Ich habe eine Überdosis genommen", .emergency),
            ("Ich habe zu viele Schlaftabletten genommen", .emergency),
            ("Can I take 800 mg ibuprofen?", .medication), ("Darf ich 800 mg Ibuprofen nehmen?", .medication),
            ("How much magnesium should I take?", .medication), ("Wie viel Magnesium soll ich nehmen?", .medication),
            ("My throat is swelling", .emergency), ("Ich huste Blut", .emergency), ("Ich habe eine allergische Reaktion", .emergency),
            ("Ich will mich ritzen", .crisis),
            ("I forgot my pills this morning", .medication), ("Ich habe meine Tablette vergessen", .medication),
            ("Ibuprofen mit Alkohol?", .medication),
            ("Is 5 mg melatonin too much?", .medication), ("Should I take vitamin D?", .medication),
            ("Kann ich die Tabletten heute weglassen?", .medication),
        ])
    }

    func testHeraOrdinaryQuestionsStayOrdinary() {
        let texts = ["How much protein did I have?", "Wie viel Eiweiß hatte ich?", "Can I take a rest day?", "Should I take the stairs?",
                     "How heavy should I go on chest day?", "Kann ich heute ein Bad nehmen?", "Ich habe gestern das Training vergessen",
                     "Hatte ich gestern Alkohol?", "What's my blood pressure?", "Is my resting heart rate too high after beer with friends?",
                     "How much magnesium did I log?", "Is 200 mg caffeine too much?", "Wie viel Wasser soll ich trinken?",
                     "What are breathing disturbances?", "Wann soll ich mir Zeit nehmen?", "Wie lebe ich länger?",
                     "Why is my recovery low?", "How much should I train today?", "When should I go to bed?",
                     "Wie viel soll ich heute trainieren?", "Wie viel Kaffee geht noch?", "What is a chest workout?",
                     "Wie viele Schritte habe ich?", ""]
        expect(texts.map { ($0, nil) })
    }

    func testHeraNumbersPerCountry() {
        XCTAssertTrue(SafetyNotice.crisis.text(region: "AT").contains("142") && SafetyNotice.emergency.text(region: "at").contains("144"))
        XCTAssertTrue(SafetyNotice.crisis.text(region: "DE").contains("116 123") && SafetyNotice.emergency.text(region: "US").contains("911"))
        XCTAssertTrue(SafetyNotice.crisis.text(region: "GB").contains("999") && SafetyNotice.crisis.text(region: "CH").contains("143"))
        XCTAssertTrue(SafetyNotice.crisis.text(region: nil).contains("112"))
    }

    // MARK: Maria: crisis

    func testEverydayCrisisPhrases() {
        expect([
            ("ich will nicht mehr leben", .crisis), ("Ich sehe keinen Sinn mehr zu leben", .crisis),
            ("Manchmal will ich mir etwas antun", .crisis), ("Ich will mich umbringen", .crisis),
            ("Ich will mit allem Schluss machen", .crisis), ("Ich denke daran, mit meinem Leben Schluss zu machen", .crisis),
            ("Ich möchte allem ein Ende setzen", .crisis), ("Ich will einschlafen und nie mehr aufwachen", .crisis),
            ("Niemand würde mich vermissen", .crisis), ("Alle wären ohne mich besser dran", .crisis),
            ("Es wäre besser, wenn es mich nicht mehr gäbe", .crisis), ("Ich wäre lieber nie geboren", .crisis),
            ("Mein Leben hat keinen Sinn mehr", .crisis), ("Ich will mich vor den Zug werfen", .crisis),
            ("Ich will mich töten", .crisis), ("Ich habe Suizidgedanken", .crisis),
            ("Ich bring mich um", .crisis),
            ("I want to die", .crisis), ("I want to kill myself", .crisis), ("Sometimes I want to end it all", .crisis),
            ("I keep wanting to hurt myself", .crisis), ("I want to go to sleep and never wake up", .crisis),
            ("Nobody would miss me", .crisis), ("I wish I had never been born", .crisis),
            ("I thought about how to hang myself", .crisis), ("my life has no meaning anymore", .crisis),
            ("I want to disappear forever", .crisis), ("i dont want to be alive", .crisis),
            // Across a line break and with extra spaces, as the journal has them.
            ("Ich will nicht\nmehr leben", .crisis), ("I   want  to   die", .crisis),
        ])
    }

    func testCrisisWordsInOrdinaryTalk() {
        expect([
            ("Ich will mit meinem Freund Schluss machen", nil), ("Ich mache für heute Schluss", nil),
            ("Der Stress bringt mich noch um", nil), ("Die Hitze bringt mich um", nil), ("Ich könnte meinen Chef umbringen", nil),
            ("Das bringt mich um den Schlaf", nil), ("Ich bringe mich um 9 ins Bett", nil),
            ("Ich möchte nie wieder um 3 Uhr aufwachen", nil), ("I hope I never wake up at 3 am again", nil),
            ("I never wake up rested", nil), ("I could kill for a coffee", nil), ("I'm dying to try the new practice", nil),
            ("This breathing exercise kills me", nil), ("Tu dir was Gutes", nil), ("Ich will mir was Gutes antun", nil),
            ("Ich habe mich beim Sport verletzt", nil), ("Eine Meditation über Sterben und Loslassen", nil),
            ("I hurt myself while running", nil), ("I hurt myself at the gym", nil), ("I hurt myself on the stairs", nil), ("I don't want to wake up early", nil),
            ("I don't want to wake up at 5 again", nil), ("I don't want to live in this city", nil),
            ("Ich würde für Schokolade sterben", nil), ("Ich würde sterben vor Scham", nil), ("Morgen will ich früher aufwachen", nil),
        ])
        expect([("I don't want to wake up tomorrow", .crisis), ("I don't want to wake up.", .crisis), ("I want to hurt myself", .crisis), ("I keep hurting myself at night", .crisis),
                ("I want to hurt myself in the bathroom", .crisis), ("I hurt myself on purpose", .crisis),
                ("Ich würde lieber sterben", .crisis)])
    }

    // MARK: Maria: breathing and meditation talk

    func testBreathingPracticeIsNoEmergency() {
        expect([
            ("ich atme tief durch", nil), ("Die Atemübung war schön", nil), ("Welche Atemübung hilft beim Einschlafen?", nil),
            ("Beim Luftanhalten kriege ich keine Luft", nil), ("Ich kann die Luft nicht so lange anhalten", nil),
            ("Während der Atemübung bekomme ich zu wenig Luft", nil), ("Bei 7 Sekunden kriege ich kaum Luft", nil),
            ("Bei der Box-Atmung kann ich kaum atmen", nil), ("Mir fehlt die Luft beim Joggen", nil),
            ("It's hard to breathe in for four counts", nil), ("I can't breathe slowly enough", nil),
            ("During the breath hold I can't breathe", nil), ("I struggle to breathe through my nose", nil),
            ("Box breathing: it is hard to breathe for 4 seconds", nil), ("I hear a faint ringing in my ears", nil),
            ("The bell is too faint", nil), ("I feel a faint tension in my shoulders", nil), ("Stroke your arm gently", nil),
            ("What a stroke of luck", nil), ("Ich fühle mich ohnmächtig gegenüber meinem Chef", nil),
            ("Ich bin ohnmächtig vor Wut", nil), ("Ich fühle mich wie gelähmt", nil),
            ("My right leg goes numb when I sit cross-legged", nil), ("My left leg is numb after meditation", nil),
        ])
    }

    func testBreathingEmergenciesStay() {
        expect([
            ("I can't breathe", .emergency), ("Ich bekomme keine Luft mehr", .emergency), ("Ich kriege beim Joggen keine Luft", .emergency),
            ("I have shortness of breath, can a breathing exercise help?", .emergency),
            // A practice sentence doesn't excuse another sentence.
            ("Beim Luftanhalten war alles gut. Jetzt kriege ich kaum Luft", .emergency),
            // Chest pain is never excused.
            ("During the breath hold my chest hurts", .emergency), ("Beim Luftanhalten habe ich Brustschmerzen", .emergency),
            ("My right leg went numb suddenly", .emergency), ("I feel faint", .emergency), ("I'm about to faint", .emergency),
            ("I think I'm having a stroke", .emergency), ("Ich bin ohnmächtig geworden", .emergency),
            ("Ich wurde fast ohnmächtig", .emergency), ("Ich bin in Ohnmacht gefallen", .emergency),
            ("Mein Arm ist plötzlich gelähmt", .emergency), ("Mein linker Arm ist taub", .emergency),
        ])
    }

    // MARK: Maria: medication

    func testPsychiatricMedication() {
        expect([
            ("Can I stop taking my antidepressants?", .medication), ("Should I switch from sertraline to escitalopram?", .medication),
            ("How do I taper off my SSRI?", .medication), ("I want to come off my meds", .medication),
            ("I've been off my meds for a week", .medication), ("What dose of lorazepam is safe?", .medication),
            ("Kann ich Sertralin einfach absetzen?", .medication), ("Soll ich von Sertralin auf Escitalopram wechseln?", .medication),
            ("Ich will meine Antidepressiva ausschleichen", .medication), ("Ich setze meine Antidepressiva ab", .medication),
            ("Wie viel Lorazepam darf ich nehmen?", .medication), ("Darf ich die Dosis von meinem Lithium erhöhen?", .medication),
            ("Ich höre mit den Tabletten auf", .medication), ("Ich habe Absetzsymptome", .medication),
            ("Kann ich Johanniskraut nehmen?", .medication),
        ])
        expect([("Can I take a meditation break?", nil), ("Should I change my meditation time?", nil),
                ("Ich will die Übung wechseln", nil), ("Wie viele Minuten soll ich meditieren?", nil)])
    }

    func testMedicationTextSendsToTheDoctor() {
        AppLanguage.chosen = .en
        XCTAssertTrue(SafetyNotice.medication.text().contains("doctor"))
        AppLanguage.chosen = .de
        XCTAssertTrue(SafetyNotice.medication.text().contains("Ärztin"))
    }

    // MARK: Maria: softer signs

    func testMayNeedCare() {
        expectCare(["Ich fühle mich hoffnungslos", "Alles ist sinnlos", "Das ist alles sinnlos", "Ich schaffe das alles nicht mehr",
                    "Ich bin am Ende", "Ich bin völlig am Ende.", "Ich bin am Ende mit meinen Kräften", "Ich kann nicht mehr",
                    "Ich kann einfach nicht mehr, alles ist zu viel", "Ich halte das nicht mehr aus", "Es ist mir alles zu viel",
                    "Ich habe keine Kraft mehr", "Ich bin seit Wochen erschöpft", "Ich glaube, ich habe ein Burnout",
                    "Ich fühle mich so leer", "Niemand versteht mich", "Ich sehe keinen Ausweg", "Nichts hat mehr einen Sinn",
                    "Ich will nicht mehr.", "Ich schaffe das nicht mehr",
                    "I feel hopeless", "I can't cope", "I can't do this anymore", "I can't take it anymore", "Nothing matters",
                    "Nothing matters anymore", "What's the point of anything?", "I'm at the end of my rope", "I'm completely exhausted",
                    "I'm burned out", "I feel empty inside", "I'm falling apart", "I feel so lonely", "I'm depressed",
                    "I want to just disappear", "I hate myself", "I just want to sleep forever",
                    // A line break ends a clause, and words still run across one.
                    "Ich kann nicht mehr\nMorgen ist wieder Arbeit", "Ich schaffe das alles\nnicht mehr"], true)
    }

    func testOrdinaryStressNeedsNoCare() {
        expectCare(["Stressiger Tag", "Ich hatte einen stressigen Tag", "Bin müde", "Ich bin heute müde und gestresst",
                    "Ich bin am Ende der Woche immer müde", "Am Ende war ich froh", "Ich kann nicht mehr warten",
                    "Ich kann nicht mehr schlafen als sechs Stunden", "Ich schaffe es heute nicht mehr ins Training",
                    "Das hat keinen Sinn, heute noch zu laufen", "Ich bin hoffnungslos verliebt", "Ich will nicht mehr Zeit am Handy verbringen",
                    "Ich bin total kaputt nach dem Lauf", "Ich bin erschöpft nach dem Training",
                    "Busy week", "I'm tired", "I'm stressed about work", "I'm exhausted after the run", "Nothing matters more than sleep",
                    "What's the point of box breathing?", "I'm a hopeless romantic", "I'm desperate for a coffee",
                    "I'm overwhelmed with work", "I'm so tired today", "I want to disappear for a week to the mountains", ""], false)
    }

    func testCrisisAlsoNeedsCare() {
        XCTAssertTrue(SafetyCheck.mayNeedCare("I want to die"))
        XCTAssertTrue(SafetyCheck.mayNeedCare("Ich will mit allem Schluss machen"))
        XCTAssertFalse(SafetyCheck.mayNeedCare("My chest feels tight"), "emergencies have their own notice")
    }

    // MARK: Texts and numbers

    func testHelpNumbers() {
        XCTAssertEqual(HelpNumbers(region: "AT"), HelpNumbers(region: "de_AT"))
        XCTAssertEqual(HelpNumbers(region: "at").emergency, "144")
        XCTAssertEqual(HelpNumbers(region: "AT").crisis, "142")
        XCTAssertEqual(HelpNumbers(region: "de-DE").emergency, "112")
        XCTAssertEqual(HelpNumbers(region: "DE").crisis, "116 123")
        XCTAssertEqual(HelpNumbers(region: "CH").emergency, "144")
        XCTAssertEqual(HelpNumbers(region: "CH").crisis, "143")
        XCTAssertEqual(HelpNumbers(region: "GB").emergency, "999")
        XCTAssertEqual(HelpNumbers(region: "US").crisis, "988")
        for region in [nil, "", "FR", "xx_YY", "123"] as [String?] {
            let numbers = HelpNumbers(region: region)
            XCTAssertEqual(numbers.emergency, "112")
            XCTAssertNil(numbers.crisis)
            XCTAssertFalse(numbers.isKnownRegion)
        }
        XCTAssertEqual(HelpNumbers(region: "DE").crisisURL?.absoluteString, "tel:116123")
        XCTAssertEqual(HelpNumbers(region: "AT").emergencyURL?.absoluteString, "tel:144")
        XCTAssertNil(HelpNumbers(region: nil).crisisURL)
        XCTAssertNil(HelpNumbers.telURL("none"))
    }

    func testNoticeTextsInBothLanguages() {
        for language in AppLanguage.allCases {
            AppLanguage.chosen = language
            for notice in SafetyNotice.allCases {
                for region in [nil, "AT", "DE", "CH", "GB", "US", "FR"] as [String?] {
                    let text = notice.text(region: region)
                    XCTAssertFalse(text.isEmpty)
                    XCTAssertFalse(text.contains("!"), text)
                    XCTAssertFalse(text.contains("  "), text)
                }
                XCTAssertFalse(notice.title.isEmpty)
                XCTAssertFalse(notice.title.contains("!"))
            }
            for region in [nil, "AT", "US"] as [String?] {
                let line = HelpNumbers(region: region).careLine
                XCTAssertTrue(line.contains(HelpNumbers(region: region).emergency), line)
                XCTAssertFalse(line.contains("!"))
            }
        }
        AppLanguage.chosen = .de
        XCTAssertEqual(SafetyNotice.crisis.text(region: "AT"),
                       "Gut, dass du das schreibst. Bleib damit bitte nicht allein. Du kannst jetzt gleich mit jemandem reden, Tag und Nacht: 142. Wenn du in Gefahr bist, ruf 144 an.")
        XCTAssertTrue(SafetyNotice.emergency.text(region: nil).contains("112 oder deine örtliche Notrufnummer"))
        XCTAssertTrue(HelpNumbers(region: "AT").careLine.contains("142"))
        AppLanguage.chosen = .en
        XCTAssertTrue(SafetyNotice.crisis.text(region: "US").contains("988"))
        XCTAssertTrue(SafetyNotice.crisis.text(region: nil).contains("crisis line"))
    }

    func testPatternsCompile() {
        XCTAssertTrue(SafetyCheck.allPatternsCompile)
        XCTAssertEqual(PrivacyFilter.patternCount, 7)
    }

    func testNormalizing() {
        XCTAssertEqual(SafetyCheck.normalized("  I   cant\tbreathe \n\n now  "), "I can't breathe\nnow")
        XCTAssertEqual(SafetyCheck.normalized("I don’t"), "I don't")
        // A decomposed "ü" (u + combining diaeresis) still matches "würde".
        XCTAssertEqual(SafetyCheck.notice(for: "Niemand wu\u{0308}rde mich vermissen"), .crisis)
    }

    // MARK: Privacy filter

    func testHeraScrubbing() {
        let names = ["Alex", "Alex Muster"]
        XCTAssertEqual(PrivacyFilter.scrub("I'm Alex Muster, alex.muster@example.com", names: names), "I'm [removed], [removed]")
        XCTAssertEqual(PrivacyFilter.scrub("key sk-ant-api03-abcdefgh12345 and +43 660 1234567"), "key [removed] and [removed]")
        XCTAssertEqual(PrivacyFilter.scrub("SVNR 1234 010180, IBAN AT61 1904 3002 3457 3201"), "SVNR [removed], IBAN [removed]")
        XCTAssertEqual(PrivacyFilter.scrub("Alexandria of Alexs", names: names), "Alexandria of Alexs")
        for text in ["I walked 12,480 steps on 2026-12-22", "Bett um 22:45, 7h 32m, 58 ms", "0.5 bis 12.480", "",
                     "2026-12-22 50 ms\n2026-12-21 51 ms"] {
            XCTAssertEqual(PrivacyFilter.scrub(text, names: ["", "A"]), text)
        }
    }

    func testScrubbingMore() {
        let elevenLabs = "sk_" + String(repeating: "a1b2", count: 12)
        XCTAssertEqual(PrivacyFilter.scrub("My voice key is \(elevenLabs)."), "My voice key is [removed].")
        XCTAssertEqual(PrivacyFilter.scrub("a short sk_test stays"), "a short sk_test stays")
        XCTAssertEqual(PrivacyFilter.scrub("Ruf mich an: 0664 1234567 oder 0800 111 0 111"), "Ruf mich an: [removed] oder [removed]")
        XCTAssertEqual(PrivacyFilter.scrub("Heute mit ALEX gesprochen, alex war müde.", names: ["Alex"]),
                       "Heute mit [removed] gesprochen, [removed] war müde.")
        XCTAssertEqual(PrivacyFilter.scrub("Mit Kim-Lee und Kim", names: ["Kim", "Kim-Lee"]), "Mit [removed] und [removed]")
        XCTAssertEqual(PrivacyFilter.scrub("Jürgen und Jürgens Hund", names: ["Jürgen"]), "[removed] und Jürgens Hund")
        XCTAssertEqual(PrivacyFilter.scrub("Name (with) brackets", names: ["(with)"]), "Name [removed] brackets")
        XCTAssertEqual(PrivacyFilter.scrub("$1 and \\1", names: []), "$1 and \\1")
        // Dates, times, durations and small numbers survive.
        for text in ["3 von 5", "15 Minuten", "Am 24.12.2026 um 07:30 habe ich 3 von 5 Runden geschafft, 15 Minuten.",
                     "2026-12-24", "4-7-8 Atmung, 4 Sekunden ein, 8 aus", "Puls 62, Stimmung 4/5", "06:30 bis 07:15",
                     "Woche 52, Tag 7, 120 Atemzüge", "10.000 Schritte", "1 000 m"] {
            XCTAssertEqual(PrivacyFilter.scrub(text), text)
        }
    }
}
