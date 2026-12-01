# Thalia v12 (Version 1.11.0, Tour-Version 12) – Planbasis, Prompt A–F, Zeitraum-Null-Regel, Design

Anlass (1. Dez. 2026): 1.10.0 (58) ist auf TestFlight. Bini möchte die Jahres- und Quartalsgrundlagen **einmal**
hinterlegen; jeder neue Chat soll sie aus „Prompt kopieren“ bekommen, der Wochenzusatz bleibt kurz. Dazu eine Null-Regel
für einen Zeitraum (Quartal) und ein professionelleres, ruhigeres Design. Die offenen Fragen aus v11 §4 entscheidet
dieser Plan selbst (§1.6). Der Ablauf bleibt: Prompt kopieren → kurzen Wochentext ergänzen → ChatGPT → CSV importieren.

**Öffentliches Repo:** Die Inhalte der Planbasis (Ziele, Regeln, Termine, Namen) sind Binis Daten. Sie stehen nur in
der App (iCloud, Sicherung), nie im Code, in Tests, Fixtures oder Doku. Beispiele bleiben neutral.

**Keine CloudKit-Schemaänderung** (wie v8–v11): neue Daten als JSON-Datensätze in `AppSetting` (`SettingRecord`-Muster
aus v10). CSV bleibt bei 15 Spalten; keine neuen Spalten, kein `period=quartal`, kein neues Flag.

## 0. Was der Code schon kann (geprüft am 1. Dez. 2026)
1. **Wochenersatz beim Import:** Eine Woche, die eine Datei plant, ersetzt die vorhandene: Punkte und Messwerte dieser
   Woche, die die Datei nicht mehr enthält, gehen in den Papierkorb, die alte Fassung ins Archiv (R49, „Widerrufen“
   holt sie zurück). Ausgelassene Altpflichten bleiben also nicht aktiv; Historie (Markierungen, Werte, Noten früherer
   Wochen) bleibt. Gleiche ids behalten ihre Markierungen und Werte.
2. **Struktur:** Ziele, Kategorien (auch neue wie „2.5“), Messwerte und Punkte kommen über die vorhandenen Zeilenarten
   `goal`, `category`, `measure`, `item`. Ein neues Ziel oder eine neue Kategorie ist ohne Codeänderung möglich.
3. **Tages-Null-Regel:** `flags` `ko` an einem Punkt – ✗ setzt die Kategorie an diesem Tag auf 0. Eine Regel über einen
   Zeitraum gibt es nicht.
4. **Prompt:** „Prompt kopieren“ enthält Grundsätze (fest im Code), CSV-Anweisungen, Struktur, Messwerte mit Quellen,
   App-Änderungen, Beispiel, Vorwochenbericht, Jahresziel-Ergebnisse, Ausgangsplan (CSV), Tendenz, „Schon
   eingetragen“. Eine dauerhafte, bearbeitbare Planbasis gibt es nicht. Einige feste Grundsätze sind veraltet bzw.
   persönlich (Fasten/Essfenster als Pflicht, zwei feste Projektnamen, Beispiele mit privaten Messwerten).

## 1. Entscheidungen

### 1.1 Planbasis (dauerhaft, bearbeitbar)
1. **Abschnitte** (`PlanBasisEntry`, JSON `plan.basis.<id>`): Titel, Text (Markdown-ähnlich, frei), optional `von`/`bis`
   (Tage), Reihenfolge, Art (`regel` · `termin` · `progression` · `hinweis`), `modifiedAt`, `deletedAt`. Ohne Datum gilt ein
   Abschnitt immer. Ein `termin` ist ein Stichtag (nur `von`).
2. **Änderungsstand:** jede Änderung schreibt einen Eintrag ins Änderungsprotokoll (`plan.basis.log`, die letzten 100:
   Datum, Gerät-Art, „neu“/„geändert“/„entfernt“, Titel); der Kopf der Planbasis zeigt „Stand 01.12.2026 · 12 Änderungen“.
   Gelöschte Abschnitte gehen in „Zuletzt gelöscht“ (Widerrufen, 30 Tage).
