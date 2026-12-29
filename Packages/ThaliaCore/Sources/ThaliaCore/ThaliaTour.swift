import Foundation
import BinisoftKitCore

/// What the tour's practice page looks like right now (built from the practice store after every change).
public struct ThaliaTourSnapshot: Equatable, Sendable {
    /// "✓ 12 · ½ 3 · ✗ 2 · – 1": changes with every tap on a mark.
    public var markSummary = ""
    public var workCount = 0
    public var trashedWorkCount = 0
    public var entryCount = 0
    /// Changes whenever a value is typed, stepped or cleared (typing replaces the day's entry).
    public var entrySummary = ""
    public var noteCount = 0
    public var isCreateOpen = false
    public var isCloseDayOpen = false
    /// "Heute im Blick" is open: the sheet on iPhone/iPad, the right column on the Mac (v7).
    public var isGlanceOpen = false

    public init() {}
}

/// Thalia's interactive tour (German). To teach a new feature: add a step with
/// `since: version + 1` and bump `version`; people who took the tour get only the new steps.
public enum ThaliaTour {
    public static let version = 23

    /// The tour without the TestFlight step (`catalog(healthShare: false)`).
    public static var catalog: TourCatalog<ThaliaTourSnapshot> { catalog(healthShare: false) }

    /// Kv14 (tour 23): 57 cards in the full tour (welcome, 55 steps, finish) – 56 without `health-share`; the step with
    /// `since: 23` (Testnotizen) makes up "Neu in Thalia" after tour 22.
    /// Kv13 (1.21, tour 22): 56 cards in the full tour (welcome, 54 steps, finish) – 55 without `health-share`; the steps with
    /// `since: 22` (Rückmeldung per Link, Thalia fragen, Kommende Woche: Bisher und Arbeitszeit) make up "Neu in Thalia"
    /// after tour 21.
    /// Kv12 wave 3 (1.20, tour 21): 53 cards in the full tour (welcome, 51 steps, finish) – 52 without `health-share`; the step with
    /// `since: 21` (Teilen und Rechenschaft) makes up "Neu in Thalia" after tour 20.
    /// Kv12 wave 2 (1.20, tour 20): 52 cards in the full tour (welcome, 50 steps, finish) – 51 without `health-share`; the step with
    /// `since: 20` (Eigene Ziele, eigenes Tracking) makes up "Neu in Thalia" after 1.19.
    /// Kv12 (1.19): 51 cards in the full tour (welcome, 49 steps, finish) – 50 without `health-share`; the step with
    /// `since: 19` (Woche mit Thalia planen) makes up "Neu in Thalia" after 1.18.
    /// v18 (v19 Buddy round): 50 cards in the full tour (welcome, 48 steps, finish) – 49 without `health-share`; the
    /// step with `since: 18` (Thalia begleitet) makes up "Neu in Thalia" after 1.17.
    /// v17 (v18 round, Kv11): 49 cards in the full tour (welcome, 47 steps, finish) – 48 without `health-share`; the seventeen
    /// steps with `since: 17` make up "Neu in Thalia" after 1.16.
    /// v16: 32 cards in the full tour (welcome, 30 steps, finish) – 31 without `health-share`; the steps with `since: 16`
    /// (Alles zu einer Kategorie, Erinnerungen mit Zahl) make up "Neu in Thalia" after 1.14.
    /// v15: 30 cards in the full tour (welcome, 28 steps, finish) – 29 without `health-share`; the steps with `since: 15`
    /// (Hinweise zuklappen, Tage nachtragen) make up "Neu in Thalia" after 1.13.
    /// v14: 28 cards in the full tour (welcome, 26 steps, finish) – 27 without `health-share`; the step with `since: 14`
    /// (Aus den Apps) makes up "Neu in Thalia" after 1.12; "Werte und Ausgaben" and "Werte kommen aus deinen Apps" name
    /// Finn's amounts.
    /// v13: 27 cards in the full tour (welcome, 25 steps, finish) – 26 without `health-share`; the steps with `since: 13`
    /// (Rückmeldung im Wochenabschluss, Werte kommen aus deinen Apps) make up "Neu in Thalia" after 1.11; the cards
    /// "Power-Hours" and "Werte und Ausgaben" name Theo and Finn.
    /// v12: 25 cards in the full tour (welcome, 23 steps, finish) – 24 without `health-share`; the step with
    /// `since: 12` (Planbasis) makes up "Neu in Thalia" after 1.10.
    /// v11: 24 cards in the full tour (welcome, 22 steps, finish) – 23 without `health-share`; the steps with
    /// `since: 11` (Sicherung, Genauer gerechnet, Health am Mac und auf der Watch) make up "Neu in Thalia"
    /// after 1.9. `healthShare`: the step `health-share` only where sharing Health values is allowed
    /// (TestFlight, the gate in Shared); `catalog` stays the tour without it.
    /// v10: 21 cards (welcome, 19 steps, finish); the four steps with `since: 10` (Ergebnisse und Wochen
    /// über 8, Leseliste, Abschnitte, Verbundene Apps) made up "Neu in Thalia" after 1.8.
    /// v9: 17 cards; the step with `since: 9` (Archiv-Wochen) made up "Neu in Thalia" after 1.7. v8 added three
    /// (Krank und Urlaub, Vergangene Wochen, PDF-Bericht).
    /// v7 had 13 cards: colours, the "Wofür" rule, weekly goals, sharing and PDF moved into other cards then.
    public static func catalog(healthShare: Bool) -> TourCatalog<ThaliaTourSnapshot> {
        // HEALTHSHARE: the TestFlight step comes last (P9 removes it before the App Store).
        let shared: [TourStep<ThaliaTourSnapshot>] = healthShare ? [healthShareStep] : []
        return TourCatalog<ThaliaTourSnapshot>(
        version: version,
        welcome: TourStep(
            id: "welcome", symbol: "hand.wave", title: "Willkommen bei Thalia",
            body: "Zwei Minuten, zum Ausprobieren. Das ist eine Übungsseite mit einer Beispielwoche – nichts hier berührt deine echten Einträge. Jeder Schritt hakt sich selbst ab, sobald du ihn probiert hast."
        ),
        whatsNew: TourStep(
            id: "whats-new", symbol: "sparkles", title: "Neu in Thalia",
            body: "Ein paar neue Dinge zum Ausprobieren – auf einer Übungsseite, ohne deine echten Einträge."
        ),
        finish: TourStep(
            id: "finish", symbol: "checkmark.seal", title: "Bereit",
            body: "Die Tour findest du jederzeit wieder unter Einstellungen → Thalia-Tour (am Mac: Hilfe → Thalia-Tour). Neue Funktionen erscheinen hier als kurzes „Neu in Thalia“."
        ),
        steps: [
            TourStep(
                id: "create", since: 2, symbol: "plus.circle", title: "Alles beginnt unten bei +",
                body: "Tippe unten auf +. Von dort erfasst du Power-Hours, Ausgaben und Notizen – jedes Fenster zeigt oben, für welchen Tag es zählt.",
                macBody: "Klicke in der Symbolleiste auf „Erfassen“ oder drücke ⇧⌘N. Jedes Fenster zeigt oben, für welchen Tag es zählt.",
                goal: .isTrue(\.isCreateOpen)
            ),
            TourStep(
                id: "day", since: 7, symbol: "calendar", title: "Welcher Tag gerade gilt",
                body: "Oben stehen Datum, Tagestyp und die Besonderheit aus dem Plan. Um Mitternacht springt Thalia selbst auf den neuen Tag. Blätterst du zurück, zeigt die Leiste unten „Zu heute“. Ist gestern noch offen, erinnert dich morgens ein Hinweis mit „Nachtragen“ und „Abschließen“.",
                macBody: "Oben stehen Datum, Tagestyp und die Besonderheit aus dem Plan. Um Mitternacht springt Thalia selbst auf den neuen Tag, ⌘T führt zu heute. Ist gestern noch offen, steht links unten „Nachtragen“ und „Abschließen“."
            ),
            TourStep(
                id: "day-hints", since: 15, symbol: "pin", title: "Hinweise zuklappen",
                body: "Die Hinweise oben auf jeder Seite von „Heute“ – „Besonderheit“ und „Arbeitsfreier Tag“ – klappen mit einem Tipp auf eine Zeile zu und wieder auf. Thalia merkt sich das für alle Kategorien und Tage.",
                macBody: "Die Hinweise oben in der Liste von „Heute“ – „Besonderheit“ und „Arbeitsfreier Tag“ – klappen mit einem Klick auf eine Zeile zu und wieder auf. Thalia merkt sich das für alle Kategorien und Tage."
            ),
            TourStep(
                id: "excused", since: 8, symbol: "cross.case", title: "Krank und Urlaub",
                body: "Oben auf den Titel tippen → Tagestyp → „Krank“ oder „Urlaub“ (in der Woche: lange auf den Tag drücken). Der Tag zählt dann nicht in die Wochenwertung: nichts ist fällig, keine Abend-Erinnerung, die Spalte in der Woche ist grau. Was deshalb in der Woche nicht mehr ging, zählt halb – 3× Training, 2 gemacht, ab Freitag krank: das dritte zählt als Teilweise. Wochenziele schrumpfen mit, etwa „4,8 statt 8 PH – 2 Tage krank“.",
                macBody: "Titelmenü in der Symbolleiste → Tagestyp → „Krank“ oder „Urlaub“ (in der Woche: Rechtsklick auf den Tag). Der Tag zählt dann nicht in die Wochenwertung: nichts ist fällig, keine Abend-Erinnerung, die Spalte in der Woche ist grau. Was deshalb nicht mehr ging, zählt halb – 3× Training, 2 gemacht, ab Freitag krank: das dritte zählt als Teilweise. Wochenziele schrumpfen mit („4,8 statt 8 PH – 2 Tage krank“)."
            ),
            TourStep(
                id: "mark", since: 7, symbol: "checkmark.circle", title: "Punkte mit einem Tipp",
                body: "Tippe bei einem Punkt auf Erledigt, Teilweise, Nicht erledigt oder Entfällt. Beantwortete Zeilen werden ruhig, offene bleiben bunt. Wische zur nächsten Kategorie oder tippe unten auf „Weiter“.",
                macBody: "Klicke auf Erledigt, Teilweise, Nicht erledigt oder Entfällt – oder drücke 1, 2, 3, 4. Die Auswahl springt zum nächsten offenen Punkt, ⌥⌘↓ wechselt die Kategorie.",
                goal: .changed(\.markSummary)
            ),
            TourStep(
                id: "today-head", since: 16, symbol: "ellipsis.circle", title: "Alles zu einer Kategorie",
                body: "Im Kopf jeder Kategorie bündelt ⋯ „Alle offenen …“ – alles auf einmal ✓, ½ oder ✗ – und die Details. Ist alles erfasst, wird aus ⋯ ein Pfeil → zur nächsten Kategorie. Alle Kategorien auf einen Blick: oben links.",
                macBody: "Im Kopf jeder Kategorie bündelt ⋯ „Alle offenen …“ – alles auf einmal ✓, ½ oder ✗ – und die Details. Ist alles erfasst, steht dort „Weiter“ zur nächsten Kategorie."
            ),
            TourStep(
                id: "folded-rows", since: 17, symbol: "rectangle.compress.vertical", title: "Erfasstes faltet sich",
                body: "Erfasste Punkte falten sich zu einer Zeile, beim nächsten Besuch der Seite – beim Abhaken bleibt alles an seinem Platz. Ein Tipp auf die Bewertung öffnet die vier Knöpfe wieder. „Bewertete aufklappen“ im ⋯ einer Kategorie lässt alle offen."
            ),
            TourStep(
                id: "quick-note", since: 17, symbol: "note.text", title: "Notiz mit langem Druck",
                body: "Drück lange auf einen Punkt, einen Messwert, ein Ziel, eine Kategorie oder ein Buch: „Notiz…“ öffnet nur das Textfeld. Die Notiz eines Punkts steht bei ihm an diesem Tag, die anderen werden eine Notiz des Tages („Gewicht: …“).",
                macBody: "Rechtsklick auf einen Punkt, einen Messwert, ein Ziel, eine Kategorie oder ein Buch: „Notiz…“ öffnet nur das Textfeld, ⌘S sichert. Die Notiz eines Punkts steht bei ihm an diesem Tag, die anderen werden eine Notiz des Tages („Gewicht: …“)."
            ),
            TourStep(
                id: "work", since: 7, symbol: "bolt.fill", title: "Power-Hours mit „Wofür“",
                body: "+ → Power-Hours: oben stehen deine letzten drei Einträge zum Antippen. Sonst Bereich, Menge und Wofür – Return sichert. In den Arbeits-Kategorien steht die Zeile „Menge · Wofür · +“ direkt unter dem Wochenziel, das von selbst mitzählt. Liefert Theo die Power-Hours, entfällt das Erfassen hier: die Blöcke „aus Theo“ zählen von selbst.",
                macBody: "⌘N: oben die letzten drei Einträge zum Anklicken, sonst Bereich, Menge und Wofür – Return sichert. Das Wochenziel zählt von selbst mit. Liefert Theo die Power-Hours, entfällt das Erfassen hier: die Blöcke „aus Theo“ zählen von selbst.",
                goal: .increased(\.workCount)
            ),
            TourStep(
                id: "measure", since: 7, symbol: "plus.forwardslash.minus", title: "Werte und Ausgaben eintragen",
                body: "Bei einem Messwert die Zahl eintippen – „Fertig“ über dem Ziffernblock speichert sofort. Ausgaben: Betrag, „Weiter“, Wofür – Vorschläge kommen aus den letzten Monaten. Ein Tipp auf eine Ausgabe ändert sie. Werden die Ausgaben in Finn erfasst, zeigt Thalia Finns Beträge je Tag und zählt sie für „Ausgaben“; Werte aus anderen Apps kommen von selbst.",
                macBody: "Bei einem Messwert die Zahl eintippen, Return speichert. Ausgaben: Betrag und Wofür – Vorschläge aus den letzten Monaten; ein Klick auf eine Ausgabe ändert sie. Werden die Ausgaben in Finn erfasst, zeigt Thalia Finns Beträge je Tag und zählt sie für „Ausgaben“; Werte aus anderen Apps kommen von selbst.",
                goal: .changed(\.entrySummary)
            ),
            TourStep(
                id: "last-value", since: 17, symbol: "arrow.uturn.backward.circle", title: "Wie zuletzt",
                body: "Messwerte merken sich den letzten Stand: Er steht grau im Feld, „Wie zuletzt“ übernimmt ihn mit einem Tipp."
            ),
            TourStep(
                id: "capture-now", since: 17, symbol: "sparkles", title: "Jetzt dran",
                body: "„Erfassen“ zeigt oben, was jetzt dran ist: abends der Tagesabschluss, morgens ein offener Vortag, sonst der nächste offene Punkt oder ein fehlender Messwert – ein Tipp, und es geht los."
            ),
            TourStep(
                id: "undo", symbol: "arrow.uturn.backward", title: "Fehler sind kein Problem",
                body: "Einen Power-Hour-Eintrag nach links wischen und löschen – dann im Hinweis auf „Widerrufen“. Der Hinweis erscheint immer im obersten Fenster.",
                macBody: "Rechtsklick auf einen Power-Hour-Eintrag → Löschen, dann im Hinweis auf „Widerrufen“ – oder ⌘Z.",
                goal: .undone(\.trashedWorkCount)
            ),
            TourStep(
                id: "close", since: 2, symbol: "moon.stars", title: "Den Tag abschließen",
                body: "Abends: „Tag abschließen“. Erst dann rechnet Thalia die Tageswertung. Danach kannst du den Tag als Bild teilen oder als PDF ansehen.",
                macBody: "Abends: „Tag abschließen“ (⌘↩, zum Bestätigen nochmal ⌘↩). Danach als Bild teilen oder als PDF sichern (⌘S) und drucken (⌘P).",
                goal: .isTrue(\.isCloseDayOpen)
            ),
            TourStep(
                id: "reminder-counts", since: 16, symbol: "bell.badge", title: "Erinnerungen mit Zahl",
                body: "Die Erinnerungen sagen, wie viel noch offen ist: abends „Tagesabschluss · noch 3 offen“, morgens, was von gestern fehlt, und zum Wochenabschluss, an wie vielen Tagen noch etwas fehlt. Ist alles erfasst, steht dort „alles erfasst“."
            ),
            TourStep(
                id: "reminder-actions", since: 17, symbol: "bell.and.waves.left.and.right", title: "Erinnerungen mit Knöpfen",
                body: "Lange auf eine Erinnerung drücken: „Tag abschließen“, „Gestern nachtragen“ oder „Woche abschließen“ öffnet gleich das Richtige. Ein langer Druck auf + unten bietet Power-Hours, Ausgabe, Messwert und Notiz direkt an.",
                macBody: "Eine Erinnerung hat Knöpfe: „Tag abschließen“, „Gestern nachtragen“ oder „Woche abschließen“ öffnet gleich das Richtige."
            ),
            TourStep(
                id: "glance", since: 7, symbol: "eye", title: "Heute im Blick",
                body: "Tippe oben auf den Ring: was noch zu tun ist, „Diese Woche noch“, die Wochenziele mit Tempo und – sobald alles erfasst ist – „Tag abschließen“. Fokus und Ausgaben öffnen sich darin; Fokus blättert durch die Wochen und zeigt die letzten 8.",
                macBody: "⌘0 blendet „Heute im Blick“ rechts ein, während du weiterarbeitest. Fokus (⌘5) blättert durch die Wochen und zeigt die letzten 8, Ausgaben (⌘6) die ganze Woche nach Zweck.",
                goal: .isTrue(\.isGlanceOpen)
            ),
            TourStep(
                id: "week", since: 7, symbol: "calendar.badge.plus", title: "Sonntag: Woche abschließen und planen",
                body: "Nach dem Tagesabschluss am Sonntag führt „Weiter: Woche abschließen“ direkt dorthin. Dann „1 · Prompt kopieren“ – er enthält den Plan der letzten Woche – und „2 · CSV einfügen“. Fällt die Planung aus: „Wie KW … wiederholen“. Eine ersetzte Woche kommt ins Archiv und lässt sich widerrufen.",
                macBody: "Nach dem Tagesabschluss am Sonntag führt „Weiter: Woche abschließen“ dorthin, ⇧⌘↩ schließt sie ab. Dann „1 · Prompt kopieren“ und „2 · CSV einfügen“; fällt die Planung aus: „Wie KW … wiederholen“."
            ),
            TourStep(
                id: "plan-basis", since: 12, symbol: "doc.text", title: "Planbasis",
                body: "Einstellungen → Jahresziele → „Planbasis“: Regeln, Termine und Hinweise einmal hinterlegen, auf Wunsch mit Zeitraum. „Prompt kopieren“ nimmt die Abschnitte der geplanten Woche von selbst mit – der Wochentext bleibt kurz. Dort stehen auch die Zeitraum-Regeln.",
                macBody: "Einstellungen (⌘,) → Jahresziele → „Planbasis“: Regeln, Termine und Hinweise einmal hinterlegen, auf Wunsch mit Zeitraum. „Prompt kopieren“ nimmt die Abschnitte der geplanten Woche von selbst mit – der Wochentext bleibt kurz. Dort stehen auch die Zeitraum-Regeln."
            ),
            TourStep(
                id: "feedback", since: 13, symbol: "text.bubble", title: "Rückmeldung im Wochenabschluss",
                body: "Sonntag → „Woche abschließen“: Oben steht „Rückmeldung“ – was von außen rückgemeldet wurde und der nächste Schritt. Darunter „Noch offen diese Woche“: Punkte mit n× pro Woche, denen noch etwas fehlt. „✓“ hakt sie am letzten passenden Tag ab, ohne zum Tag zu wechseln. Die Rückmeldung steht im Wochenbericht und geht in den nächsten Prompt.",
                macBody: "„Woche abschließen“ (⇧⌘↩): Oben steht „Rückmeldung“ – was von außen rückgemeldet wurde und der nächste Schritt. Darunter „Noch offen diese Woche“: Punkte mit n× pro Woche, denen noch etwas fehlt. „✓“ hakt sie am letzten passenden Tag ab, ohne zum Tag zu wechseln. Die Rückmeldung steht im Wochenbericht und geht in den nächsten Prompt."
            ),
            TourStep(
                id: "catch-up", since: 15, symbol: "calendar.badge.clock", title: "Tage nachtragen",
                body: "„Woche abschließen“ → „Tage nachtragen“: jeder Tag der Woche bis heute mit dem, was noch offen ist. Ein Tipp öffnet den Tag als eine Liste nach Kategorien – Punkte abhaken, Werte eintragen. „Weiter“ führt zum nächsten offenen Tag, danach zurück zum Abschluss. Für Tage, an denen das Eintragen nicht geklappt hat.",
                macBody: "„Woche abschließen“ (⇧⌘↩) → „Tage nachtragen“: jeder Tag der Woche bis heute mit dem, was noch offen ist. Ein Klick öffnet den Tag als eine Liste nach Kategorien – Punkte abhaken, Werte eintragen. „Weiter“ führt zum nächsten offenen Tag, danach zurück zum Abschluss. Für Tage, an denen das Eintragen nicht geklappt hat."
            ),
            TourStep(
                id: "week-handoff", since: 17, symbol: "arrow.up.forward.app", title: "Vom Abschluss zum neuen Plan",
                body: "Nach dem Wochenabschluss kopiert „Prompt kopieren und … öffnen“ den Planungs-Prompt und öffnet die gewählte Chat-App (Einstellungen → „Mein Tracking“); „Antwort einsetzen“ bringt die Antwort direkt in den Import. Im Tagesabschluss öffnet ein langer Druck auf einen Punkt „Notiz…“.",
                macBody: "Nach dem Wochenabschluss kopiert „Prompt kopieren und … öffnen“ den Planungs-Prompt und öffnet die gewählte Chat-App (Einstellungen → „Mein Tracking“); „Antwort einsetzen“ bringt die Antwort direkt in den Import. Im Tagesabschluss öffnet ein Rechtsklick auf einen Punkt „Notiz…“."
            ),
            TourStep(
                id: "ai-plan", since: 19, symbol: "sparkles", title: "Woche mit Thalia planen",
                body: "„Woche abschließen“ → „Mit Thalia planen“ (auch Woche → ⋯): Rückblick, Rückmeldung und kommende Woche in fünf kurzen Schritten – eine fertige Wochennotiz lässt sich einfügen. Thalia empfiehlt Modell und Tiefe, Claude schreibt den Plan, und er landet in der gewohnten Vorschau: Nichts ändert sich vor „Importieren“. Einmal einrichten unter Einstellungen → „KI (Claude)“ mit einem Schlüssel aus der Claude Console; Apple-Health-Werte gehen nur mit, wenn das dort eingeschaltet ist. Ziele → ⋯ → „Ziele prüfen lassen…“ gleicht ein Dokument mit den Zielen ab.",
                macBody: "„Woche abschließen“ (⇧⌘↩) → „Mit Thalia planen“ oder Ablage → „Woche mit Thalia planen…“: Rückblick, Rückmeldung und kommende Woche in fünf kurzen Schritten – eine fertige Wochennotiz lässt sich einfügen. Thalia empfiehlt Modell und Tiefe, Claude schreibt den Plan, und er landet in der gewohnten Vorschau: Nichts ändert sich vor „Importieren“. Einmal einrichten unter Einstellungen (⌘,) → „KI (Claude)“ mit einem Schlüssel aus der Claude Console. Ablage → „Ziele prüfen lassen…“ gleicht ein Dokument mit den Zielen ab."
            ),
            // Kv12 wave 2: the onboarding of an empty Thalia and the tracking profile (Einstellungen → „Mein Tracking“).
            TourStep(
                id: "tracking", since: 20, symbol: "slider.horizontal.3", title: "Eigene Ziele, eigenes Tracking",
                body: "Ein leeres Thalia bietet „Thalia einrichten“ an (Heute, Ziele, Einstellungen → Jahresziele): Ziele aus Vorschlägen wählen oder selbst anlegen und je Kategorie festlegen, was zählt – abhaken, so oft pro Woche, eine Menge, eine Grenze, eine Uhrzeit, Werte aus Apple Health, eine Liste oder ein Ergebnis fürs Zieljahr. Angelegt wird erst mit „Thalia einrichten“ in der Zusammenfassung. Einstellungen → „Mein Tracking“: welche Kategorien als Arbeit zählen, Power-Hours an oder aus und wie lang eine dauert, das Ziel für die Ausgaben, der Weg zur Planung und die Chat-App für den Prompt.",
                macBody: "Ein leeres Thalia bietet „Thalia einrichten“ an (Heute, Ziele, Einstellungen → Ziele): Ziele aus Vorschlägen wählen oder selbst anlegen und je Kategorie festlegen, was zählt – abhaken, so oft pro Woche, eine Menge, eine Grenze, eine Uhrzeit, Werte aus Apple Health, eine Liste oder ein Ergebnis fürs Zieljahr. Angelegt wird erst mit „Thalia einrichten“ in der Zusammenfassung. Einstellungen (⌘,) → Allgemein → „Mein Tracking“: welche Kategorien als Arbeit zählen, Power-Hours an oder aus und wie lang eine dauert, das Ziel für die Ausgaben, der Weg zur Planung und die Chat-App für den Prompt."
            ),
            // Kv12 wave 3: sharing goals and the week with other people („Teilen und Rechenschaft“); „Ansehen“ opens the
            // page on the practice store's canned shares (`TourShowcase`, nothing goes online).
            TourStep(
                id: "sharing", since: 21, symbol: "person.2", title: "Teilen und Rechenschaft",
                body: "Einstellungen → „Teilen und Rechenschaft“ → „Person einladen“: festlegen, was die andere Person sieht – alle Jahresziele oder einzelne, die Namen der Punkte, Messwerte, Power-Hours als Summe, Notizen. Reflexionen, Antworten und Werte aus Apple Health gehen nie mit. „Live in Thalia“ schickt einen Link oder zeigt einen QR-Code: Wer ihn in Thalia öffnet, sieht die laufende Woche und die 7 davor und kann eine Rückmeldung geben – sie steht dann im Schritt „Rückmeldung“ von „Woche mit Thalia planen“. Ohne Thalia auf der anderen Seite: „Wochenbericht per Nachricht“, beim Wochenabschluss als Text oder PDF. Alles ist verschlüsselt, „Teilen beenden“ löscht es wieder. Wer selbst eingeladen wurde, findet die Woche unter Heute → ⋯ → „Geteilt mit mir“.",
                macBody: "Ablage → „Teilen und Rechenschaft…“ (auch Einstellungen (⌘,) → Ziele) → „Person einladen“: festlegen, was die andere Person sieht – alle Jahresziele oder einzelne, die Namen der Punkte, Messwerte, Power-Hours als Summe, Notizen. Reflexionen, Antworten und Werte aus Apple Health gehen nie mit. „Live in Thalia“ schickt einen Link oder zeigt einen QR-Code: Wer ihn in Thalia öffnet, sieht die laufende Woche und die 7 davor und kann eine Rückmeldung geben – sie steht dann im Schritt „Rückmeldung“ von „Woche mit Thalia planen“. Ohne Thalia auf der anderen Seite: „Wochenbericht per Nachricht“, beim Wochenabschluss als Text oder PDF. Alles ist verschlüsselt, „Teilen beenden“ löscht es wieder. Wer selbst eingeladen wurde, findet die Woche in der Seitenleiste unter „Geteilt mit mir“."
            ),
            // Kv13: feedback from someone without Thalia – a questionnaire link out, the answer as a link back, optionally a share
            // of a goal's week grade.
            TourStep(
                id: "feedback-link", since: 22, symbol: "bubble.left.and.text.bubble.right", title: "Rückmeldung per Link",
                body: "Einstellungen → „Teilen und Rechenschaft“ → „Rückmeldung per Link“ → „Person hinzufügen“: Die andere Person braucht weder Thalia noch ein Konto und sieht nichts von der Woche – nur die Fragen aus „Rückmeldung“. „Link schicken“ öffnet das Teilen-Menü; im Browser tippt sie die Antworten an und schickt sie als Link zurück. Ein Tipp auf diesen Link → „In Thalia öffnen“: Thalia übernimmt die Antworten, zeigt „beantwortet“ oder „noch offen“ je Woche und unter „Antworten“, was geschrieben wurde. „Fragen und Wertung bearbeiten“ → „Zählt in die Wochennote“: Die Rückmeldung geht zu einem Anteil, etwa 50 %, in die Wochennote eines Ziels ein – auch wenn sie erst nach dem Wochenabschluss kommt.",
                macBody: "Ablage → „Teilen und Rechenschaft…“ → „Rückmeldung per Link“ → „Person hinzufügen“: Die andere Person braucht weder Thalia noch ein Konto und sieht nichts von der Woche – nur die Fragen aus „Rückmeldung“. „Link schicken“ öffnet das Teilen-Menü; im Browser klickt sie die Antworten an und schickt sie als Link zurück. Ein Klick auf diesen Link → „In Thalia öffnen“: Thalia übernimmt die Antworten, zeigt „beantwortet“ oder „noch offen“ je Woche und unter „Antworten“, was geschrieben wurde. „Fragen und Wertung bearbeiten“ → „Zählt in die Wochennote“: Die Rückmeldung geht zu einem Anteil, etwa 50 %, in die Wochennote eines Ziels ein – auch wenn sie erst nach dem Wochenabschluss kommt."
            ),
            // Kv13: the chat with Claude that proposes changes, and the analysis in Rückblick.
            TourStep(
                id: "ai-chat", since: 22, symbol: "sparkles.rectangle.stack", title: "Thalia fragen",
                body: "Heute → ⋯ oder Woche → ⋯ → „Thalia fragen…“: Fragen zu Zielen, Wochen und Wertungen stellen oder um eine Änderung bitten – etwa eine Kategorie anders beschreiben oder ein Ziel ergänzen. Ein Vorschlag erscheint als Karte; „Ansehen…“ öffnet die gewohnte Vorschau, und nichts ändert sich vor „Importieren“. Der Chat bleibt auf diesem Gerät, „Neuer Chat“ löscht ihn. Rückblick → „Thalia-Analyse“ → „Analyse erstellen“: eine kurze Zusammenfassung, drei Hinweise für die nächste Woche, dazu was gut lief, was gerutscht ist und Trends. Mit Einstellungen → „KI (Claude)“ → „Nach jedem Wochenabschluss automatisch“ entsteht sie nach jedem Abschluss im Hintergrund.",
                macBody: "Ablage → „Thalia fragen…“: Fragen zu Zielen, Wochen und Wertungen stellen oder um eine Änderung bitten – etwa eine Kategorie anders beschreiben oder ein Ziel ergänzen. Ein Vorschlag erscheint als Karte; „Ansehen…“ öffnet die gewohnte Vorschau, und nichts ändert sich vor „Importieren“. Der Chat bleibt auf diesem Mac, „Neuer Chat“ löscht ihn. Rückblick → „Thalia-Analyse“ → „Analyse erstellen“: eine kurze Zusammenfassung, drei Hinweise für die nächste Woche, dazu was gut lief, was gerutscht ist und Trends. Mit Einstellungen (⌘,) → „KI (Claude)“ → „Nach jedem Wochenabschluss automatisch“ entsteht sie nach jedem Abschluss im Hintergrund."
            ),
            // Kv13: step „Kommende Woche“ – „Bisher“ per goal and „Arbeitszeit und Projekte“.
            TourStep(
                id: "plan-coming", since: 22, symbol: "chart.pie", title: "Kommende Woche: Bisher und Arbeitszeit",
                body: "„Woche mit Thalia planen“ → Schritt „Kommende Woche“: Unter „Bisher“ steht je Ziel, was in der Vorwoche geplant war – Punkte mit ihren Tagen oder „3× pro Woche“, Messwerte mit Ziel und die letzten Änderungen. Bleibt es so, einfach weiter; ein Tipp auf einen Punkt übernimmt ihn in „Änderungen für diese Woche“. Im Ziel mit der Arbeit: „Arbeitszeit und Projekte planen“ – die verfügbare Arbeitszeit aus eingetragenen PH und Einheiten × Faktor (etwa 1 Einheit = 0,6 PH), die Einheiten und je Projekt Ergebnisse/Targets mit den zugewiesenen PH; „Verteilt“ zeigt, was noch frei ist. Alles wird von Woche zu Woche übernommen, „Namen und Einheiten…“ legt die eigenen Bezeichnungen fest.",
                macBody: "„Woche mit Thalia planen“ → Schritt „Kommende Woche“: Unter „Bisher“ steht je Ziel, was in der Vorwoche geplant war – Punkte mit ihren Tagen oder „3× pro Woche“, Messwerte mit Ziel und die letzten Änderungen. Bleibt es so, einfach weiter; ein Klick auf einen Punkt übernimmt ihn in „Änderungen für diese Woche“. Im Ziel mit der Arbeit: „Arbeitszeit und Projekte planen“ – die verfügbare Arbeitszeit aus eingetragenen PH und Einheiten × Faktor (etwa 1 Einheit = 0,6 PH), die Einheiten und je Projekt Ergebnisse/Targets mit den zugewiesenen PH; „Verteilt“ zeigt, was noch frei ist. Alles wird von Woche zu Woche übernommen, „Namen und Einheiten…“ legt die eigenen Bezeichnungen fest."
            ),
            // Kv14: „Testnotizen“ – comments with pictures while testing, exported for a chat with the developer.
            TourStep(
                id: "test-notes", since: 23, symbol: "ladybug", title: "Testnotizen",
                body: "Der kleine Knopf mit dem Marienkäfer schwebt über allem, auch über offenen Fenstern, und lässt sich an den Rand ziehen. Ein Tipp nimmt den Bildschirm auf und öffnet „Testnotiz“: aufschreiben, was auffällt, mit „Bild hinzufügen“ weitere Bilder anhängen, „Sichern“. Schütteln öffnet dieselbe Notiz; nach einem Bildschirmfoto fragt Thalia „Als Testnotiz sichern?“. Einstellungen → „Testnotizen“: „An Claude senden“ schickt Text und Bilder über ein privates GitHub-Repository in den Chat (einmal einrichten), „Für den Chat kopieren“ bringt alles als Text in den Chat, „Teilen…“ schickt Text und Bilder, „Als Datei sichern…“ legt eine ZIP-Datei an. Die Notizen bleiben auf diesem Gerät, bis sie verschickt werden – kein Abgleich, keine Sicherung, nie in Thalias KI-Aufträgen.",
                macBody: "Hilfe → „Testnotiz hinzufügen…“ (⌃⌘T) nimmt das vordere Fenster auf und öffnet „Testnotiz“ in einem eigenen Fenster – ein offenes Fenster bleibt, wie es ist: aufschreiben, was auffällt, mit „Bild hinzufügen…“ weitere Bilder anhängen, „Sichern“. Hilfe → „Testnotizen…“ (auch Einstellungen (⌘,) → Daten): „An Claude senden“ schickt Text und Bilder über ein privates GitHub-Repository in den Chat (einmal einrichten), „Für den Chat kopieren“ bringt alles als Text in den Chat, „Teilen…“ schickt Text und Bilder, „Als Datei sichern…“ legt eine ZIP-Datei an. Die Notizen bleiben auf diesem Mac, bis sie verschickt werden – kein Abgleich, keine Sicherung, nie in Thalias KI-Aufträgen."
            ),
            TourStep(
                id: "goal-bars", since: 17, symbol: "chart.bar.xaxis", title: "Vom Ziel zur Kategorie",
                body: "In der Woche springt ein Tipp auf einen Zielbalken zu seinen Kategorien; zugeklappte Kategorien bleiben zu. Ziele zeigt die Jahresziele als Kacheln – ⋯ oben bündelt Leseliste, Abschnitte und Überprüfung.",
                macBody: "In der Woche springt ein Klick auf einen Zielbalken zu seinen Kategorien; zugeklappte Kategorien bleiben zu."
            ),
            TourStep(
                id: "past-weeks", since: 8, symbol: "clock.arrow.circlepath", title: "Vergangene Wochen",
                body: "Woche → … → „Vergangene Woche nachtragen…“, drei Wege: „Vom Plan“ – Punkte einer geplanten Woche übernehmen, dann selbst abhaken und abschließen; „Mit ChatGPT“ (oder der gewählten Chat-App) – Prompt kopieren, Fotos, PDFs oder Tabellen auch vieler Wochen dazulegen, die CSV einfügen, Vorschau je Woche – die Wochen werden gleich abgeschlossen; oder „Nur Wertung“ für eine Zahl vom Papier. Abgeschlossene Wochen zählen im Rückblick und bei den Zielen.",
                macBody: "Ablage → „Vergangene Woche nachtragen…“, drei Wege: „Vom Plan“ – Punkte einer geplanten Woche übernehmen, dann selbst abhaken und abschließen; „Mit ChatGPT“ (oder der gewählten Chat-App) – Prompt kopieren, Fotos, PDFs oder Tabellen auch vieler Wochen dazulegen, die CSV einfügen, Vorschau je Woche – die Wochen werden gleich abgeschlossen; oder „Nur Wertung“ für eine Zahl vom Papier. Abgeschlossene Wochen zählen im Rückblick und bei den Zielen."
            ),
            TourStep(
                id: "archive", since: 9, symbol: "archivebox", title: "Archiv-Wochen",
                body: "Woche → … → „Vergangene Woche nachtragen…“ → der Weg mit der Chat-App („Mit ChatGPT“): Eine alte Woche darf nur den Wochenwert und Noten 0–10 der Kategorien und Jahresziele haben – ohne Punkte ist nichts offen oder verpasst. Die Woche zeigt dann die Karte „Archiv“: Die Wertung laut Unterlagen bleibt, wie sie war; „Nach heutigen Regeln“ rechnet aus den Kategoriennoten, ohne Krank- und Urlaubstage. Alte Bezeichnungen stehen unter „Ohne Zuordnung (Archiv)“. Für einen erneuten Import: „Archivdaten dieser Wochen ersetzen“ – Widerrufen holt alles zurück.",
                macBody: "Ablage → „Vergangene Woche nachtragen…“ → der Weg mit der Chat-App („Mit ChatGPT“): Eine alte Woche darf nur den Wochenwert und Noten 0–10 der Kategorien und Jahresziele haben – ohne Punkte ist nichts offen oder verpasst. Die Woche zeigt dann „Archiv“ (Noten Mo–So mit Ø (n), rechts beide Wertungen): Die Wertung laut Unterlagen bleibt, wie sie war; „Nach heutigen Regeln“ rechnet aus den Kategoriennoten, ohne Krank- und Urlaubstage. Alte Bezeichnungen stehen unter „Ohne Zuordnung (Archiv)“. Für einen erneuten Import: „Archivdaten dieser Wochen ersetzen“ – Widerrufen (⌘Z) holt alles zurück."
            ),
            TourStep(
                id: "review", since: 7, symbol: "flag", title: "Ziele über Monate",
                body: "Im Ziel-Detail zeigt der Verlauf 12 Wochen, ein Halbjahr oder das ganze Zieljahr – mit Messwerten und Ziellinie. Drei Wochen vor der Zielüberprüfung hilft „Zielüberprüfung vorbereiten“, samt aller geparkten Ideen."
            ),
            TourStep(
                id: "review-mean", since: 17, symbol: "chart.line.uptrend.xyaxis", title: "Rückblick mit Schnitt",
                body: "Rückblick zeigt oben den Schnitt seit Abschnittsbeginn – die gestrichelte Linie zeigt ihn im Diagramm."
            ),
            TourStep(
                id: "goal-results", since: 10, symbol: "trophy", title: "Ergebnisse und Wochen ab 8",
                body: "Ziele → ein Ziel → „Ergebnisse“: abhaken, +1 oder einen Wert eintragen – etwa „10 Bücher“ oder „Website online“. Die Zeile zeigt Stand, Ziel und „auf Kurs“ oder „im Rückstand“. Rückwirkend: zum Tag gehen, + → „Jahresziel eintragen“. Eine Kategorie mit einer Wochennote ab 8,00 ist gut dabei: Die Zielkarte zeigt „✓ ab 8“ und „Wochen ab 8“ der letzten zwölf Wochen, darunter die Messwerte, die im Ziel stecken.",
                macBody: "Ziele → ein Ziel → „Ergebnisse“: abhaken, +1 oder einen Wert eintragen – etwa „10 Bücher“ oder „Website online“. Die Zeile zeigt Stand, Ziel und „auf Kurs“ oder „im Rückstand“. Rückwirkend: zum Tag gehen, „Erfassen“ (⇧⌘N) → „Jahresziel eintragen“. Eine Kategorie mit einer Wochennote ab 8,00 ist gut dabei: Die Zielkarte zeigt „✓ ab 8“ und „Wochen ab 8“ der letzten zwölf Wochen, darunter die Messwerte, die im Ziel stecken."
            ),
            TourStep(
                id: "reading", since: 10, symbol: "books.vertical", title: "Leseliste",
                body: "Ziele → „Gerade dabei“ zeigt die laufenden Bücher; ein Tipp trägt den Stand ein – „bis Seite“ oder „+ Seiten“, auch für einen früheren Tag. Von dort und von der Zeile „Bücher 3 von 10“ geht es zur Leseliste: Läuft, Geplant, Fertig, Suche und „+ Buch“. Ist die letzte Seite erreicht, schlägt Thalia „fertig“ vor. Ein Messwert mit der Quelle „Leseliste“ zählt die Seiten von selbst – sie werden nur einmal eingetragen.",
                macBody: "Ziele → „Gerade dabei“ zeigt die laufenden Bücher; ein Klick trägt den Stand ein – „bis Seite“ oder „+ Seiten“, auch für einen früheren Tag. Von dort und von der Zeile „Bücher 3 von 10“ geht es zur Leseliste: Läuft, Geplant, Fertig, Suche und „+ Buch“. Ist die letzte Seite erreicht, schlägt Thalia „fertig“ vor. Ein Messwert mit der Quelle „Leseliste“ zählt die Seiten von selbst – sie werden nur einmal eingetragen."
            ),
            TourStep(
                id: "day-books", since: 17, symbol: "book", title: "Deine Bücher im Tag",
                body: "Unter einem Lese-Punkt und beim Messwert aus der Leseliste stehen die Bücher, die gerade laufen – mit Seite, Fortschritt und „+12“ für heute. Ein Tipp trägt die Seiten genau dieses Buchs ein; mehrere laufende Bücher stehen untereinander.",
                macBody: "Unter einem Lese-Punkt und beim Messwert aus der Leseliste stehen die Bücher, die gerade laufen – mit Seite, Fortschritt und „+12“ für heute. Ein Klick trägt die Seiten genau dieses Buchs ein; mehrere laufende Bücher stehen untereinander."
            ),
            TourStep(
                id: "segments", since: 10, symbol: "square.split.2x1", title: "Abschnitte",
                body: "Jahresziele neu festlegen, ohne das Bisherige zu verlieren: Ziele → ⋯ oben → „Neuen Abschnitt beginnen…“ (auch unter Einstellungen → Jahresziele und am Ende der Zielüberprüfung). Startwoche, Titel und Grund wählen, danach Ziele umbenennen und Ergebnisse aktualisieren. Die Karten zählen im aktuellen Abschnitt; ältere stehen unter „Frühere Abschnitte“, ihre Wochen bleiben so gewertet, wie sie waren.",
                macBody: "Jahresziele neu festlegen, ohne das Bisherige zu verlieren: Ziele → Jahreskarte → „Neuen Abschnitt beginnen…“ (auch unter Einstellungen → Jahresziele und am Ende der Zielüberprüfung). Startwoche, Titel und Grund wählen, danach Ziele umbenennen und Ergebnisse aktualisieren. Die Karten zählen im aktuellen Abschnitt; ältere stehen unter „Frühere Abschnitte“, ihre Wochen bleiben so gewertet, wie sie waren. Widerrufen (⌘Z) nimmt den ganzen Schritt zurück."
            ),
            TourStep(
                id: "range-pdf", since: 8, symbol: "doc.richtext", title: "PDF-Bericht",
                body: "Rückblick → „PDF-Bericht“ (oder Woche → … → „Mehrere Wochen als PDF…“): Zeitraum wählen – letzte 4, 8 oder 13 Wochen, Zieljahr bis heute oder von–bis – und den Umfang. Thalia baut den Bericht Seite für Seite: Deckblatt mit Ø und Trend je Ziel, eine Zeile je Woche, Power-Hours je Bereich, auf Wunsch jede Woche mit ihren Tabellen. Dann teilen.",
                macBody: "Ablage → „Zeitraum als PDF…“ (⌥⌘P) oder Rückblick → „PDF-Bericht“: Zeitraum und Umfang wählen. Thalia baut den Bericht Seite für Seite – Deckblatt mit Ø und Trend je Ziel, eine Zeile je Woche, Power-Hours je Bereich, Lesezeichen je Woche. Dann sichern (⌘S), drucken (⌘P) oder teilen."
            ),
            TourStep(
                id: "everywhere", since: 7, symbol: "applewatch", title: "Überall dabei",
                body: "Auf der Watch stehen Offenes und Zähler auf der ersten Seite, Werte stellst du mit der Krone ein; die Komplikation zeigt Ring, Offenes und PH. Im Widget hakst du offene Punkte direkt ab. Siri fragt bei Power-Hours nach dem Bereich, „Ausgabe in Thalia“ bucht Betrag und Wofür – auf Wunsch automatisch nach jeder Kartenzahlung.",
                macBody: "Oben in der Menüleiste zeigt Thalia den Tag und erfasst Power-Hours und Ausgaben, ohne das Fenster zu öffnen. Auf iPhone und Watch: Widgets zum Abhaken, Komplikation, Siri."
            ),
            TourStep(
                id: "mac-desk", since: 17, symbol: "macbook", title: "Am Mac schneller",
                body: "Am Mac stehen die Kategorien von heute in der Seitenleiste. In der Woche wählen die Pfeiltasten ein Feld, 1–4 bewerten, N öffnet die Notiz. Die Menüleiste hakt offene Punkte direkt ab, und die Einstellungen haben eigene Tabs.",
                macBody: "Die Kategorien von heute stehen in der Seitenleiste. Woche: Pfeiltasten wählen ein Feld, 1–4 bewerten, N öffnet die Notiz, ⌫ löscht die Bewertung, Esc beendet. Die Menüleiste hakt offene Punkte direkt ab. + in der Symbolleiste öffnet „Erfassen“, gedrückt halten zeigt alle Wege; „Zu heute“ springt zurück (⌘T). Einstellungen (⌘,) haben Tabs."
            ),
            TourStep(
                id: "quick-find", since: 17, symbol: "magnifyingglass", title: "Punkt finden",
                body: "Heute → ⋯ → „Suchen…“ findet Punkte, Kategorien und Seiten – ein Tipp springt hin. Die iPhone-Suche (Spotlight) kennt die Kategorien und Jahresziele: „Training“ tippen, Thalia öffnet sie.",
                macBody: "⌘K öffnet „Punkt finden…“: einen Teil des Namens tippen, ↑ ↓ wählen, Return springt zum Punkt – 1–4 bewerten ihn sofort. Spotlight (⌘ Leertaste) kennt die Kategorien und Jahresziele."
            ),
            TourStep(
                id: "handoff", since: 17, symbol: "laptopcomputer.and.iphone", title: "Am anderen Gerät weiter",
                body: "Was am Mac offen ist – ein Tag, eine Woche, eine Kategorie, ein Ziel –, öffnet das iPhone über Handoff an derselben Stelle: im App-Umschalter unten auf das Thalia-Banner tippen.",
                macBody: "Was am iPhone offen ist – ein Tag, eine Woche, eine Kategorie, ein Ziel –, öffnet der Mac über Handoff an derselben Stelle: das Thalia-Symbol mit dem Handoff-Zeichen im Dock anklicken."
            ),
            TourStep(
                id: "watch-next", since: 17, symbol: "applewatch", title: "Als Nächstes auf der Watch",
                body: "Auf der Watch zeigt „Als Nächstes“ alle offenen Punkte – ein Tipp hakt ab, Doppeltippen mit Daumen und Zeigefinger den obersten, „Widerrufen“ holt es zurück. + öffnet das Erfassen: Power-Hours mit einem Tipp wiederholen, Messwerte mit der Krone. In der Bewertung eines Punkts steht „Notiz“ zum Diktieren, abends „Tag abschließen“ direkt auf der ersten Seite."
            ),
            TourStep(
                id: "complications", since: 17, symbol: "watch.analog", title: "Komplikationen",
                body: "Fürs Zifferblatt gibt es neben dem Heute-Ring „Als Nächstes“, „Woche“ und „Power-Hours“ – ein Tipp öffnet auf der Watch genau diese Seite."
            ),
            TourStep(
                id: "siri-mark", since: 17, symbol: "mic", title: "Abhaken mit Siri",
                body: "„Hey Siri, in Thalia abhaken“ erledigt einen Punkt per Sprache, „Messwert in Thalia eintragen“ trägt einen Wert ein, „Wie läuft Thalia heute?“ sagt, was offen ist. × pausiert die Tour – Einstellungen → Hilfe → „Tour fortsetzen“.",
                macBody: "„In Thalia abhaken“ erledigt einen Punkt per Siri, „Messwert in Thalia eintragen“ trägt einen Wert ein. × pausiert die Tour – Einstellungen → Hilfe → „Tour fortsetzen“."
            ),
            TourStep(
                id: "widgets-gallery", since: 17, symbol: "square.grid.2x2", title: "Widgets",
                body: "Einstellungen → Widgets und Kontrollzentrum zeigt jedes Widget mit den eigenen Werten und wie es auf den Home-Bildschirm kommt. Das kleine zeigt den nächsten offenen Punkt mit ✓, „+“ am Zähler zählt einen Schritt dazu, und 10 Minuten lang steht „Rückgängig“ da. „Bereich“ zeigt eine Kategorie als Liste zum Abhaken, „Woche“ die Tage Mo–So – auch auf dem Sperrbildschirm. Neu im Kontrollzentrum: „Tag abschließen“.",
                macBody: "Auf dem iPhone: Einstellungen → Widgets und Kontrollzentrum zeigt jedes Widget mit den eigenen Werten und wie es auf den Home-Bildschirm kommt. Das kleine zeigt den nächsten offenen Punkt mit ✓, „+“ am Zähler zählt einen Schritt dazu, und 10 Minuten lang steht „Rückgängig“ da. „Bereich“ zeigt eine Kategorie als Liste zum Abhaken, „Woche“ die Tage Mo–So – auch auf dem Sperrbildschirm. Neu im Kontrollzentrum: „Tag abschließen“."
            ),
            TourStep(
                id: "paper", since: 17, symbol: "doc.plaintext", title: "Papier-Hintergrund",
                body: "Einstellungen → Darstellung → „Papier-Hintergrund“ legt einen warmen, ruhigen Grund hinter alle Listen. Mit „Kontrast erhöhen“ in den iPhone-Einstellungen werden Bewertungen und Zielfarben kräftiger.",
                macBody: "Einstellungen (⌘,) → Allgemein → „Papier-Hintergrund“ legt einen warmen, ruhigen Grund hinter alle Listen. Mit „Kontrast erhöhen“ in den Mac-Bedienungshilfen werden Bewertungen und Zielfarben kräftiger."
            ),
            TourStep(
                id: "buddy", since: 18, symbol: "star", title: "Thalia begleitet",
                body: "Thalia, der goldene Stern mit der Flagge, zeigt sich nur an Übergängen: bei einer leeren Woche, nach dem Abschließen eines Tages und in der Wochenreflexion – nie beim Erfassen. Einstellungen → Darstellung → Thalia: „Voll“, „Kompakt“ oder „Ruhig“ (ohne Figur, alle Funktionen bleiben).",
                macBody: "Thalia, der goldene Stern mit der Flagge, zeigt sich nur an Übergängen: bei einer leeren Woche, nach dem Abschließen eines Tages und in der Wochenreflexion – nie beim Erfassen. Einstellungen (⌘,) → Allgemein → Thalia: „Voll“, „Kompakt“ oder „Ruhig“ (ohne Figur, alle Funktionen bleiben)."
            ),
            TourStep(
                id: "connected-apps", since: 10, symbol: "arrow.left.arrow.right", title: "Verbundene Apps",
                body: "Einstellungen → „Verbundene Apps“: Theo, George, Nina, Finn oder Maria liefern Erledigtes und Werte auf demselben Gerät. Power-Hours stehen in Heute „aus Theo“ – „Übernehmen“ macht einen eigenen Eintrag daraus. Verknüpfte Punkte bekommen den Haken „⇄ George · Push“, solange kein eigener gesetzt ist; eigene Einträge gewinnen immer. Gruppen ohne Kategorie stehen unter „Ohne Zuordnung“. Werte aus anderen Apps erscheinen, sobald Thalia auf diesem Gerät geöffnet war. Werte aus Apple Health gehen nie in den Austausch.",
                macBody: "Einstellungen (⌘,) → „Verbundene Apps“: Theo, George, Nina, Finn oder Maria liefern Erledigtes und Werte auf demselben Mac. Power-Hours stehen in Heute „aus Theo“ – „Übernehmen“ macht einen eigenen Eintrag daraus. Verknüpfte Punkte bekommen den Haken „⇄ George · Push“, solange kein eigener gesetzt ist; eigene Einträge gewinnen immer. Gruppen ohne Kategorie stehen unter „Ohne Zuordnung“. Werte aus anderen Apps erscheinen, sobald Thalia auf diesem Gerät geöffnet war. Werte aus Apple Health gehen nie in den Austausch."
            ),
            TourStep(
                id: "app-values", since: 13, symbol: "arrow.triangle.2.circlepath", title: "Werte kommen aus deinen Apps",
                body: "Power-Hours kommen aus Theo, Ausgaben aus Finn – Thalia zeigt Finns Beträge je Tag und zählt sie für „Ausgaben“. Werte aus Nina, Maria und George landen von selbst am passenden Tag. Gruppen mit dem Namen einer Kategorie ordnet Thalia selbst zu („Zuordnung nach Namen“), und der Prompt nennt der Chat-App die Quellen – Messwerte werden verknüpft statt eingetippt. Einstellungen → „Verbundene Apps“: Power-Hours und Ausgaben je auf Automatisch, An oder Aus.",
                macBody: "Power-Hours kommen aus Theo, Ausgaben aus Finn – Thalia zeigt Finns Beträge je Tag und zählt sie für „Ausgaben“. Werte aus Nina, Maria und George landen von selbst am passenden Tag. Gruppen mit dem Namen einer Kategorie ordnet Thalia selbst zu („Zuordnung nach Namen“), und der Prompt nennt der Chat-App die Quellen – Messwerte werden verknüpft statt eingetippt. Einstellungen (⌘,) → „Verbundene Apps“: Power-Hours und Ausgaben je auf Automatisch, An oder Aus."
            ),
            TourStep(
                id: "app-day", since: 14, symbol: "square.stack.3d.up", title: "Aus den Apps",
                body: "Was die Apps an einem Tag geliefert haben, steht auf der letzten Seite von „Heute“ und in „Heute im Blick“ unter „Aus den Apps“: Theos Power-Hours und Aufgaben, Finns Ausgaben je Gruppe, Ninas Kalorien und Wasser, Georges Workouts, Marias Sitzungen. Ändern geht in der jeweiligen App – Thalia zeigt und zählt.",
                macBody: "Was die Apps an einem Tag geliefert haben, steht auf der Seite „Abschluss“ von „Heute“ und in der Spalte „Heute im Blick“ (⌘0) unter „Aus den Apps“: Theos Power-Hours und Aufgaben, Finns Ausgaben je Gruppe, Ninas Kalorien und Wasser, Georges Workouts, Marias Sitzungen. Ändern geht in der jeweiligen App – Thalia zeigt und zählt."
            ),
            TourStep(
                id: "backup", since: 11, symbol: "externaldrive", title: "Sicherung",
                body: "Einstellungen → Deine Daten zeigt, wann und auf welchem Gerät zuletzt gesichert wurde, und hat „Sicherung erstellen…“. iPhone und Mac legen außerdem jede Woche selbst eine Sicherung an (Einstellungen → Deine Daten → Sicherungen).",
                macBody: "Ablage → „Sicherung erstellen…“ legt eine Sicherung ab. Einstellungen (⌘,) → Deine Daten zeigt, wann und auf welchem Gerät zuletzt gesichert wurde. iPhone und Mac legen außerdem jede Woche selbst eine Sicherung an (Einstellungen → Deine Daten → Sicherungen)."
            ),
            TourStep(
                id: "rules-11", since: 11, symbol: "function", title: "Genauer gerechnet",
                body: "Eine verpasste Wochenquote zählt jetzt auch, wenn der letzte Tag leer bleibt. Zeitziele über Mitternacht stimmen. „10 Bücher“ zählt alle fertigen Bücher. Die letzten drei abgeschlossenen Wochen können sich dadurch einmal leicht ändern; eingefrorene bleiben."
            ),
        ] + shared
    )
    }

