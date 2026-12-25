import XCTest
@testable import KeyboardCore

/// d, t or dt. Every sentence is typed word by word, and only what the keyboard changes by itself counts.
final class DutchVerbEndingsTests: XCTestCase {
    static func typed(_ sentence: String) -> String {
        let marks: Set<Character> = [".", ",", "!", "?"]
        var text = ""
        for part in sentence.split(separator: " ") {
            let core = marks.contains(part.last!) ? part.dropLast() : part
            text += (text.isEmpty ? "" : " ") + core
            if let fix = DutchVerbEndings.fix(text, separator: core == part ? " " : String(part.last!)) {
                text = text.dropLast(fix.original.count) + fix.replacement
            }
            if core != part { text.append(part.last!) }
        }
        return text
    }

    func testMistakesAreCorrected() {
        for (wrong, right) in [
            // ik: never a t
            ("Ik vindt het leuk", "Ik vind het leuk"), ("ik besteedt veel tijd", "ik besteed veel tijd"), ("daar houdt ik van", "daar houd ik van"),
            ("Dat is wat ik leuk vindt.", "Dat is wat ik leuk vind."), ("ik vertelt het later", "ik vertel het later"),
            // hij, zij, het, a name, a noun: stem + t
            ("Hij vind het leuk", "Hij vindt het leuk"), ("hij antwoord niet", "hij antwoordt niet"), ("dat word lastig", "dat wordt lastig"),
            ("mijn moeder vind dat goed", "mijn moeder vindt dat goed"), ("de man rijd te hard", "de man rijdt te hard"), ("iedereen vind dat leuk", "iedereen vindt dat leuk"),
            ("wanneer word het laat", "wanneer wordt het laat"), ("hoe vind hij dat", "hoe vindt hij dat"), ("zij besteed veel geld", "zij besteedt veel geld"),
            ("Ik hoop dat hij het leuk vind.", "Ik hoop dat hij het leuk vindt."), ("Ik ken een vrouw die van voetbal houd.", "Ik ken een vrouw die van voetbal houdt."),
            // jij: t, but not when it comes after the verb
            ("jij vind het goed", "jij vindt het goed"), ("vindt jij dat ook", "vind jij dat ook"), ("wat vindt je ervan", "wat vind je ervan"), ("Wordt je ook gek", "Word je ook gek"),
            // gebeurt or gebeurd
            ("het gebeurd vaak", "het gebeurt vaak"), ("dat betekend niets", "dat betekent niets"), ("Hij verteld een verhaal", "Hij vertelt een verhaal"),
            ("het is vandaag gebeurt", "het is vandaag gebeurd"), ("ik heb hem iets vertelt", "ik heb hem iets verteld"), ("Wat is er gebeurt?", "Wat is er gebeurd?"),
            ("we zijn verhuist", "we zijn verhuisd"), ("Hoorde je wat er vannacht gebeurt is?", "Hoorde je wat er vannacht gebeurd is?"), ("Hij raakte verdwaalt", "Hij raakte verdwaald"),
            // the wrong person
            ("hij heb geen tijd", "hij heeft geen tijd"), ("hij wilt naar huis", "hij wil naar huis"), ("jij heb gelijk", "jij hebt gelijk"),
            // capitals and punctuation stay
            ("Wordt jij dertig?", "Word jij dertig?")
        ] {
            XCTAssertEqual(Self.typed(wrong), right, wrong)
        }
    }

    /// Not certain enough to change someone's text, so nothing happens.
    func testDoubtfulCasesAreLeftAlone() {
        for sentence in ["Tom vind schaken leuk", "Hij is groter als ik", "Hun hebben gelijk", "ik ga de de stad in"] {
            XCTAssertEqual(Self.typed(sentence), sentence)
        }
    }

    func testCorrectSentencesStay() {
        for sentence in [
            "Bedankt voor je antwoord", "Kun jij antwoord geven", "Het land is groot", "Dat antwoord is goed", "Die strijd is voorbij",
            "Ben je bereid om te komen", "Je kleed is mooi", "Wat vind je land van herkomst", "Wat ik je bied is veel", "Als ik ze vind dan bel ik",
            "Van je houd ik het meest", "Hij heeft je verleid", "Heb je beantwoord wat hij vroeg", "Als je je bed opmaakt", "Later als ik groot ben",
            "Dat vind ik leuk.", "Wat vind je ervan?", "Wat vindt je moeder ervan?", "Hij vindt je ook leuk.", "Zijn moeder vertelt een verhaal.",
            "Als ik je vind, bel ik.", "Wat houdt je tegen?", "Wie heeft dat betaald?", "Heb je hun dat echt verteld?", "Krijg ik betaald voor dit werk?",
            "Als het koud is verandert alles.", "Dat hij verteld heeft wat er is gebeurd, is goed.", "Het verhaal dat verteld moet worden.",
            "Hij werd als een held beschouwd omdat hij het leven redde.", "Ze weet hoeveel geld hij verdient.", "Wees tegen iedereen beleefd.",
            "Het Verenigd Koninkrijk is een land.", "Ik wil dat hij antwoord geeft.", "Houd u rechts.", "Je doet het verkeerd.", "Hij zei dat hij verliefd op me was.",
            "Omdat ik die misleidend vind, stop ik.", "Doe je jas aan, anders word je ziek.", "Bent u bereid te helpen?", "De man die ziek is verdient rust."
        ] {
            XCTAssertEqual(Self.typed(sentence), sentence)
        }
    }
}