3. **Auswahl nach Zielwoche**, nicht nach Exportdatum: Ein Abschnitt gehört in den Prompt, wenn sein Zeitraum die
   Zielwoche berührt. Beginnt oder endet er innerhalb der Woche, steht das am Abschnitt („gilt ab Fr 15.01.“, „gilt bis
   Do 14.01.“). Abschnitte, die in den nächsten 6 Wochen beginnen, und Termine der nächsten 6 Wochen stehen unter
   „Demnächst“. Bei `progression` mit Zeitraum: „Woche 3 von 13 dieses Zeitraums“.
4. **Bearbeiten:** Einstellungen → Jahresziele → „Planbasis“ (iPhone, iPad, Mac); auch aus „Prompt kopieren“ erreichbar
   („Planbasis bearbeiten…“). „Text einfügen“ und „Aus Datei übernehmen…“ (Text, Markdown oder PDF – PDF-Text über PDFKit,
   Seiten wählbar, z. B. ohne Seite 1) legen Entwürfe an, die Bini prüft. „Vorschau im Prompt“ zeigt Abschnitt B für eine
   gewählte Woche.
5. **Wochenwerte bleiben Wochenwerte:** Die Planbasis ändert keinen Plan, keine Woche, keine Note. Eine einmalige
   Abweichung steht in Binis Wochentext oder der week-Zeile, nie in der Planbasis.
6. **Sicherung und Sync:** `plan.basis.` und `plan.rule.` stehen in `SettingKeys.all` (Sicherung, `record`-Zeilen,
   Wiederherstellen); ältere Builds übergehen sie.

### 1.2 „Prompt kopieren“ in Abschnitten A–F
Reihenfolge (die Woche ist immer die Zielwoche):
- **A. CSV-Anweisungen** – wie heute (Header, Zeilenarten, Spalten), dazu Grundsätze, die für alle gelten (§1.3).
- **B. Planbasis für KWnn** – alle gültigen Abschnitte als Text, mit Datumsgrenzen und „Demnächst“ (§1.1.3). Ohne
  Planbasis: ein Satz „Noch keine Planbasis hinterlegt – Einstellungen → Jahresziele → Planbasis.“
- **C. Struktur** – Ziele und Kategorien mit ids, Messwerte mit Einheit, Ziel, Zeitraum und tatsächlicher Quelle (`link`),
  App-Änderungen der Woche.
- **D. Vorwoche** – Bericht der letzten Woche, Jahresziel-Ergebnisse, Tendenz, vollständiger Ausgangsplan als CSV.
- **E. Zeitraum-Regeln** – je aktive Regel: Zeitraum, ausgelöst ja/nein, Datum des ersten bestätigten Ereignisses, Tage
  ohne Angabe (§1.4). Ohne Regel entfällt E.
- **F. Hinweis** – „Darunter folgen meine Angaben für KWnn (Termine, Budgets, Ausnahmen). Was ich nicht nenne, läuft
  nach Planbasis und Ausgangsplan weiter.“ Danach die Überschrift für Binis Text.

**Vorrang** (steht in A): ausdrückliche Angaben dieser Woche → gültige Planbasis → Ausgangsplan/Vorwoche. Beispiele
erklären nur das Format. Nichts unaufgefordert steigern.

### 1.3 Grundsätze im Code: allgemein statt persönlich
Persönliche oder veraltete Sätze kommen aus dem Code und gehören in Binis Planbasis: Fasten/Essfenster als Pflicht, die
zwei festen Projektnamen, private Beispiele (Messwerte, Nachhilfe). Neu und allgemein:
- „Offen“ oder fehlende Angaben sind keine 0; „0“ ist eine ausdrückliche Menge. Fehlt ein nötiger Wochenwert (z. B. ein
  Budget), in der week-Zeile als „fehlt: …“ nennen statt ihn zu erfinden.
