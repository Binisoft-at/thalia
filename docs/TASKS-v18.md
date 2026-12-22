# Thalia v18 – große Verbesserungsrunde und Korrekturen v11 (Version 1.17.0, Tour-Version 17)

Anlass (21./22. Dez. 2026): „Mach weiter mit der nächsten Verbesserungsrunde … Design, Performance, Apple-System,
Apple Watch, Widgets, Mac, Verbindungen – alles benutzerfreundlicher.“ Dazu „Thalia Kv11“: Notizen per langem Druck,
Finn-Daten, Buchdaten bei den Dailies.

Vorgehen: acht Fach-Durchsichten (Design, Barrierefreiheit, Performance, Apple-System, Watch, Widgets, Mac,
Verbindungen) → 24 Arbeitspakete in vier Wellen, jedes Paket mit eigener Prüfung. `Shared/Models.swift` unverändert,
kein neues CloudKit-Feld, kein neues Ziel und keine neue Berechtigung. CSV weiter 15 Spalten.

## Kv11 – Korrekturen

1. **Notiz mit langem Druck** (Mac: Rechtsklick) auf Punkt, Messwert, Wochenziel, Kategorie, Ziel, Buch, in der Woche
   (Zelle, Menü, Tabelle mit Taste N), in „Heute im Blick“, in der Mac-Seitenleiste und im Tagesabschluss.
   „Notiz…“ öffnet nur ein Textfeld. Die Notiz eines Punkts steht bei ihm an diesem Tag; alles andere wird eine
   Tagesnotiz „Titel: …“. Watch: Punkt antippen → „Notiz“ (diktieren). Code: `App/Sources/QuickNote.swift`,
   `AppSheet.quickNote`.
2. **Finn → Thalia:** Thalia liest alles, was Finn schreibt. Lücken liegen in Finn: Importe ohne Person, Buchungen
   ohne Kategorie, zusammengeführte Buchungen verlieren „eingetragen“, kein Schreiben im Hintergrund, leere Dateien.
   Auftrag für Finn: [CONNECTED_APPS.md](CONNECTED_APPS.md) „Neu mit Thalia 1.17.0: Finn liefert alle Ausgaben“.
   Thalia-Seite: Bei mehreren Ausgaben-Messwerten bekommt der für den ganzen Tag („Ausgaben“, „Ausgaben gesamt“)
   Finns Summe (`SpendingFeed.isTotal`); neue Kennzahl `budget_left` („Budget übrig“).
3. **Bücher bei den Dailies:** Unter Lese-Punkten (verknüpft oder mit „lesen/Buch“ im Titel) und unter Messwerten aus
   der Leseliste stehen alle laufenden Bücher – Seite, Fortschritt, „+12“ für den Tag. Ein Tipp trägt die Seiten
   genau dieses Buchs ein; das Menü bietet „Seiten · <Buch>…“. Code: `ListMath.dayBooks`, `DayBookLines`.

## Welle 1 – Grundlagen

- **Farben und Schrift:** `Color.textSecondary/.textTertiary` statt blassem `.secondary` in Kopf- und Fußzeilen,
  Mac-Bildunterschriften 11 pt, `withMotion` respektiert „Bewegung reduzieren“, Hover auf dem Mac.
- **Blätter schützen Eingaben:** „Abbrechen“ fragt „Eingabe verwerfen?“, wenn etwas getippt ist; ⌘S sichert; die
  Tastatur lässt sich wegziehen; Abschlüsse heißen auf dem Mac „Später“. Toasts werden vorgelesen.
- **Woche:** eine Kopfkarte, Tipp auf einen Zielbalken springt zu den Kategorien, Zuklappen bleibt gemerkt.
- **Heute:** eine Zielzeile pro Wochenziel, ruhige Bewertungsknöpfe, 44-pt-Tippflächen, „Wie zuletzt“ bei Messwerten.
- **Erfassen respektiert Theo und Finn** (Siri, ⌘N, Links): kommen Power-Hours aus Theo oder Ausgaben aus Finn,
  öffnet Thalia Fokus bzw. Ausgaben statt doppelt zu buchen.
- **Einstellungen → Widgets und Kontrollzentrum:** jedes Widget mit den eigenen Werten und Anleitung.

## Welle 2 – Heute, Ziele, Rückblick, Watch, Siri, Leistung

