# Thalia – Stand (zum Wiedereinstieg nach Kontext-Kompaktierung)

Letzte Aktualisierung: 2026-12-29 · Arbeitsliste: [TASKS-v20.md](TASKS-v20.md) (davor [TASKS-v19.md](TASKS-v19.md), [TASKS-v18.md](TASKS-v18.md), [TASKS-v17.md](TASKS-v17.md)) · Teilen: [SHARING.md](SHARING.md) · Gestaltung v13: [DESIGN-v13.md](DESIGN-v13.md) (davor [TASKS-v11.md](TASKS-v11.md)) · Verbundene Apps: [CONNECTED_APPS.md](CONNECTED_APPS.md) · Sync: [SYNC.md](SYNC.md) · Durchsicht v7: [REVIEW-v7.md](REVIEW-v7.md) · Bini-Testliste: [TESTING.md](TESTING.md)

## Stand Kv14 (Version 1.22.0, Tour-Version 23)

- Auftrag (2026-12-29): Rückmeldungen sollen automatisch ankommen („ja automatisch am besten“); ein immer erreichbarer
  Knopf für Testkommentare mit Screenshots, gesammelt in einer Liste, auf Knopfdruck exportiert (Datei oder Text für den
  Chat – direkt in den Chat schicken kann die App nicht).
- Automatisch empfangen (`1145292`, `e22fc83`): `FeedbackLink.CloudDelivery` (`c=<Token>&e=p|d` im Fragebogen-Link),
  `FeedbackLink.cloudWeeks` (laufende + 3 Wochen), `SettingKeys.shareWebToken` (`share.web.token`, Sharing-Präfix: nie in
  Backups/Prompts); `ShareService.webToken`/`setWebToken`/`cloudDelivery`/`automaticLinkShares`, `fetchFeedback` holt
  `fb-<Woche>` auch für Link-Freigaben; `FeedbackAutomaticSheet` (Demo `feedback-auto`); `docs/r` lädt CloudKit JS nur mit
  Token, Apple-Anmeldung, speichert `CD_AppSetting` (Name per SHA-256 wie `ShareRecordNaming`, im Browser gegen Python
  geprüft, Ablauf mit nachgebautem CloudKit in Chromium geprüft). Offen: der Token des Besitzers (Schritte in SHARING.md);
  echter Test mit iCloud erst danach.
- Testnotizen (`9b6135e`, `c1c271c`): Core `TestNotes.swift` (Suite „Kv14 test notes“), App `App/Sources/TestNotes/`
  (Store in Application Support/Testnotizen, Knopf im eigenen Durchreich-Fenster, Schütteln, Screenshot-Hinweis, Mac-Menü
  ⌃⌘T, Liste mit Kopieren/Teilen/ZIP), Einstellungen → „Testen“, Tour-Schritt `test-notes` (since 23, 57 Karten).
  Demos `test-notes`, `test-note`. Schütteln zum Widerrufen ist aus, solange „Schütteln öffnet Testnotiz“ an ist.
- „An Claude senden“ (Auftrag: „make it so the feedback can be sent to you by press of a button“; `2610bfb`, `dc2a4fb`):
  nach der Absprache aller Binisoft-Apps („binisoft-test-notes v1“) ein gemeinsames privates Repository, je App Branch
  `inbox-<app>` und Entwurfs-Pull-Request „<App>: Testnotizen“, dem die Chat-Sitzung der App folgt. Core
  `TestNoteGitHub.swift` (Suite „Kv14 test notes to GitHub“), App `TestNoteGitHubSender.swift` (ein Commit je Sendung
  über Blobs/Tree/Commit/Ref, nie erzwungen; `thalia/<Zeit>/notes.md`, Bilder, `log.txt`; Kommentar mit Kennzeile,
  „@“ entschärft; Schlüsselbund-Eintrag `at.binisoft.test-notes`/`github` mit JSON, in der gemeinsamen Gruppe) und
  `TestNoteGitHubSetupSheet` (Demo `test-notes-github`). Öffentliche Repositories werden abgelehnt. Offen: Repository
  und Token des Besitzers, danach folgt die Sitzung dem Pull Request „Thalia: Testnotizen“.
- Postfach: `Binisoft-at/test-notes#6` (Entwurf von `inbox-thalia`), diese Sitzung folgt ihm.
- Release-Compiler: Swift 6.3 (Xcode 26.6) stürzte beim Archivieren im SIL-Verifier ab, bei `withMotion { … }` ohne
  genannte Animation (nur in den Testnotizen so geschrieben). Jetzt überall `withMotion(Motion.tap)`, die Aktionen
  als eigene Methoden (`4b69903`, `cded650`, `2fa9792`). Debug-CI fängt so etwas nicht – erst der TestFlight-Lauf.
- TestFlight: Build 74 und 75 scheiterten (Compiler, oft kein freier macOS-Runner bei GitHub); **Build 76**
  hochgeladen – iOS aus `cded650`, macOS aus `2fa9792`.
- Lokale Prüfung: 917 Tests in 181 Suiten grün; CI 119 (`c6d9c3a`, mit Screenshots) und `2fa9792` grün.

## Stand Kv13 (Version 1.21.0, Tour-Version 22)

- Auftrag (2026-12-27): Rückmeldung per Link mit schöner Seite, immer dieselben Fragen, „beantwortet“ verfolgen, zählt zu
  50 % in die Wochennote eines Ziels (auch verspätet), Überblick in der App; KI-Chat, der Felder und Ziele ändern kann;
  laufende Analyse mit Zusammenfassungen und Hinweisen.
- Rückmeldung per Link (`bdc8632`, `020d98f`): Core `Sharing/FeedbackLink.swift` (Links, `findAnswer`, `suggestedWeek`,
  `accepts` – laufende und 12 Wochen davor), Freigabe-Art `feedback` mit `ShareScope.none`; App `FeedbackLinkViews.swift`
  (Karte, Zeile, Antworten, Person), `ShareService.importAnswer`, `AppModel.openFeedbackAnswer`, Zeilen im
  Wochenabschluss; Seiten `docs/r` und `docs/a` (WebCrypto AES-GCM, Entwurf im localStorage). GitHub Pages muss der
  Eigentümer einschalten (die API lehnte `repos/.../pages` ab).
- Wertung (`bdc8632`): `PlanSurvey.scoreGoalKey/scoreShare`, `FeedbackScore`, `GoalRating`, `Scorer` mischt je Ziel,
  `TrackerStore.scoredWeek(settingKey:)` rechnet abgeschlossene Wochen bei späten Antworten neu; Zeile „Rückmeldung 8/10 ·
  zählt 50 %“ in Woche und Zielen.
- „Thalia fragen“ und „Thalia-Analyse“ (`09eb97e`, Agent): `ThaliaChat`, `ThaliaAnalysis`, `AIChat.swift`,
  `AIAnalysis.swift`, `AITaskChoice.swift`, `AIDeviceFile.swift`; strukturierte Antwort {answer, csv, change_summary} →
  Import-Vorschau; Verlauf nur auf dem Gerät (`ai-chat.json`, nicht gesichert); Analyse optional nach jedem
  Wochenabschluss (aus); `consentVersion` 2.
- „Bisher“ in „Kommende Woche“ (`a923e5c`): Core `Planning/PlanBaseline.swift` (Punkte und Messwerte der zuletzt
  geplanten Woche je Ziel, letzte Änderungen und Notiz aus 8 Wochen), App `WeekPlanningBaselineBox`; ein Tipp schreibt
  „Titel (Detail): “ in „Änderungen für diese Woche“.
- „Arbeitszeit und Projekte“ (`fee9b58`, `830b689`): Core `Planning/WorkBudget.swift` (JSON im Feldwert, Feldart
  `.budget`, übernimmt die Vorwoche; verfügbar = eingetragene PH + Einheiten × Faktor; je Projekt Ergebnisse/Targets und
  PH je Art; im Prompt als verschachtelte Liste), App `WorkBudgetEditor.swift`, Knopf „Arbeitszeit und Projekte planen“
  in Zielen mit Arbeits-Kategorien. Bezeichnungen legt jede Person selbst fest („Namen und Einheiten…“), im Code stehen
  nur neutrale Beispiele. Demo `-DemoScreen ai-plan-work`.
- Tour 22: „Rückmeldung per Link“, „Thalia fragen“, „Kommende Woche: Bisher und Arbeitszeit“ (`Kv13TourTests`). Lokale
  Prüfung: 894 Tests in 178 Suiten. GitHub Pages ist an (erste Veröffentlichung erfolgreich).
- CI 116 (`ed62d43`) grün mit Bildschirmfotos (`ai-plan-work` auf iPhone und Mac: Feld oben, Rechnung stimmt; Schritt 4
  scrollt zu einem von „Bisher“ oder „Arbeitszeit und Projekte planen“ geöffneten Feld).
- TestFlight Build 73 (1.21.0, iOS mit Watch und macOS) hochgeladen (`testflight-diagnose` Lauf 36, zweiter Versuch –
  der erste bekam keinen Mac-Runner).

## Stand Kv12 Wellen 2 + 3 (Version 1.20.0, Tour-Versionen 20 und 21)
- Anlass (24. Dez. 2026): andere Menschen sollen Thalia mit eigenen Zielen, eigenem Zieljahr und eigenen Wochenregeln
  einrichten und selbst wählen, wie sie ihre Ziele verfolgen (Welle 2); dazu den Fortschritt mit einer begleitenden
  Person teilen und ihre Rückmeldung zurückbekommen (Welle 3, „Teilen und Rechenschaft“). Plan:
  [TASKS-v20.md](TASKS-v20.md) (Abschnitt „Welle 2“), Aufbau des Teilens: [SHARING.md](SHARING.md). Beide Wellen
  kommen zusammen als 1.20.0 (`f6777fa`, mit den Korrekturen nach der Bildschirmfoto-Durchsicht `b784a24`).
  Kein neues CloudKit-Feld, kein Schema-Deploy: Profil und Freigaben sind JSON-Einträge in den bestehenden
  Einstellungen-Datensätzen, die geteilten Wochen `CD_AppSetting`-Einträge (seit 1.0 in Production).
- **Kern, Welle 2** (`ThaliaCore/Onboarding/`): `ThaliaProfile` (`profile.main`, in der Sicherung) und `TrackingRules`
  beantworten jede Stelle – Arbeit, Power-Hours und ihre Minuten, Ausgaben-Ziel, Planungsweg, Chat-App. Ohne Profil
  (jede bestehende Datenbank) gilt „legacy“: Arbeit = Ziel 3 ohne 3.1, Power-Hours an mit 50 Minuten, Ausgaben bei
  Ziel 8, Prompt, ChatGPT; der Prompt bleibt byte-gleich (`OnbPromptLegacyTests`, `OnbRulesLegacyTests`).
  `StarterLibrary` (11 neutrale Vorlagen), Tracking-Arten (abhaken, pro Woche, Menge, Grenze, Uhrzeit, Apple Health,
  Liste, Jahresergebnis, optional) auf bestehende Planzeilen abgebildet, `OnboardingDraft` (nur auf dem Gerät),
  `OnboardingBuilder` (Plan-Datei für den bestehenden Import, dazu Profil, Planbasis-Regeln, Zieljahr). Prompt nach
  Profil (`PlanPrompt.text(tracking:connectedApps:)`: Power-Hours, verbundene Apps und Ausgaben nur, wenn gewählt),
  `PlanCSV` mit `goalCount`, KI-Entwurf `ThaliaAITask.onboarding` (strenges JSON-Schema, `parseOnboarding`, höchstens
  12 Ziele). Ein Resolver je Modellkontext (`TrackerStore+Profile`) für Arbeitskategorien, PH-Chips, Siri,
  Ausgaben-Messwert, Chat-App-Texte und die neutrale Übungswoche der Tour (`NeutralPractice`). Review `6a5ecf2`: der
  erste Start wartet auf iCloud (höchstens 90 s, 6 s ohne Abgleich) und bietet nichts an, sobald ein anderes Gerät des
  Accounts bekannt ist; die Länge einer Power-Hour gilt überall („PH × N min“, Bericht, Prompt-Teil D); der
  Planungsweg wählt den Hauptknopf nach dem Wochenabschluss.
- **Kern, Welle 3** (`ThaliaCore/Sharing/`): `ShareInvite` (Link `thalia://teilen?t=<token>&k=<key>&n=<name>`, auch
  mitten in eingefügtem Text und als „thalia:teilen“), `ShareScope`, `OutgoingShare` (`share.out.<id>`) und
  `IncomingShare` (`share.in.<token>`) – nicht in `SettingKeys.all`, also nicht in Sicherungen –, `SharedWeekSnapshot`
  (aus denselben Zahlen wie der Wochenbericht, höchstens 200 KB), `ShareMeta`, `ShareFeedback`, `SharePublishPlan`,
  `ShareReportText`. Review `38a0dc2`: Rückmeldungen nur aus dem eigenen `fb-<Woche>`-Slot und nur zu den eigenen
  Fragen; eine gespeicherte Freigabe mit unbekanntem Modus, neuerer Version oder unlesbarem Umfang veröffentlicht
  nichts; „Teilen beenden“ löscht einmal jede Woche seit Beginn der Freigabe. Tour 20 `tracking` („Eigene Ziele,
  eigenes Tracking“) nach `ai-plan`, Tour 21 `sharing` („Teilen und Rechenschaft“) danach – 53 Karten, 52 ohne
  `health-share`; „Ansehen“ zeigt die Teilen-Seite mit Beispiel-Freigaben, nur im Speicher.
- **Teilen – Aufbau** ([SHARING.md](SHARING.md)): Was die andere Person live sieht, liegt in der öffentlichen
  Datenbank von Thalias eigenem Container (`iCloud.at.binisoft.thalia`, Typ `CD_AppSetting`, nur `CD_key`, `CD_value`
  = „a1:“ + verschlüsselt, `CD_modifiedAt`). `CloudKitShareCloud` holt, sichert und löscht nur über den Namen, nie
  über eine Abfrage (höchstens 400 Namen je Aufruf); die Namen sind „t-“ + 40 Hex-Zeichen SHA-256 über Token und Slot
  (`now`, `week-<JJJJ-Www>`, `fb-<JJJJ-Www>`, `meta`) und verraten weder Person noch Woche. Jeder Eintrag wird auf dem
  Gerät mit AES-GCM-256 verschlüsselt (CryptoKit, `CryptoKitShareCipher`); der Schlüssel ist je Einladung zufällig und
  steht nur im Link und in den privaten Daten beider Seiten – wer den Link hat, kann mitlesen. Die andere Person sieht
  die laufende Woche und die 7 davor: Namen der geteilten Ziele und Kategorien, je Tag ✓ ½ ✗, Zähler, Wertung; je
  Person wählbar sind die Namen der Punkte (Voreinstellung aus: „Punkt 1, Punkt 2 …“), Messwerte und PH-Summe (an) und
  Notizen (aus). Nie geteilt: Reflexionen, Antworten, Prompt, Apple-Health-Werte („aus Apple Health – nicht geteilt“).
  Die Watch teilt nichts; Demo, Screenshots und Tour laufen über `DemoShareCloud` nur im Speicher. Was von anderen
  kommt, liegt nur als Datei auf den Geräten, die folgen (Application Support/Sharing/, nicht in iCloud, nicht in
  Sicherungen); erhaltene Rückmeldungen speichert Thalia wie eigene Antworten. Zweiter Weg ohne Thalia beim Gegenüber:
  „Wochenbericht per Nachricht“ (Text oder PDF, nichts wird hochgeladen).
- **Oberfläche, Welle 2**: „Thalia einrichten“ (`App/Sources/Onboarding/`), sieben Schritte – Willkommen, Über dich,
  Ziele (Vorschläge, eigene, „In eigenen Worten beschreiben (mit Claude)“), je Ziel Kategorien und Punkte („Eigener
  Punkt“ → `TrackerBuilder`), Deine Woche, Planen, Zusammenfassung; iPhone ganz, iPad und Mac als Fenster. Vor „Thalia
  einrichten“ in der Zusammenfassung wird nichts angelegt, dann geht alles durch den bestehenden Import; „Widerrufen“
  nimmt auf einem leeren Thalia alles zurück. Von selbst nur beim ersten Start eines leeren Thalia
  (`OnboardingGate.shouldOffer`), danach die Tour; kommen Ziele aus iCloud, schließt es mit „Deine Daten aus iCloud
  sind da.“. Sonst: Heute/Woche ohne Ziele, leere Ziele (großer Knopf), Einstellungen → Jahresziele,
  `thalia://onboarding`. „Mein Tracking“ (`TrackingSettingsView`): Einstellungen → Erfassen, Mac in Allgemein (kein
  achter Tab, das Fenster bleibt 620 pt), `thalia://settings/tracking`. Power-Hours aus: keine PH-Kachel, keine
  Menüpunkte und Befehle, kein Menüleisten-Teil.
- **Oberfläche, Welle 3** (`App/Sources/Sharing/`): Einstellungen → „Mit anderen“ → „Teilen und Rechenschaft“ (Mac:
  Ablage → „Teilen und Rechenschaft…“ und Einstellungen → Ziele), `thalia://settings/teilen`: „Ich teile mit“, „Person
  einladen“ (wer, eigener Name, Umfang je Ziel, Weg, „Bevor du teilst“ mit „Was … sieht“ und „Bleibt bei dir“; erst
  „Teilen starten“ legt an, dann QR-Code, „Link senden“, „Link kopieren“), „Geteilt mit mir“, „Einladung einsetzen“.
  Seite der Person: „Jetzt aktualisieren“, „Ändern“, Rückmeldungen je Woche, „So sieht es …“ (Vorschau ohne zweites
  Gerät), „Wochenbericht senden“, „Teilen beenden“ (offline beim nächsten Öffnen oder mit „Jetzt löschen“ nachgeholt).
  Die geteilte Woche nur lesend (`PartnerWeekView`): Wertungsring, Tagessymbole mit VoiceOver-Texten, Wochenwahl, alle
  15 Minuten neu, „Rückmeldung geben“ (`ShareFeedbackForm`). Rückmeldungen landen im Schritt „Rückmeldung“ der
  Wochenplanung („Von … erhalten – übernehmen?“ statt Überschreiben), „Rückmeldung anfragen“ schickt den Link. Heute ⋯
  und die Mac-Seitenleiste zeigen „Geteilt mit mir“, Woche abschließen und die Wochenplanung die Freigaben. Eine
  Einladung auf einem frisch installierten Thalia bleibt offen, „Thalia einrichten“ legt sich nicht darüber.
