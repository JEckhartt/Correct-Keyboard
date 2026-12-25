import Foundation

/// The Dutch d/t/dt rules. They look at the sentence so far, one word at a time, and stay silent
/// unless the words around the verb settle it.
///
/// A verb can be judged at three moments: as soon as it is typed ("ik wordt"), when the next word is
/// known ("dat vind | hij"), or when the sentence ends ("wat vindt je?").
struct DutchVerbEndings {
    typealias Token = GrammarChecker.Token

    /// The current sentence, up to and including the word just finished.
    let tokens: [Token]
    /// The user just typed . ? ! , : ; or return, so nothing follows the last word in this clause.
    let closing: Bool

    enum Certainty { case sure, likely }
    struct Verdict {
        let index: Int
        let word: String
        let certainty: Certainty
        let message: String
    }

    // MARK: Word classes

    static let perfect: Set<String> = ["heb", "hebt", "heeft", "hebben", "had", "hadden", "ben", "bent", "is", "zijn", "was", "waren"]
    static let passive: Set<String> = ["word", "wordt", "worden", "werd", "werden", "geworden", "geweest"]
    static let auxiliaries = perfect.union(passive)
    /// A participle can also lean on these: "dat bedoeld lijkt", "die verteld moet worden".
    static let clusterVerbs = auxiliaries.union([
        "moet", "moeten", "moest", "moesten", "kan", "kunnen", "kon", "konden", "mag", "mogen", "mocht", "zal", "zullen", "zou", "zouden",
        "wil", "willen", "wilde", "wou", "hoeft", "blijft", "bleef", "blijven", "blijkt", "bleek", "lijkt", "leek", "raak", "raakt", "raakte", "raken",
        "krijgt", "kreeg", "krijgen", "staat", "stond", "staan", "gaat", "ging", "gaan", "komt", "kwam", "voelt", "voelde", "wordende", "zijnde", "te", "en", "of", "door", "als", "hebbende"
    ])
    /// Starts a new clause, so what comes before it says nothing about the verb after it.
    static let openers: Set<String> = [
        "dat", "die", "als", "omdat", "en", "maar", "of", "want", "wat", "wie", "toen", "terwijl", "zodat", "nadat", "voordat", "totdat",
        "hoewel", "waar", "wanneer", "hoe", "waarom", "dus", "indien", "zodra", "zoals", "dan", "tenzij", "mits", "sinds", "doordat", "waarbij",
        "waarin", "waarop", "waarvan", "waarmee", "waarvoor", "waardoor", "waaruit", "waarna", "welke", "welk", "hoeveel", "hoelang", "tot",
        "zolang", "alsof", "naarmate", "ofwel"
    ]
    static let coordinators: Set<String> = ["en", "maar", "want", "of", "dus"]
    /// Always the subject, wherever they stand.
    static let fixedSubjects: Set<String> = ["hij", "jij", "men"]
    /// Subject, unless "ik/jij/…" follows the verb: "dat vind ik".
    static let looseSubjects: Set<String> = [
        "zij", "ze", "het", "dat", "dit", "die", "deze", "wie", "er", "alles", "niets", "iets", "iedereen", "niemand", "iemand", "wat", "ie"
    ]
    static let determiners: Set<String> = [
        "de", "het", "een", "mijn", "jouw", "zijn", "haar", "ons", "onze", "hun", "deze", "die", "dit", "dat", "elke", "elk", "iedere", "ieder", "geen", "m'n", "z'n", "d'r", "uw"
    ]
    static let prepositions: Set<String> = [
        "voor", "bij", "met", "van", "aan", "op", "over", "naar", "tegen", "door", "zonder", "achter", "in", "om", "tussen", "uit", "onder", "tot", "per", "sinds", "volgens"
    ]
    static let firstAndSecond: Set<String> = ["ik", "'k", "k", "je", "jij", "jullie", "we", "wij"]
    /// "Wat vindt je", "daar wordt je": with nothing but these before the verb, "je" is the subject.
    static let inversionOpeners: Set<String> = [
        "wat", "hoe", "waar", "waarom", "wanneer", "hier", "daar", "dan", "nu", "morgen", "vandaag", "vanavond", "soms", "nooit", "altijd", "zo",
        "toen", "straks", "later", "eerst", "waarvan", "waarmee", "hoelang", "hoeveel", "misschien", "eigenlijk", "anders", "en", "maar", "of", "want", "dus", "ook", "al", "vaak", "echt", "toch"
    ]
    /// After "vindt je …" these show that "je" is not "jouw": "vindt je het" against "vindt je moeder".
    static let notAfterPossessive: Set<String> = [
        "het", "dat", "dit", "er", "ervan", "erop", "erbij", "ermee", "erover", "ook", "niet", "nu", "nog", "een", "de", "wel", "mij", "me", "hem", "ons", "hen", "ze",
        "die", "deze", "hier", "daar", "morgen", "vandaag", "vanavond", "straks", "toch", "dan", "al", "even", "zo", "in", "op", "aan", "van", "met", "bij",
        "voor", "om", "als", "geen", "iets", "niks", "niets", "alles", "weer", "soms", "altijd", "nooit", "echt", "zelf", "je", "leuker", "leuk", "mooi", "beter", "te"
    ]
    static let interjections: Set<String> = [
        "ja", "nee", "haha", "hahaha", "oke", "oké", "ok", "sorry", "hoi", "hey", "nou", "eh", "lol", "joh", "tja", "ach", "oh", "goh", "graag", "alsjeblieft", "alstublieft", "aub"
    ]
    /// xd is an adjective often enough to leave these alone after "het/dat/die".
    static let adjectives: Set<String> = [
        "beken", "vermoei", "verwen", "verwar", "verbaas", "vereer", "bedroef", "verlief", "vertrouw", "bepaal", "verveel", "ervaar", "gewen", "gemeen",
        "bewaar", "bezeer", "beroem", "verheug", "bezorg", "beperk", "getrouw", "gehandicap", "beschaaf", "begaaf", "bejaar", "geleer",
        "verontwaardig", "verwonder", "verbitter", "verslaaf", "verlam", "ontroer", "ontstem", "verdoof", "benieuw", "benauw"
    ]

