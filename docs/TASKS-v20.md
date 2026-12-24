# Thalia Kv12 – Woche mit Thalia planen, Ziele prüfen lassen, Modellempfehlung (Version 1.19.0, Tour-Version 19)

Welle 1 von Kv12. Die Version bleibt 1.18.0, bis der Release-Schritt sie auf 1.19.0 hebt.

## Anlass

Die Wochenplanung läuft jeden Sonntag über eine Notiz mit vier Teilen:

1. die Zusammenfassung der Vorwoche und der Planungs-Prompt, den Thalia schon baut;
2. ein eigener Wochenrückblick – freier Text und ein paar feste Fragen;
3. die Rückmeldung einer nahestehenden Person – ein Fragebogen mit 1–10 und Grund, Ja/Nein und offenen Fragen;
4. „Muss-Punkte der kommenden Woche“: ein fester Regelkopf (Routinen, Grenzen und Tracking-Regeln bleiben; nur die
   Wochenpunkte ändern sich; vorausgefüllte Werte sind Vorgaben; „Offen“ heißt noch nicht geplant, „0“ heißt bewusst
   nichts), die Wochennummer, Besonderheiten, wichtigste Prioritäten und offene Zusagen, dann ein Block je Kategorie
   mit Zeilen „Bezeichnung: Wert“ (auch verschachtelt).

Bisher wird all das in einen Chat kopiert und die CSV zurück in Thalia eingefügt. Der Wunsch: dieselbe Planung in
Thalia selbst – Eingabeseiten statt Notiz, ein Aufruf an Claude mit dem eigenen API-Schlüssel, das Ergebnis durch den
bestehenden Import. Dazu soll die KI ein Ziele-Dokument (oder eine CSV, oder irgendetwas anderes) mit den Zielen in
Thalia abgleichen und Korrekturen vorschlagen, und vor jeder KI-Aufgabe soll Thalia die Aufgabe einschätzen und Modell
und Tiefe empfehlen. Die bisherigen Wege zum Import bleiben.

## Entscheidungen

- **Der KI-Baustein des Binisoft-Handbuchs** (Kit v1.2, Leitfaden „AI.md“): der Schlüssel im Schlüsselbund, geteilt
  mit den anderen Binisoft-Apps (Dienst `at.binisoft.ai.anthropic`, Konto `api-key`); die Modelle kommen zur Laufzeit
  von Anthropic (`GET /v1/models`); die Zustimmung gilt je Gerät und hat eine Version; der Verbrauch wird je Gerät
  gezählt. Thalias Vendor/BinisoftKit steht noch auf einer älteren Version, darum liegt eine Kopie in
  `Packages/ThaliaCore/Sources/ThaliaCore/AI/` und `App/Sources/AI/` – jede Datei sagt im Kopf, dass sie beim Abgleich
  des Kits auf v1.2 wegfällt.
- **Keine Modellnamen** in App, Code, Tests, Doku und Commits. Die Auswahl kommt von Anthropic; Tests, Demo und
  Screenshots nutzen erfundene Kennungen („Modell A“, „Modell B“). Keine Preise in der App – die Claude Console zeigt
  Verbrauch und Kosten.
- **Apple Health ist aus, bis es eingeschaltet wird.** Im KI-Prompt stehen Health-Werte als „aus Apple Health – nicht
  mitgesendet“; die Wertung zählt sie trotzdem. Einstellungen → „KI (Claude)“ → „Apple-Health-Werte mitsenden“
  schaltet sie ein. Der Kopier-Prompt für ChatGPT bleibt, wie er war.
- **Die KI schlägt nur vor.** Plan und Korrekturen gehen durch die bestehende Import-Vorschau (Unterschiede, Hinweis
  beim Ersetzen, Widerrufen). Nichts ändert sich vor „Importieren“.
- **Alte Wege bleiben**: „Planungs-Prompt kopieren“, „Prompt kopieren und ChatGPT öffnen“, „Antwort einsetzen“, CSV
  einfügen, Datei, Vorlagen, „Wie KW … wiederholen“.
- **Kein neues CloudKit-Feld.** Neue Daten sind JSON-Einträge in den bestehenden Einstellungen-Datensätzen
  (`PlanSurvey`, `PlanSurveyAnswers`, `PlanFormSection`, `PlanFormAnswers`); die Antworten des eigenen Rückblicks
  stehen in den bestehenden Reflexions-Zeilen, also auch in „Woche abschließen“. Kein Schema-Deploy nötig.
