# Thalia – tour

The interactive tour runs the real *Heute* screen on a practice week (the template week with
realistic entries, in memory, never synced) with a German coach card on top. Each step ticks
itself off once the practice page shows it was done.

- Opens by itself **once after install**; after an update that added steps it shows only those as
  **"Neu in Thalia"**; otherwise never by itself.
- Replay: Einstellungen → Thalia-Tour, the ••• menu on iPhone, Hilfe → Thalia-Tour on the Mac.
- While it is open, Mac menu commands (⌘N …) act on the practice page.
- The coach card is Thalia's own (`TourView.swift`) because the kit's card has English button
  titles; it uses the kit's tour engine (`TourProgress`, `TourSchedule`).

## Steps (tour version 12, app 1.11.0)

Catalog: `Packages/ThaliaCore/Sources/ThaliaCore/ThaliaTour.swift`. `ThaliaTour.catalog(healthShare:)` builds it;
`ThaliaTour.catalog` is `catalog(healthShare: false)`. The app picks the catalog in one place
(`AppModel.tourCatalog`, `healthShare: HealthShareGate.isAllowed`) and waits at most 2 s for the TestFlight gate
before it offers the tour – otherwise tour 11 would be marked as seen without the step `health-share`.

- Without the TestFlight step (App Store, or the gate not open): 24 cards in the full tour – welcome, 22 steps,
  finish. With it (TestFlight, debug builds): 25 cards.
- v12 (TASKS-v12 §1.7): the step with `since: 12` makes up "Neu in Thalia" for everyone who took the tour in 1.10
  (`steps(newerThan: 11)`): whats-new, plan-basis, finish – one step, App Store and TestFlight alike.
- The steps with `since: 11` made up "Neu in Thalia" after 1.9 (`steps(newerThan: 10)`, now with plan-basis): whats-new,
  plan-basis, backup, rules-11, finish – and health-share before finish where the gate is open.
- Someone who last took it in 1.8 (tour version 9) gets the four v10 steps as well (whats-new, goal-results,
  reading, segments, connected-apps, backup, rules-11, finish); tour version 8 gets the v9 step on top (archive);
  tour version 7 the 3 v8 steps (excused, past-weeks, range-pdf); tour version 6 the 8 v7 steps as well, in tour order.
- `tourCatalogIsValid` in `CSVTests.swift` checks these lists without the TestFlight step; V11Tests C16 checks the
  catalog with and without it (3 or 2 new steps, `catalog` = `catalog(healthShare: false)`, no „du“/„deine“).
The v8, v9 and v10 cards tick off with „Weiter“ (no goal: setting a day type, the past-week window,
the archive card, the PDF report, the Ziele page, the reading list, the segment wizard and
Einstellungen → Verbundene Apps are not on the practice page).
The practice store holds the demo's v10 records (two segments, three results, three books with
readings, the inbox of the sample source „Demo“) – as in `-Demo`, never in the real store
(TASKS-v10 Grundregel 5). So the four v10 cards carry a button „Ansehen“ next to „Zurück“ that opens
their screen on the practice data (`TourShowcase` in `App/Sources/ConnectedApps.swift`):
goal-results → „Jahresziel eintragen“, reading → the Leseliste, segments → „Neuen Abschnitt
beginnen…“, connected-apps → „Verbundene Apps“ with the source „Demo“. They still tick off with
„Weiter“. The three v11 cards have no „Ansehen“ (Einstellungen is not available on the practice page, P4.19) and
tick off with „Weiter“. The v12 card „Planbasis“ has „Ansehen“ again: it opens the Planbasis as a sheet of its own on the
practice store, which holds the demo's neutral sections and one period rule (`DemoData`, never the real store); it
ticks off with „Weiter“.

