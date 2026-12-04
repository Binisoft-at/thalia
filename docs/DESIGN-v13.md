# Thalia v13 – Gestaltung auf Award-Niveau

Stand 4. Dez. 2026. Grundlage: CI-Lauf 57 (iPhone hell/dunkel, Mac 1024 × 768, Watch), Code-Stand `cbb0448`,
[DESIGN-v12.md](DESIGN-v12.md) (Regeln, die weiter gelten, wo hier nichts anderes steht). Auftrag: „ein großes
Upgrade der UI und UX – orientiert an Weltklasse-Apps, als ob wir einen Design-Award gewinnen wollen“.

## 1. Leitbild

**Thalia ist ein ruhiges Instrument mit einer Signatur.** Vorbilder und was wir von ihnen nehmen:

| Vorbild | Was wir übernehmen |
|---|---|
| Apple Fitness / Aktivität | Der Ring als Identität: Verlaufsbogen, runde Enden, füllt sich beim Erscheinen. Zahlen groß und rund. |
| Things 3 | Großzügige Leere, ein Hauptinhalt je Bildschirm, nichts erklärt sich mit Absätzen. |
| Streaks / Gentler Streak | Jede Kategorie hat eine Farbe und einen eigenen kleinen Ring – man sieht den Tag auf einen Blick. |
| Linear / Craft | Typografische Hierarchie statt Rahmen: Titel, Zahl, Metadaten – drei Stufen, nicht mehr. |
| Oura | Ein Wert pro Karte, der die Karte trägt; Details auf Abruf. |
| iOS 26 | Glas nur für Schwebendes (Tab-Leiste, Zubehör, Symbolleisten); Inhalt flach und klar. |

**Fünf Prinzipien**
1. **Eine Signatur:** der Ring (`ProgressRing`). Tag, Kategorie, Ziel, Woche, Fokus – überall derselbe Ring, nur die
   Farbe trägt die Bedeutung (Zielfarbe = Ziel/Kategorie, Akzent = Woche/Tag, Status = Status).
2. **Hierarchie durch Schrift:** `displayTitle` für Köpfe, `metric*` für Zahlen, `rowMeta`/`hint` für alles
   Nebensächliche. Keine Abkürzungen mit Punkt („Finanzverhal.“), keine abgeschnittenen Schlüssel („1.⏎1“).
3. **Weglassen:** Erklärungen über zwei Zeilen falten sich (`InfoNote`: eine Zeile + „Mehr“). Jeder Bildschirm hat
   genau eine Hauptaktion.
4. **Bewegung als Antwort:** jede Berührung antwortet – Haptik, Symbol-Effekt, Zahl mit `numericText`, Ring mit Feder.
   Nichts bewegt sich von selbst; „Bewegung reduzieren“ schaltet alles ab (`Motion`, `ProgressRing`).
5. **Gleich gebaut:** eine Karte (`thaliaCard`), ein Kopf (`SectionHeader`), eine Pille (`StatusPill`), ein Ring,
   ein Fortschrittsbalken je Bildschirmart. Mac und iPhone teilen die Bausteine, nicht die Dichte.

## 2. Bausteine (App/Sources/Style.swift – nur dort ändern)

- **Ring** `ProgressRing(progress:tint:lineWidth:track:animatesIn:) { Mitte }` – Spur = Farbe 16 %, Bogen =
  `AngularGradient` von Farbe+28 % Weiß zur vollen Farbe, runde Enden, füllt sich beim Erscheinen mit `Motion.reveal`.
  `animatesIn: false` für PDF und Bilder. `ScoreRing` und der Ring der `HeroCard` nutzen ihn schon; `FillRing`,
  `MiniFill`, `CategoryHeadRing` und alle eigenen `Circle().trim` stellen darauf um.
- **Schrift** neu: `displayTitle` (title2, rund, fett – Hero-Titel, erste Karte eines Bildschirms),
  `metricDisplay` (title, rund, fett – große Zahl außerhalb eines Rings), `eyebrow` (caption, halbfett – Bezeichnung
  über einem Wert). Bestehende Rollen aus v12 bleiben.
