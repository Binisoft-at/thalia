# Thalia v19 – Unison Buddy (Version 1.18.0, Tour-Version 18)

Anlass (22. Dez. 2026): „Schau dir das Redesign an und die Infos zum Buddy … und wende es auf unsere bestehende App
an, ignoriere die anderen Apps, nimm dir nur was du brauchst.“ Grundlage: *Unison Buddy Design System v1.0*,
Paket „Thalia Buddy Handoff v1.0“ (Character Bible, UI/UX-Spezifikation, Tokens, Microcopy, Abnahme). Das Paket
selbst liegt nicht im Repository.

Leitsatz des Pakets: **Ruhige Klarheit, persönliche Begleitung.** Daten und Abläufe bleiben, wie sie sind; Thalia
kommt als Figur nur an Übergängen dazu. `Shared/Models.swift` unverändert, kein neues CloudKit-Feld, kein neues Ziel,
keine neue Berechtigung.

## Figur und Icon

- **Thalia, „Your Tracker Buddy“:** goldener fünfzackiger Stern mit runden Zacken, kleinem dunklem Kapselgesicht,
  korallfarbener Flagge rechts und einer niedrigen Stufe (Identitätsmerkmale der Character Bible). Vier Bilder in
  `App/Resources/Assets.xcassets`: `ThaliaBuddy` (Flagge gehalten), `ThaliaBuddyCheer` (Flagge gehoben, nach einem
  gespeicherten Ergebnis), `ThaliaBuddyRest` (Flagge gesenkt, ruhige Augen – Reflexion), `ThaliaAvatar` (das App-Icon als Kachel).
- **App-Icon** (iPhone, Mac, Watch) statt des türkisen Rings: das freigegebene Original aus „Unison App Icons, Original
  Look 1.0“ (Thalia-Paket, `AppIcon.png`). iPhone: die Datei unverändert. Mac: Apples Raster (abgerundetes Quadrat
  824 px mit Schatten). Watch: auf 80 % verkleinert und der Hintergrund nach außen geglättet, damit die runde Maske
  Flaggenspitze und Stufe nicht abschneidet. Die Figur selbst ist nirgends verändert
  (`scripts/design/thalia_app_icons.py`). `ThaliaAvatar` (Auswahl „Thalia“ in den Einstellungen) ist dasselbe Icon
  als kleine Kachel.
- Die Figuren in der App (gehalten, gehoben, ruhig) sind nach der Familiengrafik gezeichnet
  (`scripts/design/thalia_buddy.py`), weil das Original-Paket keine freigestellten Posen enthält. Ein späterer
  freigestellter Master ersetzt die PNGs eins zu eins (gleiche Namen).

## Farben (Thalia-Tokens)

- **Akzent** (Text, Schalter, Auswahl): hell `#8A5A00` (5,9:1 auf Weiß), dunkel `#F1CD79`; „Kontrast erhöhen“
  `#6B4500` / `#FFE0A0`. Bis 1.17 Türkis.
- **Watch und Watch-Komplikationen:** immer das helle Gold `#F1CD79` (watchOS nimmt nur den Grundwert, nie den
  Dunkel-Wert; in CI-Lauf 90 war `#8A5A00` auf Schwarz zu matt). Schrift auf gefüllten goldenen Knöpfen: Navy `#17213B`.
- **Aktionsfläche** (Knöpfe mit weißer Schrift): `#8A5A00` in beiden Modi (5,9:1), mit „Kontrast erhöhen“ `#6B4500`.
- **Markengold für Grafiken** (`Color.brandGold`): Ringe und Fortschritt – hell `#B28216`, dunkel `#F1CD79`; nie für Text.
- **Status „im Plan / auf Kurs / im Rahmen“** jetzt Blau (`Color.statusInfo`, hell `#2459AE`, dunkel `#A8C8FF`), damit
  er nicht mit dem Gold und dem Orange von „hinter dem Plan“ verwechselt wird. Grün, Orange, Rot bleiben.
- **Papier-Hintergrund** ist jetzt standardmäßig an, hell `#F8F7F4` (der warme Grund der Unison-Familie). Wer ihn
  ausgeschaltet hatte, behält das. Zielfarben (Kategorien) bleiben unverändert – Daten werden nicht nach der Figur
  gefärbt.

## Wo Thalia erscheint (eine Figur pro Bildschirm)

| Ort | Pose | Satz |
|---|---|---|
| Leere Woche (Heute ohne Plan) | Flagge gehalten | „Wähle ein Ziel und einen kleinen Schritt für diese Woche.“ – nach einer Pause „Deine Ziele bleiben da. Wir können die nächste Woche passend planen.“ – sonst „Wir können den Wochenumfang mit deinen verfügbaren Tagen abgleichen.“ |
| Leere Zustände (z. B. keine Jahresziele) | Flagge gehalten | wie bisher |
| Tag abschließen, direkt nach „Abschließen“ | guter Tag: Flagge gehoben (einmal, kurz); sonst ruhig | „Dein Tag ist abgeschlossen.“ – „Dein Fortschritt ist erfasst.“ bzw. „… Was offen blieb, zählt nicht gegen dich.“ |
| Woche abschließen, über der Reflexion | ruhig | „Was war diese Woche möglich?“ – „Was hat geholfen, was willst du anpassen? Überspringen geht auch.“ |
| Tour: erste Karte, „Neu in Thalia“, letzte Karte | gehalten / gehoben | Kartentext wie bisher |

