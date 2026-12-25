# Correct — eigen iOS-toetsenbord

Een native iOS-toetsenbord (keyboard extension) met autocorrectie, voorstellen en
spelling- én grammaticacontrole. Eigen ontwerp, geen kopie van het Apple-toetsenbord,
en zonder dikke balk bovenaan.

## Wat zit erin

| | |
|---|---|
| **Autocorrectie** | Weegt elke mogelijke tikfout tegen hoe vaak een woord voorkomt: `neit` → `niet`, `gezelig` → `gezellig`, `ideeen` → `ideeën`. Met een eigen Nederlands woordenboek (OpenTaal, 415.000 woorden) naast dat van iOS. Twijfelgevallen worden níet gecorrigeerd. |
| **Taal herkennen** | Typ je Nederlands terwijl de spatiebalk op Engels staat, dan merkt Correct dat na een paar woorden en wisselt mee. Woorden uit je andere talen blijven staan. Uit te zetten. |
| **Ongedaan maken** | Eén backspace direct na een correctie zet je eigen woord terug, en Correct onthoudt het. Zet je de cursor midden in een bestaand woord, dan blijft Correct eraf. |
| **Voorstellen** | Woordaanvullingen, correcties, emoji-tips (`fiets` → 🚲) en voorspellingen van het volgende woord die het toetsenbord van jóu leert (lokaal). |
| **Grammatica** | Volledig op het toestel. NL: d, t en dt voor ruim 1.000 werkwoorden (`ik wordt`, `hij vind`, `mijn moeder vind`, `wat vindt je ervan`, `het gebeurd vaak`, `is gebeurt`), `hij heb`, `hij wilt`, `groter als`, `hun hebben`. EN: a/an, `could of`, `better then`, `your welcome`. DE: `ihr seit`, `größer wie`. FR: elisie (`je ai`, `si il`), smalle spatie vóór `? ! : ;`. Overal: dubbele woorden. Zekere fouten worden vanzelf verbeterd (één backspace zet ze terug), twijfelgevallen alleen voorgesteld. |
| **Top bar** | Standaard een smalle strook van 30 pt (Apple: ~45). Of helemaal weg: dan staat de correctie op de spatiebalk (`→ hallo`) en zweeft een grammaticatip even boven de toetsen. |
| **Toetsen** | De letter verschijnt groot boven je vinger. De achtergrond is die van iOS zelf, dus geen naden of afgesneden hoeken. Alle toetsen hebben een naam voor VoiceOver, met accenten, taal en instellingen als acties. |
| **Cijferrij** | Optioneel, iets lager dan een normale rij. |
| **Emoji** | Eigen paneel met categorieën en recent gebruikt. |
| **Talen** | Nederlands, English (QWERTY), Deutsch (QWERTZ), Français (AZERTY). Veeg over de spatiebalk om te wisselen. Lang drukken en schuiven geeft accenten per taal (NL: `i` → `ij`, `ï`); loslaten zonder schuiven geeft gewoon de letter. |
| **Extra's** | Spatiebalk ingedrukt houden = cursor verplaatsen. Backspace ingedrukt houden versnelt naar hele woorden. Dubbeltik shift = caps lock. Dubbele spatie = punt. Toetsen zonder dode zones tussen de knoppen, en roll-over voor snel typen met twee duimen. |

## Opbouw

```
App/                     Container-app (SwiftUI): installatie-uitleg + instellingen
Keyboard/                Keyboard extension (UIKit)
  KeyboardViewController   Tekstlogica: correctie, undo, grammatica, shift, talen
  Views/KeysView           Layout + álle touch-afhandeling (roll-over, accenten, trackpad)
  Views/SuggestionStrip    De smalle balk; middelste vak = wat spatie doet
  Views/EmojiPanelView     Emoji-paneel
  Views/SettingsPanelView  Instellingen ín het toetsenbord, met verbindingsstatus
  Engine/                  UITextChecker-brug, haptiek
KeyboardTests/           Tests op een iPhone-simulator: de echte controller typt, zet
                         elke instelling om en synchroniseert met een "app"
Packages/KeyboardCore/   Platformonafhankelijke kern + tests
  TypoModel                Gewogen Damerau-Levenshtein met toetsafstanden
  SuggestionEngine         Beslist wat er gecorrigeerd/voorgesteld wordt
  GrammarChecker           Grammaticaregels per taal
  DutchVerbEndings         d, t of dt: kijkt naar de hele zin tot nu toe
  WordList                 Bestaande woorden en hoe vaak ze voorkomen (Keyboard/Resources)
  LanguageGuesser          In welke van je talen je typt
  UserLexicon              Wat het toetsenbord van je leert (op het toestel)
  Layout / Language        Indelingen en accenten per taal
```

