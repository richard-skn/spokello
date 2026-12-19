[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/MAC-SYSTEM.md)

# Mac-Anbindung von Whisperless

Die [Mac-Anbindung](../macOS/System) steuert Ton, Tastenkürzel und die Eingabe in andere Apps. Diese Aufgaben laufen lokal. Ob anschließend Ton oder Text das Gerät verlässt, hängt von den [gewählten Modellen](ANBIETER.md) ab.

## Menüleiste und Freigaben

Das Wellensymbol in der Menüleiste öffnet ein natives Systemmenü. Der Kopf zeigt die aktuelle Tätigkeit und die Tageswerte. Bei gesperrtem Mac blendet er beides aus. Bei pausierter Statistik oder im Privatmodus entfällt die Zahlenzeile. Das Menü enthält Gerätewahl, Verarbeitungszeitpunkt, Bedienart, aktuelle Kürzel, Privatmodus und gegebenenfalls die Projektwahl. Eine eigene Bedienart je Kürzel bleibt nach einer Änderung des Standards erhalten. Für offene [Entwürfe](DATEN.md#entwürfe-auf-dem-mac) zeigt das Menü den Status und die Restzeit ohne Textvorschau. Für eine Aktion prüft die App den Zustand erneut.

Über **Einrichtung fortsetzen** im Menü oder den Status unten in der Seitenleiste kehrst du zum letzten Schritt der Einrichtung zurück. Erst nach Abschluss oder **Überspringen** kann die App **Bereit** anzeigen.

Während „Diktat prüfen“ geöffnet ist, führt „Prüfung fortsetzen“ zurück zum selben Entwurf. Weitere Diktate ohne sicheres Ziel warten in der Menüleiste, bis die Prüfung geschlossen ist. Die Ablaufzeiten laufen weiter. „Zurück“ erhält Änderungen bis zum Ablauf, „Ziel wählen“ bestätigt den bearbeiteten Text.

**Berechtigungen** bündelt **Mikrofon**, **Text einfügen** und die optionale **Eingabeüberwachung**. Bei einer fehlenden Freigabe führen Übersicht, Seitenleiste und Menü dorthin. Die App fordert den Mikrofonzugriff erst nach deiner Auswahl an. Für das Einfügen öffnet sie auf Wunsch die Systemeinstellungen. Die schwebende Hilfe benennt den zuständigen Bereich und bietet bis einschließlich macOS 27.2 die laufende lokale App als Ziehobjekt an. Für macOS ab 27.3 verweist die Anleitung auf **Datenschutz & Sicherheit** und die Auswahl einzelner Ziel-Apps. Du änderst die Freigaben selbst in macOS.

Die schwebende Hilfe schließt nach der Erlaubnis, beim Verlassen der Seite oder spätestens nach zwei Minuten. Während die Berechtigungsseite sichtbar ist, aktualisiert sie die drei Zustände alle zwei Sekunden. Die App prüft den Status beim Fokussieren ihres Fensters und beim Öffnen des Menüs. Nach einem Fokuswechsel aus einer sichtbaren Einrichtungs-, Zugriffs-, Einstellungs- oder Übersichtsansicht prüft sie ihn für höchstens zwei Minuten zusätzlich alle zwei Sekunden. Bei geschlossenem Hauptfenster läuft diese Prüfung nicht. Entfällt die Erlaubnis zum Einfügen, verwirft die App flüchtige Chatverknüpfungen.

### Wenn das Einfügen gesperrt bleibt

1. Wähle **Berechtigungen → Text einfügen → Erlauben** oder **Verwalten**. Unter **Datenschutz & Sicherheit** heißt die Systemseite je nach Version **Bedienungshilfen** oder **Gerätesteuerung und Datenzugriff**. Der Zugriff reicht über die Texteingabe hinaus. Gib ihn nur einer App, der du vertraust.
2. **Der Eintrag fehlt.** In der schwebenden Hilfe zeigt **Im Finder zeigen** die laufende App. Verwende die installierte Kopie aus „Programme“. Ziehe sie in die Liste oder wähle sie über „+“ aus, sofern macOS das anbietet. Bestätige die Freigabe direkt in den Systemeinstellungen.
3. **Der Schalter ist an, aber die App meldet keinen Zugriff.** Sichere offene Entwürfe, beende Whisperless über die Menüleiste und starte die installierte App erneut. Öffne **Berechtigungen**. Der angezeigte Stand aktualisiert sich automatisch. Nach einem [lokal signierten Update](BUILD.md) kann sich die Identität der App geändert haben. Wenn du der installierten App vertraust und macOS die beiden Tasten anbietet, markiere nur den Eintrag **Whisperless.app**. Entferne diesen Listeneintrag über „−“ und wähle über „+“ dieselbe installierte App aus „Programme“ aus. Bestätige die Systemanfrage direkt am Mac.
4. Verwende **Einfügen testen …** in der Menüleiste, sobald macOS der laufenden App den Zugriff meldet. Bestätige ein leeres Nachrichtenfeld und entferne den eingefügten Text wieder. Einzelne Apps und Felder können die Eingabe weiterhin ablehnen.

Falls macOS **Apps auswählen** anbietet, beschränke die Freigabe auf die benötigten Ziele. Über die Infotaste kannst du die Auswahl prüfen. Whisperless braucht keinen Festplattenvollzugriff.

## Aufnahme und Pegel

Die App fragt Mikrofonzugriff ausdrücklich an. Das App-Bundle braucht dafür `NSMicrophoneUsageDescription`. Ohne Freigabe startet `MacMicrophone.start` keine Aufnahme. Eine leere Gerätekennung verwendet das aktuelle Systemmikrofon. Eine gespeicherte UID wählt gezielt ein Gerät aus. Die Auswahl ändert keine macOS-Einstellung.

Beim Anschließen und Trennen eines Geräts aktualisiert die App die Geräteliste. Fehlt das gewählte Mikrofon, führt der Status in der Seitenleiste zur Auswahl. „Bereit“ setzt eine Mikrofonfreigabe, ein verfügbares Eingabegerät, eine eingerichtete Spracherkennung und mindestens ein aktives, erfolgreich registriertes Kürzel voraus. Die tatsächliche Erkennung lässt sich unter **Einrichtung → Dein erstes Diktat** prüfen.

Unter **Audio & Sprache** wird die Auswahl für Diktate, Notizen und Meetings getrennt aufgelöst. Die [Anbieterliste](ANBIETER.md) nennt mögliche Modelle und den Zeitpunkt der Übertragung. Schlüssel liegen je Dienst in einem eigenen Eintrag im [Schlüsselbund](DATEN.md#schutz-und-grenzen).

AVCaptureSession startet und stoppt auf einer seriellen Warteschlange. AVCaptureAudioDataOutput liefert vor der Übergabe an Rust geprüftes Mono-PCM mit 24 kHz, 16 Bit, vorzeichenbehaftet und Little Endian. Es gibt keinen Dateiheader. Der Pegel basiert auf der mittleren Leistung der tatsächlich eingetroffenen Samples. Der Adapter gibt höchstens 30 Pegelaktualisierungen pro Sekunde aus. Bei der Pegelanzeige unter **Audio & Sprache** bleibt die Übergabe an den Diktierkern aus.

Nach dem Start kann die Geräteinitialisierung noch laufen. Erst eintreffende Audiodaten lösen `onLevel` aus. Ein Pegel von null ist ein gültiges Signal. Fehlende Daten nach sechs Sekunden Startzeit oder zwei Sekunden im laufenden Betrieb lösen einen Fehler aus. **Pegel testen** endet nach spätestens zwölf Sekunden. Bei Sperre, Schließen oder Seitenwechsel startet eine verspätete Freigabe keine Messung mehr.

Der Adapter beobachtet die Trennung des ausgewählten Geräts, Laufzeitfehler, Unterbrechungen und unerwartete Stopps der aktuellen Aufnahmesitzung. Bei Systemstandard fordert er zusätzlich Core-Audio-Meldungen zum Standardeingang an und vergleicht die Gerätekennung. Auch ohne diesen Listener prüft er die Quelle vor dem Start, alle 500 Millisekunden und beim Beenden. Eine feste Geräteauswahl folgt keiner Änderung des Systemstandards.

`try microphone.stop()` liefert ausstehende gültige Blöcke vor der Rückkehr. Bei fehlenden Eingangsdaten, einem erkannten Quellenwechsel oder einem noch ausstehenden Paketfehler bricht die App vor der abschließenden Verarbeitung ab. `cancel()` verwirft ausstehende Blöcke. Beide Wege schließen die Sitzung auf der seriellen Warteschlange und entfernen deren Beobachter. Bei Live-Verarbeitung kann ein Abbruch bereits übermittelte Sprache nicht zurückholen.

Die Prüfung umfasst nur bereits eingegangene Daten und gemeldete Zustandsänderungen. Bei einem stark ausgelasteten Gerät kann AVFoundation verspätete Audioblöcke auslassen. Kurze Lücken ohne Systemmeldung können unbemerkt bleiben. Der tatsächliche Anlauf und mögliche Verluste am Wortende sind deshalb am jeweiligen Gerät zu prüfen.

### Gespräch aufzeichnen

[Meetings](MEETINGS.md) verwenden das ausgewählte Mikrofon und optional ab macOS 15.2 den Ton einer ausgewählten App. Die Quelle folgt keinem Fokuswechsel. Nur während der Aufnahme fordert die App eine Aktivität gegen den automatischen Display-Ruhezustand an. Eine manuelle Sperre, Ruhezustand oder Benutzerwechsel verwerfen den ungesicherten Entwurf.

## Globale Tastenkürzel

In der Standardbedienung gibt es zunächst ein Kürzel **Diktieren**. Der Mac ordnet die aktive App lokal einer Schreibweise zu, etwa einer kurzen Nachricht oder einer strukturierten Anfrage. App-Kennung und Fenstertitel sind dafür keine Modellanweisungen. Unter **Tastenkürzel → Erweitert** kannst du **Originalgetreu**, **Intelligent korrigiert** und **KI-Prompt** getrennt belegen. Beim Wechsel bleiben die Belegungen erhalten.

Normale Kombinationen laufen über die systemweite Hotkey-Registrierung von macOS. Die App vergleicht die Kürzel mit den bekannten Systembelegungen und fordert eine exklusive Registrierung an. Sie aktiviert eine geänderte Belegung erst, wenn alle neuen Registrierungen erfolgreich waren. Wiederholte Druckereignisse ohne Loslassen werden unterdrückt. Die Auswahl zwischen Halten, Umschalten und kombiniertem Modus erfolgt in der App.

Auch nach einem Wechsel in die Einstellungen öffnet ein Kürzel die unvollständige Ersteinrichtung wieder, ohne das Mikrofon zu starten. Für normale externe Diktate muss die Einrichtung beendet oder ausdrücklich übersprungen sein. Wer die Einrichtung später bewusst wiederholt und das Fenster schließt, kann gleich weiterdiktieren. Ein deaktiviertes Kürzel lässt sich direkt neu belegen und damit aktivieren. Das Übungsfeld und die Sprechtaste beenden eine gehaltene Leertaste auch dann, wenn vor dem Loslassen zusätzlich Umschalt gedrückt wird.

Einzelne Option-Tasten und Fn nutzen passive Ereignismonitore. Das setzt eine passende Systemfreigabe voraus. Die App wartet beim Halten 150 Millisekunden, ob eine andere Taste oder ein Mausklick folgt. Ein kurzer Einzeltipp wird beim Loslassen gemeldet. Die Monitore geben die ursprünglichen Eingaben unverändert weiter. Dadurch kann die Systemfunktion der Globus-Taste parallel reagieren. Ein Kürzel mit Control oder Befehlstaste ist in diesem Fall zuverlässiger.

Sobald aus der Einzeltaste eine Kombination wird, stoppt der ausstehende Start. War das Halten bereits gemeldet, erhält die App die betroffene Kürzelkennung für den Abbruch. Damit läuft ein Diktat mit einem anderen Kürzel weiter. Erst nach dem Loslassen aller beteiligten Sondertasten ist ein neuer Einzeltipp möglich. Das gilt auch, wenn beide Option-Tasten gleichzeitig gedrückt wurden.

Vor dem Ruhezustand, beim Sperren oder beim Benutzerwechsel ruft die App `resetInput()` auf. Der Adapter verwirft gehaltene Kürzel und einen ausstehenden Einzelstart und gibt die temporäre Escape-Belegung frei. Ein verspätetes Loslassen löst kein Ende eines Diktats aus. Die regulären globalen Kürzel bleiben registriert.

Escape wird nur während der von der App freigegebenen Abbruchphase registriert. Solange das Kürzel gedrückt ist, ergänzt die App eine temporäre Kombination mit denselben Modifikatortasten. So kann man etwa beim Halten von ⌃⌥1 mit ⌃⌥ Esc abbrechen. Reservierte Kombinationen wie ⌘⌥ Esc bleiben ausgespart. Scheitert die exklusive Registrierung von Esc, probiert die App eine passive Beobachtung. Dann kann auch die Ziel-App Escape empfangen. Eine geschützte Tastatureingabe und reservierte Systemkürzel können die Zustellung verhindern.

## Anmelden und Schließen

Whisperless registriert sich nur auf deinen Wunsch beim macOS-Anmeldedienst. Falls eine weitere Freigabe nötig ist, führt die App zu den Anmeldeobjekten in den Systemeinstellungen. Beim erkannten Anmeldestart erscheint nur das Menüleistensymbol. Das Schließen des Fensters lässt die App weiterlaufen. **⌘Q** beendet sie.

Beim Schließen sichert Whisperless ausstehende Notizänderungen. Schlägt das fehl, bleibt das Fenster offen. Sonst entfernt die App die Fensterinhalte einschließlich Eingabefeldern und stoppt Pegelanzeige, Einrichtungsdiktat und Vorschau. Menüleiste, reguläre Diktate und die zeitlich begrenzte Zielauswahl funktionieren weiter. Bei geschlossenem Fenster lädt die App für die Menüleiste nur Einstellungen, Statistik und Projekte. Der Verlauf und die Notizliste werden freigegeben und vor dem nächsten Fensteraufbau erneut eingelesen. Ein bloßer Fokuswechsel lässt sie sichtbar. Beim Wiederöffnen einer Notiz zeigt der Editor die markierte Passage wieder an. Alte Diktate dürfen den neu aufgebauten Editor auch bei identischem Text und Cursor nicht automatisch befüllen.

Meldet macOS eine Sperre oder einen Benutzerwechsel, verdeckt Whisperless die Oberfläche und die geöffneten Dialoge. Die Navigation und die geschützten Inhalte werden dabei für die Bedienungshilfen ausgeblendet. Nicht gesicherte Eingaben im Notizeditor bleiben bis zur Rückkehr in der App. Flüchtige Diktate in der Zielauswahl und die Eingabe des API-Schlüssels werden verworfen.

## Text am richtigen Ort einfügen

Bei einem eindeutig geprüften Feld fügt Whisperless das Diktat direkt ein. **Allgemein → Diktate → Einfügefenster anzeigen** ist standardmäßig aus. Fehlt das Feld oder ist eine Bestätigung nötig, öffnest du die Zielwahl selbst über das Streben-Symbol in der Menüleiste.

- **Diktat bereit** öffnet den Entwurf. Klicke in das gewünschte Feld und bestätige **Hier einfügen**.
- **Einfügen nicht bestätigt** bedeutet, dass der Schreibbefehl bereits ausgelöst wurde. Prüfe zuerst das Feld. Der Text kann dort schon stehen. Whisperless wiederholt den Befehl nicht automatisch.

Mit eingeschaltetem Einfügefenster öffnet sich die Zielwahl in diesen Fällen von selbst. **Unsichere Korrekturen prüfen** ist ein eigener Schalter. Ist er aus, verwendet die App bei einer unsicheren Überarbeitung den ursprünglichen Wortlaut mit gegebenenfalls lokaler Gliederung. Ein Speicherfehler bleibt sichtbar. Er löst für sich allein keine Textprüfung aus.

`MacTextTarget.capture` verwendet die Bedienungshilfen nach Freigabe. Der Adapter prüft das aktive fremde Fenster und das fokussierte Eingabefeld. Er verwirft erkennbare Passwortfelder, geschützte Eingaben, Konsolen und nicht unterstützte Ziele. Er speichert für den Vergleich eine Prüfsumme des Entwurfs und die Auswahl. Sehr große Entwürfe über 32.768 UTF-16-Einheiten und unklare Auswahlbereiche sind für die automatische Eingabe ausgeschlossen.

Während Aufnahme und Verarbeitung folgt Whisperless der aktiven App. Auch innerhalb derselben App prüft es etwa alle 220 ms im Hintergrund den Fokus und die Schutzmerkmale. Bei unverändertem Editor liest diese Prüfung keinen Entwurf. Für ein anderes Feld erfasst sie dessen Auswahl und eine lokale Prüfsumme, ohne neuen Kontext anzufordern. Pro Diktat läuft höchstens eine solche Hintergrundabfrage gleichzeitig. Die App verwirft verspätete Ergebnisse nach Abbruch, Sperre und Diktatende.

Vor der Eingabe prüft Whisperless den aktuellen Prozess und das Feld erneut. Das gilt auch für einen App-Wechsel nach der letzten Hintergrundabfrage. Ein früheres Feld im Hintergrund ist kein Ausweichziel. Eine schon beim Start markierte Passage darf bei unverändertem Ziel ersetzt werden. Eine Markierung im neu gewählten Feld oder bereits verwendeter Kontext eines anderen Empfängers erfordern deine Bestätigung. Bis dahin bleibt das Diktat in der Menüleiste verfügbar.

Unmittelbar vor dem Schreiben vergleicht der Adapter die Prozesskennung von Fenster und Feld, die AX-Objekte, das Webdokument, die Auswahl und den Entwurf. Zusätzlich prüft er Feldrolle, Feldkennung, DOM-Kennung, Platzhalter, Beschreibung und Titel. Wechselt der Empfänger in einem wiederverwendeten Editor, verfällt das alte Ziel auch nach einer manuellen Bestätigung. Bei vollständig identischen, von macOS gemeldeten Merkmalen kann ein Gesprächswechsel unsichtbar bleiben.

Die Liste der Auswahlbereiche ist optional. Meldet eine App sie, muss genau ein Bereich mit der primären Auswahl übereinstimmen. Fehler beim Lesen der Schutzmerkmale oder widersprüchliche Angaben stoppen die Eingabe. Ein nicht unterstütztes optionales Attribut darf fehlen.

Ein leeres AppKit-Textfeld kann `AXIdentifier` und `AXDescription` anbieten und dennoch bei der Abfrage `AXError.failure` ohne Wert melden. Nur bei der Rolle `AXTextArea` behandelt Whisperless diesen Fall bei diesen beiden Beschriftungen wie eine nicht gesetzte Angabe. Das gilt weder für die Schutzmerkmale noch für die Auswahl oder die Ermittlung eines fehlenden Felds. Zeitüberschreitungen bleiben Fehler.

Der Adapter bündelt unabhängige Attribute innerhalb einer Prüfung. Zuerst liest er die vier Zustandsmerkmale für Aktivierung, Bearbeitbarkeit, Schutz und Fokus, nach der Schutzprüfung die sechs Beschriftungen. Jeder Einzelwert muss die gleichen Prüfungen wie bei einer Einzelabfrage bestehen. Meldet der Editor einen Platzhalter ohne Fehlercode, fragt Whisperless das betroffene Attribut separat ab. Fehlt die gesamte Schnittstelle, bleiben die Einzelabfragen aktiv. Die App verwendet frühere Antworten bei der nächsten Zielprüfung nicht wieder.

Der Adapter prüft die Schreibbarkeit zur Laufzeit. Er ersetzt die Auswahl über `AXSelectedText`. Ist dieser Weg nicht verfügbar, darf er den gesamten Feldwert nur bei leerem oder vollständig markiertem Feld setzen.

Die [Aufnahmeleiste](DESIGN.md) zeigt neben dem Pegel nur das Symbol der aktiven App, auch wenn das Zielfeld noch offen ist. VoiceOver nennt die App und unterscheidet „Ziel“ und „Zielfeld offen“. Ein Fragezeichen erscheint nur, wenn sich keine App zuordnen lässt. Eine eigene Notiz hat ein Notizsymbol, ein Diktat aus der Einrichtung das Whisperless-Symbol. Pegel und Verarbeitungsimpuls laufen beim Wechsel weiter. Nur bei mehreren Bildschirmen und aktiver Anzeige erfragt Whisperless je erkanntem Ziel einmal Position und Größe des Fensters. Die Angaben bleiben lokal und beeinflussen die Erlaubnis zum Einfügen nicht.

Beim Lesen prüft Whisperless zuerst den vollständigen Feldwert `AXValue`. Widerspricht dessen UTF-16-Länge der gemeldeten Zeichenzahl, bricht die Prüfung ab. Das gilt auch nach einer Auswahlersetzung. Ein leerer Editor muss ausdrücklich den leeren Text zurückgeben. Bei vorhandenen Zeichen vergleicht die App den Feldwert mit dem lesbaren Textbereich, sofern der Editor beides liefert. Weichen die Texte trotz gleicher Länge voneinander ab, wird das Ziel abgelehnt.

Fehlt der Feldwert, akzeptiert Whisperless nur einen Textbereich mit passender positiver Länge. Bei solchen Feldern ist die App auf die gemeldete Zeichenzahl angewiesen. Durchgehend veraltete Angaben des Editors bleiben möglicherweise unerkannt. Lesen und Schreiben sind getrennte Systemaufrufe. Ein Wechsel genau dazwischen bleibt möglich.

### ChatGPT auf dem Mac

Für ChatGPT, Codex und Claude gelten zusätzliche Fokusprüfungen. Die Kennungen sind `com.openai.codex`, `com.openai.chat` und `com.anthropic.claudefordesktop`. Meldet die App eine Gruppe oder einen Webbereich, folgt Whisperless nur einem expliziten Fokusverweis. Bei fokussiertem statischem Text kommt dessen direkter übergeordneter Editor infrage. Meldet die App ausdrücklich keinen Fokus, kann das aktive Fenster selbst ein fokussiertes Feld benennen. In allen drei Fällen muss sich der mehrzeilige Editor im selben Prozess und Fenster befinden und seinen Fokus bestätigen. Whisperless sucht keine Eingabefelder in anderen Fenstern und setzt selbst keinen Fokus.

Vor dem Start der Live-Verbindung prüft die App nochmals, ob seit Beginn der Aufnahme das Programm gewechselt hat. Auch beim letzten Wechsel direkt vor dem Einfügen kann sie den Zugänglichkeitsbaum in Electron anfordern. Das erteilt keine Berechtigung in macOS.

Ein allgemeiner Fenstertitel allein erfordert in diesen mehrzeiligen Chatfeldern keine Bestätigung. Fehlt die primäre Auswahl, gilt die Einfügemarke am Anfang nur bei bestätigtem Fokus, ausdrücklich leerem Feldwert und gemeldeter Länge null. Eine vorhandene Auswahlliste muss dann genau diesen einzelnen Bereich enthalten. Andere Programme mit unklarem generischem Chatfenster benötigen weiterhin eine Bestätigung.

Unter **Allgemein → Diktate** ist **Einsetzen über das App-Menü** standardmäßig aktiv. In diesen Chatfeldern versucht Whisperless zuerst den Menüpunkt für Einsetzen in der geprüften App. Im Privatmodus und bei einer App-Ausnahme ist dieser Weg gesperrt. Ohne direkt schreibbare AX-Attribute muss der Editor seine Bearbeitbarkeit, seinen Fokus und seinen aktivierten Zustand ausdrücklich bestätigen. Ein ausdrücklich verneinter Feldfokus sperrt beide Eingabewege. Für die Menüaktion muss auch ein direkt beschreibbares Feld seinen Fokus bestätigen. Der Befehl muss dem jeweiligen Prozess gehören, den Standardkurzbefehl ⌘V tragen und vor der Ausführung aktiviert sein. Das kann bei zuvor leerer Zwischenablage erst mit dem neuen Text der Fall sein. Ein Verbindungsfehler oder ein unlesbares Feld reicht für die Eingabe nicht.

Für den Menüweg verwendet Whisperless kurz die lokale Zwischenablage mit `currentHostOnly`. Die App prüft vor dem Menüaufruf und der Wiederherstellung eine zufällige Kennung und den Änderungszähler. Geschützte oder nicht vollständig lesbare Inhalte verhindern diesen Weg.

Nach etwa 400 ms versucht die App, die vorherigen Inhalte bei unveränderter Zwischenablage wiederherzustellen. Das gilt auch beim Sperren und regulären Beenden. Andere Apps können den Text in der Zwischenzeit lesen. Bei einem Absturz oder erzwungenen Ende kann er zurückbleiben. Nur vor Auslösen des Menübefehls darf die App nach erneuter vollständiger Prüfung zur direkten AX-Eingabe wechseln. Nach einem Schreibbefehl ist jeder weitere automatische Versuch gesperrt.

Bei der direkten AX-Eingabe in ein leeres Chatfeld hat ein schreibbarer Feldwert Vorrang. Bei einem vorhandenen Entwurf mit Teilauswahl oder Cursor mitten im Text ersetzt Whisperless nie den gesamten Inhalt.

Nach einer akzeptierten Schreibanfrage in ChatGPT oder Claude liest die App den Feldinhalt erstmals nach rund 16 ms. Bei Bedarf liest sie nach 55 und 165 ms erneut, jeweils ab dem Schreibvorgang gerechnet. Der vollständige erwartete Wert muss übereinstimmen. Ein passender Textanfang bei verzögert aktualisierter Zeichenzahl genügt nicht. Die Nachprüfung liest nur. Fehlt die Bestätigung, bleibt der Entwurf standardmäßig ohne zusätzliches Fenster in der Menüleiste. Das Nachladen von Verlauf und Statistik wartet auf den Abschluss der Prüfung. Bei Sperre oder Beenden entfällt beides.

**Einfügen testen …** beendet die Pegelanzeige und schreibt einen festen kurzen Text nur nach Bestätigung in ein nachweislich leeres Feld. Ein Zielwechsel macht die Bestätigung ungültig. Die Funktion kommt ohne Ton, Sprachmodell, Kontext oder Verlauf aus. Entfällt die Freigabe, bleiben andere ausstehende Diktate erhalten.

Der Adapter sendet keine Tastendrücke. Die direkte AX-Eingabe kommt ohne Zwischenablage aus. Er vergleicht den gesamten erwarteten Feldinhalt mit dem Ergebnis. Dadurch reicht eine vorher bereits vorhandene Zeichenfolge am Cursor als Erfolgsnachweis nicht aus. Falls die App die Änderung erst verzögert anzeigt, kann die Bestätigung ausbleiben. Um Doppelungen zu vermeiden, erfolgt kein zweiter automatischer Versuch.

Nach einer unbestätigten Schreibanfrage bleibt der Hinweis am flüchtigen Entwurf erhalten. Bei der erneuten Zielwahl prüft Whisperless den ohnehin erfassten Feldinhalt auf das vollständige Diktat. Bei einem Treffer ist die direkte Wiederholung in diesem Feld gesperrt. Andere leere Felder bleiben wählbar. Das gilt auch für einen fehlgeschlagenen manuellen Versuch. Abweichende Formatierung, Teilstücke und verspätet gemeldete Änderungen lassen sich so nicht sicher erkennen. Selbst kopierter Text liegt außerhalb dieser Prüfung.

Solange die Zielwahl offen ist, aktualisieren ein Mausklick oder ein Programmwechsel das angebotene Feld. Direkt aufeinanderfolgende Ereignisse werden 80 ms lang zusammengefasst. Die Zielwahl benötigt auch nach einem Wechsel eine Bestätigung und verschwindet nach 14 Sekunden in der Menüleiste. Der nächste Aufruf zeigt die verbleibende Zeit. Eine späte Fehlermeldung erhält wieder bis zu 14 Sekunden Anzeigezeit. Weder die Meldung noch eine erneute Zielwahl verlängert die Lebensdauer des Entwurfs.

### Terminal

Whisperless schreibt nie automatisch in eine Konsole. Für Terminal, iTerm2, Ghostty, kitty, Alacritty und WezTerm kann die Zielwahl das Einsetzen einer einzelnen Zeile anbieten. Voraussetzung sind **Allgemein → Diktate → Einsetzen über das App-Menü** und ein eindeutig erkannter, ungeschützter Eingabebereich. Öffne **Diktat bereit** in der Menüleiste und prüfe das angezeigte Ziel. Erst **Hier einfügen** bestätigt einmalig den Einsetzen-Befehl für denselben Prozess, dasselbe Fenster und denselben Bereich.

Das Kürzel **Diktieren** verwendet im erkannten Terminal den Wortlaut der Spracherkennung ohne KI-Korrektur. Nur bei natürlichem Text kann die App klar parallele Anforderungen lokal mit ` • ` innerhalb derselben Zeile trennen. Weitere Gliederung entfällt. Dieser Schritt macht aus mehrzeiligem Text keine zulässige Terminalzeile.

Weicht ein Standarddiktat vom erkannten Wortlaut ab, musst du die Fassung vor der Terminalübergabe prüfen. Das gilt auch beim späteren Wechsel aus einem Chat. „Original vergleichen“ und „Original übernehmen“ sind verfügbar, wenn das gespeicherte Original abweicht. „Zurück“ behält Bearbeitungen ohne Freigabe. „Ziel wählen“ bestätigt die angezeigte Fassung. Erst „Hier einfügen“ setzt sie als Einzelzeile in die bestätigte Terminaleingabe ein.

Der Einsetzen-Befehl nutzt kurz die lokale Zwischenablage. Der Terminalinhalt wird nicht ausgelesen. Die App drückt weder Return noch andere Tasten. Prüfe die Zeile selbst vor dem Ausführen.

Mehrzeilige Texte, Steuerzeichen, unsichtbare Formatzeichen und Texte über 8.192 UTF-8-Bytes sind ausgeschlossen. Für die Eingabe aus der Einrichtung, nach einem unbestätigten Schreibversuch, im Privatmodus und bei App-Ausnahmen ist dieser Weg gesperrt. Ob ein Terminal das Menü und den Eingabebereich eindeutig an macOS meldet, hängt von der jeweiligen App ab.

### Ohne Textfeld als Notiz

Nur bei einem dafür eingerichteten Kürzel prüft `MissingTarget.capture(expectedPID:)` zu Beginn, ob ein normales Hauptfenster eindeutig ohne Texteingabe fokussiert ist. Zugelassen sind ein ausdrücklich leerer Fokus (`AXError.noValue` für `AXFocusedUIElement`) oder eine eindeutig fokussierte Schaltfläche, Checkbox, Optionsschaltfläche oder ein Aufklappdreieck außerhalb eines Editors. Der Abgleich benötigt keine Feldinhalte.

Vor dem Speichern vergleicht `isCurrent()` erneut Prozess, Fenster, Fokus und eine Prüfsumme aus Titel, Dokumentbezug und gegebenenfalls Bedienelementmerkmalen. Bei geschützten oder unklaren Feldern, generischen Chattiteln, fehlenden Berechtigungen, nicht unterstützten Fokusabfragen oder Zeitüberschreitungen entfällt die automatische Notiz. Das Diktat bleibt zur Zielwahl bereit. Die Prüfung vergleicht zwei Zeitpunkte. Ein zwischenzeitlicher Wechsel mit Rückkehr zum unveränderten Ausgangszustand ist damit nicht erkennbar.

### Kontext und Zielwechsel

Bei einem erkannten Zielwechsel informiert Whisperless den Kern über `targetChanged`. Der Kern verwirft noch nicht versandte Hinweise zum Ausgangsziel und entfernt den Projekt- und App-Bezug für die noch ausstehende Speicherung. Eine bereits fertige Speicherung ändert sich dadurch nicht mehr. Bereits übermittelte Gesprächsausschnitte lassen sich nicht zurückholen. In diesem Fall erfordert ein anderer Empfänger eine Bestätigung. Diktate aus der Einrichtung, erneut verarbeitete Aufnahmen und die eigene Notizeingabe folgen keinem externen Fokus.

Die Option **Aktuelles Gespräch berücksichtigen** ist zunächst aus. Im Privatmodus, bei ausgeschlossenen Apps und ohne aktive Textkorrektur bleiben Kontext und Dokumentkennung aus. Der Entwurfsvergleich im fokussierten Feld bleibt zum Schutz vor Fehleingaben aktiv. Bei freigegebenem Kontext bildet die Mac-App einen Ausschnitt von bis zu 960 Zeichen rund um die Auswahl. Bei erkennbaren ChatGPT- und Claude-Webgesprächen können darin bis zu drei sichtbare Textbausteine einer eindeutig benannten Nachrichtenliste enthalten sein. Der Kern filtert den Ausschnitt und gibt davon höchstens 480 Zeichen zur Spracherkennung an OpenAI oder an den gewählten Textanbieter weiter. Das können auch Worte anderer Personen sein. Die App durchsucht keine weiteren Fenster und erstellt keine Screenshots.

Bei Web-Editoren können Chromium und WebKit eine DOM-Kennung über die Bedienungshilfen bereitstellen. Der Adapter berücksichtigt `AXDOMIdentifier` und `AXIdentifier` nur für die Feldprüfung und klar benannte Listen. Er liest keinen ganzen Chat aus. Bei zugelassenen Electron-Apps kann `AXManualAccessibility` helfen, das aktive Eingabefeld über die bereits freigegebenen Bedienungshilfen zu melden. Wiederholte Abfragen desselben laufenden Programms wiederholen einen erfolgreichen Aufruf nicht. Die Anfrage ändert keine macOS-Freigabe.

Als Dokumentkennung dienen Prüfsummen aus App- und Dokumentbezug. Bei Web- und Chat-Apps werden lokale Startdateien einer Oberfläche grundsätzlich ausgeschlossen. Nur direkte HTTPS-Gesprächsadressen der Form `chatgpt.com/c/<ID>`, `chat.openai.com/c/<ID>` oder `claude.ai/chat/<ID>` erhalten hier eine Kennung. Bei Web- und Chat-Apps erfordern allgemeine Fenstertitel ohne solche Zuordnung eine Bestätigung. Die [geprüften mehrzeiligen Eingabefelder in ChatGPT und Claude](#chatgpt-auf-dem-mac) sind die Ausnahme. Eine Kennung für ein Gespräch liefert allein noch keine verlässliche Zuordnung zu einem Kundenprojekt.

Die [Mac-App](../macOS/App/Dictation.swift) prüft, ob der Text im vorgesehenen Feld ankommt. Sie lernt keine Wortkorrekturen aus späteren Änderungen. Die Datenübersicht erklärt, wie du [frühere Sprachdaten löschst](DATEN.md#wörterbuch-und-projektwissen).

## Einrichtung, Abbruch und Freigaben

Im ersten Schritt der Einrichtung erkennt Whisperless das Tastenkürzel ohne Mikrofon. **Dein erstes Diktat** startet nur bei aktivem Fenster. Verlässt du während der Aufnahme die Seite oder verliert das Fenster den Fokus, verwirft die App diese Aufnahme und setzt die Gestenerkennung zurück. Ein gewöhnliches Diktat bleibt dagegen beim Fensterwechsel aktiv und prüft sein Ziel erneut. Bereits übertragene Live-Pakete lassen sich nicht zurückholen.

Bei einem erkannten Entzug der Mikrofonfreigabe bricht die App eine laufende Aufnahme ab. Sie prüft den Mikrofonstatus außerdem mit der Geräteprüfung alle 500 ms und unmittelbar vor der Übergabe des letzten Tonblocks. Ein ausdrücklich gestarteter Wiederholungsversuch aus einer erlaubten lokalen Aufnahme benötigt kein Mikrofon.

Solange du das geschützte Schlüsselfeld bearbeitest, ist der nächste Einrichtungsschritt bis zur Prüfung oder zum Abbruch gesperrt. Die Einrichtung erfährt nur, ob die Eingabe läuft. Bei einer fehlgeschlagenen Zugangsprüfung prüft die App den lokalen Eintrag erneut. Ein Netzwerkfehler entfernt keinen Schlüssel.