    // HEALTHSHARE: the tour step for sharing Health values with Mac and watch (TestFlight only, §1.4).
    static let healthShareStep = TourStep<ThaliaTourSnapshot>(
        id: "health-share", since: 11, symbol: "heart.text.square", title: "Health am Mac und auf der Watch",
        body: "Einstellungen → Apple Health → „Health-Werte mit Mac und Watch teilen“. Dann zählen Mac und Watch die übernommenen Health-Werte wie das iPhone. Nur in der TestFlight-Version.",
        macBody: "Ist am iPhone „Health-Werte mit Mac und Watch teilen“ an, zeigt und zählt der Mac Gewicht, Schlaf und Co. vom iPhone."
    )
}

/// v16 (TASKS-v16 §5): a day's numbers for the reminders' text, taken when Thalia plans them (it plans them again each
/// time it comes to the front or goes to the background, so the evening's count is the one of the last look).
public struct ReminderDayCount: Equatable, Sendable {
    /// Points due that day (items that must be marked).
    public var due: Int
    /// Of them still without a mark – 0 on a closed, sick or holiday day.
    public var open: Int

    public init(due: Int, open: Int) {
        self.due = due
        self.open = open
    }
}

/// v16 (TASKS-v16 §5): what the reminders say – with the open points when they are known, the old sentences without.
public enum ReminderText {
    /// "Tagesabschluss · noch 6 offen" / "Tagesabschluss · alles erfasst".
    public static func evening(_ count: ReminderDayCount?) -> (title: String, body: String) {
        guard let count, count.due > 0 else {
            return ("Tagesabschluss", "Belege prüfen, Fehlendes ergänzen, kurz reflektieren.")
        }
        if count.open > 0 {
            return ("Tagesabschluss · noch \(count.open) offen", "Fehlendes ergänzen, Belege prüfen, kurz reflektieren.")
        }
        return ("Tagesabschluss · alles erfasst", "Nur noch abschließen und kurz reflektieren.")
    }