- Keine neuen Ziele (Targets), Berechtigungen oder Bundle-IDs. Neu ist nur der Info.plist-Schlüssel
  `BinisoftSharedKeychainGroup` (iPhone/iPad und Mac, nicht die Watch). Auf der Watch gibt es keine KI.
- **Die Rückmeldung** ist ein Fragebogen mit neutralen Standardfragen, den jede Person selbst anpasst. Gespeichert wird
  nur eine Rollenbezeichnung („Nahestehende Person“), nie Kontaktdaten.
- Der Schlüssel liegt nur im Schlüsselbund – nie in iCloud-Daten, Einstellungen, Protokoll oder Demo. Das Protokoll
  enthält nur Zahlen.
- **Demo und Screenshots** gehen nie ins Netz: Die Antworten kommen aus festen Beispieltexten.
- **Tour:** eine neue Karte „Woche mit Thalia planen“ (Tour-Version 19). Auf der Übungsseite sind die KI-Fenster nicht
  verfügbar, wie Import und Einstellungen.

## Was gebaut wurde

### Einstellungen → „KI (Claude)“

- iPhone und iPad: Einstellungen → Abschnitt „Assistent“ → „KI (Claude)“. Mac: Einstellungen (⌘,) → Tab „KI (Claude)“.
  Link: `thalia://settings/ki`.
- Schlüssel einfügen und prüfen, Modell wählen (neuere oben), Tiefe, „Daten an Anthropic senden“ mit der Liste
  „Was gesendet wird“ und „Was nie gesendet wird“, Verbrauch dieses Monats, „So bekommst du einen Schlüssel“ in fünf
  Schritten mit Links in die Claude Console, und der Health-Schalter.
- Fehler stehen in einer ruhigen Karte mit dem passenden Knopf („Einstellungen → KI öffnen“, „Noch einmal versuchen“,
  „Claude Console öffnen“ …).

### „Woche mit Thalia planen“

Fünf Schritte, alles Getippte speichert sich selbst:

1. **Rückblick KWnn** – Wertung und Zahlen der Woche, auf die geplant wird; „Notiz einfügen“ liest eine fertige
   Wochennotiz im bisherigen Format (Rückblick, Fragebogen, kommende Woche mit Blöcken je Kategorie) in die Schritte
   2–4, mit Vorschau vor „Übernehmen“; für den Weg von Hand der ganze Prompt mit „Prompt kopieren“.
2. **Mein Rückblick** – freier Text, dann die Fragen der Wochenreflexion (dieselben Antworten wie in „Woche
   abschließen“).
3. **Rückmeldung** – Bezeichnung der Person, 1–10 mit Grund, Ja/Nein mit Grund, Text; „Fragen bearbeiten“.
4. **Kommende Woche KWnn** – oben Besonderheiten, Prioritäten und Zusagen, dann eine Karte je Abschnitt (zu Beginn je
  Jahresziel einer). Jedes Feld zeigt, woher sein Wert kommt: „wie KW51“ (aus der Vorwoche übernommen), „geändert“,
  „Offen“, „0“; Knöpfe „Offen“, „0“ und „wie KW51“ (ohne früheren Wert „Leeren“); „Feld hinzufügen“, „Abschnitt
  bearbeiten“; ein gelöschter Abschnitt kommt mit „Abschnitt zurückholen“ wieder.
5. **Plan erstellen** – die Empfehlung, falls nötig die Einrichtung (Schlüssel, Zustimmung, Modell), dann schreibt
   Claude den Plan; „Stoppen“ bricht ab. Die Vorschau prüft die Antwort; findet sie übersprungene Zeilen oder Warnungen,
   bittet Thalia Claude einmal von selbst um eine Korrektur. Danach „In der Vorschau prüfen“ → der gewohnte Import.
   Claudes Annahmen stehen darunter.

Was in den Schritten 2–4 steht, geht als eigener Teil in den Planungs-Prompt („Mein Rückblick und Plan für KWnn“) –
auch in den Kopier-Prompt des Wegs von Hand.

### „Ziele prüfen lassen“

Ein Dokument wählen (PDF, auch einzelne Seiten, Text, Markdown, CSV) oder Text einfügen → Empfehlung → „Prüfen“.
Ergebnis: eine Zusammenfassung, Fehler, Hinweise und „Passt“ mit Bereich und Vorschlag, offene Fragen, und bei
Korrekturen „Änderungen in der Vorschau öffnen“ (wieder der gewohnte Import). Claude antwortet hier in einer festen
Struktur (JSON-Schema), damit Thalia die Antwort sicher lesen kann.

