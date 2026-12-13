# Thalia v14 (Version 1.13.0, Tour-Version 14) – „Aus den Apps“ je Tag, Finns Beträge in der Liste

Anlass (13. Dez. 2026), Binis weitere Aufgaben nach v13:
1. Finn-Daten **pro Tag** holen und die **Ausgaben in Thalia in der Liste** zeigen – ähnlich wie Theos Power-Hours.
2. Nina liefert Ernährungsdaten weiter an Thalia.
3. Theo, George und Maria genauso: ihre Werte je Tag in Thalia.

Damit ist die v13-Entscheidung „aus Finn nur ‚heute eingetragen‘, keine Beträge“ aufgehoben: Finn liefert wieder
Beträge, Thalia zeigt und zählt sie. „Heute eingetragen“ bleibt zusätzlich.

**Öffentliches Repo:** neutrale Beispiele (Lebensmittel, Freizeit, Oberkörper), keine Beträge oder Gruppen aus Binis
Daten. **Keine CloudKit-Schemaänderung** (`Shared/Models.swift` unverändert), CSV bleibt bei 15 Spalten.

## 1. Entscheidungen

### 1.1 „Aus den Apps“ – jeder Tag zeigt, was die Apps geliefert haben
1. Neuer Abschnitt **„Aus den Apps“** (nur lesen) auf der letzten Seite von „Heute“ (Abschluss), direkt unter dem
   Kopf, und in „Heute im Blick“ unter „Messwerte“. Je App eine Zeile mit Namen und Symbol, darunter ihre Werte des Tages:
   - Theo: Power-Hours (Summe), „Aufgaben erledigt“ (Anzahl).
   - Finn: „Ausgaben“ (Summe in €), darunter je Gruppe der Betrag (größter zuerst); bei nur einer Gruppe steht sie
     neben „Ausgaben“. „In Finn eingetragen“ als Haken.
   - Nina: Kalorien, Protein, Kohlenhydrate, Fett (Summen), Wasser (ab 1.000 ml in Litern), Gewicht (letzter Wert),
     Tages-Prüfungen als Haken.
   - George: jedes Workout (mit Minuten, wenn geliefert), Cardio-Teile, Trainings- und Cardio-Minuten.
   - Maria: achtsame Minuten, jede Sitzungsart einmal als Haken.
   - Andere Apps genauso, nach Namen. Nicht gezeigt: Apple-Health-Tatsachen, unbekannte Arten, Vermögen, Sparquote,
     Kontostände (die gehören zu Jahreszielen, nicht zum Tag).
2. Rechnen tut der Abschnitt nichts – er zeigt. Was zählt, bleibt in `ExchangeDerivation` (Messwerte, Haken,
   Power-Hours je Kategorie).
3. Kern: `AppDayDigest.day(_:inbox:sourceNames:)` in `ThaliaCore/AppDay.swift`; Anzeige: `AppDaySection` in
   `App/Sources/ConnectedApps.swift`.

### 1.2 Finns Beträge zählen für „Ausgaben“ – wie Theos Power-Hours für ihre Kategorie
1. Steht der Schalter „Ausgaben nur in Finn“ nicht auf „Aus“, liest **der eine eigene Ausgaben-Messwert der Woche**
   (in € oder Code mit „ausgabe“, von Hand, ohne Quelle) Finns Ausgaben des Tages (alle Gruppen) – ohne Link im Plan.
   Eigene ältere Ausgaben zählen dazu (Ausgaben addieren sich, wie bei `app:finn:spending`). Ein Punkt „Unter 50 €
   ausgegeben“ auf diesem Messwert hakt sich damit von selbst ab.
2. Nicht, wenn die Woche Finns Ausgaben schon selbst verknüpft (`app:finn:spending…` an einem Messwert oder Punkt) oder
   mehrere eigene Ausgaben-Messwerte hat – dann verknüpft die Wochenplanung den richtigen.
3. Die Ausgaben-Zeile in „Heute“ zeigt dann „heute 35,40 €“ (✓ wenn in Finn eingetragen), darunter Finns Gruppen als
   „aus Finn“. „Heute im Blick“: Kachel „Ausgaben“ mit dem Betrag von heute, „Woche … · Finn ✓“; Mac-Seitenleiste
   und Menüleiste: „Ausgaben … heute · … Woche (Finn)“. Solange Finn noch keine Beträge liefert, bleibt es bei
   „Finn: heute eingetragen“ (v13).
4. Planungs-Prompt (Grundsätze): genau ein Messwert „Ausgaben“ in €, Thalia zählt Finns Beträge von selbst; dazu der
   Punkt „In Finn eingetragen“, sobald Finn `logged` liefert.
5. Kern: `SpendingFeed` in `ThaliaCore/AppDay.swift`, `WeekExtras.Input.feedsSpending`.

### 1.3 Was die anderen Apps tun müssen
- **Finn:** neuer Nachtrag – „Alle Ausgaben je Tag“ **Standard an** (alle eigenen Kategorien, ohne einzeln
  einzuschalten), „heute eingetragen“ wie im v13-Nachtrag. Siehe [CONNECTED_APPS.md](CONNECTED_APPS.md).
- **Theo, Nina, George:** die v13-Nachträge (noch nicht umgesetzt, Stand 13. Dez.).
- **Maria:** der ganze Auftrag 3.6 (noch nicht umgesetzt).

### 1.4 Tour
Tour-Version 14, neuer Schritt `app-day` „Aus den Apps“ (`since: 14`) nach „Werte kommen aus deinen Apps“. Die Karten
„Werte und Ausgaben eintragen“ und „Werte kommen aus deinen Apps“ nennen Finns Beträge statt nur „eingetragen“.

## 2. Prüfung
- ThaliaCore: `V14Tests.swift` (Abschnitt je App, Reihenfolge, Health bleibt draußen, neuere Datei gewinnt; welcher
  Messwert gespeist wird, Summe mit eigenen Ausgaben, abgeleiteter Haken, Schalter „Aus“; Tour 14; Prompt; Demo).
- CI-Screenshot `app-day` (iPhone und Mac): letzte Seite von „Heute“ mit „Aus den Apps“; die Demo liefert dafür Finns
  Ausgaben zweier Gruppen.
