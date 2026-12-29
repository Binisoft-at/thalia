# Teilen und Rechenschaft (ab Version 1.20.0)

Mit „Teilen und Rechenschaft“ zeigst du Menschen, die dich begleiten, deine Ziele und deine Woche: was du geschafft hast
und was nicht. Sie können dir eine Rückmeldung schicken, die direkt in „Woche mit Thalia planen“ landet.

So kommst du hin:

- iPhone und iPad: Einstellungen → „Mit anderen“ → „Teilen und Rechenschaft“.
- Mac: Ablage → „Teilen und Rechenschaft…“ oder Einstellungen (⌘,) → Ziele → ganz unten.
- Link: `thalia://settings/teilen`.

## Zwei Wege

1. **Live in Thalia** – der Hauptweg. Du lädst eine Person mit einem Link oder einem QR-Code ein. Sie öffnet ihn in
   ihrem eigenen Thalia (mit ihrem eigenen iCloud-Konto) und sieht dann die laufende Woche und die 7 davor (8 Wochen): je
   Kategorie die Punkte mit ✓ ½ ✗ – pro Tag, die Zähler („4 von 5“), die Messwerte mit Ziel und Ist, die Wertung der
   Woche und, wenn du willst, deine Notizen. Sie kann dir zu deiner laufenden und zur letzten Woche eine **Rückmeldung**
   schicken – mit deinen eigenen Fragen aus „Rückmeldung“.
2. **Wochenbericht per Nachricht** – die andere Person braucht kein Thalia. Beim Wochenabschluss (oder jederzeit auf der
   Seite der Person) schickst du über das Teilen-Menü einen Text oder ein PDF mit genau dem, was du teilst. Dabei wird
   nichts hochgeladen.

## Rückmeldung per Link (ab 1.21.0)

Der einfachste Weg, eine Rückmeldung zu bekommen: Die andere Person braucht **kein Thalia und kein Konto**. Sie bekommt
einen Link, füllt deine Fragen aus „Rückmeldung“ im Browser aus und tippt auf „Senden“.

So geht es:

1. Einstellungen → „Teilen und Rechenschaft“ → Karte **„Rückmeldung per Link“** → „Person hinzufügen“: der Name der
   Person (so heißt sie in Thalia) und dein Name (steht oben im Fragebogen). Die Person sieht nichts von deiner Woche –
   nur deine Fragen und deinen Namen. Wer schon live oder per Wochenbericht mit dir teilt, steht dort auch.
2. Woche wählen (bis Donnerstag ist die letzte Woche vorgewählt, ab Freitag die laufende) → **„Link schicken“** → zum
   Beispiel WhatsApp oder Nachrichten.
3. Die Person öffnet den Link, beantwortet die Fragen (1–10, Ja/Nein, Text – jede Frage ist freiwillig) und tippt auf
   „Senden“ → „An … schicken“. Ihr Telefon öffnet das Teilen-Menü; sie schickt dir die Antwort als Link zurück. Ein
   angefangener Fragebogen bleibt in ihrem Browser, bis er geschickt ist.
4. Du tippst den Link an → „In Thalia öffnen“. Thalia übernimmt die Antworten und zeigt sie dir. Klappt das Öffnen nicht:
   Link kopieren → „Einladung einsetzen“ auf derselben Seite.

Danach steht bei der Person „KW 2 beantwortet“ (sonst „noch offen“), „Antworten“ zeigt, was sie geschrieben hat, und die
Antworten stehen auch im Schritt „Rückmeldung“ von „Woche mit Thalia planen“. Dort schickt „Rückmeldung anfragen“
jedem, der noch nicht geantwortet hat, denselben Link. Hattest du für die Woche schon selbst etwas eingetragen, fragt
Thalia erst: „Von … erhalten – übernehmen?“. Antworten werden für die laufende Woche und die 12 davor übernommen.

Sicherheit: Die Antworten werden im Browser der Person verschlüsselt (AES-GCM mit dem Schlüssel aus deinem Link). Der
Antwort-Link enthält keinen Schlüssel – nur deine Thalia kann ihn lesen. Alles steht nach dem „#“ im Link; diesen Teil
schickt ein Browser nie an den Server, die Seiten speichern nichts.

Die beiden Seiten liegen in diesem Repository unter `docs/r` (Fragebogen) und `docs/a` (Antwort) und werden über
**GitHub Pages** ausgeliefert: `https://binisoft-at.github.io/thalia/r/`. Einmal einschalten (siehe „Was es braucht“).