- Einmalige Umstände der Vorwoche (Krankheit, Abwesenheit, Sondertage) sind keine Vorgaben für die neue Woche; sie
  bleiben nur Rückblick.
- Überlappende Zeiten (dieselbe Stunde für zwei Zwecke) nicht doppelt als Kapazität zählen.
- Arbeitsbudgets (Power-Hours je Bereich) setzt Binis Wochentext; ohne Angabe gilt der Ausgangsplan.
- Nicht genannte Dauerregeln der Planbasis laufen weiter.
- Neue Kategorien und Punkte nur über die vorhandenen Zeilenarten; bestehende ids nie für sachfremde Inhalte; Ziele
  bleiben, wie sie sind (keine neuen Ziele ohne ausdrückliche Bitte).
- Eine Woche in der Datei ist der vollständige Wochenplan: Was fehlt, entfällt für diese Woche (§0.1).

### 1.4 Zeitraum-Null-Regel (z. B. Quartal)
1. **Datensatz** `PeriodRule` (JSON `plan.rule.<id>`): Titel, Kategorie, `von`, `bis`, Auslöser – ein Messwert mit
   Schwelle (`> 0`, „bestätigter Konsum“) und/oder ein Punkt mit ✗ („bestätigter Verstoß“), Beschreibung.
2. **Status** wird aus **allen** Tagen des Zeitraums berechnet (nie nur Vorwoche oder Tendenz): ausgelöst, sobald an
   einem Tag im Zeitraum der Messwert die Schwelle überschreitet oder der Punkt ✗ hat. Tage vor `von` zählen nicht.
   Fehlende Werte, ein leerer Punkt oder ein ausgelassener Hilfspunkt sind **kein** Ereignis. Eine Korrektur (Wert auf 0,
   ✗ entfernt) hebt den Status beim nächsten Lesen auf – er wird nie gespeichert, nur berechnet.
3. **Lücken:** Tage im Zeitraum bis heute, an denen der Auslöser keinen Wert/keine Markierung hat (nur Tage, an denen
   Messwert bzw. Punkt geplant war). „Kein bestätigter Verstoß“ ≠ „vollständig belegt“ – beides steht da.
4. **Wirkung:** nur auf die **Zeitraum-Wertung** der Kategorie (Durchschnitt der Wochen-Kategorienoten im Zeitraum):
   ausgelöst → 0, angezeigt als „Ø 8,4 → 0 (Regel ausgelöst am 12.12.)“. Tages- und Wochennoten bleiben unverändert;
   Tracking läuft weiter. Keine Division durch 0 (kein gewerteter Tag → „–“).
5. **Anzeige:** Ziele → Zielseite der Kategorie und Kategorie-Zeile (Abzeichen „Regel ausgelöst“ rot / „läuft · ohne
   Verstoß“), Zielüberprüfung für Zeiträume, die die Regel berühren, Prompt Abschnitt E, Wochenbericht eine Zeile.
6. **Bearbeiten:** in der Planbasis unter „Zeitraum-Regeln“ (Kategorie, Zeitraum, Auslöser aus den Messwerten und
   Punkten der Kategorie).
7. Die Tages-Null-Regel (`ko`) bleibt unverändert und getrennt.

### 1.5 Design: ruhiger, klarer, professioneller
Ziel: weniger Lärm, klare Hierarchie, gleiche Bausteine überall, auf iPhone und Mac.
- **Ein Satz Gestaltungsgrößen** in `Style.swift`: Abstände (4/8/12/16/24), Radien (Karte 16, Kapsel), Schriftstufen
  (Titel, Abschnitt, Zeile, Hinweis), Farben (Akzent, Statusfarben `StatusTint`, Flächen), Schatten sparsam.
- **Karten und Listen:** eine Kartenform, einheitliche Abschnittsköpfe, ruhigere Hintergründe statt bunter Flächen,
  Zahlen in Tabellenziffern, keine abgeschnittenen Titel, Statusfarben nur für Status.