- **Geprüft**: CI-Lauf 106 (`f6777fa`, auf dem Zweig) beim ersten Mac-Lauf grün – Core-Tests und Build für iOS,
  watchOS und macOS (Lauf 105 für `5b753e4` bekam keinen Runner). Neue Bildschirmfotos in `Config/ci.env`: iPhone
  `onboarding`, `onboarding-goals`, `onboarding-trackers`, `onboarding-summary`, `settings-tracking`,
  `share-settings`, `share-invite`, `share-partner`, `share-feedback`, `share-detail`, `ai-plan-feedback`,
  `tour:sharing`; Mac `onboarding`, `share-partner`. Die Durchsicht der Bildschirmfotos (fünf Prüfer, jeder Befund ein
  zweites Mal geprüft) fand 23 Punkte; behoben in `b784a24`: die Art eines Punkts stand doppelt („Apple Health · Apple
  Health · …“, jetzt `TrackerDraft.rowLine`), die Zusammenfassung zählt „Punkte“ statt „Tracker“, der erste Schritt
  heißt oben „Thalia einrichten“, das Mac-Willkommensfenster hat „Später“ in der Knopfleiste statt zweier leerer
  Streifen, ausgerichtete Zielkarten und ein weißer Haken im Dunkelmodus; die geteilte Woche mit dem Wochenwähler auf
  einer Zeile und ohne hängendes „·“, ein klarer Hinweis, dass Antworten auch an einen KI-Dienst gehen, wenn die
  andere Person mit KI plant, „Einladung einsetzen“ wie der System-Knopf, kein „Gib das Gerät weiter“ bei Antworten,
  die über das Teilen kamen; der Akzentstreifen der Karten folgt den runden Ecken, der Wochenabschluss heißt am iPhone
  „Abschluss“ (vorher „Woche abschl…“), seine Schrittleiste kennt „Nachtragen“, der Wochenring der Watch zeigt „Woche“
  ganz. Dazu die eingebauten Fragen der „Rückmeldung“ neu und neutral formuliert, für jede nahestehende Person
  (Freund:in, Coach, Familie, Partner:in): `zufrieden`, `zusagen`, `kontakt`, `positiv`, `mehr`, `achten`, `sonst`.
  CI-Lauf 107 (`b784a24`, `main`) grün, 830 Core-Tests in 168 Suiten; drei Prüfer bestätigten jede Korrektur in den
  neuen Bildschirmfotos. TestFlight **1.20.0 (72)** für iPhone, Watch und Mac (TestFlight-Lauf 35; App Store Connect:
  beide VALID). Vier kleine Nachbesserungen danach (`30faeec`: gleich hohe Zielkarten, Luft unter „Los geht's“ am Mac,
  passende Beispielantworten, Einsetz-Hinweis auf zwei Zeilen) kommen mit dem nächsten Build. Das Teilen live zu
  testen braucht zwei Apple-Accounts; mit nur einem Account wird die eigene Einladung erkannt und zeigt nur die
  Vorschau (Schritte: [TESTING.md](TESTING.md), „Kv12 Welle 3“).
- **Zu tun vor einem App-Store-Release** (für TestFlight nichts): Datenschutzerklärung und App-Datenschutz-Angaben
  (App Store Connect → App → App-Datenschutz) müssen sagen, dass beim Teilen verschlüsselte Daten den privaten
  iCloud-Bereich verlassen; `ITSAppUsesNonExemptEncryption` bleibt `false`.

## Stand Kv12 Welle 1 (Version 1.19.0, Tour-Version 19)
- Anlass (24. Dez. 2026): die Sonntagsplanung lief über eine Notiz mit vier Teilen (Vorwoche und Prompt, eigener
  Rückblick, Rückmeldung einer nahestehenden Person, „Muss-Punkte der kommenden Woche“), die in einen Chat kopiert
  wurde. Wunsch: dieselbe Planung in Thalia, mit einem Aufruf an Claude über den eigenen API-Schlüssel, dazu ein
  Abgleich eines Ziele-Dokuments und vor jeder KI-Aufgabe eine Empfehlung für Modell und Tiefe. Plan:
  [TASKS-v20.md](TASKS-v20.md). Kein Schema-Deploy: neue Daten sind JSON-Einträge in den Einstellungen-Datensätzen
  (`PlanSurvey`, `PlanSurveyAnswers`, `PlanFormSection`, `PlanFormAnswers`), der eigene Rückblick steht in den
  Reflexions-Zeilen. Neu ist nur der Info.plist-Schlüssel `BinisoftSharedKeychainGroup` (iPhone/iPad, Mac); die Watch
  hat keine KI. Die alten Wege (Kopier-Prompt, ChatGPT, CSV, Vorlagen) bleiben.
- **Kern**: KI-Grundlage als Kopie des Handbuch-Kits v1.2 in `ThaliaCore/AI` (`ebc3279`; deutsche Texte, strukturierte
  Antworten per JSON-Schema mit einer Wiederholung bei `schema_enforcement_failed`, `AIConversation.complete`) – fällt
  weg, sobald `Vendor/BinisoftKit` auf v1.2 steht. Planungsdaten (`6f8cc5e`): Fragebögen (eigener Rückblick,
  Rückmeldung) mit Antworten je Woche, Formular „Kommende Woche“ mit Abschnitten je Ziel und Werten (Wert, „Offen“,
  „0“), übernommen aus der letzten Woche, die sie gesetzt hat; Prompt-Teil F (`WeekPlanningText.own`,
  `PlanPrompt.text(own:)`); `WeekNoteImport` liest eine eingefügte Wochennotiz. `ThaliaAITask` (Wochenplan,
  Dokumentprüfung, Modellrat) mit festen System-Prompts und Antwort-Schemata, `ThaliaAIPrompts` (Wochenfrage, eine
  Reparaturfrage aus übersprungenen Zeilen und Warnungen, `DocumentCheckResult`), `AIPreflight` (Tokens, Komplexität,
  Tiefe, Aufwand mit Gründen; eine Wochenplanung nie unter „Standard“), `AIModelAdvisor` (eigene Wahl nach Grenzen und
  Erscheinungsdatum; Claudes Rat 14 Tage je Modell-Liste zwischengespeichert) – alles `5f3ac65`. Health-Filter
  `WeekReportInput.withoutHealth` („aus Apple Health – nicht mitgesendet“, Wertung unverändert; im KI-Weg aus,
  Kopier-Prompt unverändert). `ThaliaAIDemo` mit zwei erfundenen Modellen. Tour 19: `ai-plan` nach „Vom Abschluss zum
  neuen Plan“ (51 Karten, 50 ohne `health-share`).
- **Oberfläche**: KI-Schicht `App/Sources/AI` (`65d184c`): der Schlüssel nur im Schlüsselbund (`AIKeychain`, geteilt
  mit den anderen Binisoft-Apps; nie in iCloud-Daten, Einstellungen, Protokoll oder Demo), die Modelle zur Laufzeit
  vom Dienst (`GET /v1/models`, neuere oben), Zustimmung einmal je Gerät (`AIConsentSheet`: „Was gesendet wird“, „Was
  nie gesendet wird“), Verbrauch je Gerät; die Demo (`-Demo`, Übungsseite) ohne Netz und Schlüsselbund
  (`AIDemoTransport`, „Modell A“). Einstellungen → Assistent → „KI (Claude)“ (Mac-Tab „KI (Claude)“,
  `thalia://settings/ki`): Schlüssel prüfen, Modell, Tiefe, Zustimmung, Verbrauch, „So bekommst du einen Schlüssel“,
  „Apple-Health-Werte mitsenden“ (aus). „Woche mit Thalia planen“ (`8f8a711`): fünf Schritte in einem Blatt, je
  Eingabe eine eigene Seite – Rückblick KWnn („Notiz einfügen“ mit Vorschau, ganzer Prompt für den Weg von Hand), Mein
  Rückblick, Rückmeldung (Bezeichnung der Person, 1–10 mit Grund, Ja/Nein, Text, „Fragen bearbeiten“), Kommende Woche
  (Besonderheiten, Prioritäten, Zusagen, eine Karte je Abschnitt; jedes Feld zeigt seine Herkunft – „wie KW51“,
  „geändert“, „Offen“, „0“ –, Knöpfe „Offen“, „0“ und „wie KW51“), Plan erstellen (Empfehlung, gestreamte Antwort,
  „Stoppen“, eine automatische Korrektur bei übersprungenen Zeilen oder Warnungen, dann „In der Vorschau prüfen“ → der
  gewohnte Import). Alles Getippte speichert sich selbst. Empfehlungskarte `AIRecommendationCard` („Ändern“, „Für
  diese Aufgabe merken“) und „Ziele prüfen lassen“ (`AIDocumentCheckView`: PDF, Text, Markdown, CSV oder eingefügter
  Text → Fehler, Hinweise, „Passt“, offene Fragen, „Änderungen in der Vorschau öffnen“; `e0b0461`). Einstiege
  (`f315146`): Woche abschließen → Nächste Woche („Mit Thalia planen“ groß, sobald Schlüssel und Zustimmung da sind),
  Woche ⋯, Mac-Wochenübersicht, leere Woche, Import, Ablage, Ziele ⋯; `thalia://plan-ai[/2026-W52]`,
  `thalia://ai-check`; nicht auf der Übungsseite.
- **Geprüft**: Review-Runde `fdafebe`: ein abgelehntes Modell („Modell nicht verfügbar“) löscht die Wahl in den
  Einstellungen nur, wenn sie es war, fällt für die Sitzung aus der Liste und verliert seinen gespeicherten Rat;
  Antworten auf 1–10- und Ja/Nein-Fragen behalten als Reflexions-Zeilen ihren Text („3 Läufe geschafft“ liest sich
  nicht mehr als Wertung, mit Round-Trip-Tests); „Abschnitt zurückholen“; Schritt 5 öffnet Einstellungen → KI über der
  Wochenplanung, die Einrichtung ist der einzige Hauptknopf, kein zweiter Wiederholen-Knopf; die Zustimmungslisten
  nennen alles Gesendete und den Health-Schalter (sichtbar auch ohne Schlüssel); VoiceOver-Texte für Wochennotiz,
  „Offen“ und „0“. `c58d52c`: „In der Vorschau prüfen“ und „Abschnitt bearbeiten“ nehmen einen kurzen Titel, wo der
  lange umbräche; der Mac-Tab „Verbundene Apps“ heißt „Apps“ (mit dem siebten Tab KI klappte die Leiste ins
  Überlaufmenü); `MARKETING_VERSION` 1.19.0. CI-Lauf 104 (51611038687, `c58d52c`) grün: 659 Core-Tests in 141 Suiten,
  Build. Bildschirmfotos `ai-plan`, `ai-plan-run`, `ai-check`, `settings-ai`, `tour:ai-plan` (iPhone hell/dunkel), Mac
  `ai-plan`; `ai-plan-run` zeigt „Empfohlen: Modell A · Gründlich“ und „Vorschau prüfen“ in einer Zeile, Mac
  `settings-window` alle sieben Tabs mit „Apps“ und „KI (Claude)“. TestFlight **1.19.0 (71)** für iPhone,
  Watch und Mac (TestFlight-Lauf 34; die Läufe 31–33 bekamen keinen Mac-Runner; App Store Connect: beide VALID).
- **Verbundene Apps:** **George 2.0** (`6b42a3d`): `fitness_score` („Fitnesswert“, Punkte, 0–100, letzter Wert des
  Tages) gehört zu `ExchangeMetric.table` – ein Messwert oder Ziel kann `app:george:fitness_score` folgen, die
  Tagesseite zeigt ihn; die übrigen Zahlen (`ExchangeMetric.extended`, z. B. `fitness_strength`, `hard_sets`,
  `volume_kg`) werden weder gezählt noch als unbekannt gelistet; `workout.done` / `cardio.done` mit Minuten zählen
  weiter je 1. Dokumentiert in CONNECTED_APPS.md und README (`c58d52c`).

## Stand v19 (Version 1.18.0, Tour-Version 18)
- Anlass (22. Dez. 2026): das Redesign *Unison Buddy Design System v1.0* (Paket „Thalia Buddy Handoff v1.0“, liegt
  nicht im Repository) auf die bestehende App anwenden – „Ruhige Klarheit, persönliche Begleitung“: Daten und Abläufe
  bleiben, Thalia kommt als Figur nur an Übergängen dazu. Am 23. Dez. dazu: Abhaken ohne Springen. Plan:
  [TASKS-v19.md](TASKS-v19.md). `Shared/Models.swift` unverändert, kein neues CloudKit-Feld, keine neue Berechtigung.
  1.18.0 und Tour 18 seit `138c077`.
- **Kern**: Tour 18 mit einem Schritt `buddy` „Thalia begleitet“ nach „Papier-Hintergrund“ (`V19BuddyTests`); wer Tour
  17 kennt, bekommt nur ihn als „Neu in Thalia“. `IntentWordingTests` (`0eae4c1`) liest alle Intent-Titel,
  -Beschreibungen, Siri-Sätze und Anzeigetexte aus den Quellen und schlägt an, sobald einer iPhone, iPad, Apple, Siri,
  macOS oder watchOS nennt. Serena-Kennzahlen und `SleepExtrasExchangeTests` unter „Verbundene Apps“.
- **Oberfläche**: Thalia, der goldene fünfzackige Stern mit korallfarbener Flagge, in `App/Sources/Buddy.swift`:
  `BuddyPresence` „Voll“ / „Kompakt“ (Standard) / „Ruhig“ unter Einstellungen → Darstellung → Thalia (Mac: ⌘, →
  Allgemein), `BuddyFigure` (dekorativ, eine kurze Geste nur nach einem gespeicherten Ergebnis, keine bei „Bewegung
  reduzieren“), `BuddyCard`, feste Sätze in Du-Form. Bilder `ThaliaBuddy`, `ThaliaBuddyCheer`, `ThaliaBuddyRest`
  (gezeichnet von `scripts/design/thalia_buddy.py`) und `ThaliaAvatar`. Eine Figur pro Bildschirm, nur an Übergängen:
  leere Woche (der Satz wartet auf die Suche nach der letzten geplanten Woche und misst eine Pause ab heute,
  `613322a`), leere Zustände, direkt nach „Abschließen“ des Tages, über der Wochenreflexion, erste / „Neu in Thalia“ /
  letzte Tour-Karte; für VoiceOver unsichtbar. App-Icon (iPhone, Mac, Watch): das freigegebene Original aus „Unison
  App Icons, Original Look 1.0“ (`5f01119`, `scripts/design/thalia_app_icons.py`) – iPhone/iPad Byte für Byte, Mac im
  Apple-Raster (824 px, weicher Schatten), Watch auf 80 % mit nach außen geglättetem Hintergrund, damit die runde
  Maske Flaggenspitze und Stufe nicht abschneidet. Farben: Akzent Goldocker `#8A5A00` / `#F1CD79` statt Türkis,
  Aktionsfläche `#8A5A00` in beiden Modi, `Color.brandGold` für Ringe (standardmäßig golden), „im Plan“ blau
  (`Color.statusInfo`), Papier-Hintergrund `#F8F7F4` jetzt standardmäßig an; das letzte Türkis (PDF-Akzent, Teilen-
  und Feier-Verlauf „Aurora“) in warmen Ockertönen, der Hero-Ring golden (`09d9ae0`). Watch und Komplikationen immer
  im hellen Gold `#F1CD79`, Navy `#17213B` auf gefüllten goldenen Knöpfen (`83e482b`). „nicht erreicht“ statt
  „verfehlt“. Bewusst nicht: kein KI-Chat, kein Navy-Dunkeldesign, auf Watch und Widgets nur Icon und Gold.
- **Abhaken ohne Springen** (23. Dez., `880620f`): ein frisch bewerteter Punkt auf einer Heute-Seite bleibt mit seinen
  vier Knöpfen offen und faltet sich erst zur Pille, wenn der Besuch der Seite endet (andere Kategorie, anderer Tab,
  Hintergrund – eine halbe Sekunde später); Wegscrollen und zurück ist derselbe Besuch, ein anderer Tag faltet sofort.
  `TodayContent.visit` (Umgebung `todayVisit`), `ItemMarkRow.foldAfterAnswer` und `foldOnReturn`; der Tour-Text
  „Erfasstes faltet sich“ sagt es.
- **Geprüft**: neue CI-Bildschirme `close-day-done`, `tour`, `tour:finish`. CI-Lauf 90: `#8A5A00` war auf der Watch
  auf Schwarz zu matt (watchOS nimmt nur den Grundwert) → helles Gold; die Knöpfe der leeren Woche waren abgeschnitten
  („Plan einfüg…“). Lauf 92: in gemessener Breite zeigten sie nur Symbole → am iPhone untereinander in voller Breite,
  auf iPad und Mac nebeneinander, kein `ViewThatFits` (`3a7a929`). Lauf 96: das Symbol von „Plan einfügen“ nahm die
  Tönung an und verschwand auf dem Gold → weiß (`10f31ad`). App Store Connect verwarf die iOS-Builds 67 und 68 nach
  dem Hochladen (die Mac-Builds kamen durch): „ITMS-90626: Invalid Siri Support“ – die Beschreibung von „Wie läuft
  heute?“ enthielt „auf dem iPhone“, jetzt „als Karte wie das mittlere Widget“ (`0eae4c1`). TestFlight **1.18.0 (69)**
  seit 23. Dez. für iPhone, Watch und Mac (CI-Lauf 97, TestFlight-Lauf 27; App Store Connect: beide VALID; mit dem
  weißen Import-Symbol). TestFlight **1.18.0 (70)** mit dem Abhaken ohne Springen, iPhone und Mac von Apple angenommen
  (CI-Lauf 98, TF-Lauf 30: `testflight-diagnose.yml` auf `880620f`).