### Antworten automatisch empfangen (ab 1.22.0)

Statt den Antwort-Link zurückzuschicken, kann die Seite die Antwort selbst ablegen: Die Person meldet sich nach „Senden“
**einmal mit ihrer Apple-ID** an (Apple lässt nur angemeldete Personen in iCloud schreiben), danach geht es ohne
Anmeldung. Die Antwort liegt verschlüsselt in Thalias iCloud-Container, Thalia holt sie von selbst ab (beim Öffnen und
alle paar Minuten, für die laufende Woche und die drei davor) – nichts antippen. Ohne Anmeldung, oder wenn etwas nicht
klappt, bietet die Seite den Antwort-Link wie bisher an.

Einmal einrichten (etwa fünf Minuten, am Computer):

1. https://icloud.developer.apple.com öffnen und mit dem Entwickler-Konto anmelden → **CloudKit Database** → oben den
   Container **`iCloud.at.binisoft.thalia`** wählen (steht oben auch eine Umgebung zur Wahl: **Production**).
2. Links **„Tokens & Keys“** → bei **„API Tokens“** auf **„+“**.
3. Name: `Rückmeldung` · **Sign In Callback**: „Post Message“ · **Allowed Origins**: „Specific domains“ →
   `https://binisoft-at.github.io` · Save.
4. Den angezeigten Token kopieren.
5. In Thalia: Einstellungen → „Teilen und Rechenschaft“ → „Rückmeldung per Link“ → **„Antworten automatisch
   empfangen…“** → Token einsetzen → **Sichern**.

Das gilt für jeden **neu** verschickten Fragebogen-Link; schon verschickte bleiben Antwort-Links. Der Token steht im
Link und öffnet keine Daten – lesen kann die Antworten nur deine Thalia, der Schlüssel steht nur im Link. Ausschalten:
derselbe Knopf → „Ausschalten“. Den Token nie in dieses Repository schreiben.

## Rückmeldung in der Wochennote (ab 1.21.0)

Die Rückmeldung kann in die Wochennote eines Jahresziels eingehen – zum Beispiel „Familie“ zur Hälfte:

- „Teilen und Rechenschaft“ → „Rückmeldung per Link“ → **„Fragen und Wertung bearbeiten“** (oder „Woche mit Thalia
  planen“ → Schritt „Rückmeldung“ → „Fragen bearbeiten“) → „Zählt in die Wochennote“: Ziel wählen, Anteil 25, 50, 75 oder
  100 % (vorgewählt 50 %).
- Die Wochennote des Ziels ist dann: (100 % − Anteil) × deine eigene Wertung + Anteil × Schnitt der Antworten von 1 bis
  10. Beispiel 50 %: eigene Wertung 6, Rückmeldung 8 → 7. Ja/Nein- und Textfragen zählen nicht mit.
- Ohne Antwort zählt nur deine eigene Wertung. Kommt die Antwort erst nach dem Wochenabschluss, rechnet Thalia die
  abgeschlossene Woche neu.
- Unter der Wochennote des Ziels (Woche und Ziele) steht dann „Rückmeldung 8/10 · zählt 50 %“.

## Was geteilt wird

Immer dabei sind die Namen der geteilten Ziele und ihrer Kategorien, pro Tag erledigt oder nicht und die Wertung der
Woche – beim Live-Teilen auch deine Fragen aus „Rückmeldung“, damit die Person sie beantworten kann.

Für jede Person wählst du beim Einladen selbst (später unter „Ändern“, dort auch den Namen, unter dem sie dich sieht):

- alle Jahresziele oder nur einzelne,
- die Namen der Punkte – oder nur „Punkt 1, Punkt 2 …“ (Voreinstellung: ohne Namen),
- Messwerte mit Ziel und Ist – auch Ausgaben in €, nur als Wochensumme (Voreinstellung: an),
- Power-Hours als Summe der Woche, nie einzelne Blöcke (Voreinstellung: an),
- Notizen: Motto, Notizen zum Tag und zu den Punkten (Voreinstellung: aus).

Was du in eigenen Worten schreibst (Namen der Punkte, Notizen), ist am Anfang aus. Vor „Teilen starten“ zeigt Thalia noch
einmal in zwei Listen, was die Person sieht und was bei dir bleibt – erst dieser Knopf legt etwas an. Änderst du den Umfang
später, schreibt Thalia alle 8 Wochen neu; die Person sieht keine Woche mehr mit dem alten Umfang.

