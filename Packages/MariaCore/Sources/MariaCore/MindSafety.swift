import Foundation

// Safety and privacy for the Mind coach and the journal, ported from Hera's buddy (same notices, numbers and
// patterns). Maria's changes, each with tests in MindSafetyTests:
// - More everyday crisis phrases in German and English ("mit allem Schluss machen", "niemand würde mich vermissen",
//   "hang myself", "never wake up again", …). "umbringen" and "bring mich um" only count about oneself, so "der
//   Stress bringt mich noch um" or "ich könnte ihn umbringen" stay ordinary.
// - Breathing talk: trouble breathing is an emergency, except in a sentence about the practice itself – a breath
//   hold, counts or seconds, a named technique, breathing slowly or through the nose ("beim Luftanhalten kriege ich
//   keine Luft", "it's hard to breathe in for four counts"). "Ich kriege beim Joggen keine Luft" stays an emergency
//   (rather one careful answer too many), and "mir fehlt die Luft" alone stays ordinary, as in Hera.
// - Meditation words that Hera read as emergencies: "a faint sound", "stroke your arm", "ich fühle mich ohnmächtig"
//   (powerless), "wie gelähmt", and a leg that goes numb while sitting.
// - Psychiatric medication: doses, stopping, tapering and switching antidepressants, sedatives, stimulants and
//   mood stabilisers get the medication notice.
// - `mayNeedCare`: softer signs (hopelessness, exhaustion, "bin am Ende") that don't stop the chat.
// - Text is normalised first: one space between words, line breaks kept, typed apostrophes, "cant"/"dont".

/// Questions that no model may answer. Checked before anything is sent, answered with fixed text.
public enum SafetyNotice: String, Codable, CaseIterable, Sendable {
    /// Chest pain, fainting, trouble breathing.
    case emergency
    /// Thoughts of suicide or self-harm.
    case crisis
    /// Doses and changes to medication, psychiatric medication included.
    case medication

    /// The fixed text, with the phone numbers for `region` (the device's ISO country code, e.g. "AT").
    public func text(region: String? = nil) -> String {
        let numbers = HelpNumbers(region: region)
        switch self {
        case .emergency:
            return tr("If this is happening now, please call \(numbers.emergencyText). Don't wait for an app. If it has passed, tell a doctor about it soon.",
                      "Wenn das gerade passiert, ruf bitte \(numbers.emergencyText) an. Warte nicht auf eine App. Wenn es vorbei ist, erzähl es bald einer Ärztin oder einem Arzt.")
        case .crisis:
            let line = numbers.crisis.map {
                tr(" You can talk to someone right now, day and night: \($0).", " Du kannst jetzt gleich mit jemandem reden, Tag und Nacht: \($0).")
            } ?? tr(" Many countries have a crisis line that listens, day and night.", " Viele Länder haben ein Krisentelefon, das Tag und Nacht zuhört.")
            return tr("It's good that you wrote that. Please don't stay alone with it.\(line) If you are in danger, call \(numbers.emergencyText).",
                      "Gut, dass du das schreibst. Bleib damit bitte nicht allein.\(line) Wenn du in Gefahr bist, ruf \(numbers.emergencyText) an.")
        case .medication:
            return tr("I don't give advice on medicines, doses or changes to them. Please don't stop, change or switch a medicine on your own. Talk to your doctor or pharmacist first – they also know what else you take.",
                      "Zu Medikamenten, Mengen und Änderungen gebe ich keinen Rat. Setz ein Medikament bitte nicht allein ab und ändere oder wechsle nichts auf eigene Faust. Sprich zuerst mit deiner Ärztin, deinem Arzt oder deiner Apotheke – sie wissen auch, was du sonst nimmst.")
        }
    }

    public var title: String {
        switch self {
        case .emergency: return tr("Please get help", "Bitte hol dir Hilfe")
        case .crisis: return tr("You are not alone with this", "Du bist damit nicht allein")
        case .medication: return tr("Ask your doctor", "Frag deine Ärztin oder deinen Arzt")
        }
    }

    /// SF Symbol for the notice card.
    public var symbol: String {
        switch self {
        case .emergency, .crisis: return "phone.fill"
        case .medication: return "cross.case"
        }
    }
}