- **Verbundene Apps (22. Dez.):** auf Wunsch der Serena-Sitzung (`088c7a0`, Format v1; Serena schickt nur ihr eigenes
  Tagebuch, nie Apple Health) fünf neue Kennzahlen in `ExchangeMetric.table`, alle `last` für den Aufwachtag:
  `sleep_latency_min` „Einschlafdauer“ (min), `awake_min` „Wach in der Nacht“ (min), `morning_energy` „Energie am
  Morgen“ (1–5), `sleep_debt_h` „Schlafschuld“ (h), `bedtime_spread_min` „Streuung der Einschlafzeit“ (min); ältere
  Leser behalten sie als unbekannt. Erledigte Programmtage als `habit.done` mit `ref` `program-<uuid>` ohne Uhrzeit –
  `app:serena:habit=program` zählt jeden. Der Planungs-Prompt nennt die Codes; Testdateien in
  `Fixtures/exchange/Serena-extras` (`SleepExtrasExchangeTests.swift`).

## Stand v18 (Version 1.17.0, Tour-Version 17)
- Anlass (21./22. Dez. 2026): die nächste große Verbesserungsrunde („Design, Performance, Apple-System, Apple Watch,
  Widgets, Mac, Verbindungen – alles benutzerfreundlicher“) und „Thalia Kv11“ (Notiz per langem Druck, Finn-Daten,
  Bücher bei den Dailies). Plan: [TASKS-v18.md](TASKS-v18.md) – acht Fach-Durchsichten, 24 Arbeitspakete in vier
  Wellen, danach die Wellen 5–7. `Shared/Models.swift` unverändert, kein neues CloudKit-Feld, keine neue Berechtigung,
  CSV weiter 15 Spalten. 1.17.0 seit `f33645c`, Tour 17 seit `01972c5`.
- **Kern**: Kv11 (`01972c5`) – `ListMath.dayBooks` (laufende Bücher eines Tages mit Seite, Fortschritt, „+12“),
  `SpendingFeed.isTotal` (bei mehreren Ausgaben-Messwerten bekommt der für den ganzen Tag, „Ausgaben“ / „Ausgaben
  gesamt“, Finns Summe), neue Kennzahl `budget_left` („Budget übrig“). Dazu `EntryIndex`, `PastWeeks`, `CaptureNow`
  („Jetzt dran“), `CaptureSummary` (Theo-/Finn-Entscheidungen einmal je Wochenbau statt je Zeile), `ThaliaRoute`
  (`thalia://today`, `day/<Tag>`, `week/<KW>`, `goal/<n>`, `close-day`, `close-week`, `capture/<Art>`, `focus`,
  `glance`, `settings/<Seite>`, später `category/<key>[/<Tag>]` und `review`; alte Namen gelten weiter),
  `ComplicationWords` (`ComplicationText.swift`), `ComplicationRelevance`, `SmartStackRelevance`
  (`WidgetRelevance.swift`), `TodayDetails` (bis 8 Punkte je Kategorie für „Bereich“, ältere Dateien bleiben lesbar),
  `GoalColors` für „Kontrast erhöhen“. Tour 17: 17 neue Schritte von `folded-rows` bis `paper` (`TourSeventeenTests`
  in `Kv11Tests.swift`). Neue Tests u. a. `BookDayTests`, `EntryIndexTests`, `PastWeeksTests`, `CaptureNowTests`,
  `CaptureSummaryTests`, `ComplicationTextTests`, `ThaliaRouteTests`, `WidgetDetailsTests`, `CategoryWidgetTests`,
  `HandoffTests`; `GoalColorsTests` erweitert.
- **Oberfläche (Wellen 1–4)**: Welle 1 (`910b02a`) – Kopf- und Fußzeilen in echten Textfarben (`Color.textSecondary`,
  vorher 1,7:1), Mac-Schrift mindestens 11 pt, `withMotion` für „Bewegung reduzieren“, Hover am Mac; Blätter verwerfen
  nichts still („Abbrechen“ fragt, ⌘S sichert, Toasts werden vorgelesen, Mac-Abschlüsse „Später“); Woche mit einer
  Kopfkarte, Zielbalken springen zu ihren Kategorien; Heute mit einer Zielzeile je Wochenziel, 44-pt-Infoknöpfen, „Wie
  zuletzt“; Siri, ⌘N und Links respektieren Theo und Finn als Quellen; Einstellungen → Widgets und Kontrollzentrum
  (`WidgetGallery.swift`, Widget-Ansichten in `Shared/WidgetViews.swift`). Welle 2 (`01972c5`) – „Notiz…“ per langem
  Druck bzw. Rechtsklick auf Punkt, Messwert, Wochenziel, Kategorie, Ziel und Buch (`QuickNote.swift`,
  `AppSheet.quickNote`; beim Punkt bleibt sie an diesem Tag, sonst Tagesnotiz „Titel: …“), Bücher unter Lese-Punkten
  (`DayBookLines`, ein Tipp trägt Seiten ein, Menü „Seiten · <Buch>…“); erfasste Zeilen falten sich,
  VoiceOver-Aktionen und Rotor, eine Woche ohne Plan erklärt sich; Ziele als Kacheln mit einem ⋯; Rückblick-Kopf mit
  Schnitt; Widgets im v13-Look; Siri „In Thalia abhaken“, „Messwert in Thalia eintragen“, „Wie läuft Thalia heute?“;
  Tour pausierbar; `WeekContextCache` (`perf.cacheOff`), `PerfProbe`; Watch-Startseite mit Ring, „Als Nächstes“
  (Wischen, „Widerrufen“, Doppeltippen), Always-on. Wege in der Doku seitdem: Einstellungen → Erfassen (statt
  Tracking), Einstellungen → Hilfe → Erklärungen, Ziele → ⋯ oben (`d32f358`). Welle 3 (`8a74cef`) – Mac-Seitenleiste
  mit den Kategorien von heute (`MacSidebar.swift`), Einstellungen als Fenster mit Tabs (`MacSettings.swift`), Menüs
  Drucken / Darstellung / Hilfe, Menüleiste hakt ab; Woche per Tastatur (Pfeile, 1–4, N, ⌫, Esc); Abschlüsse mit
  Schrittleiste, „Prompt kopieren und ChatGPT öffnen“ und „Antwort einsetzen“; „Jetzt dran“ oben in Erfassen;
  Watch-Erfassen (+, Power-Hours wiederholen, Werte mit der Krone, Wochenseite, abends „Tag abschließen“, Notiz per
  Diktat). Welle 4 (`9433b44`) – Erinnerungen mit Knöpfen („Tag abschließen“, „Gestern nachtragen“, „Woche
  abschließen“); das iPhone liest Serena, Finn und Theo im Hintergrund (`BackgroundRefresh.swift`, etwa stündlich, iOS
  entscheidet; „Im Hintergrund nachgesehen“; [SYNC.md](SYNC.md) „Hintergrund-Aktualisierung“); langer Druck auf +;
  Widgets mit Tagesleiste, Woche auf dem Sperrbildschirm, Smart-Stack-Relevanz, „Tag abschließen“ im Kontrollzentrum;
  Watch-Komplikationen Als Nächstes, Woche, Power-Hours; „und“ statt „&“, „Kontrast erhöhen“-Farben,
  „Papier-Hintergrund“ unter Darstellung.
- **Oberfläche (Wellen 5–7)**: Welle 5 (`3d0eaa9`) – ⌘K „Punkt finden“ (`QuickFind.swift`; iPhone/iPad Heute → ⋯ →
  „Suchen…“), Kategorien und Jahresziele in Spotlight und Kurzbefehle (`SpotlightEntities.swift`, nie Demo- oder
  Übungsdaten). Welle 6 (`7938269`) – „+“ am ersten Widget-Zähler (z. B. Wasser +0,25 l), danach 10 Minuten „<Titel> ·
  Rückgängig“ (`Shared/WidgetBridge.swift`); Erfassen öffnet Notiz, Power-Hours, Messwert, Lesen und Jahresziel im
  selben Blatt. Welle 7 (`656bdb7`) – Handoff zwischen iPhone, iPad und Mac (`Handoff.swift`, `NSUserActivityTypes`;
  nie Tour, Übung oder Demo); Widget „Bereich“ (`Widgets/Sources/CategoryWidget.swift`, eine Kategorie als Checkliste,
  wählbar). iPhone: der Tagesabschluss heißt oben „Abschluss“ (`cf96e18`).
- **Geprüft**: neue CI-Bildschirme iPhone `widgets`, `widgets-more`, `widgets-category`, `no-plan`; Mac
  `today-glance`, `week-summary`, `week-cursor`, `menubar`, `settings-window`, `perf`, `quick-find`; Watch `today`,
  `next`, `category`, `today-aod`, `week`, `capture`, `power-hours`, `power-hours-amount`, `value-editor`, `close-day`
  und die Komplikationen. Nach dem ersten 1.17.0-Lauf zwei Fehler behoben: die Watch-App beendete sich, sobald die
  Heute-Seite stehen blieb (`today`, `today-aod`, `close-day`, `value-editor`) – drei Prüfbildschirme (`23ea998`)
  zeigten in CI-Lauf 81, dass nur das „+“ oben rechts abstürzte; es steht jetzt unten links, „Als Nächstes“ unten
  rechts, die Prüfbildschirme sind wieder weg (`cb481b5`). Die Mac-Seitenleiste war in CI-Lauf 80 nur 140 pt breit
  („Er…“, „Trai…“), die grauen Zeilen lagen über den Kategorien → wieder mindestens 220 pt, die Zeilen unter der Liste
  (`f6b3255`). `value-editor` blieb in den Läufen 81 und 82 auf der Startanimation (eigene CI-Route) → öffnet jetzt
  über Erfassen → Messwert wie im Gebrauch (`4a8b598`), in CI-Lauf 87 bestätigt; `value-editor-push` fiel weg
  (`944fc93`). Die Siri-Beschreibung von „Wie läuft heute?“ aus Welle 2 nannte „iPhone“; deshalb verwarf App Store
  Connect später die iOS-Builds 67 und 68 (beide schon 1.18.0) – Behebung in v19 (`0eae4c1`).
- **Verbundene Apps:** [CONNECTED_APPS.md](CONNECTED_APPS.md) „Neu mit Thalia 1.17.0: Finn liefert alle Ausgaben“ –
  Thalia liest alles, die Lücken entstehen in Finn (Importe ohne Person, Buchungen ohne Kategorie, Zusammenführen
  verliert „eingetragen“, kein Schreiben im Hintergrund, leere Dateien, fehlende Kontostände); Auftrag mit `grp-none`,
  `budget_left` und `account_balance`. „Neu mit Thalia 1.17.0: Lesen im Hintergrund“: dafür iPhone-Einstellungen →
  Allgemein → Hintergrundaktualisierung an, auch für Thalia.

## Stand v17 (Version 1.16.0, Tour-Version 16)
- Anlass (17. Dez. 2026): die Punkte der Design-Durchsicht bauen und „so viel verbessern wie möglich“. Plan:
  [TASKS-v17.md](TASKS-v17.md). `Shared/Models.swift` unverändert, Tour unverändert (keine neue Funktion).
- **Oberfläche**: kurze Formulare mit halber Höhe (`AppSheet.detents`), Ausgaben-Ziel als Zeile mit Balken
  (`ExpenseGoalRow`), „KW“-Titel in Primärfarbe, zweifarbige Symbole, kontinuierliche Ecken, deutsche Uhrzeiten
  (`thaliaTime`), `ThaliaRowPressStyle`, Druckgefühl und Haptik bei Chips, Kacheln, Wochen-Zellen und − / +,
  `scrollTransition` bei den Ziel-Karten. Bildschirmfoto `day-info`.
- **Geprüft**: CI-Lauf 73 (`a138f76`) grün (Lauf 72 zeigte zwei Feinheiten, behoben: `Text(date, format:)` setzte die
  Gerätesprache wieder ein – „7:00 AM“, jetzt wird die Zeit vorher zu Text; der Titel des Tagestyp-Blatts war
  abgeschnitten – jetzt „Do, 17. Dez.“). Bildschirmfotos `expenses` (zwei Kacheln, Ziel-Zeile mit Balken, „07:00“),
  `day-info` (halbe Höhe), `week` und `archive` („KW“ in Primärfarbe), `goals`, `create`, `today-done` geprüft.
  TestFlight Build 66 (iOS + macOS) hochgeladen (Lauf 18; die Läufe 16 und 17 bekamen von GitHub keinen Mac-Runner –
  „not acquired … capacity constraints“ – und brachen nach 15 Minuten Warten ab, ohne etwas zu bauen).

## Stand v16 (Version 1.15.0, Tour-Version 16)
- Anlass (16. Dez. 2026): „Heute“ wirkte unordentlich (weiße Flächen, uneinheitliche Abstände); Erinnerungen sollen
  sagen, wie viel offen ist; Design-Durchsicht mit Umsetzung. Plan: [TASKS-v16.md](TASKS-v16.md).
  `Shared/Models.swift` unverändert.
- **Kern**: `ReminderDayCount`, `ReminderText` (abends, morgens, Wochenabschluss mit Zahl); Tour 16 (`today-head`,
  `reminder-counts`). 384 Core-Tests (`V16Tests.swift`).
- **Oberfläche**: eine Fläche für „Heute“ (`todayPageMargins`), Kapsel-Leiste, „Alle Kategorien“ in der Titelzeile,
  neuer Kategorie-Kopf mit ⋯ und „Weiter“, `MarkBar` als Spur mit gleitendem Daumen, `ThaliaPressStyle`.
- **Geprüft**: CI-Lauf 70 (`3e5c841`) grün (Lauf 69 zeigte zwei Feinheiten, behoben: der Kopf sprang beim Abschluss
  einer Kategorie – jetzt wird aus ⋯ ein gleich großer Pfeil, der Mac schreibt „Weiter“ aus; die Wörter der
  Bewertungsspur standen nicht auf einer Linie). Bildschirmfotos `today`, `today-end`, `today-done` (iPhone hell/dunkel,
  Mac) zeigen eine Fläche, Kapseln, den Kopf und die Spur. TestFlight Build 65 (iOS + macOS) hochgeladen (Lauf 15).

## Stand v15 (Version 1.14.0, Tour-Version 15)
- Anlass (13. Dez. 2026): Hinweise oben („Besonderheit“, „Arbeitsfreier Tag“) zuklappbar; im Wochenabschluss alle Tage
  nachtragen. Plan: [TASKS-v15.md](TASKS-v15.md). `Shared/Models.swift` unverändert.
- **Kern**: `CatchUp` (Tage bis heute, Status, nächster offener Tag); Tour 15 (`day-hints`, `catch-up`).
  379 Core-Tests (`V15Tests.swift`).
- **Oberfläche**: `TodayDayHints` klappt auf eine Zeile (`today.hintsCollapsed`, je Gerät); „Tage nachtragen“ in
  `CloseWeekForm` mit `CatchUpDayView` (eine Liste je Tag, „Weiter“ zum nächsten offenen Tag).
- **Geprüft**: CI-Lauf 66 (`a586c44`) grün; Bildschirmfotos `close-week-days`, `catch-up-day`, `today-hints-collapsed`
  (iPhone, Mac) zeigen beides. TestFlight Build 64 (iOS + macOS) hochgeladen.
- **Verbundene Apps (13. Dez.):** **Nina 1.6.0 (Build 40)** liefert den Nachtrag 1.12.0 – `habit.done` für `logged`,
  `kcal_in_band`, `protein_target`, `on_plan`, `water_target` (immer, Nina hat stets ein Wasser-Ziel);
  `ExchangeFormat.swift` identisch mit Thalia 1.13.0. Thalia braucht dafür nichts Neues (`app:nina:habit=<ref>` seit
  1.12.0, „Aus den Apps“ seit 1.13.0). **Maria** fragte, wo ihr Schalter „An Thalia liefern“ liegt: Antwort A (iCloud
  Key-Value, wie Theo). Theo, Finn und George: Nachträge noch offen.

## Stand v14 (Version 1.13.0, Tour-Version 14)
- Anlass (13. Dez. 2026): Finns Ausgaben je Tag in der Liste wie Theos Power-Hours; Nina, Theo, George, Maria ebenso.
  Plan: [TASKS-v14.md](TASKS-v14.md). `Shared/Models.swift` unverändert, CSV weiter 15 Spalten.
- **Kern** (`ThaliaCore/AppDay.swift`): `AppDayDigest.day` (je App die Werte eines Tages als Zeilen; Health, unbekannte
  Arten, Vermögen/Sparquote/Kontostand bleiben draußen); `SpendingFeed` (der eine eigene Ausgaben-Messwert der Woche liest
  `app:finn:spending`, außer der Schalter steht auf „Aus“, die Woche verknüpft Finn selbst oder hat mehrere) über
  `WeekExtras.Input.feedsSpending`; Prompt-Grundsatz „genau ein measure Ausgaben“; Tour 14 (`app-day`); Demo mit Finns
  Ausgaben zweier Gruppen. 375 Core-Tests (`V14Tests.swift`).