    /// "Guten Morgen · heute 12 Punkte" and, if yesterday has some left, "Von gestern sind noch 3 offen – …".
    public static func morning(today: ReminderDayCount?, yesterday: ReminderDayCount?) -> (title: String, body: String) {
        let left: Int = yesterday?.open ?? 0
        guard let today, today.due > 0 else {
            if left > 0 { return ("Guten Morgen", "Von gestern \(left == 1 ? "ist" : "sind") noch \(left) offen – kurz nachtragen.") }
            return ("Guten Morgen", "Kurz in Thalia schauen: was heute ansteht – und ob gestern noch offen ist.")
        }
        let title: String = "Guten Morgen · heute \(today.due) \(today.due == 1 ? "Punkt" : "Punkte")"
        if left > 0 {
            return (title, "Von gestern \(left == 1 ? "ist" : "sind") noch \(left) offen – kurz nachtragen, dann in den Tag.")
        }
        return (title, "Gestern ist alles erfasst – kurz schauen, was heute ansteht.")
    }

    /// "Wochenabschluss · noch 14 offen" with the days that have something open – `days` are the week's days up to the
    /// reminder's day.
    public static func weekly(_ days: [ReminderDayCount]) -> (title: String, body: String) {
        let generic: (title: String, body: String) = ("Wochenabschluss", "Woche abschließen und die nächste planen – wiederholen statt steigern.")
        guard days.contains(where: { $0.due > 0 }) else { return generic }
        let open: Int = days.reduce(0) { $0 + $1.open }
        let openDays: Int = days.filter { $0.open > 0 }.count
        guard open > 0 else {
            return ("Wochenabschluss · alles erfasst", "Woche abschließen und die nächste planen – wiederholen statt steigern.")
        }
        let dayText: String = openDays == 1 ? "1 Tag" : "\(openDays) Tagen"
        return ("Wochenabschluss · noch \(open) offen", "An \(dayText) fehlt noch etwas – unter „Tage nachtragen“ ergänzen, dann abschließen.")
    }
}