    /// Verbs that take a participle without being auxiliaries: "krijg ik betaald", "hij raakte vermoeid".
    static let leaningVerbs: Set<String> = [
        "krijg", "krijgt", "kreeg", "krijgen", "kregen", "raak", "raakt", "raakte", "raken", "raakten", "lijk", "lijkt", "leek", "lijken", "leken",
        "blijk", "blijkt", "bleek", "blijken", "bleken", "blijf", "blijft", "bleef", "blijven", "bleven", "voel", "voelt", "voelde", "voelen",
        "zag", "zagen", "zie", "ziet", "zien", "schijnt", "scheen", "kom", "komt", "kwam", "komen", "kwamen", "sta", "staat", "stond", "staan",
        "lig", "ligt", "lag", "vind", "vindt", "vond", "acht", "moet", "moest", "kan", "kon", "mag", "wil", "zal", "zou", "gelieve", "goed"
    ]
    /// Clauses that start like this have their verb at the end: "dat hij zich dat nog herinnert".
    static let verbFinalOpeners: Set<String> = [
        "dat", "omdat", "als", "terwijl", "zodat", "nadat", "voordat", "totdat", "hoewel", "zodra", "zoals", "tenzij", "doordat", "indien", "of", "toen"
    ]
    static let pluralSubjects: Set<String> = ["we", "wij", "jullie", "ze", "zij", "deze", "die"]

    // MARK: Verb forms

    private enum Form {
        case bareStem(String)       // word, vind (stem only, never a participle)
        case doubleStem(String)     // besteed (stem and participle)
        case stemT(String)          // wordt, vindt, besteedt
        case participle(String)     // verteld → x = vertel
        case present(String)        // vertelt → x = vertel
    }

    private static func form(_ word: String) -> Form? {
        if word.hasSuffix("dt") {
            let stem = String(word.dropLast())
            return DutchVerbs.stems.contains(stem) || DutchVerbs.participleStems.contains(stem) || DutchVerbs.nounStems.contains(stem) ? .stemT(stem) : nil
        }
        if word.hasSuffix("d") {
            if DutchVerbs.stems.contains(word) { return .bareStem(word) }
            if DutchVerbs.participleStems.contains(word) { return .doubleStem(word) }
            let x = String(word.dropLast())
            return DutchVerbs.homophones.contains(x) ? .participle(x) : nil
        }
        if word.hasSuffix("t") {
            let x = String(word.dropLast())
            return DutchVerbs.homophones.contains(x) ? .present(x) : nil
        }
        return nil
    }