- **Bewegung** `Motion.tap` (Markierung, Chip, Schritt), `Motion.reveal` (Ring, Balken, Karte, die aufgeht),
  `Motion.page` (Seiten, Abschnitte). Haptik nur über `.sensoryFeedback`: `.selection` beim Wechsel von Seite/Chip,
  `.impact(weight: .light)` beim Setzen einer Markierung, `.success` beim Erledigen einer Kategorie/eines Tages,
  `.increase`/`.decrease` bei Schritten. Symbol-Effekte: `.bounce` beim Erledigen, `.contentTransition(.symbolEffect(.replace))`
  beim Wechsel eines Symbols.
- **Info** `InfoNote("eine Zeile", detail: "der Rest")` – ersetzt Fußnoten und Einleitungen über zwei Zeilen.
- **Schlüssel** `KeyBadge` bricht nie um (`fixedSize`).
- Unverändert aus v12: `thaliaCard`, `SectionHeader`, `StatusPill`, `StatusTint`, `GoalPalette.ink/fill/soft`,
  `thaliaPrimaryAction`/`thaliaSecondaryAction`, `Space`, `Radius`.

**Weicht ab von v12:** Ringe und Fortschrittsbalken dürfen einen Verlauf **in einer Farbe** tragen (hell → voll);
Inhaltsflächen bleiben ohne Verlauf und ohne Schatten. Hero-Titel in `displayTitle` statt `headline`.

## 3. Bildschirme

Jeder Punkt: was, warum, Datei. **H** Heute, **W** Woche, **Z** Ziele, **R** Rückblick, **S** Blätter, **M** Mac.

### H – Heute (TodayView.swift, RootView.swift)
- **H1 Kategorienleiste** (`CategoryChips`/`CategoryChip`): jede Kategorie als Kachel mit kleinem `ProgressRing`
  in der Zielfarbe (erledigt: Häkchen im Ring, `.bounce`), Schlüssel und Kurztitel **ohne** Abkürzungspunkt
  (zweizeilig erlaubt, sonst ganzes erstes Wort). Gewählt: Zielfarben-Füllung gleitet mit `matchedGeometryEffect` von
  Kachel zu Kachel; Wechsel mit `.sensoryFeedback(.selection)`.
- **H2 Kategorie-Kopf** (`CategoryPage`): Titel in `displayTitle`, Ring 44 pt mit „3/4“ in der Mitte, Fortschritt
  als Satz („Noch 1 offen“ / „Alles erfasst“) in `rowDetail`; ruhige Zielfarben-Fläche wie v12.
- **H3 Markierungsknöpfe** (`MarkOptionButton`): Setzen = `.impact(weight: .light)` + Symbol-`.bounce`; die letzte
  offene Markierung einer Kategorie = `.success`. Gewählter Zustand gleitet (`Motion.tap`).
- **H4 Abschluss & Notizen** (`DayPage`): Kopf mit großem Tagesring (Akzent) und Satz, „Tag abschließen“ als einzige
  Hauptaktion; Erklärsätze als `InfoNote`.
- **H5 Ringe** `FillRing`, `MiniFill`, `CategoryHeadRing` auf `ProgressRing`.

### W – Woche (WeekView.swift, WeekTable.swift, Components.swift)
- **W1 Kategorie-Köpfe** im Wochenblatt: Schlüssel + Titel + Pille links, Wert rechts – nie umbrochen
  (CI-Lauf 57: „1.⏎1“, „8,2⏎5“).
- **W2 Zielbalken** (`GoalBars`): Kapseln mit Verlauf in der Zielfarbe, wachsen beim Erscheinen (`Motion.reveal`),
  heutiger Wochenwert über dem Balken nur bei genug Breite; leere Ziele als gepunktete Spur.
- **W3 Tagesstreifen** (`WeekDayHeader`): heute als Akzent-Kapsel, abgeschlossene Tage mit kleinem Ring statt
  Siegel-Symbol, Wertung darunter in `metricInline`.
