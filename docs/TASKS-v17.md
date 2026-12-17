# Thalia v17 – Feinschliff aus der Design-Durchsicht (Version 1.16.0, Tour-Version 16)

Anlass (17. Dez. 2026), Binis Antwort auf die Design-Durchsicht: „Ja, die nächsten Punkte bauen und so viel
verbessern wie möglich.“ Umgesetzt sind die Vorschläge der Durchsicht (Blatthöhen, Symbole, Ecken, Beträge) und
eine Runde über die ganze App nach den CI-Bildschirmfotos.

`Shared/Models.swift` unverändert, kein neues CloudKit-Feld, CSV weiter 15 Spalten. Keine neue Geste und keine neue
Funktion – die Tour bleibt bei Version 16.

## 1. Kurze Formulare mit halber Höhe

- **Tagestyp** (Tagesinfo), **Wochenkontext** und **Bedingte Punkte** öffnen auf dem iPhone mit halber Höhe – die Seite
  dahinter bleibt sichtbar – und lassen sich ganz hochziehen. Alle anderen Blätter öffnen wie bisher in voller Höhe;
  iPad und Mac kennen keine halbe Höhe.
- Code: `AppSheet.detents` und `.presentationDetents(sheet.detents)` in `AppChrome` (`App/Sources/RootView.swift`).
- Das Tagestyp-Blatt heißt auf iPhone und iPad kurz „Do, 17. Dez.“ – das lange Datum war zwischen „Abbrechen“ und
  „Sichern“ abgeschnitten; der Mac schreibt es weiter aus.
- Bildschirmfoto `day-info` (iPhone): der Tagestyp über „Heute“.

## 2. Ausgaben: Ziel als Zeile mit Balken

- Das Tages- oder Wochenziel ist keine dritte Kachel mehr („noch 14,6…“ war auf dem iPhone abgeschnitten), sondern
  eine schmale Zeile unter „Heute“ und „KW“: links „Tagesziel < 50 €“, rechts „noch 14,60 €“, darunter ein dünner
  Balken, wie viel schon ausgegeben ist. Grün unter einem Limit, orange genau daran oder unter einem Mindestziel, rot
  darüber. VoiceOver liest die Zeile als eins („genau 50 €, Ziel unter 50 €“ wie bisher).
- Der Betrag beim Erfassen wächst mit der Textgröße (34 und 28 pt bei Standardgröße, `@ScaledMetric`).
- Code: `ExpenseGoalRow`, `ExpenseGoal.fraction` (`App/Sources/Expenses.swift`).

## 3. Titel, Symbole, Ecken, Zeiten

- **„KW51“** oben in Woche und Archiv in Primär- und Sekundärfarbe statt im Türkis der App (wie „Heute“ seit v16).
- **Zweifarbige Symbole** (`.symbolRenderingMode(.hierarchical)`): Mond und Siegel unten in der Leiste, der Mond in
  der Kapsel „Abschluss“, das Siegel im Kopf eines abgeschlossenen Tages, der Kalender auf „Noch kein Plan“.
- „Noch kein Plan“: solange iCloud abgleicht, dreht sich ein kleiner Kreis statt der Wolke.
- **Ecken** überall „kontinuierlich“ (die weichere Apple-Rundung), auch bei Archiv-Feldern, Wochen-Zellen und dem
  Import-Hinweis (`Radius.card`).
- **Uhrzeiten** deutsch auf jedem Gerät: „07:00“ statt „7:00 AM“ bei Einträgen und Ausgaben, Archiv-Daten ebenso
  (`Date.FormatStyle.thaliaTime`). Die Zeit wird vorher zu Text (`date.formatted(.thaliaTime)`) – `Text(date,
  format:)` setzt sonst die Gerätesprache wieder ein.

## 4. Druckgefühl und Haptik

- Unter dem Finger geben nach (`ThaliaPressStyle`): die Kacheln in „Erfassen“, die Auswahl-Chips (Tagestyp …), die
  Tage, Werte und Bewertungs-Zellen der Woche und die − / + Schritte bei Messwerten.
- Die Zeilen in „Erfassen“ leuchten beim Drücken kurz auf (`ThaliaRowPressStyle`), statt in ihrer Karte zu schrumpfen.
- **Haptik**: − / + bei Messwerten ticken abwärts und aufwärts; die schnellen „+1“ / „+5“ im Messwert-Blatt ticken.
- **Ziele**: die Karten setzen sich beim Scrollen weich ab, wenn sie an den Rand kommen (nicht mit „Bewegung
  reduzieren“).

## 5. Version, Bildschirmfotos

- Version 1.16.0. Neues Bildschirmfoto `day-info` (`Config/ci.env`, `AppModel.applyLaunchOptions`).