    // MARK: Looking around

    private func clauseStart(_ i: Int) -> Int {
        var k = i
        while k > 0, !tokens[k - 1].endsClause { k -= 1 }
        return k
    }

    private func word(_ i: Int) -> String? { tokens.indices.contains(i) ? tokens[i].word : nil }

    /// "ik" is around as the subject: "als ik je vind", "wat ik de hele dag vind".
    private func ikGoverns(_ i: Int) -> Bool {
        let start = clauseStart(i)
        for k in stride(from: i - 1, through: start, by: -1) {
            if ["ik", "'k"].contains(tokens[k].word) { return true }
            guard DutchVerbEndings.openers.contains(tokens[k].word) else { continue }
            // "ik die misleidend vind", "als ik dat vind": an object, not a new clause.
            let isObject = ["die", "dat", "wat"].contains(tokens[k].word) && (k == i - 1 || (k > start && tokens[k - 1].word == "ik"))
            if !isObject { return false }
        }
        return false
    }

    private enum Helper { case none, clear, doubtful }

    /// An auxiliary earlier in the clause asks for a participle: "het is vandaag gebeurd".
    private func auxiliary(before i: Int) -> Helper {
        let start = clauseStart(i)
        // "… hoeveel hij verdient": a subject right before the verb makes it the main verb,
        // unless the auxiliary comes right before that ("heeft hij verteld").
        if i - 1 >= start, ["hij", "jij", "men", "ze", "zij", "u", "het", "iemand", "iedereen", "niemand", "je"].contains(tokens[i - 1].word),
           i - 2 < start || !DutchVerbEndings.auxiliaries.contains(tokens[i - 2].word), !(tokens[i - 1].word == "het" || tokens[i - 1].word == "je") {
            return .none
        }
        for k in stride(from: i - 1, through: max(start, i - 10), by: -1) {
            let w = tokens[k].word
            // "de wreedheid van IS": an abbreviation.
            if DutchVerbEndings.auxiliaries.contains(w), tokens[k].raw != tokens[k].raw.uppercased() {
                // "zijn moeder vertelt": his, not are.
                if w == "zijn", k < i - 1 {
                    let around = [word(k - 1), k + 1 < i ? word(k + 1) : nil].compactMap { $0 }
                    guard around.contains(where: { ["we", "wij", "jullie", "ze", "zij", "er", "die"].contains($0) }) else { continue }
                }
                // "als het koud is | verandert alles": the auxiliary may close its own clause.
                // It already has its participle: "als het wordt doorgevoerd | betekent dat …".
                if tokens[(k + 1)..<i].contains(where: { t in
                    t.word.count > 5 && (t.word.hasSuffix("d") || t.word.hasPrefix("ge") && (t.word.hasSuffix("t") || t.word.hasSuffix("en")))
                }) { return .doubtful }
                // "schuldgevoel hebben | verandert niets": an infinitive as the subject.
                if k == i - 1, k > start, w == "hebben" || w == "worden", let before = word(k - 1),
                   !DutchVerbEndings.pluralSubjects.contains(before), !before.hasSuffix("en"), !before.hasSuffix("s") { return .doubtful }
                if k == i - 1, let opener = (start..<k).last(where: { DutchVerbEndings.openers.contains(tokens[$0].word) }), opener < k - 1 {
                    return .doubtful
                }
                return .clear
            }
            if DutchVerbEndings.openers.contains(w) {
                // "wie heeft dat betaald", "wat is die veranderd": a pronoun, not a new clause.
                if ["dat", "die"].contains(w), k > start, DutchVerbEndings.auxiliaries.contains(tokens[k - 1].word) { continue }
                return .none
            }
        }
        return .none
    }