/// The small snapshot widgets and the watch read from the shared App Group – never the full data.
public struct TodaySummary: Codable, Equatable, Sendable {
    public static let fileName = "today-v3.json"

    public struct MeasureLine: Codable, Equatable, Sendable {
        public var title: String
        public var value: String
        public var target: String
        /// true met · false missed · nil no target/value yet
        public var met: Bool?

        public init(title: String, value: String, target: String, met: Bool?) {
            self.title = title
            self.value = value
            self.target = target
            self.met = met
        }
    }

    public var day: String
    public var weekLabel: String
    /// Only set once the day is closed (the score is calculated when the day is done).
    public var dayScore: Double?
    public var weekScore: Double?
    /// Share of today's due items filled in (0…1).
    public var fill: Double
    public var powerHours: Double
    public var isClosed: Bool
    /// The first category that still has open items ("2.1 Mentale Routinen").
    public var nextCategory: String?
    public var measures: [MeasureLine]
    /// Annual goals 1–10: this week's score (nil = not complete yet).
    public var goalScores: [Double?]
    public var goalTitles: [String]
    public var updatedAt: Date

    /// A weekly target on the large widget (v5).
    public struct GoalLine: Codable, Equatable, Sendable {
        public var title: String
        public var value: Double
        public var target: Double
        public var unit: String
        public var categoryKey: String

