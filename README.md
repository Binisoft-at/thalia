<p align="center"><img src="design/icon-1024.png" width="128" alt="Thalia icon"></p>

# Thalia – Your Tracker Buddy

App Store name **Thalia - Your Tracker Buddy** · home-screen name **Thalia** · bundle ID `at.binisoft.thalia`

Thalia replaces the printed weekly goal tracker and the sheet of paper at the desk – not the
ritual. Ten annual goals give continuity, the weekly plan (written with ChatGPT, imported as CSV)
gives context, the daily record gives evidence, and the evening and weekly reflection give meaning.
Built on the [Binisoft handbook](https://github.com/Binisoft-at/binisoft-handbook) v1.

## What's in it

- **Heute** – capture during the day: + Power-Hour (50 min) with Bereich and Wofür, real
  tutoring hours, measurements with +/− and Apple Health suggestions, the items due today with
  ✓ ½ ✗ N/A, notes (trigger, success, contact, parked idea). **Tag abschließen** in the evening:
  check evidence, fill gaps, confirm categories (own score possible), reflect.
- **Woche** – the tracker sheet: ten items per category × Mo–So, week score with the annual goals
  equally weighted, weekly targets with an even-pace marker, day types, **Woche abschließen** with the
  report and the planning prompt for the next Sunday conversation.
- **Ziele** – the ten annual goals, year progress, the KW49 review, trends.
- **Rückblick** – every week's score (paper history before KW42 shown apart) and its report.
- **Import & export** – the planning prompt → ChatGPT → CSV → preview → import; your own CSV; export
  and backup in the same format („Sicherung erstellen…“, plus a weekly automatic backup on iPhone and Mac).
  Format: [docs/IMPORT.md](docs/IMPORT.md).
- **Everywhere** – iPhone, iPad, Mac (menus, shortcuts), Apple Watch (ring, open items, counters,
  power-hours with Bereich and Wofür, measurements, complication), widgets and Control Center buttons,
  Shortcuts, reminders (morning start, evening review, Sunday).
- **New in 1.22** (Kv14, tour 23) – **„Antworten automatisch empfangen“**: with the container's CloudKit web token set
  once (Teilen und Rechenschaft → Rückmeldung per Link; clicks in [docs/SHARING.md](docs/SHARING.md)), the questionnaire
  page saves the encrypted answers itself after a one-time Apple-ID sign-in, and Thalia fetches them – the answer link
  stays as the way without a sign-in. **Testnotizen**: a floating ladybug button (iPhone/iPad; shake or „Als Testnotiz
  sichern?“ after a screenshot open it too; Mac: Hilfe → „Testnotiz hinzufügen…“ ⌃⌘T) collects test comments with the
  captured screen and more pictures; the list exports them for the chat (copy), through the share sheet, or as a ZIP
  (`notizen.md` + `bilder/`), or with **„An Claude senden“** to the private test-notes repository all Binisoft apps share
  (branch `inbox-thalia`, pull request „Thalia: Testnotizen“ that the developer's chat session follows; set up once,
  [docs/TESTING.md](docs/TESTING.md)). Stored only on
  the device until sent: never synced, backed up or sent anywhere by itself.
- **New in 1.21** (Kv13, tour 22) – **„Rückmeldung per Link“** ([docs/SHARING.md](docs/SHARING.md)): the questions from
  „Rückmeldung“ go out as a web link (`docs/r`, GitHub Pages); the other person needs no Thalia and no account, answers in
  the browser, and the answer comes back as a link (sealed with AES-GCM in the browser, everything after the `#`, the page
  stores nothing) that Thalia opens with „In Thalia öffnen“ (`thalia://antwort`). Per person and week: „beantwortet“ or
  „noch offen“, „Antworten“ shows what was written; the week close lists who answered. **Feedback in the week grade**:
  „Fragen und Wertung bearbeiten“ → „Zählt in die Wochennote“ – a goal and a share (25–100 %, default 50 %); the goal's
  grade becomes (1 − share) × own + share × the mean of the 1–10 answers, closed weeks are rescored when an answer comes
  late. **„Thalia fragen“** (Heute or Woche → ⋯, Mac: Ablage): a chat with Claude about goals, weeks and grades that can
  propose changes – a proposal card opens the usual import preview, nothing changes before „Importieren“; the chat stays on
  the device. **„Thalia-Analyse“** in Rückblick: summary, three hints, wins, slips and trends; optionally after every week
  close in the background (Einstellungen → „KI (Claude)“). GitHub Pages must be on once (Settings → Pages → main, /docs).
  **„Woche mit Thalia planen“, step „Kommende Woche“**: „Bisher“ under each goal shows what last planned week held (items
  with their days or „3× pro Woche“, measures with target, the last changes and note); a tap starts a line in „Änderungen
  für diese Woche“. **„Arbeitszeit und Projekte“** in a goal that counts as work: available hours (typed in, plus units ×
  hours per unit), the units (all together „geplant“) and per project results/targets with the hours given of each kind;
  „Verteilt … frei“ turns orange when more is given than there is. Names, units and factors are set in „Namen und
  Einheiten…“; the whole block carries over week to week and goes into the planning prompt as a nested list.
- **Also new in 1.20** ([docs/SHARING.md](docs/SHARING.md), wave 3) – „Teilen und Rechenschaft“: share the goals and the
  week with people who come along. Einstellungen → „Teilen und Rechenschaft“ (Mac: Ablage → „Teilen und
  Rechenschaft…“ or the settings tab „Ziele“) → „Person einladen“: per person what they see (all annual goals or a
  selection, item names or just „Punkt 1, Punkt 2 …“, measures with target and actual, power-hours as a total, notes –
  names and notes start off; reflections, answers and Apple Health values are never shared) and the way. **Live in
  Thalia**: a link or QR code; the other person opens it in their own Thalia and sees the running week and the 7 before
  (per category the items with ✓ ½ ✗ – per day, the counts, the measures, the score), and can send back a
  „Rückmeldung“ with the owner's own questions – it lands in step „Rückmeldung“ of „Woche mit Thalia planen“ (answers
  given on the own device are never overwritten; „Von … erhalten – übernehmen?“ instead). **Wochenbericht per
  Nachricht**: no Thalia needed on the other side – at the week's close a text or PDF of only the shared part goes out
  through the share sheet. The live data are encrypted on the device (AES-GCM, a random key only in the link and the two people's private data)
  and lie in the app's own iCloud container (public database, no schema change); „Teilen beenden“ deletes them.
  „Geteilt mit mir“ is in Today's ⋯ and the Mac sidebar. **Before an App Store release** the privacy policy and the
  App Privacy label must say that data can leave the private iCloud when sharing is used (not needed for TestFlight);
  `ITSAppUsesNonExemptEncryption` stays `false`. Details: [docs/SHARING.md](docs/SHARING.md).
- **New in 1.20** ([docs/TASKS-v20.md](docs/TASKS-v20.md), wave 2) – Thalia for other people: an empty Thalia offers
  „Thalia einrichten“, seven calm steps from a welcome (no account – the data stays in the person's own iCloud) to a
  summary: own goal year and motto, goals from eleven neutral starter templates or own ones (or described in own words
  and drafted by Claude), per category what counts – tick on set days, n× per week, an amount, a limit, a time of day,
  Apple Health, a list, a result for the whole goal year or optional – work days and power-hours, spending, fixed
  weekly rules and how the next weeks get planned. Nothing is created before „Thalia einrichten“ in the summary, it
  goes through the import's own apply path and can be taken back. On a new device it waits for iCloud first and closes
  by itself when the data arrive. Einstellungen → „Mein Tracking“ edits the tracking profile (which categories count as
  work, power-hours on or off and their minutes, the spending goal, the planning way and the chat app for the prompt).
  Without a profile – every existing store – everything stays exactly as it was.
- **New in 1.19** ([docs/TASKS-v20.md](docs/TASKS-v20.md)) – „Woche mit Thalia planen“: the Sunday planning in five
  calm steps instead of a note copied into a chat (the week looked back on, your recap, feedback from a close person,
  the coming week's must-haves per category with values carried from the week before, „Offen“ and „0“), then Claude
  writes the plan with your own Anthropic API key and the answer goes through the usual import preview – nothing
  changes before you import. A weekly note can be pasted and is read into the steps. „Ziele prüfen lassen“ checks a
  goals document (PDF, text, CSV) against your goals and proposes corrections, also through the preview. Before each
  task Thalia recommends a model and a depth (asked of Claude once, then cached). Einstellungen → „KI (Claude)“ holds
  the key (Keychain, shared with the other Binisoft apps), the model, the consent and what is sent; Apple Health
  values stay out unless switched on. The ChatGPT prompt and every old import path stay as they were. George 2.0's
  „Fitnesswert“ (`fitness_score`, 0–100) can feed a measure or a target; its other figures are left alone quietly.
- **New in 1.18** ([docs/TASKS-v19.md](docs/TASKS-v19.md)) – the Unison Buddy design: Thalia, a golden star with a
  coral flag, as the new app icon and as a calm companion at transitions only (an empty week, right after closing a
  day, the week's reflection, the tour); gold/ocher accent instead of teal, blue for „im Plan“, the warm paper
  background on by default, „nicht erreicht“ instead of „verfehlt“, and Einstellungen → Darstellung → Thalia
  (Voll / Kompakt / Ruhig). Serena sends more of a night (Einschlafdauer, Wachzeit, Energie am Morgen,
  Schlafschuld, Streuung) and finished program days.
- **New in 1.17** ([docs/TASKS-v18.md](docs/TASKS-v18.md)) – a note on anything by long press, the books being
  read under each reading item, Mac sidebar with today's categories and a tabbed Settings window, week table by
  keyboard (arrows, 1–4, N), reminders with buttons, background reading of Serena, Finn and Theo on iPhone, deep
  links (`thalia://day/…`, `week/…`, `goal/…`), Siri („In Thalia abhaken“), watch „Als Nächstes“ with Double Tap and
  three new complications, a „Tag abschließen“ control, Increase Contrast colours and a paper background; ⌘K „Punkt
  finden“ (iPhone: Heute → ⋯ → „Suchen…“), categories and annual goals in Spotlight, „+“ and „Rückgängig“ in the
  widgets, a configurable „Bereich“ widget (one category as a checklist), Handoff between iPhone, iPad and Mac, and
  Erfassen opening its forms in place.
- Tour, hints, in-app explainers (scoring, power-hours, marks), Settings with iCloud status,
  "Wo deine Daten liegen", app log. German throughout.

Your workflow mapped to the app, the scoring and the research behind it: [docs/WORKFLOW.md](docs/WORKFLOW.md).

![iPhone: Heute, Woche, Ziele, Rückblick, Tag abschließen, Woche abschließen, Import, dark mode](docs/screenshots/thalia-iphone.png)
![Mac and Apple Watch](docs/screenshots/thalia-mac-watch.png)

(Demo data from the CI screenshot run – `-Demo` launches, never your data.)

## Repo layout

| Path | What |
|---|---|
| `Packages/ThaliaCore` | All rules: weeks, scoring, CSV contract, reports, template, demo. Swift Testing, runs on Linux |
| `Shared/` | SwiftData models, the store, week context, persistence, widget bridge |
| `App/` | iOS + macOS app |
| `Watch/`, `Widgets/`, `WatchWidgets/` | Apple Watch app, widgets and Control Center buttons, watch complication |
| `Config/` | identifiers (`Base.xcconfig`), `ci.env`, Info.plists, entitlements |
| `cloudkit/schema.ckdb` | CloudKit schema |
| `docs/` | [WORKFLOW](docs/WORKFLOW.md), [IMPORT](docs/IMPORT.md), [TOUR](docs/TOUR.md), [ARCHITECTURE](docs/ARCHITECTURE.md), [SETUP](docs/SETUP.md) |
| `Vendor/BinisoftKit`, `scripts/ci`, `.github/workflows` | synced from the handbook – never edited here |

## Build and check

```bash
make check      # no Mac: Core tests (Docker swift:6.2-noble or a toolchain) + syntax of the app code
make open       # Mac: generate the project and open Xcode
```

CI: every push to `main` (Linux Core tests, then unsigned macOS and iOS builds; `[screenshots]` adds
screenshots). TestFlight: `[testflight]` in the commit message. Results:
`git fetch origin ci-output && git show origin/ci-output:ci/status.txt`. Setup: [docs/SETUP.md](docs/SETUP.md).