    /// Anything earlier in the clause that could still want a participle. Wider than `auxiliary`, because
    /// it guards the opposite change: "betaald" only becomes "betaalt" when nothing asks for "betaald".
    private func mayBeParticiple(_ i: Int) -> Bool {
        let start = clauseStart(i)
        // A question or a main clause that opens with the auxiliary: "heb je hun dat echt verteld".
        if start < i, DutchVerbEndings.auxiliaries.contains(tokens[start].word) { return true }
        for k in stride(from: i - 1, through: start, by: -1) {
            let w = tokens[k].word
            if DutchVerbEndings.auxiliaries.contains(w) || DutchVerbEndings.leaningVerbs.contains(w) { return true }
            if ["omdat", "terwijl", "zodat", "maar", "want", "nadat", "voordat"].contains(w) { return false }
            if w == "dat", k + 1 < i, k > start, !DutchVerbEndings.auxiliaries.contains(tokens[k - 1].word),
               !["me", "mij", "je", "jou", "hem", "haar", "ons", "hun", "jullie", "u"].contains(tokens[k - 1].word) { return false }
        }
        return false
    }

    /// In "dat hij zich dat nog …" the verb still has to come. Returns whose verb it is.
    private enum FinalSubject { case ik, singular }

    private func verbFinalSubject(_ i: Int) -> FinalSubject? {
        let start = clauseStart(i)
        guard let opener = (start..<i).last(where: {
            DutchVerbEndings.verbFinalOpeners.contains(tokens[$0].word) || (["wat", "die", "wie", "waar", "hoe", "waarom"].contains(tokens[$0].word) && $0 > start
                // "omdat ik die misleidend vind": an object, not a new clause.
                && !DutchVerbEndings.firstAndSecond.contains(tokens[$0 - 1].word) && !DutchVerbEndings.fixedSubjects.contains(tokens[$0 - 1].word))
        }), opener + 1 < i else { return nil }
        let inside = tokens[(opener + 1)..<i].map(\.word)
        guard !inside.contains(where: { DutchVerbEndings.auxiliaries.contains($0) || DutchVerbEndings.leaningVerbs.contains($0) || $0 == "te" || DutchVerbEndings.coordinators.contains($0) }) else { return nil }
        // "een vrouw die van spelletjes houdt": "die" itself is the subject.
        if ["die", "wie"].contains(tokens[opener].word), !inside.contains("ik"), !inside.contains(where: { DutchVerbEndings.pluralSubjects.contains($0) }) { return .singular }
        // "iemand als ik | houdt": a comparison.
        if inside == ["ik"], opener > start, tokens[opener].word == "als" { return nil }
        if inside.first == "ik" {
            return inside.dropFirst().contains(where: { ["hij", "jij", "men", "we", "wij"].contains($0) }) ? nil : .ik
        }
        guard !inside.contains("ik"), let first = inside.first, !DutchVerbEndings.pluralSubjects.contains(first) else { return nil }
        if ["hij", "het", "men", "jij", "je", "u", "er", "dit", "iemand", "niemand", "iedereen", "alles", "niets"].contains(first) { return .singular }
        // "dat Mary …"
        if tokens[opener + 1].raw.first?.isUppercase == true, !inside.contains("en") { return .singular }
        // "dat mijn moeder …"
        if inside.count >= 2, DutchVerbEndings.determiners.contains(first), !inside[1].hasSuffix("en"), !inside[1].hasSuffix("s"), !inside[1].hasSuffix("e") { return .singular }
        return nil
    }

    static let neverNames = determiners.union(prepositions).union(openers).union(inversionOpeners).union(interjections)
        .union(looseSubjects).union(fixedSubjects).union(firstAndSecond).union(auxiliaries).union(leaningVerbs)

    private func isName(_ i: Int) -> Bool {
        guard tokens.indices.contains(i), let first = tokens[i].raw.first(where: \.isLetter) else { return false }
        return first.isUppercase && !DutchVerbEndings.neverNames.contains(tokens[i].word)
    }

    /// The clause is over after the verb: punctuation, or "… vind of niet", "… houd en zij ook".
    private func endsClause(_ next: String?, _ ends: Bool) -> Bool {
        next.map { DutchVerbEndings.coordinators.contains($0) } ?? ends
    }

    /// "de man", "mijn kleine broer": a singular noun phrase right before the verb.
    private func nounSubject(before i: Int) -> Bool {
        guard i >= 2, clauseStart(i) <= i - 2, let noun = word(i - 1), noun.count > 2,
              // "de mannen" is plural, "het leven" never is.
              ["het", "een", "dit", "dat", "elk", "elke"].contains(tokens[i - 2].word) || !(noun.hasSuffix("en") || (noun.hasSuffix("s") && !noun.hasSuffix("is"))),
              noun.allSatisfy(\.isLetter),
              !DutchVerbEndings.determiners.contains(noun), !DutchVerbEndings.prepositions.contains(noun) else { return false }
        if DutchVerbEndings.determiners.contains(tokens[i - 2].word) { return true }
        return i >= 3 && clauseStart(i) <= i - 3 && tokens[i - 2].word.hasSuffix("e") && DutchVerbEndings.determiners.contains(tokens[i - 3].word)
    }