### Modellempfehlung

Vor jeder Aufgabe schätzt Thalia sie ein: Länge in Tokens, Zahl der Abschnitte und Regeln, Länge des freien Textes,
Seiten eines Dokuments – daraus Tiefe und Aufwand (eine Wochenplanung nie unter „Standard“). Claude wird einmal gefragt,
welches der verfügbaren Modelle und welche Tiefe die beste Antwort geben (mit günstigerer Alternative); die Antwort
gilt 14 Tage für dieselbe Modell-Liste. Bis dahin, oder wenn die Frage nicht klappt, wählt Thalia selbst: das gewählte
Modell, wenn es passt, sonst das neueste passende. „Ändern“ wählt Modell und Tiefe für diesen Lauf, „Für diese Aufgabe
merken“ behält die Wahl.

### Wo es losgeht

- Woche abschließen → „Nächste Woche“: „Mit Thalia planen“ ist der große Knopf, sobald Schlüssel und Zustimmung da sind;
  „Prompt kopieren und ChatGPT öffnen“ steht darunter. Vorher steht „Mit Thalia planen“ als einfache Zeile da.
- iPhone: Woche → ⋯ → „KW… mit Thalia planen“. Mac: Woche → Wochenübersicht → „KW… mit Thalia planen“.
- Heute oder Woche ohne Plan: „Mit Thalia planen“ unter „Plan einfügen“ und „Woche wiederholen“.
- Import → „1 · Prompt kopieren“: „KW… mit Thalia planen“ und „Dokument mit Thalia prüfen“.
- Mac: Ablage → „Woche mit Thalia planen…“ und „Ziele prüfen lassen…“.
- Ziele → ⋯ (Mac: die Jahreskarte) → „Ziele prüfen lassen…“.
- Links: `thalia://plan-ai` (die Woche, die der Import wählen würde), `thalia://plan-ai/2026-W52`, `thalia://ai-check`.

### Tour, Screenshots, Prüfungen

- Tour-Karte `ai-plan` (since 19) nach „Vom Abschluss zum neuen Plan“; nach dem Update ist sie „Neu in Thalia“.
- Screenshots (`Config/ci.env`): iPhone `ai-plan` (Schritt 4 mit Beispielwerten), `ai-plan-run` (Schritt 5 mit
  Empfehlung und fertigem Plan), `ai-check` (Prüfergebnis), `settings-ai` (Einstellungen → KI mit dem Demo-Schlüssel),
  `tour:ai-plan`; Mac `ai-plan`.
- ThaliaCore-Tests für KI-Grundlage, strukturierte Antworten, Planungsdaten, Notiz-Leser, Prompt-Teil, Health-Filter,
  Voreinschätzung, Empfehlung, Tour 19 und die Links.

## Einmal einrichten

1. Claude Console öffnen und anmelden oder ein Konto anlegen: https://platform.claude.com/ – das ist getrennt von einem
   Chat-Abo bei Claude; das Abo bezahlt die API nicht.
2. Guthaben aufladen: https://platform.claude.com/spending/billing
3. Freiwillig ein Monatslimit setzen: https://platform.claude.com/spending/spend-limits
4. Schlüssel erstellen: https://platform.claude.com/keys/api-keys → „Create Key“ → Name zum Beispiel „Binisoft-Apps“ →
   „Create“ → „Copy“. Die Console zeigt den Schlüssel nur einmal.
5. iPhone: Thalia → Einstellungen → „KI (Claude)“ → Schlüssel einfügen → „Prüfen und sichern“. Der Schlüssel liegt dann
   im iCloud-Schlüsselbund und gilt auch am Mac und in den anderen Binisoft-Apps.
6. „Daten an Anthropic senden“ einschalten, die Liste lesen, zustimmen – einmal auf jedem Gerät (iPhone, iPad, Mac).
7. Ein Modell wählen – oder es der Empfehlung überlassen. Apple-Health-Werte nur bei Bedarf einschalten.
8. Vor der ersten Rückmeldung die nahestehende Person fragen, ob ihre Antworten an Anthropic gehen dürfen.

Ein Schema-Deploy in der CloudKit Console ist für diese Welle nicht nötig.

## Später

- **Einstieg für andere Menschen:** eigene Jahresziele, Kategorien und Messwerte statt der festen Vorlage hinter
  „Meine Struktur einrichten“, mit Hilfe der KI – nie über eine Struktur, die auf einem neuen Gerät noch aus iCloud
  kommt.
