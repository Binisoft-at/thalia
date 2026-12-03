# Thalia v12 – Gestaltung (Q3): Befund, Regeln, Änderungen

Stand 3. Dez. 2026. Grundlage: CI-Lauf 47 mit Demo-Daten (iPhone hell/dunkel 1206 × 2622, Mac 1024 × 768, Watch;
`ci/shots/` im Zweig `ci-output`), Code-Stand `13795e3`, [TASKS-v12.md](TASKS-v12.md) §1.5 und Paket Q3,
[STATUS.md](STATUS.md) „Mac-Layout“. Dieses Dokument prüft und legt fest; geändert wird erst in der Umsetzung.

**Leitlinie:** ruhig, klar, überall gleich gebaut. Die Identität bleibt (Zielfarben, Ringe, Tagesring), aber Farbe nur
mit Bedeutung: **Zielfarbe = Ziel/Kategorie, Statusfarbe = Status (`StatusTint`), Akzent = Aktion/Auswahl**, alles andere
neutral. Keine Information geht verloren, Dynamic Type und VoiceOver bleiben, keine neuen Assets.
Bildnamen ohne Endung; „-*“ heißt hell und dunkel. P1 = muss in v12, P2 = soll, P3 = kann.

## 1. Befund (D1–D15)

- **D1 Zu viele Kartenformen.** Kit-`.card()` (Radius 22, Abstand 16), `.card(padding: 10/12/14)`, Kacheln mit 14 bzw.
  16, Hero 20/24, Kategorie-Kopf 16, System-Listensektionen; `SurfaceCard` ist ungenutzt. In `App/Sources` stehen 17
  verschiedene Eckenradien (1,5–24 pt). Bilder: goals-*, overview-*, expenses-*, week-dark, close-day-*.
  Code: Style.swift:21–41, Glance.swift:47 und 612, Sharing.swift:141, TodayView.swift:1385, WeekView.swift:165/206.
- **D2 Laute Verläufe.** Der animierte Mesh-Verlauf (Teal→Violett, weiße Schrift) trägt die Köpfe von Woche, Tag/Woche
  abschließen, Fokus und Archiv; der Kategorie-Kopf ist ein Zielfarb-Verlauf mit farbigem Schatten, ausgewählte Chips
  und Markierungen sind `.gradient`. Wirkt verspielt, konkurriert mit dem Inhalt und bewegt sich (F13).
  Bilder: week-dark, close-day-*, close-week-*, focus-*, archive-*, today-*. Code: Sharing.swift:17–61 und 64–148,
  TodayView.swift:726, 790, 1385–1386, 1727; Shared/GoalPalette.swift:31–35.