    /// Short, very common verbs where the wrong person slips in, and nouns used as a verb.
    private func agreement(_ i: Int, start: Int, next: String?) -> Verdict? {
        guard i > start else { return nil }
        let subject = tokens[i - 1].word, verb = tokens[i].word
        // Only where the subject can't belong to something else: "hij en ik gaan", "wil hij antwoord".
        let opens = i - 1 == start || DutchVerbEndings.coordinators.contains(tokens[i - 2].word) && subject != "ik"
            || ["dat", "omdat", "of", "wat"].contains(tokens[i - 2].word)
        guard opens else { return nil }
        func say(_ word: String) -> Verdict { Verdict(index: i, word: word, certainty: .sure, message: "\(subject) \(word)") }
        switch subject {
        case "ik": return ["bent": "ben", "hebt": "heb", "heeft": "heb", "gaat": "ga", "doet": "doe", "ziet": "zie", "staat": "sta", "komt": "kom", "wilt": "wil", "zult": "zal", "kunt": "kan"][verb].map(say)
        case "jij": return ["heb": "hebt", "heeft": "hebt", "ben": "bent", "is": "bent", "ga": "gaat", "doe": "doet"][verb].map(say)
        case "hij":
            if let right = ["heb": "heeft", "hebt": "heeft", "ben": "is", "bent": "is", "wilt": "wil", "ga": "gaat", "doe": "doet", "zult": "zal", "kunt": "kan"][verb] { return say(right) }
            let mainClause = i - 1 == start || DutchVerbEndings.coordinators.contains(tokens[i - 2].word)
            return mainClause && DutchVerbs.nounStems.contains(verb) ? say(verb + "t") : nil
        default: return nil
        }
    }

    // MARK: The rules

    func check() -> Verdict? {
        let last = tokens.count - 1
        guard last >= 0 else { return nil }
        if let v = judge(last, next: nil, afterNext: nil, ends: closing) { return v }
        if last >= 1, !tokens[last - 1].endsClause {
            if let v = judge(last - 1, next: tokens[last].word, afterNext: nil, ends: closing) { return v }
        }
        if last >= 2, !tokens[last - 2].endsClause, !tokens[last - 1].endsClause {
            if let v = judge(last - 2, next: tokens[last - 1].word, afterNext: tokens[last].word, ends: false) { return v }
        }
        return nil
    }