| # | id | since | Title | Teaches | Ticks off when |
|---|---|---|---|---|---|
| – | welcome | – | Willkommen bei Thalia | practice page, nothing real is touched | Los geht's |
| 1 | create | 2 | Alles beginnt unten bei + | the central „Erfassen“ (⇧⌘N), every sheet names its day | the create sheet is open (`isCreateOpen`) |
| 2 | day | 7 | Welcher Tag gerade gilt | date, day type and „Besonderheit“ in the title, midnight switch, „Zu heute“ (⌘T since 1.10.0 – ⇧⌘T is gone, P6.15), the morning banner „Nachtragen / Abschließen“ | Weiter |
| 3 | excused | 8 | Krank & Urlaub | title menu → Tagestyp → „Krank“/„Urlaub“ (week: long press / right-click on the day); the day doesn't count, nothing is due, no evening reminder, grey column; what no longer fit in the week counts half (3× training, 2 done, sick from Friday → the third = Teilweise); weekly targets shrink („4,8 statt 8 PH – 2 Tage krank“) | Weiter |
| 4 | mark | 7 | Punkte mit einem Tipp | Erledigt · Teilweise · Nicht erledigt · Entfällt, answered rows turn calm, swipe or „Weiter“; Mac: keys 1–4, ⌥⌘↓ | a mark changed (`markSummary`) |
| 5 | work | 7 | Power-Hours mit „Wofür“ | the last three entries, area + amount + „Wofür“, Return saves, the inline row under the weekly target | a work block was added (`workCount`) |
| 6 | measure | 7 | Werte und Ausgaben eintragen | „Fertig“ above the number pad, spending with „Weiter“ and suggestions, tap an expense to edit it | an entry changed (`entrySummary`) |
| 7 | undo | 1 | Fehler sind kein Problem | delete + „Widerrufen“ in the topmost window, ⌘Z | a work block went to the trash and came back (`trashedWorkCount`) |
| 8 | close | 2 | Den Tag abschließen | the evening review, then image or PDF (⌘S, ⌘P on the Mac) | the close-day sheet is open (`isCloseDayOpen`) |
| 9 | glance | 7 | Heute im Blick | the ring opens it: open items, „Diese Woche noch“, weekly targets with pace, Fokus (8 weeks) and Ausgaben; Mac: right column ⌘0 (a sheet when the window is too narrow, since 1.10.0), ⌘5, ⌘6 | the sheet or the Mac column is open (`isGlanceOpen`) |
| 10 | week | 7 | Sonntag: Woche abschließen und planen | „Weiter: Woche abschließen“, prompt with last week's plan, CSV, „Wie KW … wiederholen“, archive + undo | Weiter |
| 11 | plan-basis | 12 | Planbasis | Einstellungen → Jahresziele → „Planbasis“ (Mac ⌘,): rules, appointments and notes once, with a range if wanted; „Prompt kopieren“ takes the sections of the planned week by itself – the week's text stays short; the period rules live there too. „Ansehen“ opens the Planbasis on the practice data. Symbol `doc.text` | Weiter |
| 12 | past-weeks | 8 | Vergangene Wochen | Woche → … (Mac: Ablage) → „Vergangene Woche nachtragen…“ with the window's three ways „Vom Plan“, „Mit ChatGPT“ (photos/PDFs/tables of many weeks, one CSV, preview per week), „Nur Wertung“; imported weeks are closed and count in Rückblick and Ziele | Weiter |
| 13 | archive | 9 | Archiv-Wochen | Woche → … (Mac: Ablage) → „Vergangene Woche nachtragen…“ → „Mit ChatGPT“: an old week may hold only its value and grades 0–10 of categories and annual goals – no items, nothing open or missed; the card „Archiv“ with „Wertung laut Unterlagen“ (kept as it was) and „Nach heutigen Regeln“ (from the category grades, without Krank/Urlaub days), „Ohne Zuordnung (Archiv)“ for old labels; „Archivdaten dieser Wochen ersetzen“ for a repeated import, Widerrufen (⌘Z) brings it back | Weiter |
| 14 | review | 7 | Ziele über Monate | 12 weeks / half-year / goal year in the goal detail, „Zielüberprüfung vorbereiten“ with parked ideas | Weiter |
| 15 | goal-results | 10 | Ergebnisse und Wochen ab 8 | Ziele → ein Ziel → „Ergebnisse“: abhaken, +1 or a value („10 Bücher“, „Website online“); the row shows Stand, Ziel and „auf Kurs“ / „im Rückstand“; back in time: go to the day, + → „Jahresziel eintragen“ (Mac: „Erfassen“ ⇧⌘N); a category with a week score from 8,00 is „gut dabei“: „✓ ab 8“ and „Wochen ab 8“ (v12 F2, before „über 8“) of the last twelve weeks on the goal card, with the measures in the goal. Symbol `trophy` since 1.10.0 (P1.19, P7.9) | Weiter |
| 16 | reading | 10 | Leseliste | Ziele → „Gerade dabei“ (the books being read), a tap enters „bis Seite“ or „+ Seiten“, also for an earlier day; from there and from the row „Bücher 3 von 10“ to the Leseliste (Läuft, Geplant, Fertig, search, „+ Buch“ – the + button „Buch hinzufügen“); the last page suggests „fertig“; a measure with the source „Leseliste“ counts the pages by itself – entered only once | Weiter |
| 17 | segments | 10 | Abschnitte | Ziele → year card → „Neuen Abschnitt beginnen…“ (also Einstellungen → Jahresziele and the end of the goal review): start week, title, reason, then rename goals and update results; the cards count in the current segment, older ones under „Frühere Abschnitte“, their weeks stay scored as they were; Mac: ⌘Z takes back the whole step | Weiter |
| 18 | range-pdf | 8 | PDF-Bericht | Rückblick → „PDF-Bericht“, Woche → … → „Mehrere Wochen als PDF…“, Mac Ablage → „Zeitraum als PDF…“ ⌥⌘P; period (4/8/13 weeks, goal year, from–to) and scope; built page by page (cover with Ø and trend per goal, one row per week, PH per area, optional week pages); Mac: bookmarks, ⌘S, ⌘P | Weiter |
| 19 | everywhere | 7 | Überall dabei | Watch first page and crown, complication, ticking off in the widget, Siri asks for the area, „Ausgabe in Thalia“ + Transaktion automation; Mac: the menu bar | Weiter |
| 20 | connected-apps | 10 | Verbundene Apps | Einstellungen → „Verbundene Apps“ (Mac ⌘,): Theo, George, Nina or Finn deliver done items and values on the same device; power-hours „aus Theo“ in Heute, „Übernehmen“ makes an own entry; linked items get the tick „⇄ George · Push“ while there is no own mark – own entries always win; groups without a category under „Ohne Zuordnung“; values appear once Thalia was open on that device; nothing from Apple Health goes into the exchange. Details: [CONNECTED_APPS.md](CONNECTED_APPS.md) | Weiter |
| 21 | backup | 11 | Sicherung | Einstellungen → Deine Daten shows when and on which device the last backup was made and has „Sicherung erstellen…“; iPhone and Mac also save a backup every week by themselves (Einstellungen → Deine Daten → Sicherungen); Mac: Ablage → „Sicherung erstellen…“. Symbol `externaldrive` | Weiter |
| 22 | rules-11 | 11 | Genauer gerechnet | a missed weekly quota counts even when the last day stays blank; time targets across midnight are right; „10 Bücher“ counts all finished books; the last three closed weeks may change once, frozen ones stay (same text on the Mac). Symbol `function` | Weiter |
| 23 | health-share | 11 | Health am Mac und auf der Watch | **only where the TestFlight gate is open** (HEALTHSHARE, TASKS-v11 §1.4): Einstellungen → Apple Health → „Health-Werte mit Mac und Watch teilen“ – then Mac and watch count the adopted Health values like the iPhone; Mac: with the switch on at the iPhone the Mac shows and counts weight, sleep and the rest from the iPhone. Symbol `heart.text.square`. Removed before the App Store (§1.4.12) | Weiter |
| – | finish | – | Bereit | where to replay (Einstellungen → Thalia-Tour, Hilfe → Thalia-Tour) | Fertig |