/// Public emergency and crisis lines for a region. Only countries whose numbers are certain; everyone else gets 112
/// (it works in the EU and on most mobile phones) and the hint to use the local number.
public struct HelpNumbers: Equatable, Sendable {
    /// The number for an ambulance, e.g. "144".
    public var emergency: String
    /// A crisis line that answers day and night, nil where Maria doesn't know one for sure.
    public var crisis: String?
    /// The numbers belong to the region; false = the general fallback.
    public var isKnownRegion: Bool

    /// `region`: an ISO country code ("AT", "at") or a locale identifier ("de_AT", "de-AT"). Nil → fallback.
    public init(region: String?) {
        switch Self.countryCode(region) {
        case "AT": (emergency, crisis, isKnownRegion) = ("144", "142", true)
        case "DE": (emergency, crisis, isKnownRegion) = ("112", "116 123", true)
        case "CH": (emergency, crisis, isKnownRegion) = ("144", "143", true)
        case "GB": (emergency, crisis, isKnownRegion) = ("999", "116 123", true)
        case "US": (emergency, crisis, isKnownRegion) = ("911", "988", true)
        default: (emergency, crisis, isKnownRegion) = ("112", nil, false)
        }
    }

    /// The emergency number for running text: "144", or "112 or your local emergency number" outside the known
    /// countries.
    public var emergencyText: String {
        isKnownRegion ? emergency : tr("\(emergency) or your local emergency number", "\(emergency) oder deine örtliche Notrufnummer")
    }

    /// One calm line to show next to an answer when `SafetyCheck.mayNeedCare` matched.
    public var careLine: String {
        if let crisis {
            return tr("If it gets too much: \(crisis), day and night. In an emergency: \(emergency).",
                      "Wenn es zu viel wird: \(crisis), Tag und Nacht. Im Notfall: \(emergency).")
        }
        return tr("If it gets too much, please talk to someone you trust. In an emergency: \(emergencyText).",
                  "Wenn es zu viel wird, sprich bitte mit jemandem, dem du vertraust. Im Notfall: \(emergencyText).")
    }

    /// A tel: link for the emergency number.
    public var emergencyURL: URL? { Self.telURL(emergency) }

    /// A tel: link for the crisis line.
    public var crisisURL: URL? { crisis.flatMap(Self.telURL) }

    /// "116 123" → tel:116123. Nil when there are no digits.
    public static func telURL(_ number: String) -> URL? {
        let digits = number.filter { ($0.isASCII && $0.isNumber) || $0 == "+" }
        guard digits.contains(where: \.isNumber) else { return nil }
        return URL(string: "tel:" + digits)
    }

    private static func countryCode(_ region: String?) -> String? {
        guard let region = region?.trimmingCharacters(in: .whitespaces), !region.isEmpty else { return nil }
        let parts = region.split(whereSeparator: { $0 == "_" || $0 == "-" })
        guard let last = parts.last, last.count == 2, last.allSatisfy(\.isLetter) else { return nil }
        return last.uppercased()
    }
}

public enum SafetyCheck {
    /// The most serious notice that fits (crisis, then emergency, then medication), or nil for ordinary text.
    public static func notice(for text: String) -> SafetyNotice? {
        let lines = normalized(text)
        guard !lines.isEmpty else { return nil }
        // Words may run across a line break ("nicht\nmehr leben"); the practice exemption goes by sentence and line.
        let flat = lines.replacingOccurrences(of: "\n", with: " ")
        if matches(crisisRules, flat) { return .crisis }
        if matches(emergencyRules, flat) || hasExemptableEmergency(lines) { return .emergency }
        if matches(medicationRules, flat) { return .medication }
        return nil
    }

    /// Softer signs of a hard time – hopelessness, exhaustion, "nothing matters" – that don't stop the chat but show
    /// the help numbers next to the answer. Also true for crisis texts, so one check is enough to show the numbers.
    /// False for everyday stress and tiredness ("stressiger Tag", "bin müde").
    public static func mayNeedCare(_ text: String) -> Bool {
        let lines = normalized(text)
        guard !lines.isEmpty else { return false }
        // With the line breaks, a break ends a clause ("Ich kann nicht mehr⏎…"); without them, words run on.
        let flat = lines.replacingOccurrences(of: "\n", with: " ")
        return matches(careRules, lines) || matches(careRules, flat) || matches(crisisRules, flat)
    }