    /// `next`/`afterNext` are the words after the verb as far as they are typed. `ends`: the clause ends
    /// after the last of them.
    private func judge(_ i: Int, next: String?, afterNext: String?, ends: Bool) -> Verdict? {
        let start = clauseStart(i)
        if let v = agreement(i, start: start, next: next) { return v }
        guard let form = DutchVerbEndings.form(tokens[i].word) else { return nil }
        let previous = i > start ? tokens[i - 1].word : nil
        let known = next != nil || ends     // what follows the verb is settled
        let ik = ikGoverns(i)
        // "het Verenigd Koninkrijk"
        if i > 0, tokens[i].raw.first(where: \.isLetter)?.isUppercase == true, i > start { return nil }

        func say(_ word: String, _ certainty: Certainty, _ message: String) -> Verdict {
            Verdict(index: i, word: word, certainty: certainty, message: message)
        }
        /// "je"/"u" can be the object ("als ik je vind", "voor u bied ik") as well as the subject.
        func isSubject(_ w: String) -> Bool {
            !ik && !(i - 2 >= start && DutchVerbEndings.prepositions.contains(tokens[i - 2].word))
        }

        switch form {
        case .stemT(let stem):
            // "ik wordt"
            // ("hij en ik wordt …", "iemand als ik houdt van …": there "ik" is not the subject.)
            if previous == "ik", !(i - 2 >= start && tokens[i - 2].word == "en"), !(i - 2 > start && tokens[i - 2].word == "als") {
                return say(stem, .sure, "ik \(stem): zonder t")
            }
            // "daar houdt ik van"
            if next == "ik" { return say(stem, .sure, "\(stem) ik: zonder t") }
            // "omdat ik je leuk vindt"
            if endsClause(next, ends) || next.map({ DutchVerbEndings.prepositions.contains($0) }) == true, verbFinalSubject(i) == .ik {
                return say(stem, .sure, "ik … \(stem): zonder t")
            }
            // "wordt jij"
            if next == "jij" { return say(stem, .sure, "\(stem) jij: geen t als 'jij' erachter staat") }
            // "wat vindt je ervan", but "wat vindt je moeder"
            // "wat weerhoudt je", "wat houdt je bezig": there "wat" is the subject.
            let whatDoesIt = previous == "wat" && ["houd", "bind", "leid", "red", "beweeg"].contains(where: { stem.hasSuffix($0) })
            if next == "je", !whatDoesIt, (start..<i).allSatisfy({ DutchVerbEndings.inversionOpeners.contains(tokens[$0].word) }) {
                if ends || afterNext.map({ DutchVerbEndings.notAfterPossessive.contains($0) }) == true {
                    return say(stem, .sure, "\(stem) je: geen t als 'je' erachter staat")
                }
            }
            // "hij heeft veel besteedt"
            if DutchVerbs.participleStems.contains(stem), previous != nil, auxiliary(before: i) == .clear {
                return say(stem, .sure, "Voltooid deelwoord: \(stem)")
            }
            return nil

        case .bareStem(let stem):
            let fixed = stem + "t"
            let message = "stam + t: \(fixed)"
            if let previous {
                if DutchVerbEndings.fixedSubjects.contains(previous), !(ik && previous != "hij") { return say(fixed, .sure, "\(previous) \(fixed): stam + t") }
                if ["je", "u"].contains(previous), isSubject(previous) { return say(fixed, .sure, "\(previous) \(fixed): stam + t") }
            }
            if endsClause(next, ends), verbFinalSubject(i) == .singular { return say(fixed, .sure, message) }
            guard known, !ik else { return nil }
            if let next, DutchVerbEndings.firstAndSecond.contains(next) { return nil }
            // "vind hij", "hoe word u"
            if let next, ["hij", "men", "u"].contains(next), previous != "ik", previous != nil || next != "u" { return say(fixed, .sure, message) }
            guard let previous else {
                // "Houd Tom van zwemmen?"
                let asks = stem == "word" && (next == "de" || next == "het")
                return next != nil && (asks || isName(i + 1)) ? say(fixed, .likely, message) : nil
            }
            if DutchVerbEndings.looseSubjects.contains(previous), isSubject(previous) { return say(fixed, .sure, message) }
            // "hoe vind Jan dat", "wanneer word het laat"
            if ["wat", "hoe", "waar", "waarom", "wanneer"].contains(previous), next != nil { return say(fixed, .sure, message) }
            if nounSubject(before: i) { return say(fixed, .sure, message) }
            // "Tom vind dat". At the start of a sentence every word has a capital, so only suggest there.
            if isName(i - 1), next != nil { return say(fixed, i - 1 > start ? .sure : .likely, message) }
            // "vanavond word alles anders"
            if stem == "word", next != nil, !DutchVerbEndings.coordinators.contains(previous), !DutchVerbEndings.interjections.contains(previous) {
                return say(fixed, .likely, message)
            }
            return nil

        case .doubleStem(let stem):
            guard let previous, known, !ik, !mayBeParticiple(i) else { return nil }
            if ends, next == nil, verbFinalSubject(i) == .singular { return say(stem + "t", .likely, "stam + t: \(stem)t") }
            if next == "hij" { return say(stem + "t", .sure, "\(stem)t hij: stam + t") }
            if let next, DutchVerbEndings.clusterVerbs.contains(next) || DutchVerbEndings.firstAndSecond.contains(next) { return nil }
            if DutchVerbEndings.fixedSubjects.contains(previous) || ["zij", "ze"].contains(previous) {
                return say(stem + "t", .sure, "\(previous) \(stem)t: stam + t")
            }
            if ["het", "dat"].contains(previous) || nounSubject(before: i), let next, !DutchVerbEndings.prepositions.contains(next) {
                return say(stem + "t", .likely, "stam + t: \(stem)t")
            }
            return nil

        case .present(let x):
            // "het is gebeurt"
            if previous != nil {
                switch auxiliary(before: i) {
                case .clear: return say(x + "d", .sure, "Voltooid deelwoord: \(x)d")
                case .doubtful: return ends && next == nil ? say(x + "d", .sure, "Voltooid deelwoord: \(x)d") : nil
                case .none: break
                }
            }
            // "hij raakte verdwaalt", "staat bekent om"
            if let previous, ["raak", "raakt", "raakte", "raken", "raakten", "sta", "staat", "staan", "stond", "stonden", "krijg", "krijgt", "kreeg", "krijgen", "blijft", "bleef", "lijkt", "leek"].contains(previous) {
                return say(x + "d", .sure, "Voltooid deelwoord: \(x)d")
            }
            // "omdat hij het vertelt heeft."
            if let next, ends, DutchVerbEndings.auxiliaries.contains(next) {
                return say(x + "d", .sure, "Voltooid deelwoord: \(x)d")
            }
            if previous == "ik", known {
                if let next, DutchVerbEndings.auxiliaries.contains(next) { return say(x + "d", .sure, "Voltooid deelwoord: \(x)d") }
                return say(x, .sure, "ik \(x): zonder t")
            }
            if next == "jij" { return say(x, .sure, "\(x) jij: geen t als 'jij' erachter staat") }
            if next == "ik" { return say(x, .sure, "\(x) ik: zonder t") }
            if ends, next == nil, verbFinalSubject(i) == .ik { return say(x, .sure, "ik … \(x): zonder t") }
            return nil

        case .participle(let x):
            // "Je doet het verkeerd": hardly ever a verb.
            guard x != "verkeer" else { return nil }
            guard known, !mayBeParticiple(i) else { return nil }
            if ends, next == nil, let subject = verbFinalSubject(i) {
                return subject == .ik ? say(x, .likely, "ik … \(x): zonder d")
                    : say(x + "t", DutchVerbEndings.adjectives.contains(x) ? .likely : .sure, "stam + t: \(x)t")
            }
            if let next, DutchVerbEndings.clusterVerbs.contains(next) { return nil }
            // "dan verteld hij"
            if next == "hij", previous != nil { return say(x + "t", .sure, "hij \(x)t: stam + t") }
            guard let previous else { return nil }
            if let next, next != "jullie", DutchVerbEndings.firstAndSecond.contains(next) { return nil }
            if previous == "ik" { return DutchVerbEndings.adjectives.contains(x) ? nil : say(x, .likely, "ik \(x): zonder d") }
            guard !ik else { return nil }
            if DutchVerbEndings.adjectives.contains(x) {
                // "het verbaasd me"
                if ["het", "dat"].contains(previous), let next, ["me", "mij", "hem", "ons"].contains(next) { return say(x + "t", .sure, "stam + t: \(x)t") }
                // "dat hij verliefd op haar was", "vroeg zij verwonderd."
                if next.map({ DutchVerbEndings.prepositions.contains($0) }) ?? true { return nil }
            }
            if DutchVerbEndings.fixedSubjects.contains(previous) { return say(x + "t", .sure, "\(previous) \(x)t: stam + t") }
            if ["je", "u"].contains(previous), isSubject(previous) { return say(x + "t", .likely, "\(previous) \(x)t: stam + t") }
            if ["mij", "jou", "hem", "ons", "hen"].contains(previous), next != nil { return say(x + "t", .likely, "stam + t: \(x)t") }
            if DutchVerbEndings.looseSubjects.contains(previous), isSubject(previous) {
                // "het bekende", "dat vermoeid kijkt": as good as an adjective, unless a person is doing it.
                if DutchVerbEndings.adjectives.contains(x), !["ze", "zij", "iemand", "iedereen", "niemand"].contains(previous) { return nil }
                let pointsBack = ["die", "dat", "wat", "er", "wie"].contains(previous) && i - 1 > start
                if let next, pointsBack, DutchVerbEndings.prepositions.contains(next) { return nil }
                return say(x + "t", .sure, "\(previous) \(x)t: stam + t")
            }
            if !DutchVerbEndings.adjectives.contains(x), nounSubject(before: i) || isName(i - 1), next.map({ !DutchVerbEndings.prepositions.contains($0) }) ?? ends {
                return say(x + "t", .likely, "stam + t: \(x)t")
            }
            return nil
        }
    }
}