- **Heute:** erfasste Punkte falten sich zu einer Zeile (Tipp auf die Bewertung öffnet sie wieder), VoiceOver-Aktionen
  und Rotor für Bewertungen, eine Woche ohne Plan erklärt sich („Wochenplan importieren“, „Wie KW52 wiederholen“).
- **Ziele:** Jahresziele als Kacheln, ein ⋯ oben (Leseliste, Abschnitte, Überprüfung).
- **Rückblick:** Kopfkarte mit Schnitt seit Abschnittsbeginn, gestrichelte Linie im Diagramm.
- **Watch:** Startseite mit großem Ring, „Als Nächstes“ mit allen offenen Punkten (Tipp hakt ab, Wischen bewertet,
  „Widerrufen“), Doppeltippen, ruhige Always-on-Ansicht.
- **Siri:** „In Thalia abhaken“, „Messwert in Thalia eintragen“, „Wie läuft Thalia heute?“. Die Tour lässt sich
  pausieren (×) und unter Einstellungen → Hilfe → „Tour fortsetzen“ weitermachen.
- **Widgets:** v13-Look, das kleine Widget zeigt den nächsten offenen Punkt mit ✓.
- **Leistung:** gemeinsamer Wochen-Zwischenspeicher (`WeekContextCache`, abschaltbar mit `perf.cacheOff`), Indizes,
  Messpunkte (`PerfProbe`), weniger Arbeit nach jedem Abgleich (höchstens alle 10 Minuten).

## Welle 3 – Mac, Woche, Abschlüsse, Erfassen, Watch-Erfassen

- **Mac:** die Kategorien von heute stehen in der Seitenleiste, die Seite nutzt die ganze Breite; „Zu heute“ (⌘T);
  + öffnet „Erfassen“, gedrückt halten zeigt alle Wege. Einstellungen als Fenster mit Tabs (Allgemein, Erinnerungen,
  Ziele, Apps, Daten, Hilfe). Menüs Ablage → Drucken, Darstellung, Hilfe → Tastaturkürzel. Die Menüleiste hakt offene
  Punkte direkt ab. Ein Tipp auf die Sync-Zeile öffnet „Daten“.
- **Woche mit Tastatur** (Mac, iPad mit Tastatur): Pfeiltasten wählen ein Feld, 1–4 bewerten, N Notiz, ⌫ löscht,
  Esc beendet. Zellen zeichnen sich nur neu, wenn sich ihr Wert ändert.
- **Abschlüsse:** Schrittleiste, erreichte Messwerte gefaltet, nach dem Wochenabschluss „Prompt kopieren und ChatGPT
  öffnen“ und „Antwort einsetzen“.
- **Erfassen:** oben „Jetzt dran“ (abends Tagesabschluss, morgens offener Vortag, sonst nächster Punkt oder fehlender
  Messwert); Editoren scrollen zum Fehlenden; „Tage nachtragen“ zeigt zuerst nur Offenes.
- **Watch:** + öffnet Erfassen (Power-Hours wiederholen, Werte mit der Krone), Wochenseite, abends „Tag abschließen“.

## Welle 4 – Apple-System, Widgets, Komplikationen, Feinschliff

- **Links:** `thalia://today`, `day/<Tag>`, `week/<KW>`, `goal/<n>`, `close-day`, `close-week`, `capture/<Art>`,
  `focus`, `glance`, `settings/<Seite>` (`ThaliaRoute`); alte Namen funktionieren weiter.
- **Erinnerungen mit Knöpfen:** „Tag abschließen“, „Gestern nachtragen“, „Woche abschließen“; pro Tag und Woche
  gruppiert.
- **Hintergrund (iPhone):** Thalia liest Serena, Finn und Theo etwa stündlich im Hintergrund (iOS entscheidet) und
  aktualisiert Widgets und Erinnerungen. Einstellungen → Erfassen → Verbundene Apps zeigt „Im Hintergrund
  nachgesehen: …“. Voraussetzung: iPhone-Einstellungen → Allgemein → Hintergrundaktualisierung an.
- **Langer Druck auf +** unten: Power-Hours, Ausgabe, Messwert, Notiz.
- **Widgets:** Woche mit Tagesleiste Mo–So, Woche auf dem Sperrbildschirm, Smart-Stack-Relevanz, „Tag abschließen“
  im Kontrollzentrum.
