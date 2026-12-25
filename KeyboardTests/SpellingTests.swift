import UIKit
import XCTest
import KeyboardCore

/// Everyday Dutch, with iOS's own dictionaries in play. Prints what goes wrong on lines starting with DIAG.
final class SpellingTests: XCTestCase {
    static let typos = """
    hsllo hallo;neit niet;nit niet;eht het;wnat want;misschein misschien;mischien misschien;morgne morgen;vandaga vandaag;\
    bedanjt bedankt;gezelig gezellig;onmiddelijk onmiddellijk;interresant interessant;restaurent restaurant;eignelijk eigenlijk;\
    eigenlik eigenlijk;gelijj gelijk;bellne bellen;geeen geen;zowiezo sowieso;vrijdga vrijdag;welliswaar weliswaar;addres adres;\
    aggressief agressief;paralel parallel;proffesioneel professioneel;accomodatie accommodatie;aparaat apparaat;hardstikke hartstikke;\
    burgermeester burgemeester;coordinatie coördinatie;ideeen ideeën;financien financiën;terrug terug;weekent weekend;avong avond;\
    afspraal afspraak;kijkrn kijken;gaam gaan;wachyen wachten;trzin trein;boodschapoen boodschappen;lekekr lekker;zullrn zullen;\
    gewerkd gewerkt;gemaakd gemaakt;gefietsd gefietst;gebeurdt gebeurt;vergadring vergadering;belangrjk belangrijk;verjaardga verjaardag;\
    gisteravomd gisteravond;natuulijk natuurlijk;probeer probeer;moeiljk moeilijk;eerstvolgede eerstvolgende;volegnde volgende;\
    dezw deze;sgool school;kwartie kwartier;telefoom telefoon;aub aub;zeket zeker;hartelik hartelijk;groetjs groetjes;autos auto's;fotos foto's;babys baby's
    """
    static let correct = """
    appje appen whatsappen oké joh idd gwn ff haha Jeroen Sanne Eckhartt Utrecht Antwerpen fietstas vaatwasser terrasje \
    zonnepanelen thuiswerkdag voetbalwedstrijd pannenkoek meegenomen doorgestuurd videobellen gij amai goesting tof chill nice sorry deadline
    """

    /// iOS's dictionaries together with our word list. On iOS alone this was 45 right and 7 wrong.
    func testEverydayDutchMistakesAreCorrected() {
        let spell = TextCheckerSpellProvider()
        let engine = SuggestionEngine(spell: spell, lexicon: UserLexicon())
        engine.languages = [.dutch, .english]
        engine.lists = WordLists.loadNow(engine.languages)
        XCTAssertEqual(engine.lists.count, 2, "The word lists are missing from the bundle")

        var right = 0, wrong = 0
        for pair in Self.typos.split(separator: ";") {
            let p = pair.split(separator: " ").map(String.init)
            let result = engine.autocorrection(for: p[0], language: .dutch) ?? p[0]
            if result == p[1] { right += 1; continue }
            if result != p[0] { wrong += 1 }
            print("DIAG \(p[0]) → \(result) (moet \(p[1]))")
        }
        print("DIAG typfouten: goed \(right), fout \(wrong)")
        XCTAssertGreaterThanOrEqual(right, 61)
        XCTAssertLessThanOrEqual(wrong, 3)
    }

    func testGoodWordsAreLeftAlone() {
        let engine = SuggestionEngine(spell: TextCheckerSpellProvider(), lexicon: UserLexicon())
        engine.languages = [.dutch, .english]
        engine.lists = WordLists.loadNow(engine.languages)
        let sentence = "ik ga morgen met de trein naar mijn moeder en dan eten we samen want zij wordt zestig jaar en dat vinden wij heel leuk"
        for language in engine.languages {
            let words = Self.correct.split(separator: " ").map { (String($0), false) } + sentence.split(separator: " ").map { (String($0), true) }
            let changed = words.compactMap { word, _ -> String? in
                engine.autocorrection(for: word, language: language, startsSentence: false).map { "\(word)→\($0)" }
            }
            print("DIAG [\(language.rawValue)] ten onrechte aangepast: \(changed.joined(separator: " "))")
            XCTAssertLessThanOrEqual(changed.count, language == .dutch ? 2 : 6)
            XCTAssertFalse(changed.contains { change in sentence.split(separator: " ").contains { change.hasPrefix($0 + "→") } }, "Plain Dutch was changed")
        }
    }
}
