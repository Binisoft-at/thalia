# Thalia v15 – Hinweise zuklappen, Tage nachtragen (Version 1.14.0, Tour-Version 15)

Anlass (13. Dez. 2026), Binis Wünsche:

1. „Das Gepinnte pro Kategorie sollte man zuklappen können.“
2. „Beim Wochenabschluss die Option, alle Tage noch mit auszufüllen – pro Tag eine Liste der Dinge, die man gemacht
   hat oder nicht, und die Werte dazu – falls man am Sonntag für mehr Tage erfassen will, weil man nicht dazu
   gekommen ist.“

`Shared/Models.swift` unverändert, kein neues CloudKit-Feld, CSV weiter 15 Spalten.

## 1. Hinweise zuklappen

- Über jeder Seite von „Heute“ stehen die angehefteten Hinweise des Tages: „Besonderheit: …“ (📌) und „Arbeitsfreier
  Tag: …“. Ein Tipp (Mac: Klick) klappt sie auf **eine Zeile** zu („Arbeitsfrei · Besonderheit: …“, abgeschnitten),
  ein weiterer wieder auf. Ein kleiner Pfeil rechts zeigt, was ein Tipp tut.
- Die Wahl gilt für alle Kategorien und Tage und wird auf dem Gerät gemerkt (`TodaySettings.hintsCollapsedKey`,
  `@AppStorage`). Krank- und Urlaubstage behalten ihre Karte mit „Typ ändern“.
- Code: `TodayDayHints`, `DayHintsText.collapsed` (`App/Sources/TodayView.swift`).

## 2. Tage nachtragen im Wochenabschluss

- „Woche abschließen“ hat direkt unter der Wertung den Abschnitt **„Tage nachtragen“**, solange die Woche offen ist und
  mindestens ein Tag bis heute noch offene Punkte hat. Eine Zeile je Tag (Mo bis heute, bei einer vergangenen Woche
  alle sieben): Ring, Datum, „6 offen“ / „Alles erfasst“ / „Zählt nicht“ (krank, Urlaub) / „Nichts fällig“.
- Ein Tipp öffnet den Tag als **eine Liste**: Kopf mit Ring und „6 Punkte sind noch offen.“, „Alle offenen Punkte des
  Tages …“ (alle auf einmal ✓ / ½ / ✗), dann je Kategorie die Punkte mit ihren Knöpfen und die Messwerte (Zahl,
  Ausgaben, Werte aus Apple Health als Vorschlag). Unten **„Weiter: Di, 8. Dez.“** zum nächsten Tag mit Offenem, nach
  dem letzten „Zurück zum Abschluss“.
- Alles wird sofort gespeichert wie in „Heute“; die Wertung oben im Abschluss rechnet mit.
- Kern: `CatchUp` (`ThaliaCore/CatchUp.swift`: Tage bis heute, Status, nächster offener Tag). Oberfläche:
  `CatchUpDaysSection`, `CatchUpDayView` (`App/Sources/CatchUpDays.swift`), eingebunden in `CloseWeekForm`.

## 3. Tour, Bildschirmfotos, Version

- Tour 15: „Hinweise zuklappen“ (nach „Welcher Tag gerade gilt“), „Tage nachtragen“ (nach „Rückmeldung im
  Wochenabschluss“) – „Neu in Thalia“ nach 1.13.
- Bildschirmfotos: `close-week-days`, `catch-up-day`, `today-hints-collapsed` (iPhone), `today-hints-collapsed` (Mac).
- Version 1.14.0, Tests `V15Tests.swift`.