Wie es bei der Person aussieht, zeigt die Seite der Person unter „So sieht es …“ – eine Vorschau mit dieser oder der
letzten Woche, auch ohne zweites Gerät.

## Was nie geteilt wird

- Reflexionen, deine Antworten auf „Mein Rückblick“ und „Rückmeldung“, der Planungs-Prompt.
- Werte aus Apple Health: Ein Messwert aus Apple Health zeigt bei der anderen Person nur „aus Apple Health – nicht
  geteilt“, ohne Zahlen.
- Alles, was nicht im gewählten Umfang ist (andere Ziele, einzelne Ausgaben, Leseliste, einzelne Power-Hours …).
- Die Apple Watch teilt nie etwas, und die Demo und die Übungsseite der Tour gehen nie ins Netz.

## Wo die Daten liegen

- **Deine Freigaben** (wem du was zeigst, mit dem Schlüssel) liegen in deinem privaten iCloud wie alle Thalia-Daten und
  sind auf deinen eigenen Geräten. Sie kommen nicht in Sicherungen, Exporte oder Prompts.
- **Was die andere Person live sieht**, legt Thalia verschlüsselt in die **öffentliche Datenbank von Thalias eigenem
  iCloud-Container** (`iCloud.at.binisoft.thalia`). Öffentlich heißt hier: Wer den genauen Namen eines Eintrags kennt,
  kann ihn abholen – auch ohne iCloud-Anmeldung. Ohne den Schlüssel ist er aber unlesbar. Die Namen der Einträge sind
  zufällig aussehende Prüfsummen, sie verraten weder dich noch die Woche. Ändern kann einen Eintrag nur das iCloud-Konto,
  das ihn angelegt hat: deine Woche nur du, eine Rückmeldung nur die Person, die sie geschickt hat.
- **Was du von anderen siehst**, bleibt nur auf deinen Geräten – nicht in deinem iCloud, nicht in Sicherungen (eine
  Datei unter Application Support/Sharing/ auf jedem Gerät, das der Person folgt; nie in einem Export oder Prompt).
- **Rückmeldungen, die du bekommst**, speichert Thalia wie selbst eingetragene Antworten in deinem privaten iCloud – sie
  stehen dann im Schritt „Rückmeldung“ von „Woche mit Thalia planen“, unter dem Namen, den du der Person gegeben hast.
  Hast du für die Woche schon selbst etwas eingetragen oder die erhaltenen Antworten geändert, überschreibt Thalia das
  nie, sondern fragt: „Von … erhalten – übernehmen?“
- Rückmeldungen gehen wie deine eigenen Antworten in den Planungs-Prompt – planst du mit einer KI, also auch an den
  KI-Dienst. Darum sagt das Formular der anderen Person: „Deine Antworten gehen an … und fließen in die Wochenplanung
  von … ein. Plant … mit einer KI, gehen sie dafür auch an den KI-Dienst.“

## Verschlüsselung

- Jeder Eintrag wird auf dem Gerät verschlüsselt, bevor er hinausgeht: AES-GCM mit 256 Bit, über Apples CryptoKit.
- Der Schlüssel wird für jede Einladung zufällig erzeugt. Er steht nur im Einladungslink und in den privaten Daten von dir
  und der eingeladenen Person – nie in der öffentlichen Datenbank.
- Darum gilt: **Wer den Link hat, kann mitlesen.** Schick ihn nur an die Person, die ihn bekommen soll. Ist er an die
  falsche Stelle geraten: „Teilen beenden“ und neu einladen.
- Apple sieht wie bei allen iCloud-Daten, dass es diese Einträge gibt und wann sie geschrieben wurden, aber nicht, was
  drinsteht.

## Wann aktualisiert wird

- Deine Seite: wenn Thalia in den Hintergrund geht (höchstens alle 10 Minuten), gleich nach „Tag abschließen“ und
  „Woche abschließen“ und mit „Jetzt aktualisieren“. Thalia hält höchstens 8 Wochen bereit (die laufende und die 7
  davor) und löscht ältere. Bis das erste Hochladen geklappt hat, sieht die Person nichts – die Einladung sagt das.
- Rückmeldungen holt Thalia, wenn du „Teilen und Rechenschaft“ öffnest, beim Öffnen der App (höchstens alle 30
  Minuten) und im Schritt „Rückmeldung“ der Wochenplanung.