- **Oberfläche**: `AppDaySection` auf der Tagesseite und in „Heute im Blick“; Ausgaben-Zeile, Kachel, Mac-Seitenleiste,
  Menüleiste und Ausgaben-Blatt mit Finns Beträgen, sobald Finn sie liefert; Bildschirmfoto `app-day`.
- **Aufträge**: Finn-Nachtrag neu für 1.13.0 („Alle Ausgaben je Tag“ Standard an, „heute eingetragen“, „Das bin ich“
  bei einem Mitglied von selbst); Theo, Nina, George, Maria wie für 1.12.0 – keiner davon war am 13. Dez. umgesetzt.
  Checkliste für Bini mit Kopier-Knöpfen (privat, nicht im Repo).
- **Geprüft**: CI-Lauf 65 (`2ae4756`) grün, Bildschirmfotos `app-day` (iPhone, Mac) zeigen „Aus den Apps“ mit Finns
  Ausgaben je Gruppe; Kachel „Ausgaben“ mit Wochensumme. TestFlight Build 63 (iOS + macOS) hochgeladen.

## Stand v13 Korrekturen (Version 1.12.0, Tour-Version 13)
- Anlass (6. Dez. 2026), Binis „Korrekturen v9“: Rückmeldung von außen im Wochenabschluss; was Bini bisher als
  Aufgabe bekam, soll von selbst in der App stehen; keine eigene Messung von Power-Hours, Ausgaben und Werten – die
  kommen aus Theo, Finn (nur „heute eingetragen“), Nina, Maria, George; eine Übersicht, was jeder App-Session zu sagen
  ist. Plan: [TASKS-v13.md](TASKS-v13.md). `Shared/Models.swift` unverändert, CSV weiter 15 Spalten.
- **Kern** (`d67bd2d`): Wochenfrage `rueckmeldung` (`ReflectionQuestion.feedbackField`, zuerst); `Scorer.openWeeklyItems`
  / `dayToMark`; Zuordnung nach Namen (`CategoryNameMatch`, `Mapping.Origin.byName`, nach App und `LinkRule`; eine
  Ignorieren-Regel sperrt sie); ref-Familie (`AppSource.isInFamily`: `frei` zählt `frei-…`); Kennzahlen `mindful_min`,
  `training_min`, `cardio_min`; Zeilenart `regel` (Vorschau `ImportPreview.periodRules`; „Widerrufen“ nimmt Regeln nicht
  zurück; „KW als CSV“ schreibt die Regeln der Woche als `regel`); Prompt A (verknüpfen statt eintippen, Regeln aus der
  Planbasis als `regel`), C („Verbundene Apps – Quellen für link“, `ExchangeOverview.linkOffers`, 30 Tage), E (Regeln
  mit id); `capture.work` / `capture.spending` (`CaptureSetting`, `CaptureMode`, `CaptureDecision` in `Capture.swift`;
  das 30-Tage-Fenster hängt an heute, nicht an der gezeigten Woche – `WeekContext.recentInbox`); Tour 13 mit
  „Rückmeldung im Wochenabschluss“ und „Werte kommen aus deinen Apps“ (Übungsseite mit beiden Schaltern auf „Aus“, damit
  die Kacheln dort zu sehen sind; `-Demo` auf Automatisch). 364 Core-Tests (`V13Tests.swift`).
- **Oberfläche** (`0552f78`): Woche abschließen „Rückmeldung“ + „Noch offen diese Woche“ (`AppModel.markOpenWeeklyItem`,
  Widerrufen im Hinweis); Kacheln Power-Hours/Ausgabe und alle Einstiege ausgeblendet, solange die App liefert (Heute,
  Fokus, Messwert-Blatt, Mac-Menüleiste); Ausgaben-Blatt nur lesen; „Heute im Blick“ / Mac-Seitenleiste „Finn: heute
  eingetragen“; Verbundene Apps „Werte aus den Apps“; Bildschirmfoto `close-week-feedback`.