Nie beim Erfassen, nie über Zahlen, kein schwebender Knopf, keine Sprechblase. Für VoiceOver unsichtbar (die Sätze
stehen als normaler Text daneben). Die kurze Geste beim Abschließen entfällt mit „Bewegung reduzieren“. Bei großer
Schrift wird die Figur 48 pt klein.

**Einstellungen → Darstellung → Thalia:** „Voll“ (größere Figur), „Kompakt“ (Standard), „Ruhig“ (keine Figur und keine
Buddy-Sätze; alles andere bleibt). Am Mac: Einstellungen (⌘,) → Allgemein.

## Sprache

- „verfehlt“ heißt jetzt „nicht erreicht“ (Messwerte im Tagesabschluss, VoiceOver der Wochentabelle) – das Paket
  verbietet, Lücken oder unvollständige Wochen als Versagen zu benennen.
- Buddy-Sätze in Du-Form, kurz, ohne Lob um des Lobes willen; Erfolgssätze nur nach einem gespeicherten Ergebnis.

## Serena: mehr aus der Nacht

Auf Wunsch der Serena-Sitzung (Format v1 bleibt): fünf neue Kennzahlen in `ExchangeMetric.table`, alle `last`, für
den Aufwachtag – `sleep_latency_min` „Einschlafdauer“ (min), `awake_min` „Wach in der Nacht“ (min), `morning_energy`
„Energie am Morgen“ (1–5), `sleep_debt_h` „Schlafschuld“ (h), `bedtime_spread_min` „Streuung der Einschlafzeit“ (min).
Messwerte `app:serena:<metric>`; erledigte Programmtage als `habit.done` mit `ref` `program-<uuid>` – ein Link
`app:serena:habit=program` zählt jeden Programmtag (die ref-Familie gilt für alle Arten), `app:serena:habit` zählt
sie mit. „Aus den Apps“ zeigt die Nacht ganz („Einschlafdauer 20 min · … · Schlafschuld 0,9 h“), der
Planungs-Prompt nennt die Codes. Serenas Testdateien: `Fixtures/exchange/Serena-extras`
(`SleepExtrasExchangeTests.swift`).

## Tour 18

Ein neuer Schritt: **Thalia begleitet** (nach „Papier-Hintergrund“). Wer die Tour 17 kennt, bekommt nur ihn als
„Neu in Thalia“.

## TestFlight: iPhone-Builds 67 und 68 abgelehnt

App Store Connect hat die iOS-Builds 67 und 68 nach dem Hochladen verworfen (die Mac-Builds kamen durch):
„ITMS-90626: Invalid Siri Support – App Intent description '… auf dem iPhone wie das mittlere Widget.' cannot contain
'iphone'“. Die Beschreibung von „Wie läuft heute?“ sagt jetzt „als Karte wie das mittlere Widget“. Der neue Test
`IntentWordingTests` liest alle Intent-Titel, -Beschreibungen, Siri-Sätze und Anzeigetexte und schlägt an, sobald
einer iPhone, iPad, Apple, Siri, macOS oder watchOS nennt. Build 69 bringt dazu das weiße Symbol im Import-Knopf. 1.18.0 (69) ist seit 23. Dez. für iPhone, Watch und Mac in
TestFlight (CI-Lauf 97, TestFlight-Lauf 27; App Store Connect: beide VALID).

## Abhaken ohne Springen (Bini, 23. Dez.)

„Wenn ich erledigt markiere, sollte es nicht sofort zur Erledigt-Pille werden, sondern erst beim nächsten Besuch der
Seite – sonst wird die Liste kleiner und ich kann nicht schnell markieren.“ Ein frisch bewerteter Punkt bleibt jetzt
offen mit seinen vier Knöpfen; der nächste Punkt bleibt, wo er war. Zur Zeile mit Pille faltet er sich, wenn der
Besuch endet: eine andere Kategorie (wischen, Chip, „Weiter“, Mac-Seitenleiste), ein anderer Tab oder Thalia im
Hintergrund – eine halbe Sekunde später, wenn die Seite schon weg ist. Wegscrollen und zurück ist derselbe Besuch.
Ein anderer Tag faltet wie bisher sofort. Umsetzung: `TodayContent.visit` (Umgebung `todayVisit`),
`ItemMarkRow.foldAfterAnswer` und `foldOnReturn`; der Tour-Text „Erfasstes faltet sich“ sagt es.
Auf TestFlight als 1.18.0 (70), iPhone und Mac von Apple angenommen (CI-Lauf 98, TF-Lauf 30).

## CI-Bildschirme

iPhone neu: `close-day-done` (Tagesabschluss direkt nach „Abschließen“), `tour` (erste Karte), `tour:finish`.

## Bewusst nicht umgesetzt

- Kein KI-Chat und keine AI-Persona: das Paket beschreibt sie für später („keine behauptete bereits implementierte
  AI-Funktion“). Thalias Sätze sind feste Texte zu festen Anlässen.
- Kein navyblaues Dunkel-Design: die Listen nutzen die dunklen Systemflächen; ein Navy-Grund darunter passte nicht.
- Watch und Widgets: nur das neue Icon und die Goldfarbe, keine Figur (das Paket: „Auf Watch und kleinen Widgets nur
  den wichtigsten Job zeigen“).