- Die andere Seite: beim Öffnen der Woche, beim Herunterziehen (Mac: „Aktualisieren“, ⌘R) und höchstens alle 15
  Minuten, solange die Woche offen ist. „Stand von Kim: …“ sagt, wann Kims Thalia die Woche zuletzt hochgeladen hat.

## Beenden und Löschen

- **„Teilen beenden“** löscht sofort alles, was Thalia für diese Person in die öffentliche Datenbank gelegt hat (Wochen,
  laufende Woche, Beschreibung, Rückmeldungs-Postfach). Ist gerade keine Verbindung da, holt Thalia das beim nächsten
  Öffnen der App nach (oder mit „Jetzt löschen“) – die Seite der Person sagt es. Danach schreibt Thalia nichts mehr,
  auch nicht von einem anderen deiner Geräte. Die andere Person sieht beim nächsten Aktualisieren „Geteilt
  beendet“, und die Wochen verschwinden auch von ihrem Gerät.
- **„Entfernen“ / „Nicht mehr folgen“** auf der anderen Seite (mit einer Rückfrage) löscht, was ihr Gerät gespeichert
  hat, und die Rückmeldungen, die sie geschickt hat. Klappt das Löschen gerade nicht, versucht Thalia es beim nächsten
  Öffnen wieder. Rückmeldungen kann nur die Person löschen, die sie geschickt hat; bis dahin liegen sie verschlüsselt in
  der öffentlichen Datenbank.
- Eine beendete Freigabe bleibt in deiner Liste, bis du „Aus der Liste entfernen“ tippst.

## Was es braucht

- Live teilen und Rückmeldungen schicken: das Gerät ist bei iCloud angemeldet und online. Fehlt das, zeigt Thalia eine
  Karte mit dem Grund („In iCloud anmelden, um zu teilen“, „Keine Verbindung – später erneut“) und einem Knopf.
- Lesen geht auch ohne iCloud-Anmeldung.
- Der Wochenbericht per Nachricht braucht kein iCloud.
- Rückmeldung per Link braucht kein iCloud, aber einmal **GitHub Pages** für dieses Repository: github.com/Binisoft-at/thalia
  → Settings → Pages → „Build and deployment“ → Source „Deploy from a branch“ → Branch `main`, Ordner `/docs` → Save.
  Nach ein, zwei Minuten öffnet `https://binisoft-at.github.io/thalia/r/` die Seite („Dieser Link ist unvollständig“ ohne
  Fragen ist dabei richtig).

## Mit zwei Geräten testen

Am besten mit zwei Geräten und **zwei verschiedenen Apple-Accounts** (zum Beispiel ein altes iPhone oder iPad mit einem
Test-Account und Thalia aus TestFlight). Die einzelnen Schritte zum Abhaken stehen in [TESTING.md](TESTING.md),
Abschnitt „Kv12 Welle 3“.

1. Gerät A: Einstellungen → „Teilen und Rechenschaft“ → „Person einladen“, Umfang wählen, „Weiter“, „Teilen starten“.
2. Den Link mit „Link senden“ schicken (Nachrichten, Mail …) oder den QR-Code mit der Kamera von Gerät B scannen.
3. Gerät B: den Link antippen → „Einladung annehmen“ → „Annehmen“. Klappt das Antippen nicht: die ganze Nachricht
   kopieren und in Thalia unter „Teilen und Rechenschaft“ → „Einladung einsetzen“ einsetzen.
4. Gerät B sieht die Woche; „Rückmeldung geben“ → „Senden“.
5. Gerät A: „Teilen und Rechenschaft“ öffnen → die Rückmeldung steht bei der Person und in „Woche mit Thalia planen“ im
   Schritt „Rückmeldung“.

Mit **nur einem Apple-Account** (iPhone und Mac): Der Mac kennt deine Freigaben über iCloud und zeigt beim Öffnen des
Links „Deine eigene Einladung“ – folgen geht so nicht, aber „Vorschau ansehen“ zeigt, was die Person sieht (dasselbe
wie „So sieht es …“ auf der Seite der Person). Damit lässt sich prüfen, dass der Link Thalia öffnet, der eigene Link
erkannt wird und die Ansicht stimmt; für Rückmeldungen braucht es einen zweiten Account.

## Vor einer Veröffentlichung im App Store

Für TestFlight ist nichts zu tun. Vor einem App-Store-Release:

