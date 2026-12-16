# Thalia v16 – „Heute“ neu geordnet, Erinnerungen mit Zahl (Version 1.15.0, Tour-Version 16)

Anlass (16. Dez. 2026), Binis Wünsche:

1. „Die UI der Heute-Seite ist sehr amateurhaft – Elemente ordentlich stapeln und darstellen, nicht mit komischen
   Abständen oder weißem Hintergrund.“
2. „Bei den Notifications wäre es hilfreich, wenn sie sagen würden, wie viel noch offen ist.“
3. Eine Design-Durchsicht (Apple-HIG-Handwerk, warm und taktil): Vorschläge nach Wirkung, das Passendste umsetzen,
   ohne Architektur oder Markenbild zu ändern.

`Shared/Models.swift` unverändert, kein neues CloudKit-Feld, CSV weiter 15 Spalten.

## 1. Eine Fläche

- „Heute“ steht auf **einem** Hintergrund (`surfaceBackground`): Kategorie-Leiste, Hinweise, Kopf und Karten liegen
  auf derselben Fläche – kein weißer Streifen mehr hinter dem Kopf, kein Kasten um die Leiste.
- Alles fluchtet auf 16 pt: Leiste, Hinweise, Kopf und Karten beginnen an derselben Kante.
- Die Seiten laufen unter der unteren Leiste und der Tab-Leiste weiter; der Inhalt hört mit einem gemessenen Abstand
  davor auf (`todayPageMargins`, `todayPageBottomInset`), oben blendet ein 10-pt-Verlauf weich aus.

## 2. Kategorie-Leiste und Titelzeile

- Jede Kategorie ist **eine Zeile in einer Kapsel**: kleiner Ring, Schlüssel („1.2“) und Name. Gewählt: die Farbe des
  Ziels, die zwischen den Kapseln gleitet; sonst die Kartenfläche.
- „Alle Kategorien“ (das Raster) sitzt auf dem iPhone **oben links in der Titelzeile** statt als eigener Knopf in der
  Leiste und öffnet das Blatt mit halber Höhe (ganz hochziehbar).
- Titelmenü und Info-Symbole in Primär-/Sekundärfarbe statt im Türkis der App.

## 3. Kopf einer Kategorie

- Ring (44 pt), Titel, darunter „1.2 · Noch 3 offen“ – der Schlüssel in der Farbe des Ziels.
- Rechts **⋯**: „Alle offenen (n)“ mit ✓ / ½ / ✗, „Details zu 1.2“ und „Alle leeren (n)“. Dasselbe im Kontextmenü.
- Ist alles erfasst, wird aus ⋯ auf iPhone und iPad ein **Pfeil →** in der Akzentfarbe, gleich groß und an derselben
  Stelle – der Kopf springt nicht mehr, wenn der letzte Punkt erfasst ist (VoiceOver: „Weiter: 1.3“). Der Mac hat Platz
  und schreibt **„Weiter: 1.3“** aus; unten auf jeder Seite steht „Weiter: …“ wie bisher.
- Code: `CategoryPage.head`, `headMenuItems`, `headNextButton`, `CategoryHeadRing` (`App/Sources/TodayView.swift`).

## 4. Bewertungsknöpfe

- ✓ / ½ / ✗ / Entfällt sind **eine Spur** (wie ein Segment-Schalter) statt vier grauer Kästen. Die gewählte Bewertung
  ist ein farbiger Daumen, der zur neuen Wahl gleitet (`matchedGeometryEffect`); ein Vorschlag aus dem Messwert ist
  gestrichelt umrandet. Ab den Bedienungshilfe-Schriftgrößen 2 × 2. Jedes Symbol steht in einem gleich hohen Feld,
  damit die vier Wörter auf einer Linie stehen.
- Gilt überall, wo `MarkBar` steht: „Heute“, Tagesabschluss, Bearbeiten.

## 5. Erinnerungen mit Zahl

- Abends: „Tagesabschluss · noch 3 offen“ bzw. „Tagesabschluss · alles erfasst“.
- Morgens: „Guten Morgen · heute 12 Punkte“ und „Von gestern sind noch 3 offen – kurz nachtragen, dann in den Tag.“
- Wochenabschluss: „Wochenabschluss · noch 14 offen“ – „An 2 Tagen fehlt noch etwas – unter „Tage nachtragen“
  ergänzen, dann abschließen.“
- Die Zahlen werden beim Planen der Erinnerungen berechnet (Wochen −1 bis +2) und jedes Mal neu, wenn Thalia in den
  Hintergrund geht – sie stimmen also mit dem letzten Stand in der App.
- Kern: `ReminderDayCount`, `ReminderText` (`ThaliaCore/ThaliaTour.swift`); App: `AppModel.reminderCounts`,
  `ReminderScheduler.dayCounts`.

## 6. Druckgefühl (Design-Durchsicht)

- `ThaliaPressStyle` (`App/Sources/Style.swift`, `.buttonStyle(.thaliaPress)`): eine antippbare Fläche gibt unter dem
  Finger leicht nach und federt zurück (`Motion.press`); mit „Bewegung reduzieren“ antwortet nur die Deckkraft.
- Eingesetzt bei den Kategorie-Kapseln, den Bewertungs-Segmenten, „Weiter“, den Knöpfen der unteren Leiste und den
  Ziel-Karten. Trefferfläche und Layout bleiben wie bei `.plain`.

## 7. Tour, Bildschirmfotos, Version

- Tour 16: „Alles zu einer Kategorie“ (nach den Bewertungen) und „Erinnerungen mit Zahl“ (nach dem Tagesabschluss) –
  „Neu in Thalia“ nach 1.14.
- Bildschirmfotos: `today-end` (Seitenende über der Leiste), `today-done` (Kategorie komplett, „Weiter“) auf dem
  iPhone, `today-done` auf dem Mac.
- Version 1.15.0, Tests `V16Tests.swift`.