- **D3 Zielfarben verfehlen den Kontrast.** Weiß auf Zielfarbe: Ziel 5 2,3 : 1, Ziel 9 2,7, Ziel 1 3,1, Ziel 6 3,3,
  Ziel 8 3,4, Ziele 3/7 4,0, Ziel 2 4,3 – nur 4 und 10 erreichen 4,5. Zielfarbe als Text auf der dunklen Karte
  (#1C1C1E): Ziel 4 3,0, Ziel 10 3,6, Ziel 2 3,9. Betroffen: Schlüssel-Badges, ausgewählter Chip, Kategorie-Kopf,
  Zahlen in „Woche abschließen“, „Ziel 1“-Zeilen. Bilder: today-*, close-week-*, goals-*, overview-*.
  Code: Components.swift:331–346, TodayView.swift:751–800 und 1320–1395, CloseWeekView (Zielzeilen), GoalsView.swift:349–451.
- **D4 Markierungsknöpfe unruhig und schwach lesbar.** Gewählt = Verlauf in System-Grün/-Orange/-Rot mit weißer Schrift
  (2,2 : 1 hell, 2,0 : 1 dunkel; Rot 3,5). Eine unbeantwortete Zeile zeigt drei bunte Flächen nebeneinander, das Wort
  steht fest in 10,5 pt. Bilder: today-* (Zeilen 1–4). Code: TodayView.swift:1679–1822 (`fillStyle` 1726–1730,
  `regularWord` 1696).
- **D5 Keine Schriftstufen.** 152 × `.font(.system(…))`, außerhalb PDF/Teilen 31 Stellen mit fester Größe, davon 15 bei
  8–11 pt (Diagramm-Achsen 8–9, Wochenkopf 9–10, Seitenleisten-Kopf 9,5, Chips 10/12) – skaliert nicht oder kaum.
  Abschnittsköpfe in vier Formen: `SectionHeading` (headline + Symbol), `Section("…")`, eigener Knopf-Kopf in Woche,
  `.headline`-Label in Karten. Bilder: review-* („Wochenwertungen“ vs. „Wochen“), mac-review, goals-*.
  Code: Components.swift:454–475, ReviewView.swift:214/219/243/246, WeekView.swift:645/712/780, Glance.swift:990/1020.
- **D6 iPhone Heute: viel Rahmen, wenig Inhalt.** Titelzeile mit Ring-Kapsel „78 %“, Chip-Leiste, Besonderheit,
  farbiger Kopf, Zubehörleiste (zeigt „Heute 78 %“ noch einmal) und Tab-Leiste – nur vier Punkte sind sichtbar.
  Bild: today-*. Code: TodayView.swift:3304–3337 und 3393–3436, RootView.swift:108–238.
- **D7 Kopfbereiche uneinheitlich.** Heute/Woche: Inline-Titelmenü; Ziele/Rückblick: großer Titel mit freistehendem
  „•••“; Blätter teils zentriert (Verbundene Apps), teils links neben × (Tag abschließen, Vergangene Woche nachtragen),
  teils großer Titel (Einstellungen, Apple Health). Bilder: goals-*, review-*, settings-*, health-*, close-day-*, past-import-*.
- **D8 Abgeschnitten oder schlecht umbrochen.** Jahreskarte „1. Juni 2026 – 31.⏎Mai 2027“ (GoalsView.swift:228–236);
  Wochenziele „0 von 86 Stk. – hinter dem⏎Plan“ rechtsbündig (Components.swift:781–799); Mac-Heute-Liste
  „Kategorie…“ (TodayView.swift:917–950); Mac-Rückblick-Fußnote endet in „…(krank/Urlau…“ (ReviewView.swift:221);
  Diagrammmarke „Abschnitt 2“ unter dem Kopf (mac-review); Achsentitel über Achse (mac-goal-detail, GoalsView.swift:1408).
- **D9 Hero klebt an der nächsten Karte.** Die HeroCard ist erste Zeile einer Sektion mit klarem Hintergrund; die
  Zeilen darunter beginnen mit eckiger Oberkante direkt unter dem Hero. Bilder: close-day-*, close-week-*, focus-*.
  Code: CloseDayView.swift:365–372, CloseWeekView.swift:364–370, Focus.swift:140–145.
- **D10 Bunte Kacheln ohne Bedeutung.** „Heute im Blick“ färbt Fokus/Ausgaben/Wochenziele in den Farben der Ziele 3/8/2,
  „Ausgaben“ grün/teal/orange. Bilder: overview-*, expenses-*. Code: Glance.swift:13–48, 524–620.
- **D11 Knopfstile gemischt.** `thaliaPrimaryAction()` ist Glas (18 ×) mitten im Inhalt – gegen die Kit-Regel „Glas
  nur für Schwebendes“ –, dazu 3 × `.borderedProminent`, 20 × `.bordered`; „Erfassen“ in Ausgaben wirkt grau wie
  gesperrt (expenses-*). Mac-Blätter haben unten einen breiten grauen „×“ ohne Wort (F3 offen). Code: Style.swift:45–47,
  SheetChrome.swift:29–44, GoalsView.swift:262, Glance.swift:817, TodayView.swift:2933.
- **D12 Dunkelmodus.** Bunte Zehn-Prozent-Tönungen wirken auf #1C1C1E matschig, Zieltexte unter 4,5 : 1 (D3),
  Zellrahmen der Woche (Sekundär 25 %) kaum sichtbar. Bilder: today-dark, close-week-dark, week-dark.
- **D13 Mac dicht und überladen.** Heute ist 95 pt zu breit (Seitenleiste und Kopf angeschnitten, §4); Wort-Knöpfe in
  den Symbolleisten (Woche: „Vorige/Diese/Nächste Woche“, „Woche abschließen“, Rest im Überlauf »); Seitenleisten-Fuß
  als Grautext in 9,5 pt Großbuchstaben; gestrichelte Zellen für „nicht geplant“ rauschen in der Wochentabelle.
  Bilder: mac-today, mac-week. Code: TodayView.swift:3259–3302, WeekTable.swift:119–160, Glance.swift:944–1035,
  Components.swift:166–198.
- **D14 PDF in Systemblau.** Im Zeitraum-PDF sind Balken, Kachelkanten und die Legende blau statt Teal: `Brand.accent`
  (= `Color.accentColor`) löst beim Rendern außerhalb des Fensters zum Standardblau auf. Bilder: range-pdf-*,
  mac-range-pdf. Code: RangePDF.swift:171–176, 584–587, 674–675, 939 (PDFExport.swift auf dieselbe Weise prüfen).
- **D15 Erklärtexte statt Gestaltung.** Lange Fußnoten (Rückblick 7 Zeilen, Verbundene Apps, Vergangene Woche),
  „Ziel 86 statt 100 Stk. – 1 Tag krank“ in jeder Zeile der Wochenziele, Legenden in Fließtext.
  Code: ReviewView.swift:221, Components.swift:801–807.

Nebenbei (CI, nicht Gestaltung): `iphone-week-light` ist leer bis auf die Statusleiste – Aufnahme zu früh wie
`focus-light` in Lauf 38 (P1.21); vor der zweiten Runde beheben, sonst fehlt die Woche hell im Vergleich.

## 2. Gestaltungsregeln für `App/Sources/Style.swift`

Alles unten ist API für `Style.swift` (Zielfarben in `Shared/GoalPalette.swift`, weil Widgets und Watch sie
mitkompilieren). Vendor/BinisoftKit bleibt unverändert; die App ruft das Kit-`.card()` nicht mehr auf.

```swift
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: Abstände und Radien – 4-pt-Raster, Radien immer `style: .continuous`
enum Space {
    static let xxs: CGFloat = 2   // nur in Badges/Pillen
    static let xs: CGFloat = 4
    static let s: CGFloat = 8     // Abstand in Zeilen, Symbol ↔ Text
    static let m: CGFloat = 12    // Zeilen in Karten, Kachel-Innenabstand
    static let l: CGFloat = 16    // Karten-Innenabstand, Bildschirmrand, Abstand zwischen Karten
    static let xl: CGFloat = 24   // zwischen Abschnitten ohne Kopf
    static let xxl: CGFloat = 32  // Leerzustände
}
enum Radius {
    static let cell: CGFloat = 6      // Wochenzellen, Mini-Balken
    static let control: CGFloat = 10  // Markierungsknöpfe, Kacheln, Chips, Felder
    static let card: CGFloat = 16     // Karten, Hero, Kategorie-Kopf
}                                     // Pillen, Badges, Knöpfe: `.capsule`

// MARK: Schriftrollen – nur Textstile (Dynamic Type), Untergrenze 11 pt (caption2)
extension Font {
    static var metricHero: Font { .system(.largeTitle, design: .rounded, weight: .bold).monospacedDigit() }
    static var metricValue: Font { .system(.title3, design: .rounded, weight: .semibold).monospacedDigit() }
    static var metricInline: Font { .system(.subheadline, design: .rounded, weight: .semibold).monospacedDigit() }
    static var cardTitle: Font { .headline }                       // Karten-, Hero-, Kopf-Titel
    static var sectionTitle: Font { .subheadline.weight(.semibold) } // Abschnittskopf
    static var rowTitle: Font { .body }                            // Zeilentitel (.weight(.medium) für Punkte)
    static var rowDetail: Font { .subheadline }                    // zweite Zeile, Text in Karten
    static var rowMeta: Font { .caption }                          // Datum, Menge, „1 von 10“
    static var hint: Font { .footnote }                            // Fußnoten, Legenden, Achsen
    static var badgeLabel: Font { .caption2.weight(.semibold) }    // Pillen, Chips, Tageskürzel
}

// MARK: Flächen – nur in `ShapeStyle where Self == Color`, dann gehen `Color.x` und `.background(.x, in:)`
extension ShapeStyle where Self == Color {
    /// Ebene 0: iOS systemGroupedBackground (#F2F2F7 / #000000), Mac windowBackgroundColor.
    static var surfaceBackground: Color { Color.groupedBackground }
    /// Ebene 1: Karte – iOS secondarySystemGroupedBackground (#FFFFFF / #1C1C1E), Mac controlBackgroundColor.
    static var surfaceCard: Color { Color.cardBackground }
    /// Ebene 2: Fläche in einer Karte (unbeantwortete Knöpfe, Chips, Kacheln, Felder).
    static var surfaceInset: Color   // iOS UIColor.tertiarySystemFill, Mac NSColor.quaternarySystemFill, Watch white 12 %
    /// Haarlinie: iOS UIColor.separator, Mac NSColor.separatorColor (Kartenrand am Mac, Trenner).
    static var hairline: Color
    /// Schrift/Symbol auf einer Statusfüllung: hell Weiß, dunkel Schwarz.
    static var onStatusFill: Color { Color.adaptive(light: .white, dark: .black) }
}

extension Color {
    /// Zwei Farben je Erscheinungsbild, ohne Asset: iOS UIColor(dynamicProvider:), Mac NSColor(name:dynamicProvider:)
    /// mit bestMatch(from: [.aqua, .darkAqua]), watchOS immer `dark`.
    static func adaptive(light: Color, dark: Color) -> Color
    /// Zarte Fläche in einer Farbe (Pillen, Köpfe, Kacheln): 12 % hell, 22 % dunkel.
    func soft() -> Color
}

// MARK: Bausteine
extension View {
    /// Die eine Karte: Space.l innen, Radius.card, .surfaceCard; am Mac 0,5 pt .hairline-Rand; kein Schatten.
    /// `accent`: 3 pt breiter Streifen innen links (ersetzt SurfaceCard.tint).
    func thaliaCard(padding: CGFloat = Space.l, accent: Color? = nil) -> some View
    /// Primär im Inhalt (höchstens einer je Bildschirm): .borderedProminent, .capsule, .controlSize(.large), accentFill.
    func thaliaPrimaryAction() -> some View
    /// Sekundär: .bordered, .capsule, Tint Brand.accent.
    func thaliaSecondaryAction() -> some View
    /// Zahl, die sich ändert: .monospacedDigit() + .contentTransition(.numericText()).
    func thaliaNumber() -> some View
}
struct SectionHeader: View   // init(_ title: String, trailing: String? = nil, action: (title: String, run: () -> Void)? = nil)
struct StatusPill: View      // init(_ text: String, tint: StatusTint) – Kapsel, .badgeLabel, Text tint.color auf tint.color.soft()
```

**Zielfarben** (`Shared/GoalPalette.swift`, Werte als RGB-Tupel, Mischung numerisch – `Color.mix` mischt
wahrnehmungsbasiert und ergäbe andere Werte):

```swift
extension GoalPalette {
    static let rgb: [(Double, Double, Double)]   // die zehn heutigen Werte; `colors` daraus
    /// Text/Symbol in Zielfarbe: hell 38 % Schwarz, dunkel 30 % Weiß beigemischt.
    static func ink(goal key: String) -> Color   // ≥ 5,4 : 1 auf Weiß, ≥ 4,9 auf .soft(); dunkel ≥ 5,5 auf #1C1C1E, ≥ 4,5 auf .soft()
    /// Volle Fläche hinter weißer Schrift (gewählter Chip, Schlüssel-Badge gefüllt), ohne Verlauf: 35 % Schwarz.
    static func fill(goal key: String) -> Color  // Weiß darauf ≥ 5,0 : 1
    static func soft(goal key: String) -> Color  // color(goal:).soft()
}
```
`color(goal:)` bleibt für Ringe, Balken, Punkte, Linien (Nicht-Text). `gradient(goal:)` nur noch PDF/Teilen.
Die Mischwerte ins Core legen (`GoalPaletteRGB` + Kontrastformel) und mit einem Linux-Test ≥ 4,5 : 1 absichern (P2).

**Status und Markierungen:** `StatusTint` mit seiner Zuordnung bleibt die einzige Statusfarbe. Neu nur Darstellung:
Statuswort = `StatusPill` oder Text in `tint.color`; Balken in `tint.color`. Markierung gewählt = Fläche
`Optional(mark).textColor` (Assets „Mark…Text“: hell #1E7D3A/#A85700/#C62828, dunkel die Systemfarben) mit Schrift
`.onStatusFill` → hell 5,2–5,6 : 1, dunkel 6,2–10,4 : 1. Unbeantwortet = `.surfaceInset`, Symbol in `textColor`,
Wort in `.primary`. Beantwortet, nicht gewählt = `.surfaceInset`, alles `.secondary`. „Entfällt“ gewählt = `.secondary`-Fläche.

**Abschnittsköpfe:** in Listen `Section { … } header: { SectionHeader("Ergebnisse") }`, Satzanfang groß, ohne Symbol,
rechts optional ein Wert (`metricInline`, sekundär) oder ein Textknopf („Alle“, „Leseliste“). Fußnoten höchstens zwei
Zeilen `.hint`; Längeres in einen Erklärer („Wie wird gerechnet?“).

**Knöpfe:**

| Rolle | iPhone/iPad | Mac | API |
|---|---|---|---|
| Primär im Inhalt (≤ 1 je Bildschirm) | gefüllte Kapsel, groß | gefüllt, groß | `thaliaPrimaryAction()` |
| Sekundär | umrandete Kapsel | `.bordered` | `thaliaSecondaryAction()` |
| Textaktion in Karte/Zeile | `.borderless`, Akzent | `.borderless`, Akzent | – |
| Navigation | Zeile mit Chevron, `.primary` | dto. | `NavigationLink` |
| Symbolleiste | System-Glas, Symbol | nur Symbol + `.help`; höchstens ein Wort-Knopf (der Abschluss) | – |
| Schwebend | Glas (Zubehör „+“, Toasts, Coach) | – | `floatingGlass`, `.glassProminent` |
| Blatt schließen | × (`.cancellationAction`) | Wort „Schließen“ (F3) | `SheetCloseButton` |
| Destruktiv | `role: .destructive` | dto. | – |

**Zahlen:** Jede Zahl, die sich ändert oder in Spalten steht, in `metric*` oder mit `thaliaNumber()` (Ringe, Kacheln,
Tabellen, „3 von 4“, „75 %“, Beträge, PH). Zahlen in `.primary`; Farbe trägt das Badge/der Balken daneben, nicht die Ziffer.

**Symbole:** nur SF Symbols, Größe über Textstil oder `.imageScale`, nie `size:`. Einfarbig; gefüllte Variante nur für
Zustand (gewählt, abgeschlossen); `.hierarchical` nur in Leerzuständen. Farbe: Akzent für Aktionen, `.secondary` für
Metadaten, Status-/Zielfarbe nur mit Bedeutung. Ein Begriff = ein Symbol: Heute `sun.max`, Woche `tablecells`, Ziele und
Wochenziele `target` (statt `chart.bar.fill` in Glance.swift:540), Rückblick `chart.bar.xaxis`, Tag abschließen
`moon.stars` / abgeschlossen `checkmark.seal.fill`, Woche abschließen `flag.checkered`, Erfassen `plus`, Spalte
„Heute im Blick“ `sidebar.trailing`, Fokus `bolt`, Ausgaben `eurosign.circle`, PDF `doc.richtext`, Bericht `doc.text`,
Import `square.and.arrow.down`, Nachtragen `clock.arrow.circlepath`, Mehr `ellipsis` (Symbolleiste) bzw.
`ellipsis.circle` (in Karten), Besonderheit `pin`.

**Bewegung und Verlauf:** Inhalte ohne Verlauf und ohne farbige Schatten. Der Mesh-Verlauf bleibt für geteilte Bilder,
PDF und den Feiermoment beim Abschluss (2,3 s, danach ruhig – erfüllt F13). Bewegung nur als Rückmeldung
(`.snappy`, `numericText`), alles mit „Bewegung reduzieren“ aus.

## 3. Änderungsliste

Reihenfolge: A (Bausteine) → P1 der Bildschirme → CI `[screenshots]` → P2 in zweiter Runde → P3 bei Zeit.

### A – Bausteine (zuerst)
- **A1 P1** Tokens aus §2 in `Style.swift`; `SurfaceCard` löschen; alle `.card()`/`.card(padding:)` (Explainers,
  GoalsView, ReadingList, Segments, WeekView, Components.swift:449) → `thaliaCard()`. → Eine Kartenform.
- **A2 P1** `HeroCard` ruhig (Sharing.swift:64–148): Hintergrund `.surfaceCard` mit Akzent-Hauch (linear
  `Brand.accent.soft()` → klar, oben links), Ring in Akzent auf `.surfaceInset`-Spur, Wert `metricHero` in `.primary`,
  Titel `cardTitle`, Unterzeile `rowDetail` sekundär, Fakten als `Grid` (Bezeichnung `rowMeta` sekundär, Wert
  `metricInline`). Parameter `style: .calm` (Standard) / `.aurora` (PDF, Teilen, `animated: false`); `celebrate` legt den
  Verlauf 2,3 s darüber. → Kein Weiß-auf-Verlauf mehr in der App, gleicher Kopf überall.
- **A3 P1** `GoalPalette.ink/fill/soft` (§2) und einsetzen: `KeyBadge` (Components.swift:331–346: Text `ink` auf
  `soft`, Variante `.filled` = Weiß auf `fill`), Kategorie-Chip, Kategorie-Kopf, Zielzeilen in „Woche abschließen“,
  „Ziel 1“-Labels. → Alle Zieltexte ≥ 4,5 : 1 in beiden Modi.
- **A4 P1** `MarkOptionButton` (TodayView.swift:1679–1822) nach §2: keine Verläufe, Wort `badgeLabel` statt 10,5 pt
  (`@ScaledMetric` für Höhe bleibt, 44 pt statt 46), Skalierung 0,97 bei nicht gewählten entfällt. → Ruhige Zeilen,
  gewählter Zustand klar und lesbar.
- **A5 P1** `SectionHeader` ersetzt `SectionHeading` (Components.swift:454–475) und die eigenen Köpfe; Regel §2.
- **A6 P1** Knopf-Regel: `thaliaPrimaryAction()` neu (kein Glas im Inhalt), `thaliaSecondaryAction()`; Fremdstile
  (GoalsView.swift:262, Glance.swift:817, TodayView.swift:2933) umstellen; Mac-`SheetCloseButton` zeigt
  `Text("Schließen")` (`#if os(macOS)`, SheetChrome.swift:36–43, F3).
- **A7 P2** `StatusPill` für „im Rückstand“, „✓ über 8“, „läuft“, „Archiv“, „erreicht“ (GoalResults, GoalsView,
  ReviewView.swift:381–388, WeekView-Kopf); `KindBadge` als neutrale Pille gleicher Form.
- **A8 P2** Schriftdurchgang: feste `.system(size:)` außerhalb PDF/Teilen → Rollen; Achsen `AxisValueLabel().font(.hint)`;
  Ringe behalten `size`-abhängige Schrift nur innen, mit `minimumScaleFactor`.
- **A9 P2** Hero in eigene Sektion (`Section { HeroCard … }.listRowBackground(Color.clear)`), Zeilen in neue Sektion
  (CloseDayView.swift:365, CloseWeekView.swift:364, Focus.swift:140). → Kein „Kleben“.
- **A10 P2** Symbol-Tabelle aus §2 durchsetzen; **A11 P3** Fußnoten kürzen, Rest in Erklärer (D15).

### H – iPhone Heute
- **H1 P1** Kategorie-Kopf (`CategoryPage.header`, TodayView.swift:1320–1395): Fläche `GoalPalette.soft`, Titel
  `cardTitle` in `.primary`, Schlüssel als gefülltes Badge, „3 von 4“ `metricInline`, Ring (`CategoryHeadRing`
  1400–1421) in Zielfarbe statt Weiß, kein Schatten, Radius `card`. → Farbe bleibt als Erkennung, die Fläche ist ruhig.
- **H2 P1** Markierungen nach A4 in allen Zeilen (`MarkBar`, 1620–1663). → Eine unbeantwortete Zeile ist neutral.
- **H3 P1** Chips (`CategoryChips`/`CategoryChip`, 678–800): gewählt `GoalPalette.fill` ohne Verlauf, sonst
  `.surfaceInset` + 3-pt-Strich in Zielfarbe; Texte `badgeLabel`/`rowMeta` statt 10/12 pt; Radius `control`;
  „Abschluss“-Chip gleich gebaut (gewählt `accentFill`, kein Verlauf, 726).
- **H4 P2** Doppeltes „78 %“: Ring-Kapsel in der Titelzeile (`TodayRingButton`) entfällt, die Zubehörleiste zeigt den
  Tag auf allen Tabs; Titelzeile = Titelmenü + „•••“ (Abweichung von R38, §3.11).
- **H5 P2** „Weiter: 1.2 …“ als `thaliaSecondaryAction()` über die Breite, „Neu in 1.1“ als Textaktion (1190–1218).
- **H6 P3** ⓘ in den Zeilen `.tertiary`; Besonderheit in `rowMeta`.

### W – Woche (iPhone)
- **W1 P1** Kopf (WeekView.swift:104–213): ruhiger Hero (A2, `compact`), darunter **eine** Karte mit Zielbalken,
  Tagesstreifen und Wochenkontext, durch `Divider` getrennt, statt drei Karten. → Weniger Kanten, gleiche Infos.
- **W2 P2** Tagesstreifen (`WeekDayHeader`, 529–700): heute mit `Brand.accent.soft()`, Kürzel/Status `badgeLabel`,
  „n offen“ in `StatusTint(.behind)`-Farbe statt 9 pt Orange.
- **W3 P2** Kategoriekopf im Wochenblatt: Badge + Titel + `StatusPill("✓ über 8")` + Wert `metricInline`.
- **W4 P2** Zellen (`MarkCell.face`, Components.swift:166–198): Radius `cell`; „nicht geplant“ ohne Strichrahmen,
  nur ein zarter Punkt; heute = `.soft()`-Hintergrund statt nur Rahmen; Rahmen sonst `.hairline`.
- **W5 P1** CI: leeres `iphone-week-light` beheben (Aufnahme nach dem ersten Inhalt, wie P1.21).

### Z – Ziele
- **Z1 P1** Jahreskarte (GoalsView.swift:225–272): Zeitraum als zweite Zeile `rowMeta` unter dem Titel (einzeilig),
  „•••“ rechts oben; Kopfzeile wie §3 „Kopfbereiche“; „Zielüberprüfung vorbereiten“ = `thaliaPrimaryAction()`.
- **Z2 P2** `GoalCard` (349–451): „Ziel 1“ in `ink`, Ergebniszeile in `StatusTint`, Messwert-Chips `.surfaceInset`,
  Zahlen `metricInline`; Karte `thaliaCard()`.
- **Z3 P2** Zielseite: „im Rückstand“ als `StatusPill`, Balken in `StatusTint`; Achsentitel nicht über der Achse
  (1408). **Z4 P3** Zielüberprüfung: Segmente ohne Karte dahinter.

### R – Rückblick
- **R1 P1** Köpfe nach A5 („Wochenwertungen“, „Geparkte Ideen“, „Wochen“ gleich); Fußnote (ReviewView.swift:221) auf
  zwei Zeilen kürzen, Rest in „Wie wird gerechnet?“; Legende als `.hint`. → Mac-Fußnote nicht mehr abgeschnitten.
- **R2 P2** Diagrammfarben (205–211): bewertet Akzent, laufend `Brand.accent.soft()`, vor KW42 `.surfaceInset`,
  nicht abgeschlossen `StatusTint(.behind)`; Marke „Abschnitt 2“ innerhalb der Zeichenfläche.
- **R3 P2** `WeekHistoryRow` (337+): Ring 40 pt, Wert `metricInline`, „läuft“/„Archiv“ als `StatusPill`.

### Kopfbereiche (alle vier Tabs, iPhone)
- **K1 P2** Gleiche Gliederung: Inline-Titel mit zweiter Zeile (Heute ▾ / „24. Nov. · KW48 · Arbeitstag“; KW48 ▾ /
  „23.–29. Nov.“; Ziele / „Woche 26 von 53 · Abschnitt 2“; Rückblick / „Abschnitt 2 · seit KW43“), rechts „•••“.
  Baustein `ScreenTitle(title:subtitle:menu:)` aus `TodayTitleMenu` (TodayView.swift:3360–3390) ableiten.

### S – Blätter
- **S1 P1** Tag abschließen, Woche abschließen, Fokus: ruhiger Hero (A2) in eigener Sektion (A9).
- **S2 P1** „Woche abschließen“-Zielzeilen: Badge gefüllt, Titel `.primary`, Wert `metricInline` in `.primary`
  (nicht Zielfarbe), Zielbalken bleiben farbig.
- **S3 P1** „Heute im Blick“-Kacheln und `SummaryTile` (Glance.swift:13–48, 581–620): `.surfaceInset`, Radius
  `control`, Symbol Akzent, Titel `rowMeta` sekundär, Wert `metricValue`. Ausgaben-Kacheln gleich.
- **S4 P2** Wochenziele (`WeeklyTargetRow`, Components.swift:779–838): Titel links, darunter „0 von 86 Stk.“
  `metricInline` + `StatusPill(„hinter dem Plan“)`; der Krank-Hinweis einmal als Fußnote statt je Zeile.
- **S5 P2** Titel in Blättern immer inline und zentriert (auch Einstellungen, Apple Health), × links, Bestätigen rechts.
- **S6 P3** „Erfassen“ (Editors.swift:1881+): `tint` aller Optionen `Brand.accent` statt Regenbogen (Kit unverändert);
  Ausgaben: „Erfassen“ (Expenses.swift:92) als `thaliaPrimaryAction()`, gesperrt erkennbar statt grau-gläsern.

### E – Einstellungen
- **E1 P2** Inline-Titel im Blatt (S5), Köpfe nach A5, Fußnoten `.hint`; Symbole einheitlich Akzent (ist schon so).

### M – Mac
- **M1 P1** Heute passt in 1024 pt (§4).
- **M2 P1** Symbolleisten ruhig: Heute (TodayView.swift:3259–3302) und Woche (WeekTable.swift:119–160) mit Pfeilen als
  Symbol-Paar, Titelmenü mit „Zu heute“/„Diese Woche“, ein Wort-Knopf („Tag/Woche abschließen“), „Erfassen“,
  Spalten- und PDF-Knopf nur Symbol mit `.help`; Ziele/Rückblick (MainToolbar 3439–3452, ReviewView.swift:19–38) ebenso.
  → Kein Überlauf » mehr bei 1024 pt.
- **M3 P1** Blätter: „Schließen“ statt grauem × (A6).
- **M4 P2** Seitenleisten-Fuß (Glance.swift:944–1035): `rowMeta`/`hint` statt 9,5-pt-Versalien, Bezeichnung/Wert als
  `Grid`, Abstand `Space.s`; Kopf „Heute · Di, 24. Nov.“ in `sectionTitle`.
- **M5 P2** Heute-Liste (`CategoryListRow`, 917–950): Titel `lineLimit(2)`, rechts eine Form (Prozent `metricInline`
  sekundär, Wertung `.primary`, ✓) bündig. **M6 P2** Wochentabelle nach W4, Zeilenstreifen `.surfaceInset` halb.
- **M7 P3** Karten am Mac mit Haarlinie (in `thaliaCard()`); Diagramm-Überlappung in der Zielseite (Z3).

### U – Watch
- **U1 P2** „Offen“-Zeilen (WatchHomeView.swift:222–235): Schlüssel in `GoalPalette.ink` (dunkel), Kurztitel,
  Anzahl rechts `monospacedDigit`, statt „1.1 Titel · 1“ als Fließtext.
- **U2 P2** Statuskarte (256–285): fertig-Farbe `StatusTint(kind: .reached).color` statt `.green`; Zahlen rund und
  `monospacedDigit`. **U3 P3** Power-Hours-Zeile mit `.listItemTint(Brand.accent)`.

### X – Widgets
- **X1 P2** Feste Größen 9/10/13 pt (ThaliaWidgets.swift:566–720) → `caption2`/`caption` + `minimumScaleFactor`;
  Ring- und Wochenzahl `monospacedDigit`.
- **X2 P2** Darstellungsarten: `.widgetAccentable()` an Ring und Hauptzahl; bei `widgetRenderingMode != .fullColor`
  kein Verlauf in `WidgetBackground` (310–314). **X3 P3** Schlüssel in `GoalPalette.ink`. (F8 – Sperrbildschirm – in Q2.)

### PDF
- **P1 P1** Fester Akzent `PDFStyle.accent = Color(red: 0.075, green: 0.439, blue: 0.498)` (#13707F) statt
  `Brand.accent` in RangePDF/PDFExport (D14). → Teal statt Blau, auch in den CI-Bildern prüfen.

### 3.11 Zu bestätigen (weicht von früheren Entscheidungen ab)
v11 P6.15 („Erfassen“ am Mac mit Wort) → nur Symbol (M2); R60 (Mac-Titel mit langem Datum) → „Di, 24. Nov.“ (§4);
R38 (Ring in der iPhone-Titelzeile) → nur Zubehörleiste (H4, P2); v4/V12 („lebendige Köpfe“) → ruhiger Hero, Verlauf nur
noch für Teilen/PDF/Feiermoment (A2).

## 4. Mac Heute bei 1024 pt

**Befund (mac-log Lauf 47, „… at 8 s“):**
`widths: detail=889, sidebar=230, today list=250, today page=638, window=1024`, `detail check: 1024 − 230 − 889 = −95`.
`layout` Heute: `split1 1127: [1127/fit 889, 300/fit 300]`; Woche: `split1 1024: [1024/fit 748, 270/fit 270]`.
„fit“ ist `NSView.fittingSize` der Spalte, also die **ideale Breite des SwiftUI-Inhalts**: 889 = Liste 250 + Trenner 1 +
Seite 638. Symbolleiste Heute: ‹ 36, „Zu heute“ 72, › 36, „Tag abschließen“ 144, „Erfassen“ 97, Spalte 40 = 425 pt plus
Titel „Dienstag, 24. November 2026“ (~215 pt). Die Woche hat mit 123 + 126 + 135 + 165 + 157 + 97 = 803 pt **mehr**
Symbolleiste als ihr „fit“ (748) und passt trotzdem – AppKit schiebt Überzähliges in den Überlauf ». Die Leiste setzt
die Spaltenbreite also nicht; die ideale Breite des Inhalts tut es. Darum zwei Hebel, der erste entscheidet:

1. **Ideale Breite festlegen** (TodayView.swift:343–358, `TodaySplit.split`, nur macOS):
   ```swift
   HStack(spacing: 0) {
       list.frame(width: AppModel.todayListWidth)
       Divider()
       detail.frame(minWidth: AppModel.todayPageMinWidth, idealWidth: AppModel.todayPageMinWidth, maxWidth: .infinity)
   }
   .frame(minWidth: AppModel.todayMinWidth, idealWidth: AppModel.todayMinWidth, maxWidth: .infinity)
   // AppModel: static let todayMinWidth: CGFloat = todayListWidth + 1 + todayPageMinWidth   // 651
   ```
   Ein `frame` mit `idealWidth` meldet bei offener Breite genau diesen Wert, egal wie breit Kinder ideal wären – die
   Spalte will dann 651 statt 889 pt.
2. **Symbolleiste kürzen** (TodayView.swift:136–142, 254–275, 3259–3302): Titel `day.shortLabel` („Di, 24. Nov.“),
   Untertitel „Heute · KW48 · Arbeitstag“ (am heutigen Tag) bzw. „KW48 · Arbeitstag“, Titelmenü bleibt
   (`TodayDayMenu` hat „Zu heute“ schon; ⌘T in „Gehe zu“ bleibt). „Zu heute“-Knopf entfällt; ‹ › als zwei Symbol-Knöpfe
   (oder `ControlGroup` mit `.controlGroupStyle(.navigation)`) mit `.help`; „Tag abschließen“ bleibt der einzige
   Wort-Knopf; „Erfassen“ und „Heute im Blick“ nur Symbol mit `.help` und unverändertem `Label` für VoiceOver.
   Leiste ≈ 290 pt + Titel ≈ 95 pt statt 425 + 215 – ruhiger und Reserve, falls AppKit den Titel doch mitzählt.

**Prüfen** (CI `[screenshots]`, `mac-log.txt`):
- `detail check at 8 s: window 1024 − sidebar 230 − detail 794 = 0` – R nie negativ.
- `widths at 8 s: detail=794, … today list=250, today page=543`.
- `layout at 8 s` (Heute): `split0 1024: [238/fit 208, 1024/fit ≈ 889] | split1 1024: [1024/fit ≈ 651, 300/fit 300]`
  (die Detailspalte reicht unter die Seitenleiste, daher +238 in split0 – heute 1127 = 889 + 238), Symbolleiste ohne
  den 72-pt-Eintrag, Summe ≈ 290.
- `mac-today.png`: Seitenleisten-Texte an derselben Stelle wie in `mac-week` (x ≈ 54), Kategorie-Kopf mit ⓘ und „Alle …“
  und der Spalten-Knopf ganz sichtbar; `mac-week/goals/review` unverändert R = 0. Am Gerät: ab 1150 pt Raum zeigt sich
  die Spalte wie bisher.

**Falls R danach noch < 0:** (a) Diagnose-Layout nur für macOS/DEBUG, das die ideale Breite eines Teils loggt:
```swift
struct IdealWidthProbe: Layout {
    let name: String
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        if proposal.width == nil { diagMeasure("\(name) ideal", child.sizeThatFits(.unspecified).width) }
        return child.sizeThatFits(proposal)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
    }
}
// IdealWidthProbe(name: "today page") { detail }   – ebenso für list, CategoryPage-Liste und Kopf
```
(b) Rückfall ohne Kinder-Ideal: Seite mit fester Breite aus dem bekannten Raum,
`.frame(width: max(AppModel.todayPageMinWidth, app.roomWidth - AppModel.todayListWidth - 1 - inspectorWidth))`
(`inspectorWidth` = 0, solange `showsGlanceColumn` falsch ist).

## 5. Fallen, die erst die Mac-Typprüfung findet

`swiftc -parse` unter Linux lässt alle durch – vor jedem Push die geänderten Dateien darauf durchsehen:
1. Lange `??`-/Ternär-Ketten oder Rechnungen in `body` → getypte Hilfsfunktion/`let x: T = …` davor.
   `grep -nE '\?\?.*\?\?|\?[^:]*:[^?]*\?[^:]*:' <dateien>`.
2. `Section("Titel") { … } footer: { … }` gibt es nicht → `Section { … } header: { SectionHeader("Titel") } footer: { … }`.
3. `if`/`else`, das in einem ViewBuilder ein `let` zuweist → Hilfsfunktion oder ein Ternär mit Typangabe.
4. `Optional(x)` nur auf nicht-optionalen Werten (`Optional(option).textColor` mit `option: Mark`); auf `Mark?` direkt.
5. `.background(SomeView(), in: shape)` gibt es nicht → `.background(ShapeStyle, in:)` oder `.background { … }`.
6. Verschiedene ShapeStyles in einem Ternär (`selected ? fill.gradient : color.opacity(0.1)`) → `AnyShapeStyle` aus
   einer getypten Eigenschaft (wie `fillStyle`), nie inline.
7. Neue Token-Namen dürfen nicht mit SwiftUI kollidieren: kein `background`, `foreground`, `separator`, `fill`, `tint`,
   `selection`, `placeholder`, `windowBackground` als `ShapeStyle`/`Color`-Member; Flächen nur in
   `extension ShapeStyle where Self == Color` (nicht zusätzlich in `extension Color`).
8. Keine verschachtelten Typen für Rollen (`.font(.Thalia.cardTitle)` findet der Compiler nicht) → flache Namen.
9. `Font`-/`Color`-Tokens als `static var { }` statt `static let` (Swift-6-Nebenläufigkeit), `system(_:design:weight:)`
   mit Textstil statt `size:`.
10. Plattform kapseln: `UIColor(dynamicProvider:)` gibt es auf watchOS nicht – in `GoalPalette` (auch Watch/Widgets)
    `#if os(iOS)` / `#elseif os(macOS)` / `#else` dunkel; `navigationSubtitle`, `toolbarTitleMenu`, `NSColor`,
    `.inspectorColumnWidth`-Logik, `ControlGroup`-Stil nur im macOS-Zweig; `topBarTrailing`, `listSectionSpacing`,
    `navigationBarTitleDisplayMode`, `keyboardType` nur iOS; `.glassProminent`/`glassEffect` nicht auf watchOS.
11. `frame`-Argumente in Reihenfolge `minWidth, idealWidth, maxWidth, minHeight, idealHeight, maxHeight, alignment`.
12. `self` nicht in Closures im `init` einer Struct, bevor alle Eigenschaften gesetzt sind.
13. Große Views in Teile schneiden (berechnete Eigenschaften/Unter-Views); keine geänderte Ansicht über 160 ms
    Typprüfung (Harness wie v11). Keine `.toolbar(id:)` am Mac (Absturz 1.6.0).

## 6. Abnahme Q3
- CI-Bilder nach P1 und nach P2 gegen Lauf 47: alle iPhone-Bildschirme hell und dunkel, Mac Heute/Woche/Ziele/Rückblick
  und Blätter, Watch. Kein Verlauf im Inhalt, kein Text unter 11 pt, keine abgeschnittenen Titel aus D8.
- Kontrast: Zieltexte und gewählte Markierungen ≥ 4,5 : 1 in beiden Modi (Core-Test der RGB-Mischung, §2).
- Dynamic Type bis AX3 (Heute, Tag abschließen, Wochenziele) und VoiceOver-Sätze unverändert; Mac-Symbolknöpfe mit
  `.help` und gesprochenem Namen.
- Nichts geht verloren: jede Zahl, jedes Statuswort und jeder Weg (Zu heute, Spalte, PDF, Erfassen) ist noch da – im
  Titelmenü, als Symbol oder per Kürzel.
- Mac: `detail check` R = 0 bei 1024 pt (§4); keine Überlauf-» in Heute und Woche.