Removed in v7 (content moved into the cards above): `colours` (words on the buttons → mark),
`described` (→ work, measure), `weekly-goals` (→ work, glance), `share` and `pdf` (→ close).

## Steps since tour 13 (short)

The table above is the state of tour 12. Later steps, each in „Neu in Thalia“ after the version before:

| since | id | Title | Where |
|---|---|---|---|
| 13 | feedback | Rückmeldung im Wochenabschluss | after plan-basis |
| 13 | app-values | Werte kommen aus deinen Apps | after connected-apps |
| 14 | app-day | Aus den Apps | after app-values |
| 15 | day-hints | Hinweise zuklappen | after day |
| 15 | catch-up | Tage nachtragen | after feedback |
| 16 | today-head | Alles zu einer Kategorie | after mark |
| 16 | reminder-counts | Erinnerungen mit Zahl | after close |
| 17 | (17 steps, see `Kv11Tests` „v18 tour 17“) | Neu in 1.17 | docs/TASKS-v18.md |
| 18 | buddy | Thalia begleitet | after paper |
| 19 | ai-plan | Woche mit Thalia planen | after week-handoff (docs/TASKS-v20.md) |
| 20 | tracking | Eigene Ziele, eigenes Tracking | after ai-plan (docs/TASKS-v20.md, wave 2) |
| 21 | sharing | Teilen und Rechenschaft | after tracking (docs/SHARING.md, wave 3) |

All of them tick off with „Weiter“. `V16Tests` checks tour 16 (`steps(newerThan: 15)`, texts, placement),
`V19BuddyTests` tour 18, `Kv12IntegrationTests` tour 19 (the AI sheets are not on the practice page, so the card has
no „Ansehen“), `OnbIntegrationTests` tour 20 (neither „Thalia einrichten“ nor Einstellungen is on the practice page, so
no „Ansehen“ either), `SharingIntegrationTests` tour 21 (its „Ansehen“ opens „Teilen und Rechenschaft“ on the practice
store's canned shares – `TourShowcase`, in memory; inviting and accepting say „In der Übung nicht verfügbar“). Since tour 18 the first card, „Neu in Thalia“ and the last card show Thalia, the buddy
(not with Einstellungen → Darstellung → Thalia → „Ruhig“).

## Adding a step for a new feature

1. Add a `TourStep` with `since: ThaliaTour.version + 1` (touch `body`, Mac `macBody`) and a goal over
   `ThaliaTourSnapshot` (add a field and fill it in `TourView.PracticePage.snapshot`). A card whose screen
   is not on the practice page can get „Ansehen“: add its sheet to `TourShowcase.sheet(for:day:)`.
2. Bump `ThaliaTour.version`.
3. Update `tourCatalogIsValid` in `CSVTests.swift` (card count, the "Neu in Thalia" list).
4. Update the table above and the TESTING.md line for the new „Neu in Thalia“.
5. `make check` – the Core tests check the catalog.

Screenshots of one card: `tour:<id>` in `SCREENSHOT_SCREENS` (Config/ci.env) launches with `-Demo -TourStep <id>`,
e.g. `tour:excused`.