- **Watch-Komplikationen:** Als Nächstes, Woche, Power-Hours; ein Tipp öffnet die passende Seite.
- **Feinschliff:** „und“ statt „&“ in allen Texten, echte Knöpfe statt Tippflächen, Diagramme mit Beschriftung für
  VoiceOver, kräftigere Farben bei „Kontrast erhöhen“, „Papier-Hintergrund“ unter Darstellung.

## Welle 5 – Suchen, Spotlight, Tempo

- **Punkt finden:** Mac ⌘K (Gehe zu → „Punkt finden…“), iPhone/iPad Heute → ⋯ → „Suchen…“. Teil des Namens tippen,
  ↑ ↓ wählen, Return springt zum Punkt auf seiner Seite und wählt ihn aus (1–4 bewerten sofort); Kategorien und Seiten
  auch.
- **Spotlight:** Kategorien und Jahresziele erscheinen in der iPhone-Suche und in Spotlight am Mac; ein Tipp öffnet
  sie. In Kurzbefehle: „Kategorie öffnen“, „Jahresziel öffnen“. Nie Beispiel- oder Übungsdaten.
- **Tempo:** was Theo und Finn liefern, wird pro Woche einmal ausgewertet statt pro Zeile.

## Welle 6 – Widgets zum Antippen, Erfassen ohne Fensterwechsel

- **Widget „+“:** am ersten Zähler (groß; mittel, wenn Platz ist) zählt „+“ einen Schritt dazu, z. B. Wasser +0,25 l.
- **Widget „Rückgängig“:** nach ✓ oder „+“ im Widget steht 10 Minuten lang „… · Rückgängig“; das nimmt nur zurück,
  was das Widget getan hat.
- **Erfassen:** Notiz, Power-Hours, Messwert, Lesen und Jahresziel öffnen sich im selben Fenster (iPhone mit
  Zoom), „Zurück“ führt wieder zu „Erfassen“.

## Welle 7 – Handoff, Widget „Bereich“

- **Handoff:** was auf einem Gerät offen ist (heute, ein Tag, eine Woche, eine Kategorie eines Tages, ein Ziel,
  Rückblick), öffnet das andere an derselben Stelle – iPhone im App-Umschalter unten, Mac im Dock. Nie Tour, Übung oder
  Beispieldaten. Links dazu: `thalia://category/<Kategorie>[/<Tag>]`, `thalia://review`.
- **Widget „Bereich“** (klein, mittel): eine Kategorie von heute mit Ring und offenen Punkten zum Abhaken; welche,
  wird mit lange drücken → „Widget bearbeiten“ gewählt, sonst die erste mit Offenem. „Rückgängig“ im Heute-Widget nennt
  auch dort abgehakte Punkte.
- **iPhone:** der Tagesabschluss heißt oben „Abschluss“ (der lange Titel wurde abgeschnitten).

## Nach dem ersten CI-Lauf von 1.17.0

- **Watch:** die App beendete sich, sobald die Heute-Seite stehen blieb. Ursache war das „+“ oben rechts (CI-Lauf 81:
  nur diese Variante stürzte ab). Es steht jetzt unten links, „Als Nächstes“ unten rechts.
- **Mac-Seitenleiste:** war nur 140 pt breit, die grauen Zeilen lagen über den Kategorien. Jetzt mindestens 220 pt,
  die Zeilen stehen unter der Liste.

## Tour 17

17 neue Schritte („Neu in Thalia“ nach 1.16): Erfasstes faltet sich, Notiz mit langem Druck, Wie zuletzt, Jetzt dran,
Erinnerungen mit Knöpfen, Vom Abschluss zum neuen Plan, Vom Ziel zur Kategorie, Rückblick mit Schnitt, Deine Bücher
im Tag, Am Mac schneller, Punkt finden, Am anderen Gerät weiter, Als Nächstes auf der Watch, Komplikationen, Abhaken mit Siri, Widgets (mit „+“,
„Rückgängig“ und „Bereich“), Papier-Hintergrund.
Tests: `Kv11Tests.swift` (`TourSeventeenTests`).

## Bildschirmfotos (CI)

iPhone: `widgets`, `widgets-more`, `widgets-category`, `no-plan` neu. Mac: `today-glance`, `week-summary`, `week-cursor`, `menubar`,
`settings-window`, `perf`, `quick-find`. Watch: `today`, `next`, `category`, `today-aod`, `week`, `capture`, `power-hours`,
`power-hours-amount`, `value-editor`, `close-day` und die Komplikationen.