- **Allgemeines Tracking:** selbst wählen, was erfasst wird (Messwerte, Quellen, verbundene Apps), statt fester
  Annahmen über Bereiche und Werte.
- **Accountability:** den Fortschritt mit einer Person teilen und ihre Rückmeldung von dort zurückbekommen – zuerst ohne
  CloudKit-Freigabe (Export oder Link); im Datenformat ist die Quelle „geteilt“ schon vorgesehen.
- Sobald Vendor/BinisoftKit auf v1.2 steht: die Kopien in `ThaliaCore/AI` und `App/Sources/AI` löschen.

## Welle 2 – Thalia einrichten, Mein Tracking (Version 1.20.0, Tour-Version 20)

Der Wunsch: Andere Menschen installieren Thalia, richten es mit ihren eigenen Zielen, ihrem Zieljahr und ihren
Wochenregeln ein und wählen selbst, wie sie ihre Ziele verfolgen. (Accountability folgt in Welle 3.)

### Entscheidungen

- **Kein Konto, kein Server:** „Anmelden“ heißt das eigene iCloud, wie bisher. Die Einrichtung sagt das in einer Zeile.
- **Für bestehende Daten ändert sich nichts.** Alles Neue hängt an einem neuen Eintrag `profile.main` (`ThaliaProfile`,
  JSON in den bestehenden Einstellungen-Datensätzen, kein Schema-Deploy). Ohne ihn – jede bestehende Datenbank – gelten
  die bisherigen Regeln („legacy“): Arbeit = Ziel 3 ohne 3.1, Power-Hours an mit 50 Minuten, Ausgaben bei Ziel 8,
  Planung per Prompt, ChatGPT. Wird „Mein Tracking“ ohne Einrichtung gespeichert (Herkunft „settings“), bleiben Texte
  und Prompt wie bisher. Alle bisherigen Tests laufen unverändert, nur die Tour-Zählung ist angepasst.
- **Erster Start** = keine Ziele, keine Kategorien, keine Wochenpunkte, kein Demo/Screenshot/Übungsseite, und iCloud hatte
  seine Chance (der erste Import oder höchstens 6 Sekunden). Kommen Ziele, während die Einrichtung offen ist, schließt
  sie mit „Deine Daten aus iCloud sind da.“ und legt nichts an. Danach erst die Tour.
- **Nichts wird angelegt vor der Zusammenfassung.** „Thalia einrichten“ baut eine Plan-Datei aus dem Entwurf und spielt
  sie über den bestehenden Import ein (Vorschau, Anwenden), dazu Profil, Zieljahr und Wochenregeln. Auf einem leeren
  Thalia nimmt „Widerrufen“ alles zurück. Der Entwurf liegt nur auf dem Gerät.
- **Keine neue Wertung:** jede Tracking-Art wird auf bestehende Planzeilen abgebildet (Punkt, Messwert, Ergebnis).

### Was gebaut wurde

- **Einrichtung** (`App/Sources/Onboarding/`): sieben Schritte – Willkommen („Los geht's“, „Ich nutze Thalia schon auf
  einem anderen Gerät“, „Später“), Über dich (Name, Zieljahr, Rückblick-Woche, Motto), Ziele (elf neutrale Vorschläge,
  eigene Ziele, „In eigenen Worten beschreiben (mit Claude)“, höchstens 12), je Ziel Kategorien und Punkte (Vorschläge
  an/aus, „Eigener Punkt“), Deine Woche (Arbeitstage, Power-Hours und Arbeitskategorien, Ausgaben, feste Regeln),
  Planen (mit Thalia, Prompt für eine Chat-App – ChatGPT, Claude oder eine andere mit https-Link –, selbst eintragen),
  Zusammenfassung. iPhone ganz, iPad und Mac als Fenster.
- **Tracking-Arten:** abhaken an festen Tagen, n× pro Woche, Menge (pro Tag oder Woche), Grenze, Uhrzeit, Apple Health,
  Liste (Bücher, Kurse), Jahresergebnis (abhaken, Anzahl, Wert), optional.
- **Core** (`Packages/ThaliaCore/Sources/ThaliaCore/Onboarding/`): `ThaliaProfile` und `TrackingRules` (eine Antwort für
  jede Stelle: Arbeit, Power-Hours, Ausgaben-Ziel, Planungsweg, Chat-App), `StarterLibrary`, `OnboardingDraft`,
  `OnboardingBuilder` (Plan-Datei ohne Warnungen für jede Vorlage und jede Art – getestet), der Prompt nach Profil
  (legacy byte-gleich, getestet), die Warnung zur Zahl der Jahresziele nach der Zahl in der App, die KI-Einrichtung
  (`ThaliaAITask.onboarding`, strenges JSON-Schema, `parseOnboarding`).