- **W4 Zellen** (`MarkCell`, `WeekMarkCell`): gesetzte Markierung mit Symbol-Übergang (`.replace`) und leichter Haptik.
- **W5 Wochenziele** (`WeeklyTargetRow`): ein Fortschrittsbalken-Stil (Kapsel, Verlauf in Statusfarbe, Tempo-Strich),
  „Ziel 86 statt 100 – 1 Tag krank“ einmal als `InfoNote` statt je Zeile.

### Z/R – Ziele und Rückblick (GoalsView.swift, ReviewView.swift, GoalResults.swift, ReadingList.swift, Segments.swift)
- **Z1 Jahreskarte**: „Woche 27 von 53“ in `displayTitle`, Jahresfortschritt als Kapselbalken mit Abschnittsmarken,
  „Zielüberprüfung vorbereiten“ einzige Hauptaktion.
- **Z2 Zielkarten** (`GoalCard`): Ring links in Zielfarbe (Signatur), Titel `cardTitle`, Kategorien als Zeilen mit
  Mini-Balken; Sparkline mit Verlauf darunter.
- **Z3 Zielseite** (`GoalDetailContent`): Kopf wie Hero (Ring + `displayTitle`), Ergebnisse als Karten mit Statuspille.
- **R1 Wochenwertungen** (`ReviewView.scoreChart`): Balken als abgerundete Säulen (`cornerRadius`) mit Verlauf,
  bewertete Wochen Akzent, laufende Woche hell; Wertlabels `metricInline`.
- **R2 Wochenliste** (`WeekHistoryRow`): Ring links (`ScoreRing`), KW in `cardTitle`, Zeitraum `rowMeta`, Pillen.

### S – Blätter (CloseDayView, CloseWeekView, Focus, Glance, Expenses, Editors, SettingsView, ConnectedApps,
PastImport, PlanBasisView, Backups, ImportView, HealthShareSettings, Explainers, SheetChrome)
- **S1 Erklärtexte** über zwei Zeilen → `InfoNote` (Verbundene Apps, Vergangene Woche nachtragen, Planbasis,
  Sicherungen, Apple Health, Einstellungen-Fußnoten, Tag/Woche abschließen).
- **S2 Erfassen** (`Editors`): Kacheln mit Akzent-Symbol auf Akzent-Hauch, Titel `cardTitle`, Zeile darunter `rowMeta`
  einzeilig; Liste darunter ohne Unterzeilen über eine Zeile.
- **S3 Heute im Blick / Ausgaben / Fokus**: Kacheln mit `eyebrow` + `metricDisplay`; Fokus-Diagramm mit abgerundeten
  Säulen.
- **S4 Tag/Woche abschließen**: Hero mit Ring (Signatur), Schritte als nummerierte Köpfe („1 · Belege prüfen“) in
  `SectionHeader`, Zielzeilen mit Mini-Ring in Zielfarbe statt Zahlenkreis.

### M – Mac
- Alles oben gilt auch am Mac; Dichte bleibt (Tabellen, Seitenleiste). Keine neuen Symbolleisten-Wörter.

## 4. Abnahme
- CI `[screenshots]`: alle iPhone-Bildschirme hell/dunkel und Mac gegen Lauf 57 – keine abgeschnittenen Schlüssel oder
  Titel, kein Text unter 11 pt, keine Abkürzung mit Punkt in der Kategorienleiste, Ringe überall gleich gebaut.
- Kontrast wie v12 (Zieltexte und gewählte Markierungen ≥ 4,5 : 1), Dynamic Type bis AX3 auf Heute, VoiceOver-Sätze
  unverändert oder besser, „Bewegung reduzieren“: nichts füllt oder federt.
- Nichts geht verloren: jede Zahl, jedes Statuswort und jeder Weg ist noch da.
- Fallen der Mac-Typprüfung: [DESIGN-v12.md §5](DESIGN-v12.md#5-fallen-die-erst-die-mac-typprüfung-findet).