- **Kopfbereiche** (Heute, Woche, Ziele, Rückblick) mit derselben Gliederung; Farbverläufe zurückhaltender und nach
  10 s ruhig (F13).
- **Mac:** ruhigere Symbolleisten, Heute ohne Überbreite bei 1024 pt (Rest aus v11), Spalten mit klaren Trennern.
- Vorgehen: Prüfung der CI-Bilder → Gestaltungsregeln → Umsetzung → CI-Bilder → zweite Runde.

### 1.6 Offene Fragen aus v11 §4 – entschieden
F1 iPad wertet wie der Mac · F2 Abzeichen „✓ ab 8“ (Regel ab 8,00) · F3 Mac: „Schließen“ statt × (außer Tag/Woche
abschließen) · F4 Sprung zur Kategorie reicht · F5, F7 nicht in v12 · F6 beobachten · F8 Titel und Notizen im Widget auf
dem Sperrbildschirm ausblenden · F9, F10 bleiben · F11 überall „Jänner“ · F12 Sicherungen in „Dateien“ sichtbar ·
F13 Verlauf nach 10 s ruhig · A: eigene Health-Werte des iPhones bleiben im Prompt (nützlich für die Planung) · B: das
Einspielen einer 1.9.0-Sicherung ohne iCloud bleibt wie in 1.10.0.

### 1.7 Version, Tour
`MARKETING_VERSION = 1.11.0`. Tour 12: ein Schritt „Planbasis“ (einmal hinterlegen, Prompt bekommt sie automatisch).

## 2. Pakete
- **Q1 Core** (`Packages/ThaliaCore`): `PlanBasisEntry`, `PlanBasisLog`, `PeriodRule`, `PeriodRuleStatus` (Berechnung aus
  Tagen, Marken, Werten), Auswahl nach Woche (`PlanBasis.section(for:entries:today:)`), Prompt A–F in `PlanPrompt`
  (neue Parameter mit Standardwerten), allgemeine Grundsätze (§1.3), `SettingKeys` (+ `all`, `records`), Bericht-Zeile,
  Tour 12, F2/F11; Tests `V12Tests.swift` (Auswahl 11.–17.01. mit Wechsel 15.01., Lücken ≠ Verstoß, Ereignis aus älterer
  Woche bleibt, Korrektur hebt auf, vor `von` zählt nicht, Ziel 0 ohne Division, CSV-Header unverändert, Import ersetzt
  ausgelassene Punkte ohne doppelte aktive Punkte).
- **Q2 Shared + App (Funktion):** Speicher und Lesen (`TrackerStore+Records`), Prompt-Aufruf mit Planbasis und Regeln,
  `PlanBasisView.swift` (Liste, Editor, Datei/PDF übernehmen, Vorschau, Protokoll, Regeln), Einstiege (Einstellungen →
  Jahresziele, Prompt-Fenster), Anzeige der Regel (Ziele, Zielüberprüfung), F3/F8/F12/F13, Tour-Karte, Doku (IMPORT,
  STATUS, TESTING v12, TOUR, ARCHITECTURE).
- **Q3 Design:** Gestaltungsregeln aus den CI-Bildern, Umsetzung in den Ansichten, Mac-Heute-Breite.

## 3. Abnahme
- Planbasis anlegen, App neu starten → Abschnitte da; „Prompt kopieren“ enthält Abschnitt B vollständig.
- Zielwoche 11.–17.01.2027 mit zwei Abschnitten „bis 14.01.“ / „ab 15.01.“ → beide mit Datumsgrenzen.
- Regel: Ereignis in einer älteren Woche des Zeitraums bleibt in späteren Prompts; fehlende Werte lösen nicht aus; Wert
  korrigiert → Status aufgehoben; Ereignis vor `von` zählt nicht.
- CSV-Header unverändert; Import einer Woche ohne einen alten Punkt → der Punkt ist für diese Woche weg, frühere Wochen
  behalten ihn.
- Kein CloudKit-Schema geändert; keine persönlichen Inhalte im Repo.