- **Mein Tracking:** iPhone und iPad Einstellungen → Erfassen → „Mein Tracking“, Mac Einstellungen (⌘,) → Allgemein →
  „Mein Tracking“ (kein achter Tab – das Fenster bleibt 620 pt breit). Link `thalia://settings/tracking`.
- **Die Stellen im Code** fragen das Profil: Arbeitskategorien und Planung freier Tage, die Power-Hours-Chips und das
  Power-Hours-Menü (aus, wenn Power-Hours aus sind – auch im langen Druck auf + und in den Mac-Befehlen), das
  Ausgaben-Ziel, die Texte mit der Chat-App, die Übungswoche der Tour (neutral, wenn ein Profil aus der Einrichtung da ist).

### Wo es losgeht

- Erster Start eines leeren Thalia: von selbst (siehe oben).
- Heute oder Woche ohne Plan und ohne Ziele: „Thalia einrichten“ über „Plan einfügen“.
- Ziele ohne Jahresziele: „Thalia einrichten“ als großer Knopf, darunter „Wochenplan importieren“ und – nur ohne Profil
  aus der Einrichtung – „Meine Struktur einrichten“.
- Einstellungen → Jahresziele ohne Ziele: „Thalia einrichten …“; „Meine Struktur einrichten (10 Ziele, 18 Kategorien)“
  nur ohne Profil aus der Einrichtung.
- Link `thalia://onboarding`.

### Tour, Screenshots, Prüfungen

- Tour-Karte `tracking` (since 20) „Eigene Ziele, eigenes Tracking“ nach „Woche mit Thalia planen“; nach dem Update ist
  sie „Neu in Thalia“. Einrichtung und Einstellungen gibt es auf der Übungsseite nicht.
- Screenshots (`Config/ci.env`): iPhone `onboarding`, `onboarding-goals`, `onboarding-trackers`, `onboarding-summary`
  (mit einem festen Beispiel-Entwurf, nichts wird gespeichert), `settings-tracking`; Mac `onboarding`. Dazu gibt es
  `onboarding-ai` (die Beschreibung mit der festen Beispiel-Antwort), nicht in der Liste.
- ThaliaCore-Tests: Profil und Regeln (legacy unverändert), Vorlagen, Arten, Entwurf, Plan-Datei, Prompt, Zahl der Ziele,
  KI-Einrichtung, Tour 20 und die Links (`OnbIntegrationTests`).

### Nach der Prüfung (Review-Runde)

- Erster Start: wartet, solange iCloud lädt (höchstens 90 s, 6 s, wenn gar kein Abgleich beginnt), und bietet die
  Einrichtung nicht an, sobald ein anderes Gerät desselben Accounts bekannt ist. Ziele, Kategorien oder Punkte aus iCloud
  schließen sie; „Thalia einrichten“ prüft direkt vor dem Schreiben noch einmal und fragt, solange iCloud noch laden kann.
  Ohne speicherbaren Speicher (nur vorübergehend) keine Einrichtung von selbst.
- Die Länge einer Power-Hour gilt überall: „PH × 25 min = … netto“ (Tag abschließen, Fokus, Woche, PDF) und der
  Wochenbericht im Prompt. Ohne Power-Hours hat der Bericht keinen Arbeitsteil und der Verlauf kein „· 0 PH“.
- „Mein Tracking“ beim eigenen Profil (aus den bisherigen Werten): Power-Hours aus, eine andere Länge oder kein
  Ausgaben-Ziel ändern den Prompt; alles andere bleibt wie bisher. Ohne Eintrag unverändert.
- Der Planungsweg wirkt nach dem Wochenabschluss: „Mit Thalia“ führt, „Prompt“ führt mit dem Prompt, „Selbst eintragen“
  hebt nichts hervor (ohne Profil wie bisher).
- „Welche Kategorien sind Arbeit?“ steht bei den Arbeitstagen, auch ohne Power-Hours. Ohne Ziele ist „Thalia einrichten“
  der einzige Hauptknopf auf Heute. Die Import-Vorschau vergleicht die Zahl der Ziele überall mit der App.

Ein Schema-Deploy in der CloudKit Console ist auch für diese Welle nicht nötig.