        public init(title: String, value: Double, target: Double, unit: String, categoryKey: String) {
            self.title = title
            self.value = value
            self.target = target
            self.unit = unit
            self.categoryKey = categoryKey
        }

        public var fraction: Double { target > 0 ? min(1, value / target) : 0 }
    }

    /// The next open items of today ("1.1 Protein im Zielbereich"), at most five (v5).
    public var open: [String] = []
    public var openCount: Int = 0
    public var weekly: [GoalLine] = []
    public var powerHoursWeek: Double = 0
    /// Sum of the weekly power-hour targets, if the plan has any.
    public var powerHoursTarget: Double?
    /// Today's and the week's spending, if the plan has a € measurement.
    public var expensesToday: Double?
    public var expensesWeek: Double?

    // v7 – all optional, so snapshots of older app versions stay readable.
    /// The ISO day ("2026-11-16") this snapshot is about (R4).
    public var dayKey: String? = nil
    /// 0…1 element: the snapshot written ahead for tomorrow (R4).
    public var nextDay: [TodaySummary]? = nil
    /// Neutral "Neuer Tag" state: the app hasn't written today yet (R4).
    public var isNewDay: Bool? = nil
    /// Item keys ("2026-W47|1.1-03"), parallel to `open` (R87).
    public var openKeys: [String]? = nil
    /// Required items due today, for the optimistic fill after a tick in the widget (R87).
    public var dueCount: Int? = nil
    /// Day type and the plan's note for the day ("Besonderheit", R90).
    public var dayType: String? = nil
    public var dayNote: String? = nil
    /// false: no plan for this week (R5).
    public var hasPlan: Bool? = nil
    /// n×-per-week items still missing this week (R5).
    public var weeklyOpenCount: Int? = nil