## Bouwen

Vereist: een Mac met Xcode 15+ en [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
xcodegen generate
open Correct.xcodeproj
```

1. Kies bij beide targets je team onder *Signing & Capabilities* (of vul `DEVELOPMENT_TEAM` in `project.yml` in).
2. Wil je eigen bundle-ID's? Pas `nl.correct.app` en `group.nl.correct.keyboard` aan in
   `project.yml` (en eventueel `AppGroup.projectDefault` in de kern).
3. Run het `Correct`-schema op je iPhone, open de app en volg de stappen.

Tests van de kern draaien ook zonder Xcode (macOS of Linux):

```bash
cd Packages/KeyboardCore && swift test
```

De toetsenbordtests (`CorrectKeyboardTests`) draaien in Xcode met ⌘U op een simulator, en in CI bij elke push.

### Hoe goed is de controle?

Gemeten op 195.000 alledaagse Nederlandse zinnen van [Tatoeba](https://tatoeba.org), woord voor woord getypt:

- **d/t/dt:** van 11.254 ingebouwde fouten wordt 64% vanzelf verbeterd en 13% voorgesteld. Van de goede zinnen
  worden er 25 aangepast, waarvan een groot deel echte fouten van de schrijver zijn.
- **Spelling:** van 2.500 nagebootste tikfouten wordt 88% goed verbeterd en 5% verkeerd; ongeveer 1 op de 1.000
  goede woorden wordt ten onrechte aangepast, vooral zeldzame namen.

Een vaste steekproef van 4.000 zinnen draait mee in de tests. De lijsten maak je opnieuw met
`scripts/make-word-lists.py` en `scripts/make-dutch-verbs.py`; herkomst en licenties staan in
`Keyboard/Resources/LICENTIES.txt`.

## Instellingen

Instellen kan op twee plekken:

- **In het toetsenbord zelf:** houd de emoji-toets ingedrukt (of tik op het tandwiel in het emoji-paneel).
  Dit werkt altijd, ook zonder volledige toegang.
- **In de app:** wordt gedeeld met het toetsenbord via een App Group. Dat vraagt *volledige toegang* en een
  installatie waarin app én toetsenbord een App Group hebben.
  Bovenaan in de app zie je of het toetsenbord verbonden is; onder *Technische details* staat welke App Groups
  de installatie heeft, welke bereikbaar zijn en wanneer het toetsenbord voor het laatst iets liet horen.
  Onderaan het paneel in het toetsenbord staat hetzelfde vanaf de andere kant.

Per instelling wint de laatste wijziging, dus wat je in de app en in het toetsenbord omzet zit elkaar niet in de
weg. Het toetsenbord synchroniseert als het opent, als je het paneel opent en tijdens het typen (hooguit elke 2 s);
de app als hij opent en elke 2 s zolang hij openstaat.

### Opslag en de App Group

Sideload-tools (zoals KravaSign) geven vaak al je apps dezelfde App Group. Daarom:

- App en toetsenbord bewaren alles in hun **eigen** opslag (eigen UserDefaults, eigen Application Support).
  Er wordt geen SwiftData of Core Data gebruikt.
- In de App Group komt alleen één eigen bestand: `nl.correct.keyboard/settings.plist`. Niets anders in de
  groep wordt gelezen, gewijzigd of verwijderd, en de gedeelde UserDefaults van de groep worden niet gebruikt.
- Welke App Group(s) de installatie echt heeft, leest de app uit zijn eigen code-handtekening, het meegeleverde
  provisioning profile en `ALTAppGroups`. Het bestand komt in elke bereikbare groep, zodat app en toetsenbord
  elkaar ook vinden als ze met verschillende groepen zijn gesigneerd.
- De IPA is nep-gesigneerd mét entitlements, zodat signeer-tools die de entitlements van een app overnemen
  ook het toetsenbord een App Group geven.

## Privacy

Het toetsenbord maakt geen netwerkverbindingen. *Volledige toegang* is alleen nodig
om instellingen uit de app te lezen en voor haptiek/klikgeluid. Zonder volledige
toegang werkt typen, corrigeren en voorspellen gewoon, met standaardinstellingen.

## Beperkingen van iOS (niet te omzeilen)

- In wachtwoordvelden en telefoonnummer-velden gebruikt iOS altijd het systeemtoetsenbord.
- Popups kunnen niet boven de rand van het toetsenbord uitsteken. De bovenste rij toont de vergrote letter
  daarom over de voorstellenbalk; zonder balk is daar geen ruimte voor en licht alleen de toets op.
- Dicteren via de microfoonknop is niet beschikbaar voor toetsenborden van derden.
