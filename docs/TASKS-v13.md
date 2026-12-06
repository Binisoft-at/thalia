# Thalia v13 (Version 1.12.0, Tour-Version 13) – Rückmeldung im Wochenabschluss, automatisch eingerichtet, Werte nur aus den Apps

Anlass (6. Dez. 2026), Binis „Korrekturen v9“:
1. Die wöchentliche Rückmeldung (Feedback einer nahestehenden Person, vier Fragen, laut Planbasis 1× pro Woche) soll
   **am Ende im Wochenabschluss** eintragbar sein.
2. Was Bini bisher als Aufgabe bekam (Planbasis einlesen, Regel anlegen, Messwerte verknüpfen, Gruppen zuordnen), soll
   **von selbst** in der App stehen – Bini will nur noch tracken und angeben.
3. **Keine eigene Messung** von Arbeitsstunden, Ausgaben und Werten in Thalia: Theo liefert die Power-Hours je Tag, Finn
   nur „heute eingetragen“, Nina, Maria und George die konkreten Werte – automatisch zum passenden Tag.
4. Eine klare Übersicht, was Bini jeder App-Session sagen muss.

Gestaltung wie [DESIGN-v13.md](DESIGN-v13.md). **Öffentliches Repo:** keine Namen, Beträge, Fragen oder Ziele aus
Binis Planbasis in Code, Tests oder Doku – die Texte hier bleiben allgemein („Rückmeldung von außen“).
**Keine CloudKit-Schemaänderung** (`Shared/Models.swift` unverändert), CSV bleibt bei 15 Spalten.

## 0. Stand der anderen Apps (gelesen am 6. Dez. 2026)

| App | Version | liefert heute | fehlt für v13 |
|---|---|---|---|
| Theo | 1.5.0 | `task.done`, `ph` (Schätzung der erledigten Aufgabe, Tag = Erledigt-Datum), Gruppen als `grp-<UUID>` mit Pfad-Titel, `thalia.category` nur bei gewählter „Thalia-Kategorie“ | nichts zwingend; Thalia ordnet ab v13 selbst nach Namen zu. Kopie von `ExchangeFormat.swift` veraltet |
| George | 1.3.0 | `workout.done` (je Vorlage, freie als `frei`), `cardio.done` | Minuten als Werte (`training_min`, `cardio_min`), freie Workouts je Art (`frei-<art>`) |
| Nina | 1.5.0 | `value`: `kcal`, `protein_g`, `carbs_g`, `fat_g`, `water_ml`, `body_weight_kg` | Ja/Nein-Tatsachen (`habit.done`): Protein-Ziel erreicht, Kalorien im Band, Wasser-Ziel, Tag erfasst, Plan-Checks |
| Finn | 1.3.0 | `spending`, `net_worth`, `savings_rate` (alle Standard aus); kein `account_balance` | `habit.done` `logged` = „heute in Finn eingetragen“ (von Hand erfasste Buchung mit Erstell-Datum dieses Tages), Standard an, ohne Beträge |
| Maria | 1.0.0 | nichts (App Group vorhanden) | ganzer Auftrag: `habit.done` je Sitzung (`kind-<art>`), `value` `mindful_min` je Tag |

Grenze bleibt (CONNECTED_APPS §1): Werte kommen auf dem Gerät an, auf dem die App schreibt **und** Thalia geöffnet
wird – praktisch das iPhone, das Bini täglich zum Tracken öffnet.

## 1. Entscheidungen

### 1.1 Rückmeldung im Wochenabschluss
1. Neue Wochenfrage `rueckmeldung` – „Rückmeldung von außen“, Hinweis „Was wurde dir rückgemeldet – und was ist dein
   nächster Schritt?“. In `ReflectionQuestion.week` an **erster** Stelle; damit steht sie im Wochenbericht (der in den
   nächsten Planungs-Prompt unter D geht), im PDF, in der Sicherung (`review`-Zeile mit `title` `rueckmeldung`).