    public init(day: String, weekLabel: String, dayScore: Double?, weekScore: Double?, fill: Double, powerHours: Double,
                isClosed: Bool, nextCategory: String?, measures: [MeasureLine], goalScores: [Double?], goalTitles: [String],
                updatedAt: Date) {
        self.day = day
        self.weekLabel = weekLabel
        self.dayScore = dayScore
        self.weekScore = weekScore
        self.fill = fill
        self.powerHours = powerHours
        self.isClosed = isClosed
        self.nextCategory = nextCategory
        self.measures = measures
        self.goalScores = goalScores
        self.goalTitles = goalTitles
        self.updatedAt = updatedAt
    }

    public static let placeholder = TodaySummary(
        day: "Mo, 2. Nov.", weekLabel: "KW45", dayScore: nil, weekScore: 7.1, fill: 0.62, powerHours: 3.5, isClosed: false,
        nextCategory: "2.1 Mentale Routinen",
        measures: [
            MeasureLine(title: "TEREA", value: "3 Stk.", target: "≤ 6", met: true),
            MeasureLine(title: "Seiten", value: "4 Seiten", target: "≥ 10", met: false),
        ],
        goalScores: [7.0, 8.1, 6.4, 7.8, 6.0, 7.5, 6.9, 8.4, 5.0, 8.8],
        goalTitles: Template.goals.map(\.title),
        updatedAt: Date(timeIntervalSince1970: 0)
    ).with {
        $0.open = ["2.1 Atemübung", "2.2 Ins Journal eingetragen", "4 Bildschirm aus um 22:30"]
        $0.openCount = 7
        $0.weekly = [
            GoalLine(title: "stammloop", value: 5, target: 8, unit: "PH", categoryKey: "3.2"),
            GoalLine(title: "Zweite Aufschläge", value: 60, target: 100, unit: "Stück", categoryKey: "1.2"),
        ]
        $0.powerHoursWeek = 14.5
        $0.powerHoursTarget = 28
        $0.expensesToday = 23.4
        $0.expensesWeek = 141
    }

