import UIKit
import XCTest
import KeyboardCore

/// Shows what iOS's own dictionaries make of everyday Dutch. Lines start with DIAG.
final class SpellingProbeTests: XCTestCase {
    static let typos = """
    hsllo hallo;neit niet;nit niet;eht het;wnat want;misschein misschien;mischien misschien;morgne morgen;vandaga vandaag;\
    bedanjt bedankt;gezelig gezellig;onmiddelijk onmiddellijk;interresant interessant;restaurent restaurant;eignelijk eigenlijk;\
    eigenlik eigenlijk;gelijj gelijk;bellne bellen;geeen geen;zowiezo sowieso;vrijdga vrijdag;welliswaar weliswaar;addres adres;\
    aggressief agressief;paralel parallel;proffesioneel professioneel;accomodatie accommodatie;aparaat apparaat;hardstikke hartstikke;\
    burgermeester burgemeester;coordinatie coördinatie;ideeen ideeën;financien financiën;terrug terug;weekent weekend;avong avond;\
    afspraal afspraak;kijkrn kijken;gaam gaan;wachyen wachten;trzin trein;boodschapoen boodschappen;lekekr lekker;zullrn zullen;\
    gewerkd gewerkt;gemaakd gemaakt;gefietsd gefietst;gebeurdt gebeurt;vergadring vergadering;belangrjk belangrijk;verjaardga verjaardag;\
    gisteravomd gisteravond;natuulijk natuurlijk;probeer probeer;moeiljk moeilijk;eerstvolgede eerstvolgende;volegnde volgende;\
    dezw deze;sgool school;kwartie kwartier;telefoom telefoon;aub aub;zeket zeker;hartelik hartelijk;groetjs groetjes
    """
    static let correct = """
    appje appen whatsappen oké oke joh idd gwn ff haha Jeroen Sanne Eckhartt Utrecht Antwerpen fietstas vaatwasser terrasje \
    zonnepanelen thuiswerkdag voetbalwedstrijd pannenkoek meegenomen doorgestuurd videobellen gij amai goesting tof chill nice sorry deadline
    """

    func testProbe() {
        let spell = TextCheckerSpellProvider()
        print("DIAG talen: \(UITextChecker.availableLanguages.sorted().joined(separator: " "))")
        for language in [KeyboardLanguage.dutch, .english] {
            let engine = SuggestionEngine(spell: spell, lexicon: UserLexicon())
            var right = 0, wrong = 0, nothing = 0
            for pair in Self.typos.split(separator: ";") {
                let p = pair.split(separator: " ").map(String.init)
                let result = engine.autocorrection(for: p[0], language: language) ?? p[0]
                if result == p[1] { right += 1; continue }
                if result == p[0] { nothing += 1 } else { wrong += 1 }
                if language == .dutch {
                    print("DIAG \(p[0]) → \(result) (moet \(p[1])) bekend=\(spell.isKnown(p[0], language: language)) gokken=\(spell.guesses(for: p[0], language: language).prefix(6).joined(separator: ","))")
                }
            }
            print("DIAG [\(language.rawValue)] typfouten: goed \(right), fout \(wrong), niets \(nothing)")
            let changed = Self.correct.split(separator: " ").map(String.init).compactMap { w in engine.autocorrection(for: w, language: language).map { "\(w)→\($0)" } }
            print("DIAG [\(language.rawValue)] ten onrechte aangepast: \(changed.joined(separator: " "))")
        }
        let sentence = "ik ga morgen met de trein naar mijn moeder en dan eten we samen want zij wordt zestig jaar en dat vinden wij heel leuk"
        let engine = SuggestionEngine(spell: spell, lexicon: UserLexicon())
        let mangled = sentence.split(separator: " ").map(String.init).compactMap { w in engine.autocorrection(for: w, language: .english).map { "\(w)→\($0)" } }
        print("DIAG goed Nederlands met de spatiebalk op Engels: \(mangled.joined(separator: " "))")
    }
}