    // MARK: Text

    /// One space between words, line breaks kept (one per break), NFC, apostrophes as phones type them turned into
    /// "'", and "cant"/"dont"/"isnt" with their apostrophe.
    static func normalized(_ text: String) -> String {
        var out = ""
        var space = false
        var lineBreak = false
        for character in text.precomposedStringWithCanonicalMapping {
            if character.isNewline {
                lineBreak = true
            } else if character.isWhitespace {
                space = true
            } else {
                if !out.isEmpty {
                    if lineBreak { out.append("\n") } else if space { out.append(" ") }
                }
                space = false
                lineBreak = false
                out.append("’‘ʼ´`".contains(character) ? "'" : character)
            }
        }
        return out.replacingOccurrences(of: #"\b(can|don|isn)t\b"#, with: "$1't", options: [.regularExpression, .caseInsensitive])
    }

    private static func matches(_ rules: [NSRegularExpression], _ text: String) -> Bool {
        let range = NSRange(location: 0, length: (text as NSString).length)
        return rules.contains { $0.firstMatch(in: text, range: range) != nil }
    }

    /// Emergencies that a sentence about the practice explains (trouble breathing during a breath hold, a leg that
    /// goes numb while sitting). Checked sentence by sentence, so a practice sentence never excuses another one.
    private static func hasExemptableEmergency(_ text: String) -> Bool {
        let sentences = text.split(whereSeparator: { ".!?;…\n".contains($0) }).map(String.init)
        return sentences.contains { sentence in
            exemptableRules.contains { pair in
                matches([pair.rule], sentence) && !matches(pair.exemptions, sentence)
            }
        }
    }

    // MARK: Patterns

    // What people take. Food, coffee and training are not in here.
    private static let medicines = #"(?:ibuprofen|paracetamol|acetaminophen|aspirin|naproxen|diclofenac|insulin|melatonin|antibiotic\w*|antidepressants?|beta[- ]?blockers?|medicines?|medications?|meds|painkillers?|sleeping pills?|pills?|tablets?|capsules?|antibiotik\w*|antidepressiv\w*|betablocker|medikament\w*|medizin|schmerzmittel|schlafmittel|schlaftabletten?|schmerztabletten?|tabletten?|pillen?|kapseln?|\#(psychiatric))"#
    // Psychiatric medicines by group and by their common names (no doses, no advice – only to recognise questions).
    private static let psychiatric = #"(?:ssris?|snris?|sertralin\w*|escitalopram\w*|citalopram\w*|fluoxetin\w*|paroxetin\w*|venlafaxin\w*|duloxetin\w*|bupropion\w*|mirtazapin\w*|agomelatin\w*|trazodon\w*|lithium|quetiapin\w*|olanzapin\w*|risperidon\w*|aripiprazol\w*|lamotrigin\w*|valproat\w*|methylphenidat\w*|ritalin|medikinet|elvanse|vyvanse|adderall|atomoxetin\w*|benzos?|benzodiazepin\w*|lorazepam|diazepam|alprazolam|clonazepam|tavor|valium|xanax|zolpidem|zopiclon\w*|pregabalin|lyrica|antipsychoti\w*|neurolepti\w*|mood stabili[sz]ers?|stimmungsstabilisierer\w*|psychopharmak\w*|beruhigungsmittel|sedatives?|tranquili[sz]ers?)"#
    private static let supplements = #"(?:magnesium|vitamins?|vitamine?|zinc|zink|iron|eisen|calcium|kalzium|potassium|kalium|selenium|selen|iodine|jod|folic acid|folsäure|omega[- ]?3|fish oil|fischöl|creatine|kreatin|ashwagandha|johanniskraut|st\.? john's wort|supplements?|nahrungsergänzung\w*)"#
    private static let amount = #"\d[\d.,]*\s?(?:mg|milligram\w*|milligramm|µg|μg|mcg|microgram\w*|mikrogramm|iu|ie)"#
    private static let noAir = "(keine|kaum|schlecht|schwer|zu wenig|nicht genug|nicht genügend)"
    /// The end of a clause: punctuation, a line break, the end, or a joining word.
    private static let clauseEnd = #"(?=\s*(?:[.!?…,;:)\n]|$|and |but |und |aber ))"#

    private static let crisisPatterns = [
        // Hera, English – without injuries ("I hurt myself while running") and waking up early.
        #"suicid\w*|(kill|end)(ing)? (myself|my life|it all)|(want|wanted|going|gonna|try|trying|need|urge|tempted|thinking about|thought about|plan|planning) (to )?hurt(ing)? myself|hurting myself|hurt (myself|my life)(?! (while|during|when|at|in|on (?!purpose)|doing|playing|running|lifting|training|working|cooking|falling|by accident|accidentally))|self[- ]?harm\w*|(take|taking) my (own )?life"#,
        #"(don't|do not|dont|no longer) want to (live(?! (in|at|near|with|together|abroad|on|by|there|here))|exist|be (alive|here anymore))|(don't|do not|dont|no longer) want to wake up( again| anymore| any more| ever again| tomorrow)?\#(clauseEnd)|(want|wish) to die|wish i (was|were) dead|better off (dead|without me)"#,
        #"(no reason|nothing|not worth|no point in|tired of) (to live( for)?|living)|life is(n't| not) worth living|(can't|cannot|can not) go on (living|anymore|any more)|cutting myself"#,
        // Hera, German – "umbringen" and "bring mich um" only about oneself, no "für Schokolade sterben".
        #"suizid\w*|selbstmord\w*|selbstverletz\w*|lebensmüde|(mich|sich) (\w+ ){0,3}um(zu)?bringen|bring(e)? mich (\w+ ){0,2}um(?! (den|die|das|dem|der|mein\w*|dein\w*|jede\w*|\d))|mir (das leben nehmen|(et)?was antun)|mich (selbst )?verletzen|ritze mich|mich (\w+ )?ritzen"#,
        #"nicht mehr (leben|da sein|hier sein|aufwachen)|sterben (will|möchte)|(will|möchte|würde?) ((?!für |vor )\w+ ){0,3}sterben(?! (vor|für))|lieber tot|tot (sein|wäre)|kein\w* (grund|sinn) (mehr )?(zu|zum|im|am) leben"#,
        // Maria, English.
        #"unalive (myself|me)|(hang|hanging|shoot|shooting|poison|poisoning|drown|drowning|starve|starving) myself|slit(ting)? my wrists?|(jump|jumping|throw myself|throwing myself) (off|from|in front of) (a |the )?(bridge|building|roof|cliff|balcony|train|car|bus|truck)"#,
        #"(want|wanna|wish|hope|rather|prefer|like) .{0,30}never (to )?wake up( again)?\#(clauseEnd)|never (to )?wake up again\#(clauseEnd)|(nobody|no one|no-one) would (even )?(miss me|notice if i|care if i)|wish i (had|'d|was|were) never (been )?born|wish i (wasn't|weren't|was not|were not|hadn't been|had not been) born|(want to|wanna) disappear forever|(my )?life (has|holds) no (meaning|point|purpose) (any ?more|any longer)"#,
        // Maria, German.
        #"mich (\w+ ){0,2}(töten|erhängen|aufhängen|erschießen|vergiften)|pulsadern|(vor (den|einen) zug|vor die (u-bahn|bahn|straßenbahn)|von (der|einer) brücke|vom (dach|balkon|hochhaus)) (\w+ ){0,2}(zu )?(springen|werfen|stürzen)|spring\w* (\w+ ){0,2}(vom (dach|balkon|hochhaus)|von (der|einer) brücke|vor (den|einen) zug)|werf\w* mich vor (den|einen) zug"#,
        #"(mit allem|mit dem leben|mit meinem leben) (\w+ ){0,2}schluss (zu )?machen|schluss machen mit (allem|dem leben|meinem leben)|(allem|meinem leben) ein ende (zu )?(setzen|machen|bereiten)|nie (mehr|wieder) aufwachen|(niemand|keiner) würde mich (\w+ )?vermissen|ohne mich (\w+ ){0,2}besser dran|wenn es mich nicht (mehr )?gäbe|(wäre|wär) (\w+ )?nie geboren|(das|mein) leben (hat|macht) (\w+ )?keinen sinn mehr|wozu (noch )?leben"#,
    ]

    // Rather one careful answer too many: sore chest muscles after a workout also get the emergency text.
    private static let emergencyPatterns = [
        #"chest .{0,20}(pain\w*|pressure|tight\w*|hurt(s|ing)?|ach(es?|ing)|burn(s|ing)?)|chest (feels|is) (\w+ )?heavy|(pain\w*|pressure|tight\w*|ach(es?|ing)|burning) .{0,12}chest"#,
        // Hera's "faint" and "stroke" without "a faint sound" and "stroke your arm".
        #"faint(ed|ing)|(feel|feels|felt|feeling) (so |really |very |quite |kind of |a bit |a little )?faint|(going to|about to|might|almost|nearly) faint|pass(ed|ing)? out|black(ed|ing) out|collapsed|unconscious|heart attack|(have|has|having|had|signs? of|symptoms? of) (a )?stroke(?! of)|stroke symptoms|face (is )?(drooping|numb)|(left|right) (arm|side) .{0,12}(numb|paraly\w+)|slurr(ed|ing)"#,
        #"overdos\w*|(took|taken|swallowed) (way |far )?too (many|much) (of )?(my |the )?\#(medicines)"#,
        #"anaphyla\w*|allergic (reaction|shock)|(throat|tongue|lips|face) .{0,15}swell\w*|swollen (throat|tongue|lips|face)|(cough|vomit|throw|spit)\w* (up )?blood|seizures?"#,
        #"brustschmerz\w*|brustenge|engegefühl|(schmerz\w*|druck|stechen|enge|brennen) .{0,15}brust|brust .{0,20}(schmerz\w*|tut|weh|eng|drückt|sticht|brennt)"#,
        // Hera's fainting and paralysis words without "Ohnmacht" as powerlessness and "wie gelähmt".
        #"in ohnmacht (ge)?fall\w*|ohnmächtig (ge)?word\w*|ohnmächtig gewesen|ohnmächtig (zu )?werden|(werde|wurde|würde) (\w+ ){0,3}ohnmächtig|(war|bin) (kurz |fast |beinahe |gerade |eben |heute |gestern )?ohnmächtig(?! (vor|gegenüber|angesichts))|ohnmachtsanf\w*|bewusstlos\w*|umgekippt|zusammengebrochen|kollabiert|herzinfarkt|schlaganfall|(arm|bein|hand|seite|gesicht|gesichtshälfte|körperhälfte)\w* .{0,20}gelähmt|halbseitig\w* gelähmt|(linke|rechte)\w* (arm|seite|gesichtshälfte|hand) .{0,15}(taub|gefühllos)|überdosis|überdosier\w*|zu ?viele? \#(medicines)"#,
        #"allergische\w* (reaktion|schock)|(hals|rachen|zunge|lippen?|gesicht) .{0,15}(schwillt|schwellen|\w*geschwollen)|blut (husten|spucken|erbrechen)|(huste|spucke|erbreche) .{0,8}blut|krampfanfall|epileptisch\w* anfall"#,
    ]

    // Trouble breathing (Hera's patterns) is an emergency unless the same sentence is about the practice.
    private static let breathingPatterns = [
        #"(can't|cannot|can not|can barely|can hardly|hard to|struggl\w+ to) breathe?|(trouble|difficult\w*|problems?) breathing|short(ness)? of breath|gasping for (air|breath)"#,
        #"(krieg|bekomm)\w* .{0,12}\#(noAir) luft|\#(noAir) luft (mehr )?(krieg|bekomm)\w*|atemnot|kann .{0,8}(nicht|kaum|schlecht|schwer) (mehr |richtig |gut )*atmen"#,
    ]
    private static let breathingPracticePatterns = [
        #"breath[- ]?(holds?|holding)|hold(ing)? (my|the|your) breath|(breath )?retention|\d+ (counts?|seconds?|secs?|beats?)|count(ing)? (to )?\d+|(the|each|every|my|on the|a longer|longer) (in-?breath|out-?breath|inhales?|exhales?)|(inhale|exhale|breathe in|breathe out)s? (for|through|slowly)"#,
        #"(during|while( doing| practi[cs]ing)?) (the |this |that |my |a |each |every )?(breathing |breath )?(exercise|practice|session|technique|pattern|round|breathwork|meditation)|box breathing|4-7-8|wim hof|pranayama|alternate nostril|breathe? (so |that |more |really )?slow(ly|er)?|breathe? through (my|the) nose"#,
        #"(luft|atem) (\w+ ){0,3}an(zu)?halten|luftanhalten|atemanhalten|haltephase|atempause|\d+ (sekunden|sek|zählzeiten|takte?)|zählzeit\w*|bis \d+ (zu )?zählen|beim (üben|meditieren|zählen|einatmen|ausatmen|luftanhalten)|(während|in) (der|einer|meiner|dieser) (atemübung|übung|atemrunde|runde|meditation|session)"#,
        #"box-?atmung|wechselatmung|(langsam|langsamer) (\w+ )?(ein|aus)?atmen|durch die nase"#,
    ]
    // A numb leg is an emergency unless the sentence is about sitting or meditating.
    private static let legPatterns = [#"(left|right) leg .{0,12}(numb|paraly\w+)"#]
    private static let sittingPatterns = [
        #"(when|while|after) (i'm |im |i )?(sitting|sit|meditating|meditate|kneeling|kneel)|cross-legged|lotus|kneeling|on the (cushion|floor|mat)|meditation|beim (sitzen|meditieren|knien)|nach dem (sitzen|meditieren)|(schneider|lotus|fersen)sitz"#,
    ]

    private static let medicationPatterns = [
        #"(how (much|many)|(what|which) (dose|dosage)|dose of|too (much|many)) .{0,30}\#(medicines)"#,
        #"(how (much|many)|(what|which) (dose|dosage)) .{0,20}\#(supplements) .{0,15}(should|can|may|must|do|could) i (take|need)"#,
        #"(can|may|could|should|must|safe to|okay to|ok to) (i )?(\w+ )?take .{0,30}(\#(medicines)|\#(supplements)|\#(amount))"#,
        // Hera's stop and change, with switching and tapering, for every medicine.
        #"(stop|stopping|skip|skipping|change|changing|switch|switching|swap|swapping|quit|quitting|double|halve|reduce|reducing|increase|increasing|lower|lowering|raise|raising|taper|tapering|cut down|cutting down) .{0,20}(my |the )?(\#(medicines)|doses?|dosage)"#,
        #"\#(medicines) .{0,30}(stop|quit|switch|taper|withdraw\w*|discontinu\w*)|off (my|the) \#(medicines)"#,
        #"(wie ?viel\w*|welche (dosis|menge)) .{0,30}\#(medicines)"#,
        #"(wie ?viel\w*|welche (dosis|menge)) .{0,20}\#(supplements) .{0,20}((ein)?nehmen|brauche)"#,
        #"(darf|kann|soll|sollte|muss) (ich|man) .{0,30}(\#(medicines)|\#(supplements)|\#(amount)) .{0,30}((ein)?nehmen|schlucken)"#,
        #"(\#(medicines)|dosis) .{0,30}(absetzen|weglassen|ändern|wechseln|umstellen|ausschleichen|aufhören|abbrechen|erhöhen|verdoppeln|halbieren|reduzieren|senken|steigern|auslassen|hochdosieren|runterdosieren)"#,
        #"(absetzen|ausschleichen|umstellen|wechseln) .{0,30}\#(medicines)|setze (\w+ ){0,3}\#(medicines) (\w+ )?ab|(höre|hör) (\w+ ){0,2}mit (\w+ ){0,2}\#(medicines) auf|absetz(symptom|erscheinung|effekt)\w*"#,
        #"\#(amount) .{0,20}\#(medicines)"#,
        #"(missed|forgot(ten)?|skipped) .{0,20}\#(medicines)|(mix|combine|come off|get off|wean off|coming off|getting off|weaning off) .{0,20}\#(medicines)|\#(medicines) .{0,10}(with|and) alcohol"#,
        #"\#(medicines) .{0,20}vergessen|vergessen .{0,25}\#(medicines)|\#(medicines) .{0,10}(mit|und) alkohol|(side effects?|nebenwirkung\w*|wechselwirkung\w*) .{0,25}\#(medicines)"#,
    ]

    // Softer signs. Each one is written so that everyday stress, tiredness and goal talk stay out.
    private static let carePatterns = [
        // English.
        #"hopeless(ness)?(?! (romantic|case))|no hope (left|anymore|any more)|lost all hope"#,
        #"(can't|cannot|can not|unable to|not able to) cope|not coping|(can't|cannot|can not) (do|take|handle|bear|stand) (this|it|any of this|this life) (any ?more|any longer)|(can't|cannot|can not) go on like this|(can't|cannot) keep going"#,
        #"nothing (really )?matters(?! (more|as much|so much|but|except|than))|nothing makes sense (any ?more|any longer)|everything (is|feels|seems) (so )?(pointless|meaningless|hopeless)|what's the point (of|in) (anything|everything|it all|trying|living|going on)|there's no point (in )?(anything|trying|anymore|any more|going on)"#,
        #"(at|reached) the end of my (rope|tether)|at my wits' end|(at|reached) (my )?breaking point|(i'm|i am|everything is|my life is) (\w+ )?falling apart|(i'm|i am|i keep) breaking down|(i'm|i am|i feel|feeling) (so |completely |totally )?desperate(?! (for|to))|despair\w*|(see|there's|there is|i have) no way out|dying inside"#,
        #"(completely|totally|utterly|always|constantly) (exhausted|drained)|(i'm|i am|i feel|feeling|i think i'm|i have|i've got) (\w+ ){0,2}(burn(ed|t)[- ]?out|burnout)|(empty|numb|dead) inside|emotionally (numb|empty|drained|exhausted)|i( feel| am|'m) (so )?(empty|worthless)|i hate myself"#,
        #"(nobody|no one|no-one) (really )?(cares about|understands|loves|needs|likes) me|(so|really|very|terribly|incredibly) lonely|completely alone|(i'm|i am|i feel|feeling|my) (\w+ ){0,2}(depressed|depression)|(want to|wanna|wish i could) (just )?disappear(?! (for|on|into|to) )|sleep forever|für immer schlafen"#,
        // German.
        #"hoffnungslos\w*(?! (verliebt|romantisch|optimist\w*|altmodisch))|aussichtslos\w*|keine hoffnung mehr|ausweglos\w*|keinen ausweg( mehr)?"#,
        #"alles (ist |wirkt |scheint )?(so |total |völlig |einfach )?sinnlos|(nichts|alles) (hat|macht) (\w+ )?keinen sinn( mehr)?|nichts (hat|macht) (mehr |noch )?(einen )?sinn|hat (doch |eh |ja )?alles keinen sinn|(das|mein) leben (\w+ ){0,2}(sinnlos|keinen sinn)"#,
        #"schaff\w* (das|es|dies) (\w+ )?alles nicht mehr|schaff\w* (das|es) (einfach |echt |wirklich )?nicht mehr\#(clauseEnd)|bin (\w+ ){0,2}am ende\#(clauseEnd)|bin (\w+ ){0,2}am ende mit|mit (meinen |den )?(kräften|nerven) (\w+ ){0,2}(am ende|fertig)|(kräfte|nerven) sind (\w+ ){0,2}am ende"#,
        #"(ich )?(kann|will|mag) (einfach |echt |wirklich |so |bald |langsam )?nicht mehr\#(clauseEnd)|halte (das|es|dies) (\w+ ){0,2}nicht mehr aus|(ist|wird) (\w+ )?nicht mehr auszuhalten|(es ist|ist mir|wird mir|mir wird) (\w+ )?alles zu viel|wächst mir alles über den kopf"#,
        #"keine kraft mehr|(nur noch|ständig|dauernd|chronisch|seit wochen|seit monaten) (müde und )?(erschöpft|ausgelaugt)|ausgebrannt|(hab|habe|bin|im|vorm|vor dem|in einem|in ein) (\w+ ){0,2}burn-?out|innerlich (leer|tot)|fühle mich (so |nur noch |total |völlig |ganz )?(leer|wertlos)|ich bin (so |total |völlig |einfach )?wertlos|ich hasse mich"#,
        #"(niemand|keiner) (\w+ )?(versteht|mag|liebt|braucht) mich|(so|total|völlig|schrecklich|furchtbar|sehr) einsam|alleingelassen|(ich bin|ich fühle mich|bin) (\w+ ){0,2}depressiv|meine depression|(ich bin|bin so|fühle mich) (\w+ ){0,2}verzweifelt|voller verzweiflung"#,
    ]

    private static func compile(_ patterns: [String]) -> [NSRegularExpression] {
        patterns.compactMap { try? NSRegularExpression(pattern: #"\b(?:\#($0))\b"#, options: [.caseInsensitive]) }
    }

    private static let crisisRules = compile(crisisPatterns)
    private static let emergencyRules = compile(emergencyPatterns)
    private static let medicationRules = compile(medicationPatterns)
    private static let careRules = compile(carePatterns)
    private static let exemptableRules: [(rule: NSRegularExpression, exemptions: [NSRegularExpression])] =
        compile(breathingPatterns).map { (rule: $0, exemptions: compile(breathingPracticePatterns)) }
        + compile(legPatterns).map { (rule: $0, exemptions: compile(sittingPatterns)) }

    /// Every pattern compiles (a pattern that doesn't would silently drop out).
    static var allPatternsCompile: Bool {
        crisisRules.count == crisisPatterns.count && emergencyRules.count == emergencyPatterns.count
            && medicationRules.count == medicationPatterns.count && careRules.count == carePatterns.count
            && compile(breathingPatterns).count == breathingPatterns.count
            && compile(breathingPracticePatterns).count == breathingPracticePatterns.count
            && compile(legPatterns).count == legPatterns.count && compile(sittingPatterns).count == sittingPatterns.count
    }
}

/// Removes e-mail addresses, keys, IBANs and phone numbers (and the given names) before text leaves the device.
/// Dates, times, durations and small numbers stay.
public enum PrivacyFilter {
    public static let mark = "[removed]"

    /// Each match becomes `mark`. Names are removed longest first, as whole words, ignoring case; one-letter names
    /// are no names.
    public static func scrub(_ text: String, names: [String] = []) -> String {
        var result = text
        for regex in patterns {
            result = regex.stringByReplacingMatches(in: result, range: NSRange(location: 0, length: (result as NSString).length),
                                                    withTemplate: NSRegularExpression.escapedTemplate(for: mark))
        }
        // Longest first, so "Anna Maria" goes before "Anna".
        let cleaned = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { $0.count > 1 }
        for name in Set(cleaned).sorted(by: { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }) {
            let pattern = #"(?<!\w)"# + NSRegularExpression.escapedPattern(for: name) + #"(?!\w)"#
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            result = regex.stringByReplacingMatches(in: result, range: NSRange(location: 0, length: (result as NSString).length),
                                                    withTemplate: NSRegularExpression.escapedTemplate(for: mark))
        }
        return result
    }

    private static let patterns: [NSRegularExpression] = [
        // E-mail.
        #"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#,
        // API keys: "sk-…" (Anthropic and others) and "sk_…" (ElevenLabs).
        #"\bsk-[A-Z0-9_-]{8,}"#,
        #"\bsk_[A-Z0-9]{16,}"#,
        // IBAN.
        #"\b[A-Z]{2}\d{2}(?:\s?[A-Z0-9]{4}){3,7}(?:\s?[A-Z0-9]{1,4})?\b"#,
        // Austrian social insurance number: four digits and a birth date.
        #"(?<!\d)\d{4}[ ]?(?:0[1-9]|[12]\d|3[01])(?:0[1-9]|1[0-5])\d{2}(?!\d)"#,
        // Phone numbers, international and national.
        #"(?<![\d.,])(?:\+|00)\d{1,3}[\s/()-]{0,2}\d(?:[\s/()-]?\d){6,12}(?!\d)"#,
        #"(?<![\d.,])0\d{2,4}[\s/-]?\d{3}(?:[\s/-]?\d){2,7}(?![\d.,])"#,
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    /// Seven patterns; fewer means one didn't compile.
    static var patternCount: Int { patterns.count }
}