2. „Woche abschließen“ bekommt vor der Wochenreflexion den Abschnitt **„Rückmeldung“**: das Textfeld aus 1 und darunter
   **„Noch offen diese Woche“** – Punkte mit `n× pro Woche`, die ihre Anzahl noch nicht haben (nicht entschuldigt). Je
   Punkt ein Knopf „✓“: setzt Erledigt am spätesten passenden Tag der Woche ohne Markierung (bis heute bzw. Sonntag).
   So lässt sich „Rückmeldung eingeholt“ am Sonntag abhaken, ohne zum Tag zu wechseln.
3. Der Name der Person steht nur in Binis Daten (Planbasis, Punkt-Titel), nie im Code.

### 1.2 Automatisch eingerichtet
1. **Zuordnung nach Namen:** Hat eine Gruppe (Theo `ph`/`task.done`; Finns Ausgaben-Gruppen ordnet Thalia keiner
   Kategorie zu) weder eine Kategorie aus der App
   noch eine Zuordnung in Thalia, ordnet Thalia sie der Kategorie mit **gleichem Namen** zu (Groß/klein, Umlaute,
   Leerzeichen egal; der ganze Pfad oder ein Teil davon, „Firma/stammloop“ → „stammloop“; nur bei genau einer
   passenden Kategorie). Reihenfolge: App → Zuordnung in Thalia → gleicher Name. Verbundene Apps zeigt die Herkunft
   „Zuordnung nach Namen“.
2. **Prompt kennt die Quellen:** Abschnitt C nennt unter „Verbundene Apps – Quellen für link“ jede Quelle der letzten 30
   Tage mit Code und Namen (`app:george:workout=<id>` – „George · Workouts · Push“, `app:nina:kcal`,
   `app:finn:habit=logged`, `app:maria:habit=kind-break` …). Abschnitt A sagt: was eine App liefert, wird verknüpft,
   nicht von Hand erfasst; Power-Hours kommen aus Theo (Wochenziele je Bereich weiter `arbeit:<Kategorie>`); Ausgaben ohne
   Beträge – ein Punkt „In Finn eingetragen“ mit `link` `app:finn:habit=logged`, sobald C ihn anbietet. So verknüpft
   ChatGPT jede Woche selbst.
3. **Zeitraum-Regeln über die CSV:** neue Zeilenart `regel` (15 Spalten bleiben): `id` = Regel-id (stabil, z. B.
   `r-rauchfrei-q1`), `parent` = Kategorie, `title`, `description` = Beschreibung, `period` = `JJJJ-MM-TT..JJJJ-MM-TT`,
   `link` = Messwert-Code und/oder `punkt:<Punkt-id>` (mit `;` getrennt), `target` = Schwelle (leer = `> 0`), `flags`
   `löschen` = in den Papierkorb. Gleiche id ersetzt die Regel. Abschnitt E nennt die ids der bestehenden Regeln;
   Abschnitt A sagt: eine Zeitraum-Regel der Planbasis, die in E fehlt, als `regel`-Zeile anlegen. Vorschau:
   „Zeitraum-Regeln: 1 neu“.
4. **Einrichtungsdatei:** Was ChatGPT nicht anlegen kann (die Planbasis selbst), bekommt Bini als **eine** Datei
   (`record`-Zeilen, wie bisher). Einmal öffnen → Vorschau → „Übernehmen“. Sie liegt nie im Repo.

### 1.3 Werte nur aus den Apps
1. **Power-Hours aus Theo** (Einstellungen → Verbundene Apps, synchron, `capture.work`: `auto` | `an` | `aus`):
   `auto` = an, sobald eine Quelle in den letzten 30 Tagen `ph` geliefert hat. An: Erfassen ohne Kachel
   „Power-Hours“, Fokus und Heute ohne „Power-Hours erfassen“; die Blöcke „aus Theo“ zählen wie bisher, eigene alte
   Blöcke bleiben sichtbar und änderbar. Der Kurzbefehl bleibt.
2. **Ausgaben in Finn** (`capture.spending`: `auto` | `an` | `aus`): `auto` = an, sobald Finn in den letzten 30 Tagen
   etwas geliefert hat. An: Erfassen ohne Kachel „Ausgabe“, „Heute im Blick“ zeigt statt Beträgen „Finn: heute
   eingetragen“ / „noch nicht eingetragen“ (aus `habit.done` `logged`), das Ausgaben-Blatt öffnet nur noch lesend.
