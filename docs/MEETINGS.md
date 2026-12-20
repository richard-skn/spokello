[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/MEETINGS.md)

# Meetings

Unter **Meetings** nimmst du bis zu 60 Minuten auf und hältst währenddessen Stichpunkte, Entscheidungen und Aufgaben fest. Erst nach dem Stoppen entscheidest du über die Transkription. Eine Notiz entsteht nur, wenn du sie selbst sicherst.

Besprich vorab mit allen Beteiligten, was du aufnimmst und wer Ton oder Text verarbeitet. Hole ihre Zustimmung ein und beachte die für das Gespräch geltenden Regeln. **Auch bei lokaler Spracherkennung kann die automatische Analyse das Transkript an einen Cloud-Dienst senden.** Prüfe beide Einstellungen vor dem Start.

Die folgenden Schritte gelten für macOS. Die [GTK-App unter Linux und Windows](#meetings-in-gtk) verwendet andere Tonquellen und einen eigenen Ablauf.

![Die Mac-App zeigt Beispielmeetings mit Datum, Stichpunkten und den Bedienelementen für die Anruferkennung.](readme/meetings.svg)

## Hinweise auf mögliche Anrufe

Unter **Meetings** kannst du ab macOS 14.2 **Anrufe erkennen** einschalten. Die Hinweise sind anfangs aus. Spokello fragt nach, wenn etwa Zoom, Teams, Webex, FaceTime, Slack, Discord, WhatsApp, Signal, Telegram oder ein unterstützter Browser das Mikrofon nutzt. Dazu gehören Safari, Zen, Firefox, Chrome, Edge, Brave und Arc. Klicke neben dem Schalter auf das Reglersymbol und dann auf **App auswählen …**, um eine weitere App hinzuzufügen.

**Meeting öffnen** führt zur Vorbereitung. Ein Hinweis allein startet keine Aufnahme. Um den nächsten erkannten Anruf innerhalb von 30 Minuten aufzunehmen, wähle **Automatisch …**, die App und das Mikrofon. Bestätige die Zustimmung aller Beteiligten und klicke auf **Einmal aktivieren**. Über **Deaktivieren** nimmst du die Freigabe zurück. Browser sind davon ausgeschlossen. Die Freigabe verfällt nach dem Start, bei einem Wechsel der Tonquelle, bei Sperre und bei Änderungen der App-Ausnahmen. Endet die erkannte Aktivität, stoppt die automatische Aufnahme.

Ein Klick auf **Aufnahme starten** bereitet eine manuelle Aufnahme vor. Das funktioniert auch ohne aktivierte Erkennung. Wenn die App beim Start nicht erkannt wurde, erhält die Aufnahme ein neutrales Symbol. Für bekannte Apps zeigt die [Meetingliste](../macOS/UI/MeetingDetails.swift) das installierte Symbol oder ein Ersatzsymbol.

Die [Erkennung](../macOS/System/MeetingDetection.swift) beobachtet lokal über Core Audio, welche Prozesse einen aktiven Audioeingang haben. Sie nimmt selbst keinen Ton auf. Die Grundfunktion kommt ohne Kamera, Bedienungshilfen oder Tabinhalte aus. Sie erzeugt keine Verlaufseinträge oder Netzwerkanfragen.

**Plattform im Browser erkennen** ist eine eigene, anfangs ausgeschaltete Option. Mit vorhandenen Bedienungshilfen kann Spokello bei einem Mikrofonhinweis die Adresse der aktiven Browserseite lokal prüfen. [Bekannte HTTPS-Muster](../crates/core/src/meeting_site.rs) umfassen Google Meet, Teams, Zoom, Webex, Jitsi Meet und Whereby. Es bleibt nur die Dienstbezeichnung im Hinweis. Die Adresse wird weder gespeichert noch übertragen. Erreichbarkeit der Seite und Teilnahme am Gespräch werden nicht geprüft.

Nach etwa drei Sekunden prüft Spokello den Eingang erneut. Wenn mehrere Apps gleichzeitig starten, erscheint nur ein Hinweis. Eine später hinzukommende App kann einen eigenen Hinweis auslösen, auch wenn die erste noch das Mikrofon nutzt.

Für Eingänge, die beim Einschalten oder Entsperren schon aktiv sind, erscheint kein Hinweis. Bei einer Unterbrechung unter zwei Minuten erscheint für dieselbe App kein zweiter Hinweis. Das gilt auch für einen neuen Anruf, der unmittelbar auf den ersten folgt. Bei Sperre und im Privatmodus ruht die Erkennung.

Unter **Datenschutz → Ausnahmen je App → App ausschließen** unterdrückst du Hinweise auch für selbst hinzugefügte Apps. Manchmal meldet macOS nur einen Hilfsprozess, den mehrere Browser verwenden können. Mit eingerichteten App-Ausschlüssen entfällt bei unklarer Zuordnung der Hinweis.

Eine Pegelprüfung oder eine Sprachnachricht kann ebenfalls einen Hinweis auslösen. Ein Browser kann das Mikrofon in einem anderen als dem sichtbaren Tab nutzen. Auch mit erkannter Plattform bleibt der Aufnahmestart im Browser manuell. Ein Gespräch ohne aktiven Audioeingang, mit einer unbekannten App oder ohne passende Systemmeldung kann unbemerkt bleiben. Du kannst ein Meeting jederzeit selbst vorbereiten.

## Vor dem Gespräch

Mit einer [kurzen Probe ohne Anruf](MEETINGTEST.md) kannst du Mikrofon, App-Ton und Transkript getrennt prüfen.

1. Wähle das Mikrofon unter **Audio & Sprache** und prüfe es dort über **Pegel testen**. Öffne dann **Meetings**. Die App verwendet dieselbe Geräteauswahl wie beim Diktieren.
2. Für ein Online-Meeting kannst du ab macOS 15.2 über **App-Ton → App wählen …** den Ton einer einzelnen App hinzufügen. Prüfe den angezeigten Namen. Bei einer Browser-App können auch andere Tabs und Benachrichtigungen hörbar sein. Schließe nicht benötigte Tonquellen. Kopfhörer helfen gegen Echo und verhindern, dass das Mikrofon andere Lautsprecherausgaben mit aufnimmt.
3. Kläre die Zustimmung zu Aufnahme und Verarbeitung. Aktiviere **Alle Beteiligten stimmen der Aufnahme zu.** und klicke auf **Jetzt aufnehmen**. Die Auswahl einer App allein beginnt keine Aufnahme.

Im Privatmodus sind Meetings ausgeschaltet. Solange eine Aufnahme oder die Transkription läuft, kann kein Diktat parallel starten. Die Aufnahme folgt keinem Fensterwechsel. Sie läuft weiter, wenn du zu einer anderen App wechselst oder das Spokello-Fenster schließt.

## Aufnehmen und beenden

Warte nach dem Start auf **Meeting wird aufgenommen**. Bis das erste gültige Tonpaket vom Mikrofon ankommt, steht dort **Aufnahme startet**. Das Mikrofon darf dabei still sein. Kommt der freigegebene App-Ton früher an, hält Spokello bis zu sechs Sekunden davon im Arbeitsspeicher bereit. Bei Abbruch oder einem Fehler vor dem Mikrofonstart wird dieser Ton verworfen.

Die Seite zeigt die Dauer und für jede Quelle einen eigenen Pegel. Die Menüleiste zeigt die laufende Aufnahme. Über **Zum laufenden Meeting …** kommst du zurück. Mit **Beenden** auf der Seite oder **Aufnahme beenden** im Menü stoppst du die Aufnahme. **Verwerfen …** stoppt sie ebenfalls und fragt vor dem Löschen nach.

Bleibt die gewählte App still, erscheint nach sechs Sekunden oder beim früheren Beenden ein Hinweis. Prüfe die Audioausgabe der App. Der Hinweis verschwindet, sobald Spokello auf der App-Spur in drei kurzen Zeitfenstern von je 20 Millisekunden Ton erkennt. Auch eine Benachrichtigung kann dafür ausreichen. Prüfe deshalb, ob der App-Pegel ausschlägt, wenn andere Personen sprechen.

**Nur während der Aufnahme hält Spokello den Bildschirm wach.** Sobald du die Aufnahme beendest oder sie unterbrochen wird, gibt die App die temporäre macOS-Aktivität frei. Die Systemeinstellungen bleiben unverändert. Während der Transkription und beim Bearbeiten kann der Bildschirm wieder automatisch in den Ruhezustand wechseln.

**Bei Sperre, Benutzerwechsel oder Ruhezustand von Bildschirm oder Mac geht das ungesicherte Meeting einschließlich deiner Stichpunkte verloren.** Sichere bei Bedarf zuerst eine Notiz. Beim regulären Beenden der App warnt Spokello vor ungesicherten Inhalten. Ein Absturz oder erzwungenes Beenden lässt sich so nicht abfangen.

Entfällt die Mikrofonfreigabe während der Aufnahme, verwirft Spokello den Ton. Deine selbst geschriebenen Einträge bleiben vorläufig erhalten. Ein Gerätefehler oder eine unterbrochene App-Freigabe stoppt die Aufnahme. Schon empfangene gültige Abschnitte können noch vorliegen. Kontrolliere die Meldung und die Dauer. Die App startet keine andere Quelle als Ersatz.

## Transkribieren und sichern

Unter **Audio & Sprache → Meetings** wählst du ein Sprachmodell und eine Sprache. **Wie bei Diktaten** übernimmt die Modellwahl aus dem Diktat. Die Live-Einstellung hat hier keine Wirkung. Die Aufnahmefreigabe allein startet keine Übertragung.

- **Lokales Modell.** Mit **Transkribieren** beginnt die Erkennung auf dem Mac. Dafür muss das lokale Modell eingerichtet sein.
- **Cloud-Dienst.** Wähle **Transkribieren …**, prüfe den angezeigten [Anbieter](ANBIETER.md) und bestätige **Übertragung freigeben**. Erst dann erhält der Dienst Ton. Dabei können Kosten entstehen. Eine zusätzlich freigegebene automatische Analyse verarbeitet im Anschluss den Text.
- **Ohne Transkription.** Wenn du nur deine eigenen Einträge behalten möchtest, wähle **Als Notiz sichern**. Bei ausstehenden Tonabschnitten bestätigst du mit **Text sichern**, dass nur der vorhandene Text bleibt und der Ton gelöscht wird.

Die Zeitmarken beziehen sich auf den Beginn des jeweiligen Abschnitts. `[03:00]` steht beispielsweise für den Abschnitt ab Minute drei. Es gibt keine Sprecherzuordnung oder wortgenauen Zeitangaben. Kurze oder sehr leise Abschnitte können fehlen. Stille erkennt Spokello bereits vor der Übertragung. Meldet die Erkennung bei hörbaren Geräuschen ausdrücklich, dass Sprache fehlt, setzt Spokello beim nächsten Abschnitt mit der ursprünglichen Zeitmarke fort. Eine unvollständige Antwort bleibt ein Fehler. Wörter an Abschnittsgrenzen können falsch erkannt werden.

Für die lokale Erkennung verschiebt die App einen Schnitt innerhalb einer Wortfolge nach Möglichkeit in eine Sprechpause. Sie prüft dafür die acht Sekunden vor der geplanten Dreiminutengrenze. Bei mehreren Pausen ab 300 ms wählt sie die längste, bei Gleichstand die nächstgelegene. Jedes Tonsample gehört zu genau einem Abschnitt. Die nächste Zeitmarke kann deshalb vor `[03:00]` liegen. Ist die Grenze bereits ruhig oder folgt keine hörbare Fortsetzung, bleibt sie erhalten. Für Cloud-Modelle ändert sich die Aufteilung nicht. Auch nach einer Unterbrechung zeigen die Marken den tatsächlichen Anfang des jeweiligen Abschnitts.

Erkannte Abschnitte bleiben bei einem Fehler erhalten. **Fortsetzen** beginnt mit dem noch offenen Abschnitt. Bei einem Cloud-Dienst bestätigst du die Übermittlung erneut. Nach einer abgebrochenen oder unterbrochenen Anfrage kann dieser Abschnitt bereits beim Anbieter angekommen sein. Weitere Anfragen können erneut Kosten verursachen.

**Analysieren** ordnet Vorschläge nach Stichpunkten, Entscheidungen und Aufgaben. Die lokale Auswertung erkennt Satzgrenzen und einzelne Formulierungen in den acht Oberflächensprachen, zum Beispiel „Wir haben beschlossen“ und „We decided to“. Die ausgewählten Sätze bleiben in ihrer ursprünglichen Sprache. Die Auswahl kann unvollständig oder falsch zugeordnet sein.

Unter **Audio & Sprache → Meetings → Analyse** kannst du alternativ ein [Textmodell](ANBIETER.md) festlegen. Für ein neues Meeting erhält es nach Freigabe das Transkript ohne die separat erfassten Stichpunkte. Die API kann Kosten verursachen.

**Automatisch analysieren** startet die zusätzliche Textanfrage nach erfolgreicher Transkription mit der zuvor freigegebenen Konfiguration. Bei einem Wechsel des Anbieters musst du die Automatik erneut aktivieren. Prüfe das Ergebnis, bevor du es mit **Kopieren** übernimmst oder über **Übernehmen** in die Abschnitte einfügst.

**Als Notiz sichern** übernimmt den Titel, deine ausgefüllten Abschnitte und das bisherige Transkript in eine neue lokale Notiz. Ohne Titel verwendet die App Datum und Uhrzeit. Mit **In Notizen öffnen** kannst du den Text später bearbeiten, einem Projekt zuordnen oder separat zusammenfassen.

Wenn du ein gespeichertes Meeting über seine Zeile öffnest, prüfe vor einer erneuten Analyse den **gesamten gespeicherten Text**. Das gewählte Textmodell kann dann auch deine eigenen Mitschriften erhalten. Über **Als neue Notiz** sicherst du den Vorschlag getrennt.

## Technik und Grenzen

- [MeetingSession](../macOS/App/Meetings.swift) verarbeitet den Ton im Arbeitsspeicher als Mono-PCM mit 24 kHz und 16 Bit. Eine Stunde entspricht rund 173 MB Audiodaten zuzüglich Arbeitspuffern und gegebenenfalls lokalem Sprachmodell. Es entsteht keine eigene Audiodatei. Ein Neustart stellt die Aufnahme nicht wieder her.
- Die App übergibt die Abschnitte nacheinander an denselben Kern wie ein Diktat. In der Regel dauert ein Abschnitt drei Minuten. Beim Beenden bleiben bereits empfangene App-Tonpakete über die Abschnittsgrenze hinweg erhalten. Ein Rest unter zwei Sekunden wird dem letzten vollständigen Abschnitt angehängt. Nach erfolgreicher Verarbeitung gibt die App den jeweiligen Tonabschnitt frei. Für die Erkennung bleiben Verlauf, Audioarchiv, Statistik und Gesprächskontext aus. Eigene Mitschriften gehen nicht mit der Aufnahme an den Anbieter.
- [MeetingCapture](../macOS/System/MeetingCapture.swift) verwendet die macOS-Auswahl von ScreenCaptureKit für genau eine App. Der Systemdialog kann die Auswahl als Bildschirmfreigabe bezeichnen. Spokello registriert ausschließlich einen Audioausgang und empfängt keine Bildpuffer. Ab macOS 15.2 kann es die gewählte App und zugeordnete Fenster prüfen. Ausgeschlossene Apps, fremde Fensterzuordnungen und die eigene App werden abgewiesen. Unter macOS 14 bis 15.1 ist nur das Mikrofon verfügbar.
- Mikrofon und App-Ton werden zu einer Spur gemischt. Je nach Gerät und App können Versatz, Stille oder doppelt hörbare Stimmen auftreten. Prüfe beide Pegel. Die Auswahl einer App garantiert keine Freigabe geschützter Inhalte.
- Die [lokalen Speicherregeln](DATEN.md#schutz-und-grenzen) gelten für gesicherte Notizen. Der Text bleibt unabhängig von den Fristen für den Diktatverlauf erhalten. Löschen auf dem Mac entfernt keine Daten, die bereits bei einem Cloud-Dienst angekommen sind.

## Meetings in GTK

Die [GTK-App](../linux/src/capture/meetings.rs) für [Linux](LINUX.md) und [Windows](WINDOWS.md) zeigt deine gespeicherten Meetings mit Dienst, Datum und Uhrzeit. Ein unbekannter Dienst erhält ein allgemeines Symbol. Mit **Öffnen** bearbeitest du die Notiz. **Analysieren** führt zum Vorschlag für Stichpunkte, Entscheidungen und Aufgaben.

### Manuell aufnehmen

1. Schalte den Privatmodus aus. Wähle unter **Audio & Sprache → Meetings** das Sprachmodell, die Sprache und die Art der Analyse. Über den Modellnamen in der Meetingliste gelangst du direkt dorthin. Prüfe den Pegel unter **Audio & Sprache**.
2. Für eine manuelle Aufnahme kannst du **Systemton** zuschalten. [PipeWire](../linux/src/audio/linux.rs) beziehungsweise [WASAPI](../linux/src/audio/wasapi.rs) erfasst den gesamten Ton der Standardausgabe. Das kann Benachrichtigungen, andere Apps und auf Windows auch weitere Sitzungen betreffen. Beim nächsten Meeting ist der Schalter wieder aus.
3. Wähle **Aufnehmen** und bestätige die Zustimmung aller Beteiligten. Beende die Aufnahme mit **Aufnahme beenden**. Die Höchstdauer beträgt 60 Minuten.
4. Nach dem Stopp bleibt die Aufnahme zunächst im Arbeitsspeicher. Wähle **Lokal transkribieren** oder bestätige den Versand der offenen Abschnitte an den gewählten Cloud-Anbieter. Ein erfolgreicher Abschnitt wird bei einem erneuten Versuch übersprungen.
5. Bearbeite Titel und Text. Mit **Analysieren** erhältst du einen getrennten Vorschlag. Erst **An Transkript anhängen** fügt ihn ein. **Als Notiz sichern** speichert den aktuellen Text. **Verwerfen** löscht die ungesicherten Inhalte nach Bestätigung.

Die lokale Analyse ordnet erkennbare Sätze nach Schlüsselwörtern. Sie kann Aussagen falsch einordnen oder übersehen. Für ein Textmodell erscheint vor dem manuellen Versand eine Bestätigung. Mit **Automatisch analysieren** kannst du die Übermittlung des Transkripts nach der Transkriptionsfreigabe vorab erlauben. Auch bei lokaler Spracherkennung kann der Text dann an den gewählten Anbieter gehen und Kosten auslösen.

### Erkennung und einmalige Freigabe

**Anrufe erkennen** ist anfangs aus. Die GTK-App prüft bei unterstützten Anruf-Apps, Messengern und Browsern die Zuordnung zwischen Vordergrundfenster und wiederholter Mikrofonaktivität. Unter Linux verwendet sie PipeWire, unter Windows die Prozess-ID der Audiositzung. Auch erkennbare Hilfsprozesse eines Browsers kommen infrage. Die gesonderte Option **Plattform im Browser erkennen** prüft, soweit verfügbar, die aktive Adresse lokal. Eine unklare Prozesszuordnung kann einen Hinweis verhindern. Browserhinweise starten keine Aufnahme. Eine Pegelprüfung kann wie ein Anruf wirken.

Unter **Automatik …** wählst du die App und bestätigst, dass alle Beteiligten zugestimmt haben. Die Freigabe gilt für einen erkannten Anruf innerhalb der nächsten 30 Minuten und für das angezeigte Mikrofon. Sie wird nur im Speicher gehalten. Eine erkannte Sitzungssperre, ein Wechsel der Sitzung, das Abschalten der Erkennung oder ein Wechsel der Aufnahmeeinstellungen hebt sie auf. Endet der erkannte Mikrofonzugriff, stoppt die Aufnahme bei der nächsten Prüfung. Die App wartet auch dann auf deine Transkriptionsentscheidung. Eine Sperre während der Aufnahme verwirft die temporäre Aufnahme.

## Aus einer Vereinbarung einen Termin machen

Über **Termin …** kontrollierst du die vorgeschlagene Zeit und die bearbeitbare Zusammenfassung. Wähle eine Kalenderdatei oder den [MCP-Export für Google Kalender und Outlook](UEBERGABE.md). Du entscheidest über die Übernahme. Spokello öffnet keine Kalenderkonten und lädt niemanden ein.
