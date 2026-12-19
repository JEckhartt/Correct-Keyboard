# Correct — eigen iOS-toetsenbord

Een native iOS-toetsenbord (keyboard extension) met autocorrectie, voorstellen en
spelling- én grammaticacontrole. Eigen ontwerp, geen kopie van het Apple-toetsenbord,
en zonder dikke balk bovenaan.

## Wat zit erin

| | |
|---|---|
| **Autocorrectie** | Op Apple's offline woordenboeken (`UITextChecker`), maar met een eigen typo-model: toetsen die naast elkaar liggen, verwisselde letters, vergeten apostroffen en accenten wegen elk anders. Twijfelgevallen worden níet gecorrigeerd. |
| **Ongedaan maken** | Eén backspace direct na een correctie zet je eigen woord terug, en Correct onthoudt het. |
| **Voorstellen** | Woordaanvullingen, correcties, emoji-tips (`fiets` → 🚲) en voorspellingen van het volgende woord die het toetsenbord van jóu leert (lokaal). |
| **Grammatica** | Regels per taal, volledig op het toestel. NL: d/t (`ik wordt`, `hij word ziek`, `wordt jij`), voltooid deelwoord (`is gebeurt`), `groter als`, `hun hebben`. EN: a/an, `could of`, `better then`, `your welcome`. DE: `ihr seit`, `größer wie`, zelfstandige naamwoorden met hoofdletter. FR: elisie (`je ai`, `si il`), smalle spatie vóór `? ! : ;`. Overal: dubbele woorden. |
| **Top bar** | Standaard een smalle strook van 30 pt (Apple: ~45). Of helemaal weg: dan staat de correctie op de spatiebalk (`→ hallo`) en zweeft een grammaticatip even boven de toetsen. |
| **Cijferrij** | Optioneel, iets lager dan een normale rij. |
| **Emoji** | Eigen paneel met categorieën en recent gebruikt. |
| **Talen** | Nederlands, English (QWERTY), Deutsch (QWERTZ), Français (AZERTY). Veeg over de spatiebalk om te wisselen. Lang drukken geeft accenten per taal (NL: `i` → `ij`, `ï`). |
| **Extra's** | Spatiebalk ingedrukt houden = cursor verplaatsen. Backspace ingedrukt houden versnelt naar hele woorden. Dubbeltik shift = caps lock. Dubbele spatie = punt. Toetsen zonder dode zones tussen de knoppen, en roll-over voor snel typen met twee duimen. |

## Opbouw

```
App/                     Container-app (SwiftUI): installatie-uitleg + instellingen
Keyboard/                Keyboard extension (UIKit)
  KeyboardViewController   Tekstlogica: correctie, undo, grammatica, shift, talen
  Views/KeysView           Layout + álle touch-afhandeling (roll-over, accenten, trackpad)
  Views/SuggestionStrip    De smalle balk; middelste vak = wat spatie doet
  Views/EmojiPanelView     Emoji-paneel
  Engine/                  UITextChecker-brug, haptiek
Packages/KeyboardCore/   Platformonafhankelijke kern + tests
  TypoModel                Gewogen Damerau-Levenshtein met toetsafstanden
  SuggestionEngine         Beslist wat er gecorrigeerd/voorgesteld wordt
  GrammarChecker           Grammaticaregels per taal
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
   `project.yml` **én** `KeyboardSettings.appGroup` in de kern.
3. Run het `Correct`-schema op je iPhone, open de app en volg de stappen.

Tests van de kern draaien ook zonder Xcode (macOS of Linux):

```bash
cd Packages/KeyboardCore && swift test
```

## Instellingen

Instellen kan op twee plekken:

- **In het toetsenbord zelf:** houd de emoji-toets ingedrukt (of tik op het tandwiel in het emoji-paneel).
  Dit werkt altijd, ook zonder volledige toegang.
- **In de app:** wordt gedeeld met het toetsenbord via een App Group. Dat vraagt *volledige toegang*, en een
  installatie die de App Group behoudt (Xcode of TestFlight; Sideloadly/AltStore met een gratis Apple ID vaak niet).
  Bovenaan in de app zie je of het toetsenbord verbonden is.

Wie het laatst iets wijzigde wint; beide kanten worden gesynchroniseerd zodra het toetsenbord opent.

### Opslag en de App Group

Sideload-tools (zoals KravaSign) geven vaak al je apps dezelfde App Group. Daarom:

- App en toetsenbord bewaren alles in hun **eigen** opslag (eigen UserDefaults, eigen Application Support).
  Er wordt geen SwiftData of Core Data gebruikt.
- In de App Group komt alleen één eigen bestand: `nl.correct.keyboard/settings.plist`. Niets anders in de
  groep wordt gelezen, gewijzigd of verwijderd, en de gedeelde UserDefaults van de groep worden niet gebruikt.
- Welke App Group de installatie echt heeft, leest de app uit het meegeleverde provisioning profile.

## Privacy

Het toetsenbord maakt geen netwerkverbindingen. *Volledige toegang* is alleen nodig
om instellingen uit de app te lezen en voor haptiek/klikgeluid. Zonder volledige
toegang werkt typen, corrigeren en voorspellen gewoon, met standaardinstellingen.

## Beperkingen van iOS (niet te omzeilen)

- In wachtwoordvelden en telefoonnummer-velden gebruikt iOS altijd het systeemtoetsenbord.
- Toetsen-popups kunnen niet boven de rand van het toetsenbord uitsteken; daarom licht
  een toets op in plaats van een "bubbel" te tonen, en blijven accent-popups binnen het toetsenbord.
- Dicteren via de microfoonknop is niet beschikbaar voor toetsenborden van derden.