    /// A copy with changes (keeps the long initialiser stable).
    public func with(_ change: (inout TodaySummary) -> Void) -> TodaySummary {
        var copy = self
        change(&copy)
        return copy
    }

    /// Same content ignoring the time, so widgets reload only when something changed.
    public func hasSameContent(as other: TodaySummary?) -> Bool {
        guard let other else { return false }
        return other.withoutTimes == withoutTimes
    }

    /// Audit v12: the times cleared – also in `nextDay`, whose fresh `Date()` made every publish reload all widgets.
    private var withoutTimes: TodaySummary {
        var copy = self
        copy.updatedAt = Date(timeIntervalSince1970: 0)
        copy.nextDay = nextDay?.map { next in
            var plain = next
            plain.updatedAt = Date(timeIntervalSince1970: 0)
            plain.nextDay = nil
            return plain
        }
        return copy
    }

    /// "62 %"
    public var fillText: String { "\(Int((fill * 100).rounded())) %" }
    /// "62 % ausgefüllt" / "abgeschlossen"
    public var statusText: String { isClosed ? "abgeschlossen" : "\(fillText) ausgefüllt" }

    /// The snapshot to show on `today` (R4): this one when it is about today, the one written ahead
    /// for tomorrow once that has come, a snapshot of an older app version (no `dayKey`) when it was
    /// written today – otherwise a neutral "Neuer Tag".
    public func resolved(for today: DayKey) -> TodaySummary {
        if let dayKey {
            if dayKey == today.string { return self }
            if let next = nextDay?.first, next.dayKey == today.string { return next }
            return newDay(today)
        }
        return DayKey(date: updatedAt) == today ? self : newDay(today)
    }