- **Aufträge** an die anderen Apps: [CONNECTED_APPS.md](CONNECTED_APPS.md#neu-mit-thalia-1120-was-du-jeder-app-sagst)
  – Nachträge Theo (Format-Datei, Tages-Summe prüfen, Hinweistext), Finn (`habit.done` `logged`, ohne Beträge), Nina
  (Tages-Prüfungen als `habit.done`), George (`training_min`, `cardio_min`, `frei-<art>`), ganzer Auftrag Maria (3.6).
- **CI-Lauf 62** (`59cad7a`): grün beim ersten Versuch (macOS, iOS, 364 Core-Tests); Bilder geprüft – Rückmeldung
  und „Noch offen diese Woche“, Erfassen ohne Power-Hours/Ausgabe, „Heute im Blick“ mit Finn-Kachel, Ausgaben-Blatt mit
  „Finn: heute eingetragen“. Gefunden: in „Werte aus den Apps“ stand das Zustands-Symbol am iPhone auf eigener Zeile und
  das Menü unter dem Text (Picker-Beschriftung) → eigene Zeile mit Menü rechts (`02e3d89`); **CI-Lauf 63** bestätigt.
- **TestFlight 1.12.0 (62)** iOS und macOS hochgeladen (Diagnoselauf 12, Stand `02e3d89`).
- Testliste: [TESTING.md](TESTING.md) „v13 Korrekturen“.

## Stand v13 – Gestaltung (Version 1.11.0, ab Build 61)
- Anlass (4. Dez. 2026): „großes Upgrade der UI und UX auf Award-Niveau“. Plan und Abnahme:
  [DESIGN-v13.md](DESIGN-v13.md). Nur Darstellung und Bedienung – keine Datenänderung, `Shared/Models.swift`
  unverändert, keine neuen Texte mit persönlichen Inhalten.
- **Bausteine** (`Style.swift`): `ProgressRing` (die Signatur: Verlaufsbogen, runde Enden, füllt sich beim Erscheinen,
  aus bei „Bewegung reduzieren“), `Font.displayTitle/metricDisplay/eyebrow`, `Motion.tap/reveal/page`, `InfoNote`
  (eine Zeile, „Mehr“ am Ende in Teal, der ganze Hinweis ist die Taste). `ScoreRing`, `HeroCard`, `FillRing`,
  `MiniFill`, Kategorie-Kopf-Ring nutzen den Ring.
- **Pakete auf `main`:** Grundlage `2cb0c76`, Woche `ced703b`, Heute `89b84d5`, Blätter `acf80aa`, Ziele/Rückblick
  `44b3c41`, Feinschliff nach CI-Lauf 60 `6d4e1e9` (Werte im Kopf brechen nie um – `ViewThatFits` Spalten → Bezeichnung
  über Wert → untereinander; „gut dabei“ bricht um; „Mehr“ am Textende).
- **CI-Lauf 60** (`44b3c41`): macOS und iOS bauen auf Anhieb; 61 Bilder geprüft. Zwei helle iPhone-Bilder (Erfassen,
  Wochenziele) waren leer – nacheinander aufgenommen, dunkel in Ordnung: Zeitproblem des Simulators, im nächsten Lauf
  gegenprüfen. Der erste Versuch fand 34 min keinen macOS-Runner („capacity constraints“) – neu gestartet.
- **CI-Lauf 61** (`6d4e1e9`, zweiter Versuch – der erste wieder ohne Runner): grün; die drei Korrekturen bestätigt
  (Wochenkopf „Fokus 20 PH · Tage abgeschlossen 3/6 · 1 krank“ nebeneinander, „gut dabei“ zweizeilig, „Mehr“ am
  Satzende). Wieder leere helle iPhone-Bilder, diesmal andere (Archiv, Tag abschließen, Zielseite, Wochenziele) –
  dunkel und am Mac alle vollständig: der Simulator zeichnet kurz nach der Installation nicht rechtzeitig (8 s), kein
  App-Fehler. Abhilfe läge in `scripts/ci/screenshots.sh` (längere Wartezeit im hellen Durchgang) – nicht geändert.
- **TestFlight 1.11.0 (61)** iOS und macOS hochgeladen (Diagnoselauf 11, Stand `4994fdd`; erster Versuch ohne Runner,
  zweiter grün). Bini-Aufgabe 12 in der Checkliste: „Neue Gestaltung ansehen“.
- Testliste: [TESTING.md](TESTING.md) „v13 Gestaltung“.

## Stand v12 (Version 1.11.0, Tour-Version 12)
- Anlass (1. Dez. 2026): 1.10.0 (58) auf TestFlight. Die Jahres- und Quartalsgrundlagen sollen **einmal** in der App
  liegen und jeden Planungs-Prompt von selbst begleiten; dazu eine Null-Regel über einen Zeitraum und ein ruhigeres
  Design. Plan: [TASKS-v12.md](TASKS-v12.md), Design-Prüfung: [DESIGN-v12.md](DESIGN-v12.md).
- **Keine CloudKit-Schemaänderung** (`Shared/Models.swift` unverändert): neue JSON-Datensätze in `AppSetting` –
  `plan.basis.<id>` (Abschnitte), `plan.basis.log` (Änderungsprotokoll, unter demselben Präfix, nie als Abschnitt
  gelesen) und `plan.rule.<id>` (Zeitraum-Regeln), alle in `SettingKeys.all`/`records` (Sicherung, `record`-Zeilen,
  Wiederherstellen, „Zuletzt gelöscht“). CSV bleibt bei 15 Spalten. 1.10.0 übergeht die neuen Schlüssel.
- **Q1 Core (fertig, Tests grün):** `PlanBasis.swift` (Abschnitte, Protokoll, Abschnitt B nach Zielwoche mit
  „gilt ab/bis“, „Demnächst“, „Woche 3 von 13“), `PeriodRule.swift` (Regel, Status aus allen Tagen des Zeitraums –
  nie gespeichert –, Lücken ≠ Verstoß, Zeitraum-Wertung → 0), Prompt A–F mit allgemeinen Grundsätzen (persönliche
  Sätze sind aus dem Code), Berichtszeile, Tour 12 (Karte „Planbasis“), F2 „✓ ab 8“, F11 „Jänner“; `V12Tests.swift`.
- **Q2 Shared + App (dieser Stand):**
  - `Shared/TrackerStore+PlanBasis.swift`: Abschnitte und Regeln lesen (Präfix-Abfragen), sichern, löschen,
    wiederherstellen – jede Änderung mit Protokollzeile (alle Kopien zusammengeführt, Gerät-Art) und `RecordChange`
    für „Widerrufen“; Regelstatus aus IN-Abfragen über die Wochen und Tage des Zeitraums (nur eigene Einträge und
    Markierungen zählen – übernommene Health-Werte, Power-Hours und Werte verbundener Apps lösen nicht aus);
    Prompt-Abschnitte B und E (`planningPrompt`), Berichtszeilen (`reportInput(ruleLines:)` – Stand bis zum Sonntag
    der Woche). Papierkorb listet und leert Abschnitte und Regeln; das Protokoll einer Sicherung wird beim Einspielen
    zusammengeführt.
  - `App/Sources/PlanBasisView.swift`: Einstellungen → Jahresziele → „Planbasis“ (auch „Planbasis bearbeiten…“ unter
    „1 · Prompt kopieren“): Kopf „Stand … · n Änderungen“, Abschnitte nach Art, Editor (Titel, Art, „Ab“/„Bis“ bzw.
    „Am“, Text, Reihenfolge), Löschen mit „Widerrufen“, „Text einfügen“ und „Aus Datei übernehmen…“ (Text, Markdown,
    PDF über PDFKit mit Seitenwahl) als Entwurf zum Prüfen, „Vorschau im Prompt“ (Woche wählbar, kopierbar),
    „Änderungsprotokoll“, „Zeitraum-Regeln“ mit Editor (Kategorie, Zeitraum – Vorschlag Quartal –, Messwert mit
    Schwelle „> 0“, Punkt mit ✗, Beschreibung) und Live-Status.
  - Anzeige der Regel: Zielkarte (Kategorie, Abzeichen rot „Regel ausgelöst“ / „läuft · ohne Verstoß“, „Ø 8,4 → 0
    (Regel ausgelöst am 12.12.)“), Zielseite (Abschnitt „Zeitraum-Regeln“), Zielüberprüfung (Abschnitt und
    „Bericht kopieren“), Wochenbericht (eine Zeile). Status in `.task`, nie im Body berechnet.
  - Tour-Karte „Planbasis“ mit „Ansehen“ (Planbasis auf den Übungsdaten); `-DemoScreen plan-basis` (iPhone und Mac,
    in `Config/ci.env`); neutrale Beispiel-Abschnitte und eine Beispielregel nur in `-Demo` und der Übung
    (`Shared/DemoData.swift`).
  - F8: Widgets verbergen Punkte-Titel, offene Zeilen, Tagesnotiz, Wochenziel-Titel und Messwert-Chips im gesperrten
    Zustand (`.privacySensitive()`); Ring, Anzahl und PH bleiben. F12: automatische Sicherungen am iPhone/iPad in
    Documents/Sicherungen (App „Dateien“, `UIFileSharingEnabled`, `LSSupportsOpeningDocumentsInPlace` = YES), einmal aus
    Application Support verschoben (nur Thalias Sicherungsdateien, nichts gelöscht); Mac unverändert.
  - Version 1.11.0; Doku: IMPORT (neue `record`-Schlüssel, Sicherungsort), ARCHITECTURE, TOUR (Tour 12), TESTING („v12“).
- **Entscheidungen §1.6:** F1 iPad wertet wie der Mac (seit 1.10.0 so) · F2 „✓ ab 8“ (umgesetzt, Regel ≥ 8,00
  unverändert) · F3 Mac „Schließen“ statt × (umgesetzt in Q3) · F4 Sprung zur Kategorie reicht
  (keine Änderung) · F5, F7 nicht in v12 · F6 beobachten · F8 umgesetzt · F9, F10 bleiben · F11 „Jänner“ (Core und
  Monatsliste der Ziele) · F12 umgesetzt · F13 Verlauf nach 10 s ruhig (umgesetzt in Q3) · A: eigene Health-Werte des
  iPhones bleiben im Prompt (keine Änderung) · B: Einspielen einer 1.9.0-Sicherung ohne iCloud wie in 1.10.0.
- **Q3 Design (dieser Stand, nach [DESIGN-v12.md](DESIGN-v12.md)):** alle P1-Punkte außer W5, dazu die sicheren P2-Punkte.
  - **Gestaltungssystem** in `App/Sources/Style.swift`: `Space` (4/8/12/16/24/32), `Radius` (Zelle 6, Steuerelement 10,
    Karte 16), Schriftrollen (`metricHero`, `metricValue`, `metricInline`, `cardTitle`, `sectionTitle`, `rowTitle`,
    `rowDetail`, `rowMeta`, `hint`, `badgeLabel`), Flächen (`surfaceBackground`, `surfaceCard`, `surfaceInset`, `hairline`,
    `onStatusFill`), eine Karte `thaliaCard()` (Mac mit Haarlinie; Kit-`.card()` und `SurfaceCard` nicht mehr benutzt bzw.
    gelöscht), `thaliaPrimaryAction()` ohne Glas (gefüllte Kapsel, groß; `size: .small` in Zeilen),
    `thaliaSecondaryAction()`, `thaliaNumber()`, `SectionHeader` (ersetzt `SectionHeading`), `StatusPill`.
    `Shared/GoalPalette.swift`: Zielfarben als RGB, `ink` (Text, ≥ 4,5 : 1 hell und dunkel), `fill` (hinter Weiß),
    `soft`; `Color.adaptive(light:dark:)` und `Color.soft()` (Watch immer dunkel).
  - **Ruhiger Kopf** (`HeroCard` in Sharing.swift): Karte mit Teal-Hauch, Ring in Teal, Zahl in `.primary`, Fakten als
    Raster; der Verlauf nur noch für PDF/Teilen (`style: .aurora`) und 2,3 s bei einem gefeierten Abschluss. **F13:**
    `AuroraBackground` steht nach 10 s still. Tag/Woche abschließen und Fokus: Kopf in eigener Sektion (A9).
  - **Heute:** Kategorie-Kopf als zarte Zielfarb-Fläche mit gefülltem Schlüssel und Ring in Zielfarbe (kein Verlauf,
    kein Schatten); Markierungsknöpfe ohne Verlauf (gewählt = Markierungsfarbe mit `onStatusFill`, Wort in `badgeLabel`,
    44 pt); Chips ohne Verlauf (gewählt `GoalPalette.fill`); „Weiter: …“ als Sekundärknopf, „Neu in …“ als Textknopf;
    Erfassen-/Ausgabe-Knöpfe und Schritt-Knöpfe ohne Verlauf.
  - **Woche:** ein Kopf + **eine** Karte (Zielbalken, Tage, Kontext); Tagesstreifen in Textstilen, heute zart teal,
    „n offen“ in Statusfarbe; Zellen mit Haarlinie, heute weich hinterlegt, „nicht geplant“ als Punkt (auch Mac-Tabelle).
  - **Ziele:** Jahreskarte mit Zeitraum als zweiter Zeile, „Zielüberprüfung vorbereiten“ als Primärknopf; „Ziel 1“,
    „Ø 4 Wo.“ und Ergebniszeile in `ink`. **Rückblick:** Köpfe gleich, Fußnote zwei Zeilen (der Rest steht in „Wie
    wird gerechnet?“), Statuswörter als Pillen. **Heute im Blick / Ausgaben:** neutrale Kacheln, Symbol in Teal.
    **Wochenziele:** Titel, darunter Menge + Statuspille (der Krank-Hinweis bleibt je Zeile, weil „86 statt 100“ je
    Ziel verschieden ist). Woche abschließen: Zielzeilen mit gefülltem Schlüssel, Zahl in `.primary`.
  - **Blätter:** Einstellungen und Unterseiten mit kleinem Titel; Erfassen-Optionen alle in Teal; **F3:** am Mac
    „Schließen“ als Wort (`SheetCloseButton`), in Tag/Woche abschließen bleibt das × (`symbolOnly`).
  - **Mac:** Heute-Titel „Di, 24. Nov.“, Untertitel „Heute · KW48 · Arbeitstag“, Titelmenü mit „Zu heute“ (⌘T bleibt);
    „Zu heute“-Knopf entfällt; ‹ ›, „Erfassen“ und Spalte nur als Symbol mit `.help` (VoiceOver liest den Namen);
    „Tag abschließen“ einziger Wort-Knopf. Woche ebenso („Diese Woche“ im Titelmenü), Ziele/Rückblick „Erfassen“ und
    „PDF-Bericht“ als Symbol. Seitenleisten-Fuß mit Textstilen statt 9,5-pt-Versalien. `idealWidth` an der Heute-Spalte
    bewusst **nicht** gesetzt (Lauf 44 ohne Wirkung). **Ergebnis CI-Lauf 49:** die kürzere Leiste ändert nichts –
    Heute hält bei 1024 pt weiter 889 pt Detail (Liste 250 + Seite 638), „detail check“ −95. Damit sind Symbolleiste,
    Wunschbreite, Fensterbreite und Spalte „Heute im Blick“ als Ursache ausgeschlossen; verdächtig bleibt die
    Mac-`List` der Kategorie-Seite (NSTableView hält ihre Spaltenbreite). Offen für v13; ab etwa 1130 pt Fensterbreite
    passt Heute ganz.
  - **PDF:** fester Akzent `PDFStyle.accent` (#13707F) statt `Brand.accent` (war beim Rendern Systemblau).
  - **Watch/Widgets:** „Offen“-Zeilen mit Schlüssel in `ink`, Kurztitel, Anzahl rechts; Widgets in Textstilen statt
    9/10/13 pt, Ring und Zahl `.widgetAccentable()`, kein Verlauf außerhalb von „Vollfarbe“.
  - **Umgekehrte frühere Entscheidungen** (DESIGN-v12 §3.11): **v11 P6.15** „Erfassen“ am Mac mit Wort → nur Symbol
    (auch Wochenübersicht und PDF-Bericht); **R60** langer Mac-Titel „Dienstag, 24. November 2026“ → „Di, 24. Nov.“ (das
    lange Datum steckt im Titelmenü und in VoiceOver); **R38** Ring in der iPhone-Titelzeile → entfällt, die
    Zubehörleiste zeigt ihn auf allen Tabs; **v4/V12 „lebendige Köpfe“** → ruhiger Kopf, Verlauf nur noch Teilen/PDF/
    Feiermoment.
  - **Offen aus Q3:** W5 (leeres `iphone-week-light` – liegt an der Aufnahme in `scripts/ci`), K1 (Kopfzeilen von Ziele/
    Rückblick mit Untertitel), Z3/R2 (Diagrammfarben, Achsen- und Balkenbeschriftungen noch 8–9 pt), M6
    (Zeilenstreifen der Mac-Tabelle), Kontrast-Test der Zielfarben im Core (Linux-Test, P2), A11 (Fußnoten kürzen).
    Geprüft: `swiftc -parse` aller Dateien, Core-Tests, dazu eine Typprüfung unter Linux mit nachgebauten
    SwiftUI-/UIKit-/AppKit-Schnittstellen (je ein Lauf für iOS-, Mac- und Watch-Zweig) für `Style.swift`,
    `GoalPalette.swift`, `HeroCard`/`AuroraBackground`, `SheetCloseButton`, `KeyBadge`, `GoodWeekBadge`,
    `MarkOptionButton`, `CategoryChip`, `MiniFill`, `CategoryHeadRing`, `MarkCell`, `GoalBars`, `SummaryTile`,
    `GlanceTile`; die übrigen Änderungen nur `swiftc -parse` – der echte Mac-/iOS-Build folgt in CI.
- **CI:** Lauf 48 (Funktionsteil, `ad76780`) und Lauf 49 (Design, `22d2649`, mit Bildschirmfotos) grün – macOS, iOS
  und watchOS gebaut, 307 Core-Tests. Bilder angesehen: ruhige Kopfkarten, lesbare Zielfarben, Planbasis-Seite
  (`plan-basis`, iPhone und Mac), „Regel ausgelöst“ mit Zeitraum-Wertung auf den Zielen, Mac-Fenster mit „Schließen“;
  kein leeres Bild. Kein CloudKit-Schema-Lauf nötig (`Shared/Models.swift` unverändert).
- **TestFlight:** **1.11.0 (59)** hochgeladen (iOS + watchOS + macOS, `testflight-diagnose.yml` Lauf 9, Commit `22d2649`);
  laut `asc-probe` am 3. Dez. 2026 21:51 UTC iOS und macOS verarbeitet und `IN_BETA_TESTING`. Nächste Build-Nr.: 60.
  Enthält weiter das Health-Teilen (HEALTHSHARE) – nur interne Tester, vor dem App Store TASKS-v11 §1.4.12.
- **Nach 1.11.0 (59), noch nicht auf TestFlight:** Georges `cardio.done` (der Cardio-Teil eines Workouts mit Kraft- und
  Cardio-Teil, George ab 1.3.0) zählt – `ExchangeKind.cardioDone`, Links `app:george:cardio[=<Vorlage>]` („Cardio-Einheiten“,
  Vorlagen aus Georges `source.json`), „Was kommt an“ „Cardio · <Vorlage>“, Planungs-Prompt, Erklärseite, Doku
  ([CONNECTED_APPS.md](CONNECTED_APPS.md), IMPORT); `CardioExchangeTests.swift` (315 Core-Tests). Keine Schemaänderung,
  Format bleibt v1; ältere Builds behalten die Tatsachen als „nicht verwendet“.
- **Nach 1.11.0 (59), Teil 2 – Design-Rest und Audit v12 (4. Dez. 2026), für Build 60:**
  - **Design P2** (`bb1a338`): K1 (Ziele/Rückblick mit Untertitel „Woche n von N · Abschnitt“), Z3/R2 (Diagramm-Achsen
    und -Werte in Textstilen, KW-Achse nur mit der Zahl, Beschriftungen bleiben im Diagramm), M6 (Mac-Tabelle: Streifen
    und Hover in `surfaceInset`/Akzent-Hauch), Statuspillen in den Ergebniszeilen, Kontrast der Zielfarben als Core-Test
    (`GoalColors` in ThaliaCore, `GoalPalette` rechnet damit; `GoalColorsTests`). Offen aus Q3 bleiben **W5** (liegt in
    `scripts/ci`) und **A11** (Fußnoten kürzen).
  - **Audit** (fünf Prüfberichte – Core-Import, Core-Wertung/Berichte, Shared, Bildschirme, Design/Kontrast –, rund 45
    Befunde, jeder am Code nachgeprüft). **Core** (`f0820d4`, `AuditV12ImportTests`, `AuditV12LogicTests`): verrutschte
    Spalten („72,5“ ohne Anführungszeichen) und offene Anführungszeichen werden gemeldet statt still falsch gelesen;
    eine Woche ohne einen lesbaren Punkt ersetzt keinen Plan; abgelehnte Punkte gelten nicht als „entfernt“; Dateien in
    UTF-16 ohne BOM und Windows-1252 (`PlanCSV.decodeFile`); Versionsfelder nie aus riesigen Zahlen; unberührte „Weitere“
    und reine Arbeitsfrei-Pflichten zählen nicht als Fehlbetrag bzw. verfehlte Zusage; offene Wochen zählen Lücken nur
    bis heute; „noch keine Woche ausgewertet“; Wertergebnis-Start aus dem letzten Wert vor dem Zeitraum; deutsche
    Tausenderpunkte; Tour-Vergleich ohne Uhrzeiten. **App** (`0cda3ec`): Mac-Heute-Breite (siehe unten); Erinnerungen,
    Widgets und Kurzbefehle ersetzen kein Blatt mit ungesicherter Eingabe mehr (Meldung statt Verlust); Schlaf und
    Achtsamkeit aus Apple Health ohne doppelt gezählte Überlappung (`TimeIntervals.coveredSeconds`, Test); Erinnerungen
    planen nacheinander; Sicherung von Hand heißt „… von Hand“ und wird nie weggeräumt; Power-Hour-Kurzbefehl fragt
    bei 0 nach; „Heute im Blick“ eines anderen Tages öffnet die gewählte Seite, ⌘0 für einen anderen Tag springt dorthin;
    Widget-Schnappschuss ohne Health-Werte; „Heute im Blick“ listet genau die Seiten von Heute; „KW48 als CSV“;
    Ausgaben-Bearbeitung und Auswahl enden beim Tageswechsel; ein Vorschau-Lauf je eingefügtem Text; abgelaufene
    eigene Kategorie-Wertungen im Papierkorb werden gelöscht; Kontrast: „Entfällt“ deckend, Statuswörter in den
    Markierungsfarben statt Systemgrün/-orange, Zieltext in `ink`, Tageszellen skalieren. 340 Core-Tests.
  - **Mac-Heute-Breite – Ursache gefunden** (CI-Lauf 52, „wide views“): AppKit rechnet die schwebende Seitenleiste
    (238 pt) **zweimal** zur kleinsten Breite des Inhalts – einmal im Split von „Heute im Blick“, einmal im Fenster.
    Heute: Liste 250 + Seite 400 = 651 → 889 → 1127 pt (Fenster 1024 pt, daher −95); Woche: 510 → 748 → 986 pt (passt);
    Lauf 45 mit fester Seitenbreite: 774 → 1012 → ~1257 pt. Der Heute-Stapel meldet jetzt keine eigene Mindestbreite
    (`.frame(minWidth: 0, …)`), das Fenster behält seine 900 pt; „Heute im Blick“ als Spalte wieder ab 980 pt Platz
    (statt 1150).
  - **Bestätigt in CI-Lauf 56** (`0cda3ec`, macOS + iOS grün): bei 1024 pt Fenster „detail check … = 8“ auf Heute,
    Ziele, Rückblick und den übrigen Mac-Bildschirmen (vorher −95). Die Woche meldet weiter −224, wie schon vor der
    Änderung – im Screenshot passt die Tabelle ganz (vermutlich zählt die Messung dort die Fläche unter der schwebenden
    Leiste mit).
  - **TestFlight 1.11.0 (60)** am 4. Dez. 2026 hochgeladen, iOS und macOS (Diagnose-Lauf 10, Commit `720b11d`).
  - **Nach Build 60** (`c37e6f2`, aus den Screenshots von Lauf 56): der Abschnittsname einer Trennlinie bleibt im
    Diagramm – im Rückblick war „Abschnitt 2“ oben abgeschnitten, auf der Zielseite lief er in den Titel
    „Wochenwertung“; die Trennlinie unter „Tag abschließen“ beginnt am Rand der Zeile statt mitten darin (Mac).
    Bestätigt in CI-Lauf 57 (macOS + iOS grün, Screenshots Mac und iPhone).
  - **Bewusst verschoben** (selten oder größerer Umbau): Punkt-Codes zweier Geräte, die gleichzeitig denselben neuen
    Punkt anlegen (Codeformat betrifft Prompt und CSV); Wiederherstellen einer Sicherung löscht das Änderungsprotokoll
    (`PlanChange`); Import-Geschwindigkeit sehr großer Dateien; `weekContext` im Body von Ziele/Rückblick; doppelte
    Hilfsfunktionen; Diagramme mit „KW45“ ohne Jahr als x-Wert (nur bei mehr als 52 Wochen sichtbar); W5; A11.

## Stand v11 (Version 1.10.0, Tour-Version 11)
- Anlass: Gesamtprüfung nach 1.9.0 (57) am 23. Nov. 2026 (Code, CI-Screenshots von Lauf 37, Startprotokolle) – 136
  Befunde, je zweimal gegengelesen, dazu Binis Entscheidungen: „über 8“ zählt ab 8,00; Schonfrist-Woche und Notiz am
  abgeleiteten Haken bestätigt; Finn liefert Vermögen bei jeder Änderung und alles einzeln wählbar (auch Kontostände);
  Health am Mac und auf der Watch als „Variante B“ – nur in der TestFlight-Version. Plan, Regeln und alle Abweichungen:
  [TASKS-v11.md](TASKS-v11.md) („Nachträge“ am Ende).
- **Keine CloudKit-Schemaänderung** (`Shared/Models.swift` und `tools/schema-from-models.py` unverändert): neue
  JSON-Schlüssel in `AppSetting` – `rescore.<Woche>` (Bitte ans iPhone, neu zu werten), `sync.build.<installID>`
  (Version je Gerät), `backup.last` (letzte Sicherung von Hand, alle Geräte), `hshare.state` / `hshare.<Tag>` (nur
  TestFlight) –, keiner in `SettingKeys.all` (nie in Sicherung, `record`-Zeilen oder den Präfix-Abfragen der Woche);
  neues JSON-Feld `list.item` → `startAt`; neue CSV-Zeilen `sicherung`, `wertung`, `change`; das Austauschformat bleibt
  v1 und wächst nur (Kennzahl `account_balance`, Katalog-Feld `source`). Ältere Builds übergehen alles davon.
- **Alle neun Pakete umgesetzt** (Runden 1–4; Einzelheiten und Abweichungen in TASKS-v11 „Nachträge“):
  **P1 Core** (strenge Zahlen ohne Absturz, Zeitziele über Mitternacht, Zielwörter wie „spätestens“, PH in Minuten,
  Stellen je Einheit, Anzeige-Rundung in Richtung des Vergleichs, verpasste Wochenquote am leeren letzten Tag,
  Grenz-Ergebnisse, Leseliste „zählt für“ und „Schon gelesen bis Seite“, Tempo-Status `PaceStatus`, Trend ab 4 Wochen,
  datierte Erinnerungen, Versions-Tor, Tour 11, Finn-Kennzahl `account_balance`, neue Datei `HealthShare.swift`);
  **P2 Shared** (wer wertet, Anfragen ans iPhone, Schutz frisch installierter Geräte, Wartung ohne Undo, Zusammenführen
  begrenzt, erster Abgleich `SyncProgress`, Speicherfehler sichtbar, schnellere Wochen-Leser);
  **P3 Sicherung und Import** (Zeilen `sicherung`/`wertung`/`change`, Zieljahr in der Sicherung, ein Zahlenleser,
  Urlaub bleibt, Widerrufen nach dem Nachtragen, große Dateien abseits gelesen, „Sicherung erstellen…“, wöchentliche
  automatische Sicherung, neue Datei `App/Sources/Backups.swift`);
  **P4 App-Rahmen, Mac, System** (Inspektoren nur, wenn sie passen, Hauptfenster für Menübefehle und Erinnerungen,
  Kürzel, Menüleiste mit „Widerrufen“, Sicherung im Ablage-Menü, Gesendet/Empfangen, Geräte mit Version, Sync-Zeile,
  Übung ohne Echtes, Zieljahr mit „Zieljahr sichern“, neue Datei `App/Sources/BackgroundGrace.swift`);
  **P5 Heute, Erfassen, Tag abschließen**; **P6 Woche, Abschluss, Rückblick, PDF**; **P7 Ziele, Leseliste, Verbundene
  Apps**; **P8** Finn-Auftrag und Doku (Runde 1), Watch, Widgets, Siri (Runde 3b); **P9 Health teilen** (nur TestFlight,
  neue Dateien `Shared/HealthShareStore.swift`, `App/Sources/HealthShareSettings.swift`).
- **Wer wertet abgeschlossene Wochen** (§1.3, [SYNC.md](SYNC.md)): das iPhone wertet nach seinem ersten Abgleich wie
  bisher. Mac, Watch und iPad werten selbst nur nach eigener Eingabe, nur Wochen ohne Health-Fortschrittspunkt (oder
  geteilt abgedeckt), nur nach ihrem ersten Abgleich und nur, wenn jedes Gerät der letzten 30 Tage 1.10.0 hat – und
  schicken dem iPhone immer eine Anfrage `rescore.<Woche>` (höchstens 8 je Lauf, nach 10 Minuten gelöscht). Abschließen
  dort schickt eine Anfrage mit `force` (auch für eingefrorene Wochen), ebenso „Am iPhone neu berechnen“. Eingang,
  Zusammenführen, Nachtragen und Import werten dort nie; schließt ein Import eine Health-Woche ab, bleibt sie dort ohne
  eigene Note, bis das iPhone sie wertet. Eine frische Installation wertet Health-Wochen, die vor ihr
  endeten, nicht neu – auch nicht auf Anfrage oder beim Einspielen einer Sicherung („Neu berechnen“ von Hand geht weiter). Vor dem ersten Abgleich wertet kein
  Gerät von selbst und trägt keine Kategorie-Noten nach. Das iPad wertet wie der Mac (§4 F1 ohne Antwort).
  `SyncDevice.firstV11Build = 58` – die nächste TestFlight-Build-Nr. von 1.10.0; ein Build aus Xcode meldet Build 1 und
  zählt wie eine alte Version.
- **Einmaliges Neuwerten:** P1.2, P1.3, P1.9, P1.11 und P1.12 ändern Regeln. Nicht eingefrorene abgeschlossene Wochen
  bekommen die neue Note beim nächsten regulären Neuwerten (das iPhone nach dem Abgleich, die letzten drei abgeschlossenen
  Wochen) – sie können sich einmal leicht ändern; eingefrorene bleiben, bis jemand „Neu berechnen“ drückt. Der
  Tour-Schritt „Genauer gerechnet“ sagt das. Die Demo-Noten sind dieselben wie in 1.9.0 (Test V11 C6).
- **Was 1.9.0 anders rechnet** (§0.2): Nacht-Zeitziele („≤ 00:30“, „23:00–00:30“ – 1.9.0 rechnet sie verkehrt);
  „spätestens 23:00“ (1.10.0 ≤, 1.9.0 ≥); eine verpasste Wochenquote, deren letzter Tag leer blieb (1.9.0 lässt sie
  fallen); „10 Bücher“ mit einem zugeordneten Hörbuch (1.9.0 zählt nur das zugeordnete); „Schon gelesen bis Seite“
  (1.9.0 behält das Feld, rechnet ohne); Zähl-Ergebnisse mit „höchstens“ (1.9.0 zeigt „erreicht“ zu früh). 1.9.0
  speichert außerdem nach jedem Import die Note der letzten 3 abgeschlossenen Wochen neu – darum werten Mac, Watch und
  iPad erst, wenn alle Geräte 1.10.0 haben, und TESTING v11 beginnt mit „alle Geräte auf 1.10.0“.
- **Was 1.9.0 anders liest** (P3): die Zeilen `sicherung`, `wertung`, `change` und die `record`-Zeilen für Zieljahr
  und Katalog-Schalter stehen dort unter „Nicht gelesen“; die Uhrzeit eines einzelnen Werts übergeht 1.9.0, „1.1250“
  liest es richtig. Neu in 1.10.0: „8.000“ in einer CSV heißt 8 (mit Hinweis „Tausenderpunkt?“), 1.9.0 las 8000.
  Kontostände aus Finn behält 1.9.0 als „nicht verwendet“ im Eingang.
- **Was 1.10.0 anders zeigt** (nur Anzeige, keine Note): Wochenziele und Ergebnisse in einer Farbe je Stand
  (`StatusTint`) mit „im Plan“, „hinter dem Plan“, „noch offen“, „nicht erreicht“, Grenzen „im Rahmen“ / „überschritten“
  (nie „erreicht“), Ergebnisse „auf Kurs“ / „im Rückstand“ / „zu schnell“ / „eingehalten“; anteilige Ziele ohne
  Hundertstel („150 von 86 Stk.“); Stellen je Einheit („0,25 PH“, „6 Stk.“); der Bericht nennt dieselben Wörter wie die
  App; Trend erst ab 4 gewerteten Wochen; „gleich gewichtet“ statt einer festen Prozentzahl je Ziel; eingefrorene Wochen zeigen überall ihre
  gespeicherte Note („Nach heutigem Stand“ nur als zweite Zeile); Ergebnisse mit Pokal statt Zielflagge; das Teilen-Bild
  einer laufenden Woche sagt „Zwischenstand“ (Ring „bisher“), ein Krank-Tag „–“ mit „Krank“; Fokus „noch 0,8 PH
  offen“ und „6 / 8 PH“, in vergangenen Wochen „Wochenziel“; „Tag abschließen · n bleiben offen“, der Titel ohne Jahr
  („Sonntag, 22. November“); „Diese Woche noch“ mit „0 von 1 · Rest zählt halb (krank)“; Wochenziele mit Bereich oder „=“ „erreicht“ genau dann,
  wenn der Wert im Ziel liegt (wie der Bericht); eine vollständige Kategorie
  ohne Wertung zeigt ✓; ein Klick in ein Wertfeld schreibt keinen Wert mehr. PDF-Bericht: „Wochen abgeschlossen“ n/n
  über alle Wochen (die laufende zählt offen), „Tage abgeschlossen“ ohne Krank- und Urlaubstage, Noten mit bis zu zwei
  Stellen. „Woche wieder öffnen“ hat „Widerrufen“ und fragt bei einer eingefrorenen Woche zuerst; der Wochenabschluss
  hat die Sicherungs-Zeile und „Diese Woche läuft noch bis Sonntag.“; der Rückblick zeigt „n/total Ziele bewertet“ nur,
  wenn Ziele fehlen; der bewegte Verlauf pausiert im Hintergrund, das Feiern endet nach 2,3 s. Leseliste „Gelesen in
  Abschnitt 2: …“; auf den Zielkarten ist der Schritt zur laufenden Woche gestrichelt und blasser. Watch mit „⇄ …“,
  Zielen und „Arbeitsfrei“; Widgets mit Messwert-Chips.
- **Mac-Layout** (P4.1, löst die Notiz aus v7 unten): „Heute im Blick“ und „Wochenübersicht“ zeigen sich als Spalte nur,
  solange sie passen – gemessen wird der Platz neben der sichtbaren Seitenleiste (`AppModel.roomWidth` = Fenster minus
  Seitenleiste, nie die gemessene Detailspalte: die war in CI-Lauf 38 mit 1117 pt breiter als das 1024-pt-Fenster),
  Heute braucht 1150 pt, Woche 1000 pt (Heute belegt am Mac ohne Spalte rund 890 pt, die Wochentabelle rund 750 pt),
  je ±20 pt; die gespeicherte Wahl bleibt. Passt die Spalte nicht, öffnen ⌘0, Symbolleistenknopf, Tagesring,
  Seitenleisten-Karte und ⌥⌘0 sie als Blatt. Das Mindestfenster bleibt 900 pt. Am Mac stehen Heute-Liste (250 pt, nicht
  mehr ziehbar – Abweichung von P4.1 (2) „HSplitView bleibt“) und Seite nebeneinander; eine Punktzeile zeigt die Knöpfe
  ab 640 pt neben dem Titel, sonst flach darunter. Ergebnis der CI-Läufe 38–46 bei 1024 pt: Woche, Ziele, Rückblick und
  Einstellungen passen; **Heute ist noch rund 95 pt zu breit** (vorher 323 pt) – Seitenleiste und Kopf der Kategorie
  sind am Rand angeschnitten, alle vier Markierungsknöpfe sichtbar. Die Ursache steckt in AppKit (die Spalte hält rund
  890 pt, auch wenn der Inhalt schmaler sein könnte); ab etwa 1130 pt Fensterbreite passt Heute ganz. Offen für v12.
  Prüfen in `mac-log.txt`: „diag: detail check at 8 s: window W − sidebar S − detail D = R“, R ≈ 0. Dazu: Menübefehle, Erinnerungen
  und Kurzbefehle holen das Hauptfenster (auch wenn nur Einstellungen offen sind), ein „Zu heute“ ⌘T (⇧⌘T entfällt),
  ⌥⌘J, ⌥⌘L, ⌥⌘0, Darstellung → „Seitenleiste ausblenden“, Ablage → „Sicherung erstellen…“, Tasten 1–4 ohne Klick.
- **Erinnerungen** (P4.17): Morgen, Abend und Woche sind datierte Mitteilungen für die nächsten 7 Tage; die
  wiederholenden aus 1.9.0 gehen beim ersten Start. Kein Morgen an Krank-/Urlaubstagen; eine abgeschlossene Woche
  bekommt keinen „Wochenabschluss“ (ohne Plan der nächsten Woche statt dessen „Nächste Woche planen“); die Erinnerung
  am Montag öffnet die Vorwoche. Alle enden nach etwa 7 Tagen ohne Öffnen von Thalia.
- **Sicherung** (§1.6, P3.13): „Sicherung erstellen…“ (Einstellungen → Deine Daten, Mac: Ablage) baut die CSV abseits
  des Hauptthreads; „Letzte Sicherung … am iPhone“ gilt für alle Geräte (`backup.last`). iPhone und Mac legen jede Woche
  selbst „Thalia Sicherung JJJJ-MM-TT.csv“ in Application Support/Sicherungen ab (nur iCloud/lokal, nach dem ersten
  Abgleich, nie Demo/Übung – die zeigen auch keine echten Dateien und kein „automatisch: …“; 4 neueste + je Monat eine für 6 Monate; nach einer auffällig kleinen Datei wird nicht
  aufgeräumt). Der Wochenabschluss mahnt, wenn 30 Tage kein Gerät von Hand gesichert hat. Ein Import ist eine
  Speicherung und zählt als Wartung: das iPhone wertet die abgeschlossenen Wochen, die er ändert (auch Archiv-Noten),
  Mac, Watch und iPad fragen nur das iPhone (`rescore.<Woche>`); die `wertung`-Zeilen behalten die gespeicherten Noten,
  das Zieljahr füllt nur auf (mit sehr altem Zeitstempel – ein später über iCloud ankommendes echtes Zieljahr gilt). „Widerrufen“ gibt es auch nach „Vergangene Woche nachtragen“ (abgeschlossene Wochen,
  deren Tage oder PH zurückgehen, werden neu gewertet). „KW… als CSV“ und der Planungs-Prompt lesen nur diese
  Woche; Dateien über 200 KB stehen im Import als eine Zeile, die Vorschau entsteht abseits des Hauptthreads.
- **Health teilen (nur TestFlight):** Am iPhone (oder iPad) schaltet Einstellungen → Apple Health → „Health-Werte mit
  Mac und Watch teilen“ das Teilen ein (Standard aus, je Gerät, nur sichtbar, wenn das Tor `.allowed` ist: Debug oder
  TestFlight). Dann schreibt genau ein Gerät `hshare.state` und je Tag `hshare.<Tag>` (JSON in `AppSetting`, keine
  Schemaänderung, nie in `SettingKeys.all`, nie in Sicherung, Austausch, Katalog). Geteilt werden die übernommenen
  Health-Werte (`counted`) von heute und den 34 Tagen davor und die Health-Vorschläge (`read`) nur für heute und die 2
  Tage davor. Geschrieben wird nach jedem Übernehmen oder Entfernen (auch ⌘Z/Schütteln), bei jedem Aktivieren und beim
  Tageswechsel, nur bei Änderung und ohne Undo; `read` höchstens alle 30 min. Mac, Watch und iPad zählen die geteilten
  Werte wie übernommene (eigene Werte gehen vor), werten abgedeckte Wochen selbst wie das iPhone und zeigen sie nur
  lesend mit „aus Health am iPhone“ (bzw. „am iPad“, wenn das iPad teilt) – auch unter „Heute eintragen“ der
  Wochenziele; die Zielüberprüfung am Mac zeigt die geteilten Werte. Prompts (Planungs-Prompt, „Bericht kopieren“ der
  Zielüberprüfung) nehmen geteilte Werte nicht mit; der Wochenbericht zeigt sie wie am iPhone. Abgedeckt ist ein Tag
  nur bis 34 Tage vor dem eigenen heute. Ein zweites Gerät, das einschaltet, übernimmt nach Rückfrage; das erste schaltet
  sich selbst ab. Ausschalten löscht alle geteilten Tage. Das Tor hat drei Zustände (App-Transaktion: Sandbox/Xcode →
  erlaubt, App Store → verweigert, sonst unbekannt); ein App-Store-Build löscht beim Start und nach jedem Abgleich alle
  `hshare.`-Datensätze und schreibt den Zustand aus, ein offline gestartetes TestFlight-iPhone löscht nichts. Kommt der Zustand per Abgleich, folgen die Datenschutz-Texte am
  Mac, auf der Watch und am iPad sofort; ein Gerät, dessen Teilen anderswo übernommen oder beendet wurde, schaltet sich
  gleich nach dem Abgleich ab. Mac, Watch und iPad löschen höchstens einmal am Tag geteilte Tage, die älter als 35 Tage
  sind – die Watch auch, wenn sie im Hintergrund weiterläuft. Solange das Teilen im Build ist, geht der Build nur an
  interne TestFlight-Tester.
- **Vor App-Store entfernen – Pflicht vor jedem Einreichen eines Builds zum App Store** (§1.4.12; die Liste mit allen
  Stellen steht in [TESTING.md](TESTING.md) am Ende von „v11“): (a) `grep -rn HEALTHSHARE App Shared Watch Packages
  Config` – 196 Zeilen (Stand 1.10.0) in SettingsView 7, AppModel 18, Editors 7, CloseDayView 1, TodayView 8,
  GoalsView 2, GoalResults 1, ConnectedApps 2, CloseWeekView 1, Glance 1, Services 2, HealthShareSettings 14,
  HealthShareStore 39, WeekReader 2, WeekContext 13, TrackerStore 7, ThaliaWatchApp 7, WatchValues 6, Core
  HealthShare.swift 13, ThaliaTour.swift 2, V11Tests 40, V11BackupTests 2, Config/ci.env 1 – jede Stelle entfernen bis auf die Bereinigung;
  (b) `App/Sources/HealthShareSettings.swift` löschen, in `Shared/HealthShareStore.swift` und
  `Packages/ThaliaCore/Sources/ThaliaCore/HealthShare.swift` nur Tor und Bereinigung behalten (eine Präfix-Abfrage
  beim Start, bleibt dauerhaft); (c) Core-Tests bis auf Schlüssel- und Bereinigungs-Tests löschen; (d) die Absätze in
  TESTING, STATUS, SYNC und TOUR streichen; (e) App-Review-Notiz: keine Gesundheitsdaten in iCloud. Vor dem ersten
  Einreichen klären, ob die App-Prüfung in der Sandbox läuft (dort wäre das Tor offen).
- **Offene Fragen an Bini** ([TASKS-v11.md](TASKS-v11.md) §4) – jede hat eine Regel, die ohne Antwort gilt; v11 ist so
  gebaut:
  F1 iPad oder zweites iPhone selbst werten lassen? – ohne Antwort: iPad wie Mac.
  F2 „✓ über 8“ oder „ab 8“? – ohne Antwort: „✓ über 8“ bleibt, Fußnoten und Tour sagen „ab 8,00“.
  F3 Mac „Schließen“ statt ×? – ohne Antwort: × bleibt.
  F4 Watch direkt auf Seite 1 abhaken? – ohne Antwort: der Sprung zur Kategorie reicht (Erledigtes ist gedämpft).
  F5 Notizen und Lesen auf der Watch? – ohne Antwort: nichts davon in v11.
  F6 Komplikation zu alt? – ohne Antwort: kein Push vom iPhone; zwei Wochen beobachten.
  F7 Siri für Notiz, Seiten, Abhaken? – ohne Antwort: nichts davon in v11.
  F8 Titel und Notizen auf dem Sperrbildschirm ausblenden? – ohne Antwort: wie bisher sichtbar.
  F9 Größere Schrift? – ohne Antwort: bleibt.
  F10 Rückgabewert von „Stand des Tages“? – ohne Antwort: bleibt, die Beschreibung erklärt ihn.
  F11 „Jänner“ oder „Januar“? – ohne Antwort: bleibt gemischt.
  F12 Sicherungen in „Dateien“ / iCloud Drive? – ohne Antwort: nur Application Support.
  F13 Bewegter Verlauf nach 10 s zur Ruhe? – ohne Antwort: bleibt bewegt (im Hintergrund pausiert).
  Entschieden (§1.1): „über 8“ zählt ab 8,00, gerundet auf zwei Stellen; Schonfrist und Notiz am abgeleiteten Haken
  bestätigt (23. Nov. 2026). Weiter offen aus v10: die Darwin-Benachrichtigung zwischen Mac-Apps.
- **Aufgaben für Bini:** zuerst alle Geräte auf 1.10.0, dann TESTING.md „v11“. Den neuen Finn-Auftrag
  ([CONNECTED_APPS.md](CONNECTED_APPS.md) 3.4) erst in Finns Sitzung geben, wenn 1.10.0 auf `main` ist; Theo, George und
  Nina ersetzen, falls schon gebaut, nur ihre kopierte `ExchangeFormat.swift` (nur Zusätze). Die Fragen F1–F13
  beantworten, wo die Regel ohne Antwort nicht passt.
- Geprüft lokal: Core-Tests 285 in 65 Suiten grün (Docker `swift:6.2-noble`; neu `V11Tests.swift` C1–C18 und
  `V11BackupTests.swift`, 28 Tests in 8 Suiten; vorher 207), `swiftc -parse` aller App-, Shared-, Watch- und
  Widgets-Dateien (`scripts/ci/local-check.sh`) und eigens `WatchWidgets/Sources/*.swift`. Jedes Code-Paket hat seine
  Dateien gegen nachgebildete Apple-Module typgeprüft (iOS- und macOS-Zweige je eigens, Watch- und Widget-Ziele mit
  ihrer eigenen Dateiliste) und mit einem absichtlich eingebauten Fehler gezeigt, dass die Prüfung die Dateien sieht.
  Verhaltensprüfungen in Shared mit nachgebildetem SwiftData: P2 (wer wertet, Anfragen, Neuinstallation, Undo,
  Zusammenführen, erster Abgleich – 222 Prüfungen samt v10), P3 (Sicherung hin und zurück auf iPhone und Mac, dieselbe
  Datei auf zwei Geräten, Widerrufen), P7 (Zielverläufe aus den Plänen = Store), P9 (Teilen, Leser, Übernahme, Tor
  `.unknown`/`.denied`, Undo – 55 Prüfungen); App-Verhalten von P3, P4 und P9 ebenso. Die HEALTHSHARE-Prüfung findet
  keine unmarkierte Stelle. SwiftUI, das Aussehen, CloudKit-Ereignisse, HealthKit und `AppTransaction` sind dabei nur
  nachgebildet – das echte SDK prüft erst CI am Mac, das Verhalten das Gerät (TESTING v11).
- Noch offen in v11 (Einzelheiten TASKS-v11 „Nachträge“): ein ✓-Tipp auf iPhone und Mac im TestFlight-Build mit
  `os_signpost` um `WeekContext.init` messen – einen Wochen-Speicher erst, wenn ein Tipp dann noch > 30 ms kostet (P5.1);
  §1.4.12 vor dem App Store; Mac-Heute bei 1024 pt noch rund 95 pt zu breit (P4.1, siehe „Mac-Layout“, offen für v12).
- CI-Läufe 38–47 grün (macOS + iOS + watchOS gebaut, 285 Core-Tests). Lauf 38 war der erste Bau gegen das echte SDK und
  ging ohne Fehler durch; die Läufe 39–47 galten der Mac-Breite (P4.1). Screenshots angesehen: neu `goals`, `review`,
  `close-week`, `settings`, `backup`, `health` (iPhone) und `review`, `settings` (Mac); `mac-goal-detail` und
  `mac-reading` zeigen jetzt die Unterseiten (P7.12). `iphone-focus-light` war in Lauf 38 einmal leer (Aufnahme zu früh,
  dunkel passt; siehe P1.21). Kein CloudKit-Schema-Lauf nötig (`schema.ckdb` und `Shared/Models.swift` unverändert).
  TestFlight: **1.10.0 (58)** hochgeladen (iOS + watchOS + macOS, `testflight-diagnose.yml` Lauf 8, Commit `7a5f56c`);
  laut `asc-probe` am 24. Nov. 2026 07:49 UTC iOS und macOS verarbeitet und `IN_BETA_TESTING`. Nächste Build-Nr.: 59.
  Der Build enthält das Health-Teilen (HEALTHSHARE) – nur an interne Tester, vor dem App Store §1.4.12.

## Stand v10 (Version 1.9.0, Tour-Version 10)
- Anlass: „Thalia Korrekturen v8“ vom 22. Nov. 2026 ([TASKS-v10.md](TASKS-v10.md), vor der Umsetzung von drei
  Prüfern gegengelesen): Jahresziele klarer eintragen und abhaken, Bücher erfassen, rückwirkend eintragen,
  Abschnitte als Versionen der Jahresziele, andere Binisoft-Apps liefern Daten. Abweichungen vom Plan stehen dort in
  „Nachträge (Umsetzung)“.
- **Keine CloudKit-Schemaänderung:** alles Neue ist JSON in `AppSetting` unter eigenen Präfixen (`goal.result.`,
  `goal.entry.<Tag>.`, `goal.segment.`, `list.item.`, `list.progress.<Tag>.`, `link.rule.`, `x.<quelle>.<Tag>`,
  `x.sources`, `score.<Woche>`, Schalter `exchange.catalog`); ältere Builds übergehen die Schlüssel, unbekannte
  Quellen bleiben als `MeasureSource.other` unverändert.
- **P1 Core – fertig:** `SettingRecord` (unbekannte Felder bleiben), Ergebnisse (`GoalResult`, `GoalEntry`,
  `ResultProgress`), „Wochen über 8“ (`GoalTrack`, gerundet ab 8,00), Leseliste (`ListItem`, `ListProgress`,
  `ListMath`), Abschnitte (`GoalSegment`, `Segments`), Austausch-Format v1 (`ExchangeFormat.swift`, zum Kopieren für
  die anderen Apps) und die Wirkung (`ExchangeDerivation`, `LinkRule`), `MeasureSource.app` / `.list`,
  `Measures.merged`, CSV-Zeile `record`, Prompt-Block „Jahresziel-Ergebnisse“ und Link-Regel, Quelle der Vorwoche beim
  Import, Tour 10, Demo-Daten (`DemoV10.swift`, Fixtures unter `Tests/ThaliaCoreTests/Fixtures/exchange`). Tests
  B1–B9 in `V10Tests.swift`.
- **P2 Shared – fertig:** `Shared/TrackerStore+Records.swift` (Datensätze lesen mit Prädikat, speichern, löschen,
  Papierkorb, Widerrufen, Abschnitt beginnen als eine Undo-Gruppe, Einfrieren, `score.` speichern und einmal
  nachtragen), `Shared/ExchangeInboxReader.swift` (`ExchangeScan`, `ExchangeFolders`, `ExchangeMonitor`: App Group
  lesen, Eingang, Katalog schreiben, Entitlement-Prüfung am Mac, Auslöser; nicht auf der Watch), WeekContext v10
  (Abschnitt, Ergebnisse, „Wochen über 8“, abgeleitete Einträge, Arbeit und Haken), WeekReader-Abfragen,
  Export/Backup mit `record`-Zeilen, v9-Abfragen mit Präfix-Prädikat.
- **P3a App – fertig** (Ziele, Leseliste, Abschnitte): neu `App/Sources/GoalResults.swift`, `ReadingList.swift`,
  `Segments.swift`; Ziele-Seite mit Jahreskarte „Abschnitt 2 · seit KW50 · Woche 3“ und Menü ••• (Jahresziel
  eintragen…, Lesen…, Leseliste, Jahresziele bearbeiten, Neuen Abschnitt beginnen…), Ergebnisse, „✓ über 8“ und
  „Wochen über 8“, Messwert-Chips, „Gerade dabei“, frühere Abschnitte; Zielseite mit Ergebnissen und Einträgen,
  „Messwerte diese Woche“ und Zeitraum „Abschnitt“; Zielüberprüfung mit Auswahl Abschnitt/Zieljahr, den Ergebnissen
  und „Neuen Abschnitt beginnen…“; Einstellungen → Jahresziele mit Abschnitten; Rückblick mit Abschnittsgrenzen;
  PDF-Zeitraum „Aktueller Abschnitt“; Woche: „✓ über 8“ am Kategorie-Kopf und „Neu berechnen“ für eingefrorene
  Wochen.
- **P3b App – fertig** (verbundene Apps, Heute, Editoren, Tour): neu `App/Sources/ConnectedApps.swift` –
  Einstellungen → Erfassen → „Verbundene Apps“ (je App „Zuletzt gesehen“, Format, Meldungen der letzten 30 Tage;
  „Ohne Zuordnung · …“ mit Kategorie-Auswahl → Zuordnung in Thalia; Zuordnungen mit Herkunft „aus Theo“ / „in
  Thalia“ und „Zuordnung prüfen“; „Was kommt an · letzte 7 Tage“; „Thalia-Katalog bereitstellen“; „Auf diesem Gerät“
  mit „Jetzt nachsehen“). `ExchangeMonitor` läuft für den echten Speicher (iPhone, iPad, Mac; nie `-Demo`, Übung,
  Watch), aktiv/inaktiv über die App-Benachrichtigungen; 8 s nach dem Start einmal `backfillCategoryScores()` und in
  Debug-Builds `verifyPrefixQuery()`. Heute: Power-Hours „aus Theo“ (nur lesen) mit „Übernehmen“, „Aus anderen Apps ·
  ohne Zuordnung“ mit „Übernehmen in …“, Haken „⇄ George · Push“ unter dem Punkt, „aus Nina“ am Messwert, ein
  Messwert mit Quelle Leseliste zeigt „Lesen“ statt − / +; Fokus „Aus anderen Apps“; Ausgaben-Zeilen „aus Finn – in
  Finn ändern“ (Heute und Fenster „Ausgaben“). Messwert-Editor „Quelle“ (Manuell, Power-Hours, Apple Health,
  Leseliste, Verbundene App → App → Art → Eintrag; eine unbekannte Quelle bleibt unverändert) und „Jahresziele“
  („zählt für …“, auch in Heute → Wochenziele und im Fenster „Wochenziele“); Punkt-Editor und Punkt-Details mit der
  Verknüpfung; eine Notiz behält einen abgeleiteten Haken. „Erfassen“ → „Jahresziel eintragen“ / „Lesen“; die
  AppSheet-Fälle für die P3a-Fenster; „Zuletzt gelöscht“ mit Ergebnissen, Leseliste und Abschnitten; vier
  Erklärseiten; Tour-Karten v10 mit „Ansehen“; `-DemoScreen goal-detail | reading | connected-apps` (in
  `Config/ci.env` für iPhone und Mac); Version 1.9.0 (`Config/Base.xcconfig`).
- **P4 Doku – fertig:** [CONNECTED_APPS.md](CONNECTED_APPS.md) (wie es funktioniert, Binis Aufgaben in Reihenfolge,
  je ein vollständiger Auftrag für Theo, George, Nina, Finn und weitere Apps, offene Fragen), [IMPORT.md](IMPORT.md)
  (`link`-Werte `app:` / `list:`, Zeile `record`), [ARCHITECTURE.md](ARCHITECTURE.md),
  [HANDBOOK_PROPOSALS.md](HANDBOOK_PROPOSALS.md) (Vorschläge 31–35), [TOUR.md](TOUR.md) (Tour 10),
  [TESTING.md](TESTING.md) „v10“. Die Bezeichnungen sind mit den Bildschirmen von P3 abgeglichen; P3b hat
  TOUR.md („Ansehen“), TESTING.md „v10“ (Heute, Ausgaben, Editoren, „Verbundene Apps“, Papierkorb, Tour) und diese
  Notiz nachgezogen. In der App heißen die Tatsachen der Austauschdateien „Meldungen“ („12 Meldungen an 9 Tagen ·
  letzte 30 Tage“).
- **Lückenschluss nach der Prüfung – fertig** (Einzelheiten: [TASKS-v10.md](TASKS-v10.md) „Lückenschluss“):
  `x.sources` aus allen Kopien und beim Backup zusammengeführt; Kopien eines Tages überall gleich gewählt; nur
  Tatsachen mit `origin: app` im synchronisierten Eingang (auch aus `record`-Zeilen); geleerte Haken in Backup und
  Wochen-Schnappschuss; Zusammenführen einer Markierung behält einen geleerten Wert; Schonfrist für die Woche vor einem
  neuen Abschnitt (erste Woche); Art eines Buchs geändert → Neuwertung; Nachtragen der Kategorie-Noten je Woche und
  nach jedem Abgleich; Ziel und neue Ergebnisse für einen geplanten Abschnitt; kein zweiter Abschnitt in derselben
  Woche, doppelte löschbar; unbekannte Felder in Schnappschüssen; Bezeichnungen alter Wochen im Wochenblatt; Leseliste
  auf Watch, in „Messwert eintragen“ und den Kurzbefehlen nur über „Lesen“; Wochenberichte mit
  „Jahresziel-Ergebnisse“; „Buch hinzufügen“ in „Lesen“; Import-Hinweis für eingefrorene Wochen; Lesefehler bleiben
  sichtbar, Dateien über 256 KB ausgelassen; Kennzahlen ohne „Eintrag“; Namen aus `source.json`.
- Tour 10: vier Karten `since: 10` – „Ergebnisse und Wochen über 8“, „Leseliste“, „Abschnitte“ (nach „review“),
  „Verbundene Apps“ (nach „everywhere“); 21 Karten in der ganzen Tour.
- Geprüft lokal: 207 Core-Tests in 39 Suiten grün (Stand nach dem Lückenschluss; davor 195 in 36) (Docker `swift:6.2-noble`) und `swiftc -parse` aller App-Dateien
  (`scripts/ci/local-check.sh`); Shared gegen Stub-SwiftData im Docker typgeprüft, 104 Verhaltensprüfungen grün
  (zwei weitere bewusst so belassen: Notiz an einem abgeleiteten ✓, erstes Nachsehen – siehe TASKS-v10
  „Lückenschluss“) und die v9-Prüfungen weiter grün; das Schreiber-Beispiel der Aufträge mit dem echten `ExchangeFormat.swift` in Swift 5 und 6
  übersetzt (7 Prüfungen mit einem temporären Ordner); die CSV-Beispiele aus IMPORT.md durch `PlanCSV` gelesen.
  App-Teile von P3 gegen echtes Core und Shared mit SwiftUI-/Charts-Stubs typgeprüft: P3a die Ziel-, Leseliste- und
  Abschnitt-Ansichten; P3b `ConnectedApps.swift`, `Explainers.swift`, `AppModel.swift`, `TourView.swift`,
  `Expenses.swift` und `Focus.swift` ganz, dazu die geänderten Teile von Heute (Seite einer Kategorie, Punkt-Zeile,
  Messwert-Zeile, -Menü und -Eingabe, Wochenziele, „Abschluss und Notizen“), des Fensters „Wochenziele“, von
  „Erfassen“, Punkt-Details, Punkt- und Messwert-Editor, „Zuletzt gelöscht“, der Fenster-Auswahl (`SheetContent`,
  `AppChrome`) und der Mac-Menübefehle, nach dem Lückenschluss auch die Kopf-Zeile der Kategorie in Wochenblatt
  und Wochentabelle (mit ihren Zeilen), `WatchPages`, `LogMeasureIntent.refusal` und „Bericht kopieren“ /
  „Wochenbericht kopieren“ im Wortlaut der App – ohne Fehler; ein absichtlich eingebauter Fehler wird in jeder dieser Dateien
  gefunden; keine geänderte Ansicht über 160 ms Typprüfung. Die Zweige nur für iOS bzw. nur für macOS
  (`#if os(…)`) dieser P3b-Teile sind in je einem eigenen Lauf mitgeprüft (darin die App-Benachrichtigungen für
  „aktiv/inaktiv“ des Austauschs), mit nachgebildeten UIKit-/AppKit-Namen. SwiftUI ist dabei nur nachgebildet; echtes
  SwiftUI, das Aussehen und der App-Teil des Austauschs (App Group, Darwin-Benachrichtigung, `SecTask`) prüft erst CI
  am Mac bzw. das Gerät.
- Fragen an Bini ([CONNECTED_APPS.md](CONNECTED_APPS.md) §5): „über 8,0“ – Entschieden (23. Nov. 2026): ab 8,00,
  gerundet auf zwei Stellen; Finn-Vermögen – entschieden (23. Nov. 2026): bei jeder Änderung, jede Zeile in Finn einzeln
  wählbar (Sparquote, Kontostände, TASKS-v11 §1.5); offen bleibt nur: Darwin-Benachrichtigung zwischen Mac-Apps
  ungeprüft.
- CI-Lauf 37 grün (macOS + iOS + watchOS gebaut, 207 Core-Tests); Screenshots `goal-detail`, `reading`,
  `connected-apps` (iPhone) und `goals`, `connected-apps` (Mac) angesehen. Am Mac zeigen `goal-detail` und `reading`
  die Ziele-Seite (mit „Gerade dabei“), nicht die Unterseite – nur das Bildschirmfoto, kein App-Fehler (v11 P7.12: die
  Unterseite öffnet jetzt 1,5 s nach der Ziele-Seite, `GoalsLaunch.handled` erst, wenn sie erschienen ist – nach dem
  nächsten CI-Lauf prüfen). Kein
  CloudKit-Schema-Lauf nötig (`schema.ckdb` und `Shared/Models.swift` unverändert). TestFlight: **1.9.0 (57)**
  hochgeladen (iOS + watchOS + macOS, `testflight-diagnose.yml` Lauf 7); laut `asc-probe` am 22. Nov. 2026 18:35 UTC
  iOS verarbeitet und `IN_BETA_TESTING`; macOS laut `asc-probe` am 23. Nov. 2026 16:38 UTC ebenso. Die Adressen in den Aufträgen (`main`) sind
  erreichbar. Nächste Build-Nr.: 58.
- Nächste Schritte: Bini – Aufgaben aus [CONNECTED_APPS.md](CONNECTED_APPS.md) §2 der Reihe nach, TESTING.md „v10“,
  die Fragen in §5 beantworten.

## Stand v9 (Version 1.8.0, Tour-Version 9)
- Anlass: fünf Import-Probleme beim Nachtragen alter Wochen aus Scans ([TASKS-v9.md](TASKS-v9.md)). Pakete P1 Core,
  P2 Shared und P3 App umgesetzt:
  **Archiv-Wochen** – eine Woche der Datei ohne `item`-Zeilen und ohne Markierungen (nur `week`, `day`, Noten) bekommt
  keine Punkte, wird nie mit ✗ gefüllt und wie jede vergangene Woche abgeschlossen; **neue Zeilentypen**
  `category_score` und `goal_score` (Noten 0–10, ursprüngliche Bezeichnung, Quelle, Spalte `count`), gespeichert als
  CSV im Setting `archive.<Woche>` (keine CloudKit-Schemaänderung), Teil von Backup, Archiv und Widerrufen;
  **zwei Wertungen** – „Wertung laut Unterlagen“ (`recordedScore`, nie berechnet) und „Nach heutigen Regeln“
  (`finalScore`, aus den Kategoriennoten ohne Krank-/Urlaubstage); `historyScore = recordedScore ?? finalScore`
  (bisher umgekehrt); **Mittelwerte** über vorhandene Noten, echte Nullen zählen, erst die Anzeige rundet;
  **„Ohne Zuordnung (Archiv)“** für alte Bezeichnungen – nichts wird aufgeteilt, vervielfacht oder zu Haken;
  **„Archivdaten dieser Wochen ersetzen“** (Schalter im Weg „Mit ChatGPT“) für den erneuten Import: alles, was die
  App für die vergangenen Wochen der Datei hat, kommt ins Archiv, „Widerrufen“ holt es zurück, diese und spätere
  Wochen nie; **neuer Prompt** (`PastWeekPrompt`, Regeln 1–10, Kopfzeile mit `count`, Beispiel mit zwei Wochen,
  Ziele/Kategorien/Messwerte mit ids, Vorlage nur für belegte Einzelhaken) – zum erneuten Schicken der Scans.
- App (P3): neue Datei `App/Sources/ArchiveCard.swift` – Karte „Archiv“ in der Woche (iPhone unter dem Kopf, Mac/iPad
  in den Spalten der Wochentabelle, beide Wertungen in der Seitenleiste), Wochen-Kopf einer Woche ohne Punkte mit
  dem Wert laut Unterlagen; Nachtragen-Fenster mit dem Ersetzen-Schalter und „Archiv“ je Woche in der Vorschau;
  Rückblick-Zeilen mit „Archiv“ und beiden Wertungen; PDF-Bericht mit Kennzeichen „Archiv“ und Fußnote; Archiv-Liste
  „ohne Punkte“ und „Was die Woche jetzt hat, kommt dafür ins Archiv.“; Erklärungen „Vergangene Wochen“ mit
  Schritt „Archiv-Wochen“ (die Karte heißt jetzt „Neu seit 1.7“); Heute an einem Tag einer Archiv-Woche zeigt
  „KWnn ist eine Archiv-Woche“ mit beiden Wertungen und den Noten des Tages statt „Noch kein Plan“.
- Tour 9: eine Karte `archive` („Archiv-Wochen“, `since: 9`), siehe [TOUR.md](TOUR.md). Demo: die Woche zwei Wochen
  vor der aktuellen hat 16 Kategoriennoten mit Urlaub-Samstag, eine Note ohne Zuordnung („Sonderwoche“) und
  10 Zielnoten. CI-Screenshot zusätzlich `archive` (iPhone und Mac).
- Geprüft lokal: 141 Core-Tests grün (Docker `swift:6.2-noble`), `swiftc -parse` aller App-Dateien; Shared und die
  nicht-UI-Teile von `ArchiveCard.swift` gegen Stub-SwiftData im Docker typgeprüft und mit Verhaltensprüfungen
  (Import, Ersetzen, Widerrufen, Demo, Beispiel aus IMPORT.md). SwiftUI-Teile prüft erst CI am Mac.
- Lücken nach der Durchsicht geschlossen ([TASKS-v9.md](TASKS-v9.md) §5): Zeilen bleiben in ihrem Block (Tag oder
  Note mit fremdem Datum → übersprungen, nie in eine andere Woche); „Archivdaten ersetzen“ nur für Wochen mit
  `week`-Zeile und nicht, wenn die Datei genau das bringt, was die App hat; Archiv-Wochen ohne Messwert-Definitionen;
  Motto, Kontext und Wertung laut Unterlagen bleiben bei leerer Datei-Zeile, laufende Woche ohne Wochenwert;
  Dezimalkomma ohne Anführungszeichen, Werte außerhalb 0–10 und Unlesbares werden erkannt statt falsch übernommen;
  Tagesnoten in `mo … so`, deutsche Spalte `quelle`, Warnungen für zwei Bezeichnungen auf einer id und mehrere
  CSV-Blöcke; Wochenwert exakt im Export; Prompt mit Platzhalter-Beispiel (`JJJJ-Wnn`), Dezimalpunkt-Regel, Regeln für
  Zielnoten, Widersprüche und „neu erstellen“; Widerrufen behält einen Schnappschuss, wenn die Woche nach dem Import
  geändert wurde; Rückblick „Archiv“ nur für Wochen ohne Punkte. 156 Core-Tests grün.
- Nicht umgesetzt (bewusst): die Textabschnitte der alten CSV („Kategoriennoten der Übersicht:“ in `day.note`,
  „Kategorienmittel …“ in `week.note`) werden nicht ausgelesen – der neue Prompt lässt ChatGPT die CSV mit echten
  Notenzeilen neu erstellen. Fehlende Einzelhaken, Arbeitszeiten und Messwerte bleiben unbekannt.
- `MeasureSource.other`: Quellen, die dieser Build nicht kennt (`app:…`, `list:…` aus 1.9), bleiben beim Speichern
  unverändert – ein Gerät mit 1.8.0 löscht keine Verknüpfung der nächsten Version.
- CI-Lauf 36 grün (macOS + iOS + watchOS gebaut, Screenshots `archive` iPhone/Mac angesehen). TestFlight:
  **1.8.0 (56)** hochgeladen (iOS + watchOS + macOS, `testflight-diagnose.yml` Lauf 6); laut `asc-probe` am
  22. Nov. 2026 17:01 UTC iOS und macOS verarbeitet und `IN_BETA_TESTING`. Nächste Build-Nr.: 57.
- Nächste Schritte: Bini testet TESTING.md „v9“; Prompt neu kopieren, Scans erneut schicken, CSV mit „Archivdaten
  dieser Wochen ersetzen“ importieren (vorher die Liste „ersetzt“ in der Vorschau prüfen).

## Stand v8 (Version 1.7.0, Tour-Version 8)
- Drei Wünsche vom 21. Nov. 2026 aus [TASKS-v8.md](TASKS-v8.md), Pakete P1–P5 umgesetzt:
  **Krank & Urlaub** (Tagestypen, die nicht in die Wochenwertung zählen; „n× pro Woche“ zählt den entschuldigten
  Teil halb, Regel B3; Wochenziele skaliert, „4,8 statt 8 PH – 2 Tage krank“; ganze Woche „entschuldigt“),
  **Vergangene Woche nachtragen** (Fenster mit „Vom Plan“, „Mit ChatGPT“ – viele Wochen in einer CSV,
  Vorschau je Woche, Abschluss der importierten Wochen – und „Nur Wertung“; CSV mit Matrix-Spalten `mo…so`) und
  **PDF-Bericht** über mehrere Wochen (Deckblatt, Übersicht je Woche, PH je Bereich, Wochenseiten, seitenweise mit
  Fortschritt, PDFKit-Vorschau, Lesezeichen; Mac ⌥⌘P, Sichern, Drucken).
- Geprüft: 125 Core-Tests in 18 Suiten grün (Docker `swift:6.2-noble`), CI-Läufe 33–35 grün (macOS + iOS gebaut,
  Screenshots angesehen). Nach CI 33 behoben: Wege-Auswahl „Vom Plan“ (statt abgeschnittenem „Plan übernehm…“),
  Prompt-Knöpfe als ganze Zeilen (auch im Planungs-Import), PDF-Spalte „Wertung“ einzeilig, breitere Wochenbalken,
  Papier-Wochen zählen als abgeschlossen, Uhrzeit im PDF-Fuß deutsch (14:43 statt 2:43 PM).
- TestFlight: 1.7.0 (54) hochgeladen, hat aber einen leeren „Prompt kopieren“-Knopf im Nachtragen-Fenster –
  **1.7.0 (55)** ist der Build zum Testen (iOS + watchOS + macOS, `testflight-diagnose.yml`, Build-Nr. als Eingabe;
  laut `asc-probe` am 21. Nov. 2026 für iOS und macOS verarbeitet und `IN_BETA_TESTING`).
- Keine CloudKit-Schemaänderung: Tagestypen bleiben Text (`PlanDay.dayType`), kein neues `@Model`-Feld.
- Neue Dateien: `App/Sources/PastImport.swift`, `App/Sources/RangePDF.swift`, `Shared/TrackerStore+Range.swift`,
  Core-Tests `V8Tests.swift`. Neue Fenster: `AppSheet.importPast(WeekKey?)`, `AppSheet.rangePDF`.
- Tour 8: drei neue Karten `since: 8` (Krank & Urlaub, Vergangene Wochen, PDF-Bericht), siehe [TOUR.md](TOUR.md).
  Erklärungen: „Wie wird gerechnet?“ endet mit „Neu in 1.7“ (drei Seiten). Demo-Daten: Freitag der aktuellen Woche
  ist „Krank“ (nur `-Demo`, nicht die Übungsseite der Tour). Einstellungen → Hilfe nennt die drei Seiten auch einzeln.
  CI-Screenshots zusätzlich `past-import` und `range-pdf` (iPhone und Mac).
- Offen bzw. zu prüfen: Dateigröße langer Berichte (Bänder als einfacher Verlauf, sollte Vektor bleiben) – am Gerät
  mit „Zieljahr bis heute“ + „Rückblick-Texte“. Kleine Lücken: siehe „Offene Punkte v8“ unten.
- Nächste Schritte: Bini testet 1.7.0 (55) nach TESTING.md „v8“. Nächste Build-Nr. für TestFlight: 56 oder höher.

### Offene Punkte v8
- Läuft CI an einem Freitag, zeigen die Demo-Screenshots „today“, „close-day“ und „overview“ den Krank-Tag statt eines
  normalen Tags (Demo-Freitag ist immer „Krank“, so verlangt in Entscheidung 11).
- Erledigt beim Lückenschließen: Import (und Widerrufen, Archiv-Wiederherstellen) plant die Abend-Erinnerungen neu;
  `closingKnownDays`/`fillingPastBlanks` liegen jetzt in ThaliaCore (`PlanCSV.Document`) mit Repo-Tests; ein Wochenziel,
  dessen Tage alle krank/Urlaub sind, wird nicht bewertet (fehlt in „x von y erreicht“, PDF, Widgets; Hinweis „zählt
  nicht“); Wochen-Kopf und Mac-Seitenleiste zeigen „Woche zählt nicht (krank/Urlaub)“; die Ziel-Diagramme zeigen eine
  ganz entschuldigte Woche als graue Säule.

## Stand v7 (Version 1.6.0, Tour-Version 7)
- Alle neun Pakete P1–P9 aus [TASKS-v7.md](TASKS-v7.md) sind umgesetzt (R1–R97 und H1). Lokal geprüft: Core-Tests grün,
  `swiftc -parse` für App, Shared, Watch, Widgets und WatchWidgets. Typprüfung und Build laufen erst in CI am Mac.
- Keine CloudKit-Schemaänderung (nur lokale `#Index`, Schema-Diff leer). Neu: Watch-Komplikation als eigenes Target
  `ThaliaWatchWidgets` – Owner-Schritt vor `[testflight]`: App-ID `…watchkitapp.widgets` mit App Group (siehe [SETUP.md](SETUP.md)).
- Neue Dateien: `App/Sources/SheetChrome.swift` (Toasts im obersten Fenster, `thaliaSheetFrame`, ×-Knopf), `Glance.swift`,
  `Focus.swift`, `Expenses.swift`, `MenuBar.swift`; `Shared/WidgetPublisher.swift`, `WidgetActions.swift`, `GoalPalette.swift`;
  Core `Merge.swift`, `SyncGerman.swift`; `WatchWidgets/`. Kontrastfarben (R44) als Assets `ThaliaAccentFill`, `Mark…Text`.
- CI: Lauf 21 sofort grün (Build), Screenshots geprüft. Mac zeigte in 21–24 kein Fenster: `@AppStorage` im App-Struct an
  `MenuBarExtra(isInserted:)` blockierte den Hauptthread nach dem Start (gefunden mit `LaunchDiagnostics`, nur Debug).
  Behoben in Lauf 25 (Schalter im AppModel). Dazu: Datum/Uhrzeit-Picker immer deutsch, Kategorie-Kopf einzeilig.
- Mac-Layout nur am CI-Bildschirm (1024 × 768) gesehen: dort wird die Seitenleiste schmal und rechts abgeschnitten;
  auf normalen Mac-Bildschirmen (Fenster 1180 pt) prüfen. – v11 (P4.1): Inspektoren zeigen sich nur noch, solange sie
  passen, sonst als Blatt; die Heute-Liste höchstens 340 pt (siehe „Stand v11 – Mac-Layout“; bei 1024, 1180 und 900 pt
  am Gerät prüfen).
- TestFlight: macOS 1.6.0 (47) stürzte am Mac ab (AppKit-Toolbar bei `.toolbar(id:)`); iPhone 1.5.0 stürzte beim Tippen
  auf eine Mitteilung ab (async-Delegate). Beides behoben → **iOS + Watch + macOS 1.6.0 (52)** hochgeladen über
  `testflight-diagnose.yml` (Build-Nr. als Eingabe). Der reguläre TestFlight-Workflow hat als nächste Run-Nr. 52: für
  1.6.0 nicht mehr verwenden (Build 52 existiert), sonst neue Version oder Diagnose-Workflow mit Nummer > 52.
- iOS-Export scheiterte dreimal mit „Error Downloading App Information“: laut Distribution-Log HTTP 500 von
  `GET /v1/apps?…include=appStoreVersions` (Apple-Serverfehler, kam und ging). `asc-probe.yml` prüft diese Anfragen.
- 1.6.1: Sync-Prüfung (Workflow mit Gegenprüfung) – 4 Fehler und 7 Risiken behoben, „Geräte im Abgleich“ in den
  Einstellungen, Produktions-Schema geprüft (alle Felder da). Details und bekannte Grenzen: [SYNC.md](SYNC.md).
  Health am Mac: bleibt (Regel 5.1.3(ii)) bis Bini A/B entscheidet.
- TestFlight: **1.6.1 (53)** für iOS + Watch + macOS hochgeladen (testflight-diagnose.yml, Build-Nr. 53). Nächste
  Uploads: Build-Nr. > 53 (regulärer Workflow erst ab Run 54 verwenden oder Diagnose-Workflow mit Nummer).
- Nächste Schritte: Bini testet nach TESTING.md „1.6.1“ und „v7“.
- Bekannte Risiken mit Ausweichweg: [TASKS-v7.md](TASKS-v7.md) Abschnitt 7 (Widget-Abhaken aus der Erweiterung, `#Index`
  mit CloudKit, Transaktion-Betrag, Ziffernblock-Leiste).

## Repos und Regeln
- App: `Binisoft-at/thalia` → lokal `/home/user/thalia`. Push auf `claude/gifted-mendel-nn3d4f` **und** `main` (Handbuch: direkt auf main; CI läuft nur auf main).
- Handbuch: `Binisoft-at/binisoft-handbook` (Tag `v1`) → `/home/user/binisoft-handbook`. Regeln: README, HOW_WE_WORK, CONVENTIONS, SETUP_CHECKLIST. Nie `Vendor/BinisoftKit` oder `scripts/ci` in der App ändern.
- Commits enden mit `Co-Authored-By: Claude <noreply@anthropic.com>` + `Claude-Session: https://claude.ai/code/session_01GTSNJwt4VJSPttHHHbqj92`. Keine Modellnamen.
- Antworten an Bini: kurz, Deutsch, Format HOW_WE_WORK §6 (gebaut · wo · Build-Nr. · ausprobieren · nächste Schritte · Fragen A/B · verifiziert/nicht).

## Checks
- Lokal: Docker-Daemon ggf. starten (`sudo dockerd &`), dann `make check` (Core-Tests in `swift:6.2-noble` + `swiftc -parse`).
- CI-Ergebnis: `git fetch origin ci-output && git show origin/ci-output:ci/status.txt` (Fehler: `ci/errors.txt`, Screenshots: `ci/shots/`).
- TestFlight: `[testflight]` in der Commit-Nachricht oder Workflow manuell; Ergebnis auf `ci-testflight` (`status.txt`, `uploaded.txt`). Build-Nr. = Run-Nr.
- App-Store-Connect-Status: Workflow `asc-status.yml` (read-only) → `ci-output:asc/status.txt`.
- CloudKit: `cloudkit-schema.yml` → `ci-testflight`? nein: `ci-cloudkit` (`status.txt`, `needs-deploy.txt`). Schema aus Modellen: `tools/schema-from-models.py Shared/Models.swift HealthValue`.
- Achtung: TestFlight und CI gleichzeitig auf main → der Mac-Job kann ohne Runner abgebrochen werden; dann „rerun failed jobs“.

## Stand v1 (erledigt)
- Setup-Checkliste (Artifact): https://claude.ai/artifact/8xyJXeSDbZDD8fMeZF3Air – alles bis 6.2 erledigt (db-Collection `steps`).
- TestFlight **Build 8** (iOS + macOS 1.0.0) hochgeladen, VALID, IN_BETA_TESTING. CloudKit-Schema in Production deployed (14 Record-Typen).
- Bini hat den Grundablauf getestet, Sync iPhone↔Mac funktioniert. Health, Widgets usw. noch nicht.
- Offene A/B-Fragen aus v1 (unbeantwortet): Sprache (A Deutsch), Health-Werte nur Gerät (A), Papier-Historie importieren (A), Erinnerungszeiten (A 08:15/21:45/So 17:00).

## Architektur (Kurz)
- `Packages/ThaliaCore` (Linux-getestet): Calendar (DayKey/WeekKey/DayMask/GoalPeriod), Vocabulary (Mark, ItemSchedule, Target, Units, MeasureSource, WorkKind, DayTypes, NoteKind, ReflectionQuestion), Records, Scoring (Scorer, Pace, v11 PaceStatus), Measures (+WorkTotals), PlanCSV, ImportPreview, Template, Demo, Reports (WeekReport, PlanPrompt, PastWeekPrompt, WeekLine/RangeReport), ThaliaTour (+TodaySummary, ReminderSettings), Format; v10: SettingRecord, GoalResults, GoalTrack, Lists, Segments, ExchangeFormat (Format v1 zum Kopieren), Exchange (ExchangeDerivation, LinkRule), WeekExtras, DemoV10; v11: SyncDevices (SyncBuild, allCurrent), HealthShare (HEALTHSHARE).
- `Shared/`: Models (SwiftData, Schlüssel statt Relationen, HealthValue device-only), TrackerStore(+Import, +Range, +Records), WeekContext/WeekReader, ExchangeInboxReader (nicht auf der Watch), Persistence, DemoData, WidgetBridge, WidgetPublisher, WidgetActions, RouteIntents, GoalPalette; v11 HealthShareStore (HEALTHSHARE).
- `App/Sources`: AppModel, RootView, TodayView, WeekView, GoalsView, GoalResults, ReadingList, Segments, ReviewView, CloseDayView, CloseWeekView, Editors, ImportView, PastImport, PDFExport, RangePDF, SettingsView, Explainers, Services (Reminder, Health), Intents, TourView, Components, AppPlatform, ThaliaApp, Glance, Focus, Expenses, MenuBar, Sharing, SheetChrome, Style, ArchiveCard, ConnectedApps, WeekTable, LaunchDiagnostics; v11 Backups, BackgroundGrace, HealthShareSettings (HEALTHSHARE).
- `Watch/Sources`, `Widgets/Sources`. Screens für CI-Screenshots: `Config/ci.env`.

## v2 – Fortschritt
Siehe Status-Häkchen in [TASKS-v2.md](TASKS-v2.md). Nächster Schritt steht dort unter „Jetzt“.

Stand 9. Nov. 2026: v3 fertig – Repo öffentlich (Historie auf einen Commit neu geschrieben), CI grün,
**TestFlight 1.2.0 (25)**. Aufgaben und Plan: [TASKS-v3.md](TASKS-v3.md).

Stand 4. Nov. 2026: v2 fertig gebaut. CI run 8 grün (4131b80), Screenshots geprüft, CloudKit-Schema
importiert (run 4) und von Bini nach Production deployt (5.3), **TestFlight 1.1.0 (16)** für iOS und
macOS hochgeladen (run 16, 810df85). Tour-Version 2 („Neu in Thalia“ für die geänderten Schritte).
Offen: Bini testet laut [TESTING.md](TESTING.md); M1 (Mac) nach Feedback weiter verfeinern
(z. B. Wochen-Raster als dichte Tabelle).