- **Datenschutzerklärung** und **App-Datenschutz-Angaben** (App Store Connect → App → App-Datenschutz) müssen sagen,
  dass Daten den privaten iCloud-Bereich verlassen können, wenn jemand „Teilen und Rechenschaft“ nutzt: verschlüsselte
  Ziele und Wochenstände (mit dem Namen, den man in der Einladung angibt, und – falls gewählt – Notizen) für die
  eingeladenen Personen, und Rückmeldungen von ihnen. Sie werden nicht für Werbung oder Tracking genutzt.
- **`ITSAppUsesNonExemptEncryption` bleibt `false`.** Thalia verschlüsselt nur mit Apples CryptoKit und
  Standardverfahren (AES-GCM, SHA-256), und nur um die eigenen Daten zu schützen. Das gilt bei der
  Export-Kontrolle als ausgenommen; es braucht keine Unterlagen.

## Technik in Kürze (für Entwickler)

- Core (`Packages/ThaliaCore/Sources/ThaliaCore/Sharing/`): Einladungslink `thalia://teilen?t=<token>&k=<key>&n=<name>`
  (`ShareInvite`, auch mitten in eingefügtem Text), Umfang (`ShareScope`), Freigaben (`OutgoingShare` `share.out.<id>`,
  `IncomingShare` `share.in.<token>` – beide nicht in `SettingKeys.all`, also nicht in Sicherungen), die Woche
  (`SharedWeekSnapshot`, aus denselben Zahlen wie der Wochenbericht), `ShareMeta`, `ShareFeedback`, der Plan fürs
  Hochladen (`SharePublishPlan`) und der Text des Wochenberichts (`ShareReportText`).
- App (`App/Sources/Sharing/`): `CryptoKitShareCipher` (AES-GCM-256, SHA-256), `CloudKitShareCloud` (öffentliche
  Datenbank, Typ `CD_AppSetting`, nur die Felder `CD_key` = „x“, `CD_value` = „a1:“ + verschlüsselt, `CD_modifiedAt`;
  nur Abholen, Sichern und Löschen über den Namen, nie eine Abfrage, höchstens 400 Namen je Aufruf), `ShareService`
  (`app.sharing`), `DemoShareCloud` (Demo, Screenshots, Tour – nur im Speicher).
- Eintragsnamen: „t-“ + die ersten 40 Hex-Zeichen von SHA-256 über „thalia-share|<token>|<slot>“; Slots `now`,
  `week-<JJJJ-Www>`, `fb-<JJJJ-Www>`, `meta`. Inhalt höchstens 200 KB vor dem Verschlüsseln (sonst gekürzt, „Nicht alles
  passt in die geteilte Woche“).
- Kein neues CloudKit-Feld, kein neuer Datensatztyp, keine neue Berechtigung: `CD_AppSetting` ist seit 1.0 in Production.
- Rückmeldung per Link (1.21, `FeedbackLink`): Fragebogen-Link `https://binisoft-at.github.io/thalia/r/#v=1&t=<token>&k=<key>
  &w=<JJJJ-Www>&n=<Name>&q=<base64url(SharedSurvey-JSON)>`; die Seite verschlüsselt die `ShareFeedback`-Nutzlast (dieselbe
  wie im Slot `fb-<Woche>`) mit WebCrypto AES-GCM (12-Byte-Nonce + Chiffrat + 16-Byte-Tag, also CryptoKits `combined`) und
  gibt `…/thalia/a/#v=1&t=<token>&d=<base64url>` zurück; die Antwortseite öffnet `thalia://antwort?t=…&d=…`
  (1.22: mit `&c=<CloudKit-Web-Token>&e=p|d` legt die Seite die Antwort nach einer Apple-Anmeldung per CloudKit JS selbst
  als Datensatz `fb-<Woche>` der Freigabe ab – `CD_AppSetting`, Name „t-“ + 40 Hex-Zeichen von SHA-256, `CD_value`
  „a1:“ + Base64; `ShareService.fetchFeedback` holt den Slot dann auch für Link-Freigaben, `FeedbackLink.cloudWeeks`;
  der Token liegt in `share.web.token`, nie in Backups oder Prompts)
  (`AppModel.openFeedbackAnswer`, `ShareService.importAnswer`). Freigabe-Art `feedback` („Rückmeldung per Link“) teilt
  nichts (`ShareScope.none`, `publishes` false); ältere Builds lesen sie als Wochenbericht. Wertung: `PlanSurvey`
  `scoreGoal`/`scoreShare` → `FeedbackScore.goalRatings` → `WeekData.goalRatings` → `Scorer` mischt je Ziel; späte
  Antworten rechnen über `TrackerStore.scoredWeek(settingKey:)` die abgeschlossene Woche neu.