3. **Neue Kennzahlen** im Format (Thalias `ExchangeFormat.swift`, die anderen Apps kopieren sie): `mindful_min`
   (Maria, Summe, min, „Achtsame Minuten“), `training_min` (George, Summe, min, „Trainingsminuten“), `cardio_min`
   (George, Summe, min, „Cardio-Minuten“). Ältere Thalia-Versionen behalten sie als „nicht verwendet“.
4. **Ref-Familie:** ein `link` `app:<quelle>:<art>=X` zählt Tatsachen mit `ref` `X` **und** `X-…` – so zählt
   `app:george:workout=frei` weiter alle freien Workouts, wenn George sie als `frei-tennis`, `frei-mobility` liefert.
5. Messwerte mit App-Quelle erscheinen nicht mehr unter Erfassen → „Messwert eintragen“ (der eigene Eintrag bleibt in
   der Woche möglich, er geht wie bisher vor).

### 1.4 Übersicht für Bini
[CONNECTED_APPS.md](CONNECTED_APPS.md) bekommt oben „**v13: Was du jeder App sagst**“ – eine Tabelle und je App
einen kurzen, vollständigen Nachtrag zum Kopieren (Theo, George, Nina, Finn) bzw. den ganzen Auftrag (Maria, §3.6).
Reihenfolge: erst Thalia 1.12.0 auf `main` (die Aufträge verlinken die neue `ExchangeFormat.swift`), dann die Apps.

## 2. Umsetzung

| Teil | Dateien |
|---|---|
| Kern: Wochenfrage, Zuordnung nach Namen, Ref-Familie, Kennzahlen, `regel`-Zeile, Prompt A/C/E, Einstellungen `capture.*` | `Packages/ThaliaCore/…`, `Shared/…`, Tests, [IMPORT.md](IMPORT.md) |
| Oberfläche: Abschnitt „Rückmeldung“, ausgeblendete Kacheln, Finn-Status, Schalter, Herkunft „nach Namen“ | `App/Sources/…` |
| Aufträge, Übersicht, Testliste, Stand | `docs/CONNECTED_APPS.md`, `docs/TESTING.md`, `docs/STATUS.md` |

Schnittstelle Kern → Oberfläche (Namen fest):
- `WeekContext.workFromApps: Bool`, `WeekContext.spendingInFinn: Bool`, `WeekContext.finnLogged(on: DayKey) -> Bool?`
  (nil = Finn liefert kein `logged`).
- `TrackerStore.captureSetting(_ key: CaptureSetting) -> CaptureMode`, `setCaptureSetting(_:_:)`;
  `enum CaptureSetting { case work, spending }`, `enum CaptureMode: String { case auto, on = "an", off = "aus" }`.
- `WeekContext.openWeeklyItems: [ItemRecord]` (1.1.2) und `AppModel.markOpenWeeklyItem(_ item: ItemRecord, week:)` –
  setzt Erledigt am spätesten passenden freien Tag.
- `ExchangeSourceSummary.Mapping.Origin.byName` neben `.source` und `.thalia` (`originLabel` „Zuordnung nach Namen“);
  `ExchangeDerivation.category(of:…)` bekommt die Kategorie-Titel (`titles: [String: String]`, Schlüssel → Titel) und
  ordnet nach Namen erst nach App und `LinkRule` zu.
- Tour: Version 13, zwei Schritte `since: 13` („Rückmeldung im Wochenabschluss“, „Werte kommen aus deinen Apps“);
  die Schritte „Power-Hours“ und „Werte und Ausgaben“ nennen Theo bzw. Finn.

## 3. Abnahme
- Core-Tests: Zuordnung nach Namen (eindeutig, Pfad, keine bei zwei Treffern, App und Thalia gehen vor), Ref-Familie,
  neue Kennzahlen, `regel`-Zeile (neu, ersetzen, löschen, Vorschau), Prompt C listet Quellen, Wochenfrage im Bericht,
  `capture.*` (auto aus Tatsachen der letzten 30 Tage).
- CI-Screenshots: „Woche abschließen“ mit „Rückmeldung“, Erfassen ohne Power-Hours/Ausgabe mit Demo-Quellen.
- Version 1.12.0; TestFlight; [TESTING.md](TESTING.md) „v13 Korrekturen“.