    /// Neutral state for a day the app hasn't written yet: nothing filled in, nothing open, no score.
    /// The week's figures stay while `today` is in the same week.
    public func newDay(_ today: DayKey) -> TodaySummary {
        let shownDay = dayKey.flatMap { DayKey($0) } ?? DayKey(date: updatedAt)
        let sameWeek = shownDay.week == today.week
        var copy = self
        copy.day = today.shortLabel
        copy.dayKey = today.string
        copy.dayScore = nil
        copy.fill = 0
        copy.powerHours = 0
        copy.isClosed = false
        copy.nextCategory = nil
        copy.measures = measures.map { MeasureLine(title: $0.title, value: "–", target: $0.target, met: nil) }
        copy.open = []
        copy.openKeys = []
        copy.openCount = 0
        copy.dueCount = 0
        copy.expensesToday = nil
        copy.dayType = nil
        copy.dayNote = nil
        copy.nextDay = nil
        copy.isNewDay = true
        if !sameWeek {
            copy.weekLabel = today.week.label
            copy.weekScore = nil
            copy.goalScores = goalScores.map { _ in nil }
            copy.weekly = weekly.map { GoalLine(title: $0.title, value: 0, target: $0.target, unit: $0.unit, categoryKey: $0.categoryKey) }
            copy.powerHoursWeek = 0
            copy.expensesWeek = nil
            copy.weeklyOpenCount = nil
            copy.hasPlan = nil
        }
        return copy
    }

    /// Optimistic state right after ✓ in the widget (R87): the row leaves the open list, one less is
    /// open and the fill moves up by one due item. Unknown keys change nothing.
    public func markingDone(itemKey: String) -> TodaySummary {
        guard var keys = openKeys, let index = keys.firstIndex(of: itemKey) else { return self }
        var copy = self
        keys.remove(at: index)
        copy.openKeys = keys
        if index < open.count { copy.open.remove(at: index) }
        copy.openCount = max(0, openCount - 1)
        if let due = dueCount, due > 0 {
            copy.fill = min(1, fill + 1 / Double(due))
        }
        return copy
    }
}

/// A tick from the widget (R87), queued in the App Group until the app applies it.
public struct WidgetMarkAction: Codable, Equatable, Sendable {
    /// "2026-W47|1.1-03"
    public var itemKey: String
    /// "2026-11-16"
    public var dayKey: String
    public var createdAt: Date

    public init(itemKey: String, dayKey: String, createdAt: Date = Date()) {
        self.itemKey = itemKey
        self.dayKey = dayKey
        self.createdAt = createdAt
    }

    /// "2026-W47"
    public var weekKey: String {
        guard let bar = itemKey.firstIndex(of: "|") else { return "" }
        return String(itemKey[..<bar])
    }

    /// "1.1-03"
    public var itemCode: String {
        guard let bar = itemKey.firstIndex(of: "|") else { return itemKey }
        return String(itemKey[itemKey.index(after: bar)...])
    }
}

/// Reminders (local notifications): a prompt start in the morning, the evening review and the
/// Sunday weekly review.
public struct ReminderSettings: Codable, Equatable, Sendable {
    public var morning: Bool = true
    public var morningMinutes: Int = 8 * 60 + 15
    public var morningDays: Int = DayMask.workdays.rawValue
    public var evening: Bool = true
    public var eveningMinutes: Int = 21 * 60 + 45
    public var weekly: Bool = true
    public var weeklyDay: Int = Weekday.sunday.rawValue
    public var weeklyMinutes: Int = 17 * 60

    public init() {}

    enum CodingKeys: String, CodingKey {
        case morning, morningMinutes, morningDays, evening, eveningMinutes, weekly, weeklyDay, weeklyMinutes
    }

    /// Every field optional, so settings stored by older versions stay readable.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = ReminderSettings()
        morning = try container.decodeIfPresent(Bool.self, forKey: .morning) ?? defaults.morning
        morningMinutes = try container.decodeIfPresent(Int.self, forKey: .morningMinutes) ?? defaults.morningMinutes
        morningDays = try container.decodeIfPresent(Int.self, forKey: .morningDays) ?? defaults.morningDays
        evening = try container.decodeIfPresent(Bool.self, forKey: .evening) ?? defaults.evening
        eveningMinutes = try container.decodeIfPresent(Int.self, forKey: .eveningMinutes) ?? defaults.eveningMinutes
        weekly = try container.decodeIfPresent(Bool.self, forKey: .weekly) ?? defaults.weekly
        weeklyDay = try container.decodeIfPresent(Int.self, forKey: .weeklyDay) ?? defaults.weeklyDay
        weeklyMinutes = try container.decodeIfPresent(Int.self, forKey: .weeklyMinutes) ?? defaults.weeklyMinutes
    }

    public static let storageKey = "thalia.reminders"

    /// The Mac starts with every reminder off (R80).
    public static let macDefault: ReminderSettings = {
        var settings = ReminderSettings()
        settings.morning = false
        settings.evening = false
        settings.weekly = false
        return settings
    }()

    /// Notification action "In 30 Min." and the category that carries it (R80).
    public static let snoozeActionID = "thalia.snooze"
    public static let eveningCategoryID = "thalia.evening"
    public static let snoozeMinutes = 30

    /// "thalia.evening.2026-11-16"
    public static func eveningID(_ day: DayKey) -> String { "thalia.evening.\(day.string)" }

    /// A one-off notification on a given day (the evening reminder, R80).
    public struct DatedRequest: Equatable, Sendable {
        public let id: String
        public let day: DayKey
        public let hour: Int
        public let minute: Int
        public let title: String
        public let body: String
        /// "close-day:2026-11-16"
        public let destination: String
    }

    /// The evening reminder as one notification per day from `start` for `count` days, closed days
    /// left out; empty when the evening reminder is off (R80). v16: with `counts`, the title says how much of the day is
    /// still open ("Tagesabschluss · noch 6 offen").
    public func eveningRequests(from start: DayKey, count: Int = 7, isClosed: (DayKey) -> Bool,
                                counts: [DayKey: ReminderDayCount] = [:]) -> [DatedRequest] {
        guard evening, count > 0 else { return [] }
        return (0..<count).map { start.adding(days: $0) }.filter { !isClosed($0) }.map { day in
            let text = ReminderText.evening(counts[day])
            return DatedRequest(id: ReminderSettings.eveningID(day), day: day, hour: eveningMinutes / 60, minute: eveningMinutes % 60,
                                title: text.title, body: text.body, destination: "close-day:\(day.string)")
        }
    }

    public struct Request: Equatable, Sendable {
        public let id: String
        /// Apple's weekday (Sunday = 1); nil = every day.
        public let gregorianWeekday: Int?
        public let hour: Int
        public let minute: Int
        public let title: String
        public let body: String
        /// Where tapping it leads ("today", "close-day", "week").
        public let destination: String
    }

    /// The repeating notifications to schedule – none since v11 (P4.17): the mornings and the weekly review
    /// are planned per day like the evening (`morningRequests`, `weeklyRequests`), so a sick day gets no
    /// morning and a closed week no "Wochenabschluss". Like the evenings they end after about 7 days
    /// without opening Thalia. Kept for callers of older code.
    public func requests() -> [Request] { [] }

    /// "thalia.morning.2026-11-16"
    public static func morningID(_ day: DayKey) -> String { "thalia.morning.\(day.string)" }

    /// "thalia.weekly.2026-W47" – the reminder of the week it is about (removed when that week is closed).
    public static func weeklyID(_ week: WeekKey) -> String { "thalia.weekly.\(week.string)" }

    /// The morning reminder as one notification per day from `start` for `count` days (v11 P4.17): only on
    /// `morningDays`, days `isSkipped` (sick and holiday days) left out; empty when it is off.
    /// v16: with `counts`, it says how much is due today and what of yesterday is still open.
    public func morningRequests(from start: DayKey, count: Int = 7, isSkipped: (DayKey) -> Bool,
                                counts: [DayKey: ReminderDayCount] = [:]) -> [DatedRequest] {
        guard morning, count > 0 else { return [] }
        let mask = DayMask(rawValue: morningDays)
        return (0..<count).map { start.adding(days: $0) }.filter { mask.contains($0.weekday) && !isSkipped($0) }.map { day in
            let text = ReminderText.morning(today: counts[day], yesterday: counts[day.adding(days: -1)])
            return DatedRequest(id: ReminderSettings.morningID(day), day: day, hour: morningMinutes / 60, minute: morningMinutes % 60,
                                title: text.title, body: text.body, destination: "today")
        }
    }

    /// The weekly reminder on each `weeklyDay` from `start` for `count` days (v11 P4.17). It is about the
    /// reminder day's week on Friday to Sunday, else the week before. Left out when that week is closed and
    /// the next one has a plan; closed without a next plan → "Nächste Woche planen" (opens the import);
    /// otherwise "Wochenabschluss" for that week (`close-week:<week>`). Empty when it is off.
    /// v16: with `counts`, "Wochenabschluss" says how much of the week (up to the reminder's day) is still open.
    public func weeklyRequests(from start: DayKey, count: Int = 7, isClosed: (WeekKey) -> Bool,
                               hasPlan: (WeekKey) -> Bool, counts: [DayKey: ReminderDayCount] = [:]) -> [DatedRequest] {
        guard weekly, count > 0, let weekday = Weekday(rawValue: weeklyDay) else { return [] }
        var result: [DatedRequest] = []
        for day in (0..<count).map({ start.adding(days: $0) }) where day.weekday == weekday {
            let week = day.weekday >= .friday ? day.week : day.week.adding(weeks: -1)
            let next = week.adding(weeks: 1)
            let hour = weeklyMinutes / 60
            let minute = weeklyMinutes % 60
            if isClosed(week) {
                guard !hasPlan(next) else { continue }
                result.append(DatedRequest(id: ReminderSettings.weeklyID(week), day: day, hour: hour, minute: minute,
                                           title: "Nächste Woche planen", body: "Planungs-Prompt kopieren und den Plan importieren.",
                                           destination: "import"))
            } else {
                let text = ReminderText.weekly(week.days.filter { $0 <= day }.compactMap { counts[$0] })
                result.append(DatedRequest(id: ReminderSettings.weeklyID(week), day: day, hour: hour, minute: minute,
                                           title: text.title, body: text.body, destination: "close-week:\(week.string)"))
            }
        }
        return result
    }
}
