[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/MAC-SYSTEM.md)

# Mac-Anbindung von Spokello

Die [Mac-Anbindung](../macOS/System) steuert Ton, Tastenkürzel und die Eingabe in andere Apps. Diese Aufgaben laufen lokal. Ob anschließend Ton oder Text das Gerät verlässt, hängt von den [gewählten Modellen](ANBIETER.md) ab.

## Menüleiste und Freigaben

Das Wellensymbol in der Menüleiste öffnet ein natives Systemmenü. Der Kopf zeigt die aktuelle Tätigkeit und die Tageswerte. Bei gesperrtem Mac blendet er beides aus. Bei pausierter Statistik oder im Privatmodus entfällt die Zahlenzeile. Das Menü enthält Gerätewahl, Verarbeitungszeitpunkt, Bedienart, aktuelle Kürzel, Privatmodus und gegebenenfalls die Projektwahl. Eine eigene Bedienart je Kürzel bleibt nach einer Änderung des Standards erhalten. Für offene [Entwürfe](DATEN.md#flüchtige-entwürfe) zeigt das Menü den Status und die Restzeit ohne Textvorschau. Für eine Aktion prüft die App den Zustand erneut.

Lass eine einzelne Option- oder Fn-Taste vor dem Klicken los. Solange die App das Loslassen nicht erkannt hat, kann sie einen Mausklick als Kombination werten und die Aufnahme verwerfen. Bei einer laufenden Aufnahme kannst du im Menü **Aufnahme beenden** wählen, um den Ton wie beim Loslassen zu verarbeiten. **Diktat abbrechen** verwirft die laufende Eingabe. **Verarbeitung abbrechen** verhindert das Einfügen eines noch ausstehenden Ergebnisses. Bereits übertragener Ton oder ein bereits gespeicherter Verlaufseintrag lässt sich so nicht zurückholen. Die Aktionen gelten nur für das Diktat, für das du das Menü geöffnet hast.

Über **Einrichtung fortsetzen** im Menü oder den Status unten in der Seitenleiste kehrst du zum letzten Schritt der Einrichtung zurück. Erst nach Abschluss oder **Überspringen** kann die App **Bereit** anzeigen.

Während „Diktat prüfen“ geöffnet ist, führt „Prüfung fortsetzen“ zurück zum selben Entwurf. Weitere Diktate ohne sicheres Ziel warten in der Menüleiste, bis die Prüfung geschlossen ist. Die Ablaufzeiten laufen weiter. „Zurück“ erhält Änderungen bis zum Ablauf, „Ziel wählen“ bestätigt den bearbeiteten Text.

**Allgemein → Berechtigungen** bündelt **Mikrofon**, **Text einfügen** und die optionale **Eingabeüberwachung**. Bei einer fehlenden Freigabe führen Übersicht, Seitenleiste und Menü dorthin. Die App fordert den Mikrofonzugriff erst nach deiner Auswahl an. Für das Einfügen öffnet sie auf Wunsch die Systemeinstellungen. Die schwebende Hilfe benennt den zuständigen Bereich und bietet bis einschließlich macOS 27.2 die laufende lokale App als Ziehobjekt an. Für macOS ab 27.3 verweist die Anleitung auf **Datenschutz & Sicherheit** und die Auswahl einzelner Ziel-Apps. Du änderst die Freigaben selbst in macOS.

Die schwebende Hilfe schließt nach der Erlaubnis, beim Verlassen der Seite oder spätestens nach zwei Minuten. Solange die Gruppe „Berechtigungen“ geöffnet ist, aktualisiert die App die drei Zustände alle zwei Sekunden. Die App prüft den Status beim Fokussieren ihres Fensters und beim Öffnen des Menüs. Nach einem Fokuswechsel aus einer sichtbaren Einrichtungs-, Einstellungs- oder Übersichtsansicht prüft sie ihn für höchstens zwei Minuten zusätzlich alle zwei Sekunden. Bei geschlossenem Hauptfenster läuft diese Prüfung nicht. Entfällt die Erlaubnis zum Einfügen, verwirft die App flüchtige Chatverknüpfungen.

### Wenn das Einfügen gesperrt bleibt

1. Wähle **Allgemein → Berechtigungen → Text einfügen → Erlauben** oder **Verwalten**. Unter **Datenschutz & Sicherheit** heißt die Systemseite je nach Version **Bedienungshilfen** oder **Gerätesteuerung und Datenzugriff**. Der Zugriff reicht über die Texteingabe hinaus. Gib ihn nur einer App, der du vertraust.
2. **Der Eintrag fehlt.** In der schwebenden Hilfe zeigt **Im Finder zeigen** die laufende App. Verwende die installierte Kopie aus „Programme“. Ziehe sie in die Liste oder wähle sie über „+“ aus, sofern macOS das anbietet. Bestätige die Freigabe direkt in den Systemeinstellungen.
3. **Der Schalter ist an, aber die App meldet keinen Zugriff.** Sichere offene Entwürfe, beende Spokello über die Menüleiste und starte die installierte App erneut. Öffne **Allgemein → Berechtigungen**. Der angezeigte Stand aktualisiert sich automatisch. Nach einem [lokal signierten Update](BUILD.md) kann sich die Identität der App geändert haben. Wenn du der installierten App vertraust und macOS die beiden Tasten anbietet, markiere nur den Eintrag **Spokello.app**. Entferne diesen Listeneintrag über „−“ und wähle über „+“ dieselbe installierte App aus „Programme“ aus. Bestätige die Systemanfrage direkt am Mac.
4. Verwende **Einfügen testen …** in der Menüleiste, sobald macOS der laufenden App den Zugriff meldet. Bestätige ein leeres Nachrichtenfeld und entferne den eingefügten Text wieder. Einzelne Apps und Felder können die Eingabe weiterhin ablehnen.

Falls macOS **Apps auswählen** anbietet, beschränke die Freigabe auf die benötigten Ziele. Über die Infotaste kannst du die Auswahl prüfen. Spokello braucht keinen Festplattenvollzugriff.

## Aufnahme und Pegel

Die App fragt Mikrofonzugriff ausdrücklich an. Das App-Bundle braucht dafür `NSMicrophoneUsageDescription`. Ohne Freigabe startet `MacMicrophone.start` keine Aufnahme. Eine leere Gerätekennung verwendet das aktuelle Systemmikrofon. Eine gespeicherte UID wählt gezielt ein Gerät aus. Die Auswahl ändert keine macOS-Einstellung.

Beim Anschließen und Trennen eines Geräts aktualisiert die App die Geräteliste. Fehlt das gewählte Mikrofon, führt der Status in der Seitenleiste zur Auswahl. „Bereit“ setzt eine Mikrofonfreigabe, ein verfügbares Eingabegerät, eine eingerichtete Spracherkennung und mindestens ein aktives, erfolgreich registriertes Kürzel voraus. Die tatsächliche Erkennung lässt sich unter **Einrichtung → Dein erstes Diktat** prüfen.

Unter **Audio & Sprache** wird die Auswahl für Diktate, Notizen und Meetings getrennt aufgelöst. Die [Anbieterliste](ANBIETER.md) nennt mögliche Modelle und den Zeitpunkt der Übertragung. Schlüssel liegen je Dienst in einem eigenen Eintrag im [Schlüsselbund](DATEN.md#schutz-und-grenzen).

AVCaptureSession startet und stoppt auf einer seriellen Warteschlange. AVCaptureAudioDataOutput liefert vor der Übergabe an Rust geprüftes Mono-PCM mit 24 kHz, 16 Bit, vorzeichenbehaftet und Little Endian. Es gibt keinen Dateiheader. Der Pegel basiert auf der mittleren Leistung der tatsächlich eingetroffenen Samples. Der Adapter gibt höchstens 30 Pegelaktualisierungen pro Sekunde aus. Bei der Pegelanzeige unter **Audio & Sprache** bleibt die Übergabe an den Diktierkern aus.

Nach dem Start kann die Geräteinitialisierung noch laufen. Erst eintreffende Audiodaten lösen `onLevel` aus. Ein Pegel von null ist ein gültiges Signal. Fehlende Daten nach sechs Sekunden Startzeit oder zwei Sekunden im laufenden Betrieb lösen einen Fehler aus. **Pegel testen** endet nach spätestens zwölf Sekunden. Bei Sperre, Schließen oder Seitenwechsel startet eine verspätete Freigabe keine Messung mehr.

Der Adapter beobachtet die Trennung des ausgewählten Geräts, Laufzeitfehler, Unterbrechungen und unerwartete Stopps der aktuellen Aufnahmesitzung. Bei Systemstandard fordert er zusätzlich Core-Audio-Meldungen zum Standardeingang an und vergleicht die Gerätekennung. Auch ohne diesen Listener prüft er die Quelle vor dem Start, alle 500 Millisekunden und beim Beenden. Eine feste Geräteauswahl folgt keiner Änderung des Systemstandards.

`try microphone.stop()` liefert ausstehende gültige Blöcke vor der Rückkehr. Bei fehlenden Eingangsdaten, einem erkannten Quellenwechsel oder einem noch ausstehenden Paketfehler bricht die App vor der abschließenden Verarbeitung ab. `cancel()` verwirft ausstehende Blöcke. Erfährt die App vom Entzug der Mikrofonfreigabe, schließt sie den Paketpuffer auch dann, wenn die Geräteeinrichtung noch aussteht. Beide Wege schließen die Sitzung auf der seriellen Warteschlange und entfernen deren Beobachter. Bei Live-Verarbeitung kann ein Abbruch bereits übermittelte Sprache nicht zurückholen.

Die Prüfung umfasst nur bereits eingegangene Daten und gemeldete Zustandsänderungen. Bei einem stark ausgelasteten Gerät kann AVFoundation verspätete Audioblöcke auslassen. Kurze Lücken ohne Systemmeldung können unbemerkt bleiben. Der tatsächliche Anlauf und mögliche Verluste am Wortende sind deshalb am jeweiligen Gerät zu prüfen.

### Gespräch aufzeichnen

[Meetings](MEETINGS.md) verwenden das ausgewählte Mikrofon und optional ab macOS 15.2 den Ton einer ausgewählten App. Die Quelle folgt keinem Fokuswechsel. Nur während der Aufnahme fordert die App eine Aktivität gegen den automatischen Display-Ruhezustand an. Eine manuelle Sperre, Ruhezustand oder Benutzerwechsel verwerfen den ungesicherten Entwurf.

## Globale Tastenkürzel

In der Standardbedienung gibt es zunächst ein Kürzel **Diktieren**. Der Mac ordnet die aktive App lokal einer Schreibweise zu, etwa einer kurzen Nachricht oder einer strukturierten Anfrage. App-Kennung und Fenstertitel sind dafür keine Modellanweisungen. Unter **Tastenkürzel → Erweitert** kannst du **Originalgetreu**, **Intelligent korrigiert** und **KI-Prompt** getrennt belegen. Beim Wechsel bleiben die Belegungen erhalten.

Normale Kombinationen laufen über die systemweite Hotkey-Registrierung von macOS. Die App vergleicht die Kürzel mit den bekannten Systembelegungen und fordert eine exklusive Registrierung an. Sie aktiviert eine geänderte Belegung erst, wenn alle neuen Registrierungen erfolgreich waren. Wiederholte Druckereignisse ohne Loslassen werden unterdrückt. Die Auswahl zwischen Halten, Umschalten und kombiniertem Modus erfolgt in der App.

Auch nach einem Wechsel in die Einstellungen öffnet ein Kürzel die unvollständige Ersteinrichtung wieder, ohne das Mikrofon zu starten. Für normale externe Diktate muss die Einrichtung beendet oder ausdrücklich übersprungen sein. Wer die Einrichtung später bewusst wiederholt und das Fenster schließt, kann gleich weiterdiktieren. Ein deaktiviertes Kürzel lässt sich direkt neu belegen und damit aktivieren. Das Übungsfeld und die Sprechtaste beenden eine gehaltene Leertaste auch dann, wenn vor dem Loslassen zusätzlich Umschalt gedrückt wird.

Einzelne Option-Tasten und Fn nutzen passive Ereignismonitore. Das setzt eine passende Systemfreigabe voraus. Die App wartet beim Halten 150 Millisekunden, ob eine andere Taste oder ein Mausklick folgt. Ein kurzer Einzeltipp wird beim Loslassen gemeldet. Die Monitore geben die ursprünglichen Eingaben unverändert weiter. Dadurch kann die Systemfunktion der Globus-Taste parallel reagieren. Ein Kürzel mit Control oder Befehlstaste ist in diesem Fall zuverlässiger. Für die Erkennung eines Doppeltipps zählt der Zeitpunkt der Tastendrücke und des Loslassens. So verändert ein langsamer Mikrofonstart die gemessene Geste nicht.

Sobald aus der Einzeltaste eine Kombination wird, stoppt der ausstehende Start. War das Halten bereits gemeldet, erhält die App die betroffene Kürzelkennung für den Abbruch. Das gilt nur, solange die Aufnahme tatsächlich läuft. Ein Diktat mit einem anderen Kürzel und die bereits laufende Verarbeitung bleiben erhalten. Erst nach dem Loslassen aller beteiligten Sondertasten ist ein neuer Einzeltipp möglich. Das gilt auch, wenn beide Option-Tasten gleichzeitig gedrückt wurden.

Beim Einschlafen, Aufwachen, Sperren oder Benutzerwechsel ruft die App `resetInput()` auf. Der Adapter verwirft gehaltene Kürzel und einen ausstehenden Einzelstart und gibt die temporäre Escape-Belegung frei. Ein verspätetes Loslassen löst kein Ende eines Diktats aus. Die regulären globalen Kürzel bleiben registriert. Entfallen beide Freigaben zur Beobachtung einzelner Sondertasten, setzt Spokello auch einen noch ausstehenden zweiten Tipp zurück.

Escape wird nur während der von der App freigegebenen Abbruchphase registriert. Solange das Kürzel gedrückt ist, ergänzt die App eine temporäre Kombination mit denselben Modifikatortasten. So kann man etwa beim Halten von ⌃⌥1 mit ⌃⌥ Esc abbrechen. Reservierte Kombinationen wie ⌘⌥ Esc bleiben ausgespart. Scheitert die exklusive Registrierung von Esc, probiert die App eine passive Beobachtung. Dann kann auch die Ziel-App Escape empfangen. Eine geschützte Tastatureingabe und reservierte Systemkürzel können die Zustellung verhindern.

## Anmelden und Schließen

Spokello registriert sich nur auf deinen Wunsch beim macOS-Anmeldedienst. Falls eine weitere Freigabe nötig ist, führt die App zu den Anmeldeobjekten in den Systemeinstellungen. Beim erkannten Anmeldestart erscheint nur das Menüleistensymbol. Das Schließen des Fensters lässt die App weiterlaufen. **⌘Q** beendet sie.

Beim Schließen sichert Spokello ausstehende Notizänderungen. Schlägt das fehl, bleibt das Fenster offen. Sonst entfernt die App die Fensterinhalte einschließlich Eingabefeldern und stoppt Pegelanzeige, Einrichtungsdiktat und Vorschau. Menüleiste, reguläre Diktate und die zeitlich begrenzte Zielauswahl funktionieren weiter. Bei geschlossenem Fenster lädt die App für die Menüleiste nur Einstellungen, Statistik und Projekte. Der Verlauf und die Notizliste werden freigegeben und vor dem nächsten Fensteraufbau erneut eingelesen. Ein bloßer Fokuswechsel lässt sie sichtbar. Beim Wiederöffnen einer Notiz zeigt der Editor die markierte Passage wieder an. Alte Diktate dürfen den neu aufgebauten Editor auch bei identischem Text und Cursor nicht automatisch befüllen.

Meldet macOS eine Sperre oder einen Benutzerwechsel, verdeckt Spokello die Oberfläche und die geöffneten Dialoge. Die Navigation und die geschützten Inhalte werden dabei für die Bedienungshilfen ausgeblendet. Nicht gesicherte Eingaben im Notizeditor bleiben bis zur Rückkehr in der App. Flüchtige Diktate in der Zielauswahl und die Eingabe des API-Schlüssels werden verworfen. Startet die App bereits bei gesperrter oder inaktiver Sitzung oder bei schlafenden Bildschirmen, wartet sie bei entsprechendem Systemsignal mit dem Öffnen der Bibliothek und dem Start der Dienste. Sie startet dabei im Hintergrund. Die zusätzliche Sperrinformation aus der Sitzungsabfrage ist nicht in jeder macOS-Version garantiert.

## Text am richtigen Ort einfügen

**Allgemein → Diktate → Im ursprünglichen Textfeld einfügen** ist auch nach einem Update standardmäßig eingeschaltet. Setze den Cursor vor dem Diktat. Du kannst danach in einer anderen App weiterarbeiten. Spokello prüft das ursprüngliche Fenster, das Feld, den Text und die Auswahl erneut. Es schreibt im Hintergrund nur direkt über die [Bedienungshilfen](https://developer.apple.com/documentation/applicationservices/1460434-axuielementsetattributevalue). Die andere App bleibt vorne. Ein Menü zum Einsetzen, ein Fensterwechsel oder eine automatische Wiederholung sind dafür ausgeschlossen. Ist das Zielfenster ausgeblendet, minimiert oder nicht sicher erkennbar, findest du den Entwurf in der Menüleiste.

Bei einem eindeutig geprüften Feld fügt Spokello das Diktat direkt ein. **Allgemein → Diktate → Einfügefenster anzeigen** ist standardmäßig aus. Fehlt das Feld oder ist eine Bestätigung nötig, öffnest du die Zielwahl selbst über das Streben-Symbol in der Menüleiste.

- **Diktat bereit** öffnet den Entwurf. Klicke in das gewünschte Feld und bestätige **Hier einfügen**.
- **Einfügen nicht bestätigt** bedeutet, dass der Schreibbefehl bereits ausgelöst wurde. Prüfe zuerst das Feld. Der Text kann dort schon stehen. Spokello wiederholt den Befehl nicht automatisch.

**In Zen und anderen Browsern** unterstützt Spokello auch Adressleisten, Suchfelder mit Vorschlägen und Webeditoren, sofern der Browser den Fokus und die Bearbeitbarkeit meldet. Lass den Cursor dort, bis der Text erscheint. Die Suche oder Nachricht schickst du selbst ab. Prüfe bei einem Feldwechsel die Markierung, denn Einsetzen ersetzt die Auswahl.

**Falls die App den Cursor oder Text nicht vollständig meldet**, kann **Diktat bereit → Hier einfügen** einmalig den Einsetzen-Befehl eines fokussierten Editors verwenden. Eine Markierung kann dabei ersetzt werden. Prüfe das Ergebnis im Ziel. Ohne vollständigen Vergleich bleibt der Hinweis **Einfügen nicht bestätigt** stehen. Fehlt ein verlässlicher Fokus oder der passende Menübefehl, wähle **Kopieren** und füge selbst mit **⌘V** ein. Kopieren ersetzt den bisherigen Inhalt der Zwischenablage.

Mit eingeschaltetem Einfügefenster öffnet sich die Zielwahl in diesen Fällen von selbst. Wenn Spokello das erste Feld beibehält und du in einer anderen App arbeitest, wartet der Entwurf in der Menüleiste. **Unsichere Korrekturen prüfen** ist ein eigener Schalter. Ist er aus, verwendet die App bei einer unsicheren Überarbeitung den ursprünglichen Wortlaut mit gegebenenfalls lokaler Gliederung. Ein Speicherfehler bleibt sichtbar. Er löst für sich allein keine Textprüfung aus.

`MacTextTarget.capture` verwendet die Bedienungshilfen nach Freigabe. Der Adapter prüft das aktive fremde Fenster und das fokussierte Eingabefeld. Er verwirft erkennbare Passwortfelder, geschützte Eingaben, Konsolen und nicht unterstützte Ziele. Er speichert für den Vergleich eine Prüfsumme des Entwurfs und die Auswahl. Sehr große Entwürfe über 32.768 UTF-16-Einheiten und unklare Auswahlbereiche sind für die automatische Eingabe ausgeschlossen.

Ist **Im ursprünglichen Textfeld einfügen** ausgeschaltet, folgt Spokello während der Aufnahme der aktiven App. Beim Loslassen prüft es den Fokus ein letztes Mal und hält den Empfänger für die Verarbeitung fest. Ein späterer Fokuswechsel gibt kein anderes Ziel frei. Auch innerhalb derselben App prüft es etwa alle 220 ms im Hintergrund den Fokus und die Schutzmerkmale. Bei unverändertem Editor liest diese Prüfung keinen Entwurf. Für ein anderes Feld erfasst sie dessen Auswahl und eine lokale Prüfsumme, ohne neuen Kontext anzufordern. Pro Diktat läuft höchstens eine solche Hintergrundabfrage gleichzeitig. Die App verwirft verspätete Ergebnisse nach Abbruch, Sperre und Diktatende.

Vor der Eingabe prüft Spokello den Zielprozess und das Feld erneut. Bei eingeschalteter Option darf nur das ursprünglich erfasste Feld im Hintergrund beschrieben werden. Meldet eine inaktive App keinen Fokus mehr, prüft Spokello die gespeicherten AX-Objekte und deren Zugehörigkeit. Ein anderes gemeldetes Feld, ein Fehler oder eine Zeitüberschreitung sperrt das Einfügen. Eine schon beim Start markierte Passage darf bei unverändertem Ziel ersetzt werden. Eine Markierung im neu gewählten Feld oder bereits verwendeter Kontext eines anderen Empfängers erfordern deine Bestätigung. Bis dahin bleibt das Diktat in der Menüleiste verfügbar.

Unmittelbar vor dem Schreiben vergleicht der Adapter die Prozesskennung von Fenster und Feld, die AX-Objekte, das Webdokument, die Auswahl und den Entwurf. Zusätzlich prüft er Feldrolle, Feldkennung, DOM-Kennung, Platzhalter, Beschreibung und Titel. Wechselt der Empfänger in einem wiederverwendeten Editor, verfällt das alte Ziel auch nach einer manuellen Bestätigung. Nach der Zielprüfung liest er Text und Auswahl nach Möglichkeit [zusammen](https://developer.apple.com/documentation/applicationservices/1462051-axuielementcopymultipleattribute). Eine neu gedrückte Taste oder Maustaste seit Diktatende stoppt die automatische Übergabe, sobald die [Ereigniszähler](https://developer.apple.com/documentation/coregraphics/cgeventsource/counterforeventtype%28_%3Aeventtype%3A%29) die Änderung anzeigen. Der Vergleich benötigt weder Tastenwerte noch Koordinaten. Beim manuellen Einfügen beginnt der Vergleich erst mit der Aktion. Das Loslassen einer Taste und ein reines Bewegen des Zeigers zählen nicht als neuer Tastendruck. Prüfung und Schreiben in einer anderen App sind getrennte Operationen. Bei identischen Merkmalen oder stillen Änderungen nach der letzten Antwort kann ein Wechsel unbemerkt bleiben. Insbesondere in einem vorher leeren Feld kann eine solche Änderung überschrieben werden.

Die Liste der Auswahlbereiche ist optional. Meldet eine App sie, muss sie genau einen Bereich enthalten. Eine vorhandene primäre Auswahl muss damit übereinstimmen. Fehlt sie, kann der einzelne Bereich aus der Liste den Cursor oder die Auswahl angeben. Fehler beim Lesen der Schutzmerkmale oder widersprüchliche Angaben stoppen die Eingabe. Ein nicht unterstütztes optionales Attribut darf fehlen.

Ein AppKit-Editor kann `AXIdentifier` und `AXDescription` anbieten und dennoch bei der Abfrage `AXError.failure` ohne Wert melden. Bei Text-, Such- und Kombinationsfeldern behandelt Spokello diesen Fall nur für diese beiden Beschriftungen wie eine nicht gesetzte Angabe. Das gilt weder für die Schutzmerkmale noch für die Auswahl oder die Ermittlung eines fehlenden Felds. Zeitüberschreitungen bleiben Fehler.

Der Adapter bündelt unabhängige Attribute innerhalb einer Prüfung. Zuerst liest er die vier Zustandsmerkmale für Aktivierung, Bearbeitbarkeit, Schutz und Fokus, nach der Schutzprüfung die sechs Beschriftungen. Bei Textfeldern prüft die App zusätzlich auf die DOM-Klasse `xterm-helper-textarea` für eine eingebettete Konsole. Jeder Einzelwert muss die gleichen Prüfungen wie bei einer Einzelabfrage bestehen. Meldet der Editor einen Platzhalter ohne Fehlercode, fragt Spokello das betroffene Attribut separat ab. Fehlt die gesamte Schnittstelle, bleiben die Einzelabfragen aktiv. Die App verwendet frühere Antworten bei der nächsten Zielprüfung nicht wieder.

Der Adapter prüft die Schreibbarkeit zur Laufzeit. Bei direkten Eingaben verwendet er nach Möglichkeit `AXSelectedText`. So kann ein natives Feld am Cursor einfügen, auch wenn es anfangs leer war. Einen vollständigen Feldwert darf Spokello nur bei leerem oder vollständig markiertem Feld setzen.

Die [Aufnahmeleiste](DESIGN.md) zeigt neben dem Pegel nur das Symbol der Ziel-App, auch wenn das Zielfeld noch offen ist. VoiceOver nennt die App und unterscheidet „Ziel“ und „Zielfeld offen“. Ein Fragezeichen erscheint nur, wenn sich keine App zuordnen lässt. Eine eigene Notiz hat ein Notizsymbol, ein Diktat aus der Einrichtung das Spokello-Symbol. Pegel und Verarbeitungsimpuls laufen beim Wechsel weiter. Bei mehreren Bildschirmen und aktiver Anzeige aktualisiert Spokello Position und Größe des Zielfensters auch beim Verschieben. Beim An- oder Abstecken eines Monitors und bei einer gemeldeten Änderung der Arbeitsfläche berechnet die App die Position neu. Mit einem einzelnen Bildschirm entfällt die laufende Fensterabfrage für die Leiste. Die Angaben bleiben lokal und beeinflussen die Erlaubnis zum Einfügen nicht.

Beim Lesen prüft Spokello zuerst den vollständigen Feldwert `AXValue`. Widerspricht dessen UTF-16-Länge der gemeldeten Zeichenzahl, bricht die Prüfung ab. Das gilt auch nach einer Auswahlersetzung. Ein leerer Editor muss ausdrücklich den leeren Text zurückgeben. Bei vorhandenen Zeichen vergleicht die App den Feldwert mit dem lesbaren Textbereich, sofern der Editor beides liefert. Weichen die Texte trotz gleicher Länge voneinander ab, wird das Ziel abgelehnt.

Fehlt der Feldwert, akzeptiert Spokello nur einen Textbereich mit passender positiver Länge. Bei solchen Feldern ist die App auf die gemeldete Zeichenzahl angewiesen. Durchgehend veraltete Angaben des Editors bleiben möglicherweise unerkannt. Lesen und Schreiben sind getrennte Systemaufrufe. Ein Wechsel genau dazwischen bleibt möglich.

### Browser und andere Editoren

Spokello folgt höchstens vier ausdrücklichen Fokusverweisen innerhalb desselben Prozesses und Fensters. Bei statischem Text kommt der gemeldete bearbeitbare Vorfahr oder der direkte Elternknoten infrage. Ein indirekt ermittelter Editor muss seinen Fokus bestätigen. Eine Gruppe muss zusätzlich aktiviert und ausdrücklich bearbeitbar sein. Spokello durchsucht keine Seite nach dem ersten Textfeld und setzt keinen Fokus.

Für Bedienelemente bekannter Browser außerhalb eines Webdokuments entfallen Gesprächskontext und Dokumentzuordnung. Ein erkanntes Such- oder Kombinationsfeld dort benötigt allein wegen eines allgemeinen Fenstertitels keine Bestätigung. Beim Einsetzen prüft Spokello erneut das Fenster, das Feld und alle verfügbaren Angaben zu Text und Auswahl. Bei unvollständigen Angaben gibt es keine automatische Eingabe, keine Kontextübernahme, keinen Einfügetest und keine erneute Übergabe eines unbestätigten Entwurfs an so ein Feld. Änderungen an nicht gemeldeten Texten oder Auswahlbereichen können unbemerkt bleiben.

### ChatGPT auf dem Mac

Spokello erkennt die mehrzeiligen Chatfelder in ChatGPT, Codex und Claude über die App-Kennungen `com.openai.chat`, `com.openai.codex` und `com.anthropic.claudefordesktop`. Es gelten dieselben Prüfungen für Fokus, Prozess und Fenster wie in anderen Editoren.

Wenn das Diktat dem Fokus folgt, prüft die App vor dem Start der Live-Verbindung nochmals, ob seit Beginn der Aufnahme das Programm gewechselt hat. Auch beim letzten Wechsel vor dem Loslassen kann sie den Zugänglichkeitsbaum in Electron anfordern. Das erteilt keine Berechtigung in macOS.

Ein allgemeiner Fenstertitel allein erfordert in diesen mehrzeiligen Chatfeldern keine Bestätigung. Fehlen in einem Editor beide Auswahlangaben, gilt die Einfügemarke am Anfang nur bei bestätigtem Fokus, ausdrücklich leerem Feldwert und gemeldeter Länge null. Andere Programme mit unklarem generischem Chatfenster benötigen weiterhin eine Bestätigung.

### Einsetzen über das App-Menü

Unter **Allgemein → Diktate** ist **Einsetzen über das App-Menü** standardmäßig aktiv. Spokello bevorzugt diesen Weg in bekannten Browsern wie Zen, in Webeditoren und in den genannten Chatfeldern. Andere Editoren erhalten den Text nach Möglichkeit direkt über die Bedienungshilfen. Ist das für die aktuelle Auswahl nicht möglich oder bestätigst du nach einem unklaren Versuch erneut, kann die App auch dort das Menü verwenden. Im Privatmodus und bei einer App-Ausnahme ist dieser Weg gesperrt. Als sensibel markierte Diktate kommen bei der automatischen Eingabe ohne Zwischenablage aus.

Ohne direkt schreibbare AX-Attribute muss der Editor seine Bearbeitbarkeit, seinen Fokus und seinen aktivierten Zustand ausdrücklich bestätigen. Ein ausdrücklich verneinter Feldfokus sperrt beide Eingabewege. Für die Menüaktion muss auch ein direkt beschreibbares Feld seinen Fokus bestätigen. Der Befehl muss dem jeweiligen Prozess gehören, den Standardkurzbefehl ⌘V tragen und vor der Ausführung aktiviert sein. Das kann bei zuvor leerer Zwischenablage erst mit dem neuen Text der Fall sein. Ein Verbindungsfehler oder widersprüchliche Angaben sperren die Eingabe.

Für den Menüweg verwendet Spokello kurz die lokale Zwischenablage mit `currentHostOnly`. Die App prüft vor dem Menüaufruf und der Wiederherstellung eine zufällige Kennung und den Änderungszähler. Geschützte oder nicht vollständig lesbare Inhalte verhindern diesen Weg.

Nach etwa 400 ms versucht die App, die vorherigen Inhalte bei unveränderter Zwischenablage wiederherzustellen. Das gilt auch beim Sperren und regulären Beenden. Andere Apps können den Text in der Zwischenzeit lesen. Bei einem Absturz oder erzwungenen Ende kann er zurückbleiben. Nur vor Auslösen des Menübefehls darf die App nach erneuter vollständiger Prüfung zur direkten AX-Eingabe wechseln. Nach einem Schreibbefehl ist jeder weitere automatische Versuch gesperrt.

Bei der direkten AX-Eingabe in ein leeres Chatfeld **innerhalb eines Webdokuments** hat ein schreibbarer Feldwert Vorrang. Das berücksichtigt Webeditoren, die eine leere Auswahl ignorieren können. Eine stille Änderung nach der letzten Prüfung kann bei diesem Weg verloren gehen. Bei einem vorhandenen Entwurf mit Teilauswahl oder Cursor mitten im Text ersetzt Spokello nie den gesamten Inhalt.

Bei einer überprüfbaren Eingabe liest eine Hintergrundaufgabe das Zielfeld sofort zurück. Bei Bedarf prüft sie nach 20, 50, 90, 140, 230, 360 und 510 ms ab Beginn der Prüfung erneut. Sie überspringt verpasste Zeitpunkte, beendet die Prüfung bei Erfolg und verwirft Antworten nach 650 ms. Bei hoher Auslastung kann die Anzeige später reagieren. Eingaben im Zielprogramm, ein anderes Zielfeld oder ein geschütztes Feld können die Prüfung vorher beenden. Der vollständige erwartete Text muss übereinstimmen. Eine Cursorbewegung oder ein passender Textanfang allein genügt nicht. Es gibt keinen zweiten automatischen Schreibversuch. Anschließend lädt die App Verlauf und Statistik nach, sofern sie nicht gesperrt oder beendet wurde.

**Einfügen testen …** beendet die Pegelanzeige und schreibt einen festen kurzen Text nur nach Bestätigung in ein nachweislich leeres Feld. Ein Zielwechsel macht die Bestätigung ungültig. Die Funktion kommt ohne Ton, Sprachmodell, Kontext oder Verlauf aus. Entfällt die Freigabe, bleiben andere ausstehende Diktate erhalten.

Der Adapter sendet keine Tastendrücke. Die direkte AX-Eingabe kommt ohne Zwischenablage aus. Er vergleicht den gesamten erwarteten Feldinhalt mit dem Ergebnis. Dadurch reicht eine vorher bereits vorhandene Zeichenfolge am Cursor als Erfolgsnachweis nicht aus. Falls die App die Änderung erst verzögert anzeigt, kann die Bestätigung ausbleiben. Um Doppelungen zu vermeiden, erfolgt kein zweiter automatischer Versuch.

Nach einer unbestätigten Schreibanfrage bleibt der Hinweis am flüchtigen Entwurf erhalten. Bei der erneuten Zielwahl prüft Spokello den ohnehin erfassten Feldinhalt auf das vollständige Diktat. Bei einem Treffer ist die direkte Wiederholung in diesem Feld gesperrt. Andere leere Felder bleiben wählbar. Das gilt auch für einen fehlgeschlagenen manuellen Versuch. Abweichende Formatierung, Teilstücke und verspätet gemeldete Änderungen lassen sich so nicht sicher erkennen. Selbst kopierter Text liegt außerhalb dieser Prüfung.

Solange die Zielwahl offen ist, aktualisieren ein Mausklick oder ein Programmwechsel das angebotene Feld. Direkt aufeinanderfolgende Ereignisse werden 80 ms lang zusammengefasst. Die Zielwahl benötigt auch nach einem Wechsel eine Bestätigung und verschwindet nach 14 Sekunden in der Menüleiste. Der nächste Aufruf zeigt die verbleibende Zeit. Eine späte Fehlermeldung erhält wieder bis zu 14 Sekunden Anzeigezeit. Weder die Meldung noch eine erneute Zielwahl verlängert die Lebensdauer des Entwurfs.

### Terminal

Spokello schreibt nie automatisch in eine erkannte Konsole. Für Terminal, iTerm2, Ghostty, kitty, Alacritty, WezTerm und Warp kann die Zielwahl das Einsetzen einer einzelnen Zeile anbieten. Voraussetzung sind **Allgemein → Diktate → Einsetzen über das App-Menü** und ein eindeutig erkannter, ungeschützter Eingabebereich. Öffne **Diktat bereit** in der Menüleiste und prüfe das angezeigte Ziel. Erst **Hier einfügen** bestätigt einmalig den Einsetzen-Befehl für denselben Prozess, dasselbe Fenster und denselben Bereich.

Auch in anderen Apps kann die Zielwahl ein eindeutig als Terminaleingabe gekennzeichnetes Feld erkennen, etwa eine eingebettete xterm-Konsole. Dafür prüft sie Beschriftungen und Kennungen des fokussierten Elements. Fehlt die Kennzeichnung, lässt sich eine eingebettete Konsole mitunter nicht von einem gewöhnlichen Textfeld unterscheiden. Verwende bei Unsicherheit **Kopieren** und prüfe im Terminal vor dem manuellen Einsetzen besonders bei mehrzeiligem Text, was der aktive Befehl erwartet.

Das Kürzel **Diktieren** verwendet in einer erkannten Terminal-App den Wortlaut der Spracherkennung ohne KI-Korrektur. Nur bei natürlichem Text kann die App klar parallele Anforderungen lokal mit ` • ` innerhalb derselben Zeile trennen. Weitere Gliederung entfällt. Dieser Schritt macht aus mehrzeiligem Text keine zulässige Terminalzeile.

Weicht ein Standarddiktat vom erkannten Wortlaut ab, musst du die Fassung vor der Terminalübergabe prüfen. Das gilt auch beim späteren Wechsel aus einem Chat. „Original vergleichen“ und „Original übernehmen“ sind verfügbar, wenn das gespeicherte Original abweicht. „Zurück“ behält Bearbeitungen ohne Freigabe. „Ziel wählen“ bestätigt die angezeigte Fassung. Erst „Hier einfügen“ setzt sie als Einzelzeile in die bestätigte Terminaleingabe ein.

Der Einsetzen-Befehl nutzt kurz die lokale Zwischenablage. Der Terminalinhalt wird nicht ausgelesen. Die App drückt weder Return noch andere Tasten. Prüfe die Zeile selbst vor dem Ausführen.

Mehrzeilige Texte, Steuerzeichen, unsichtbare Formatzeichen und Texte über 8.192 UTF-8-Bytes sind ausgeschlossen. Für die Eingabe aus der Einrichtung, nach einem unbestätigten Schreibversuch, im Privatmodus und bei App-Ausnahmen ist dieser Weg gesperrt. Ob ein Terminal das Menü und den Eingabebereich eindeutig an macOS meldet, hängt von der jeweiligen App ab.

### Ohne Textfeld als Notiz

Nur bei einem dafür eingerichteten Kürzel prüft `MissingTarget.capture(expectedPID:)` zu Beginn, ob ein normales Hauptfenster eindeutig ohne Texteingabe fokussiert ist. Zugelassen sind ein ausdrücklich leerer Fokus (`AXError.noValue` für `AXFocusedUIElement`) oder eine eindeutig fokussierte Schaltfläche, Checkbox, Optionsschaltfläche oder ein Aufklappdreieck außerhalb eines Editors. Der Abgleich benötigt keine Feldinhalte.

Vor dem Speichern vergleicht `isCurrent()` erneut Prozess, Fenster, Fokus und eine Prüfsumme aus Titel, Dokumentbezug und gegebenenfalls Bedienelementmerkmalen. Bei geschützten oder unklaren Feldern, generischen Chattiteln, fehlenden Berechtigungen, nicht unterstützten Fokusabfragen oder Zeitüberschreitungen entfällt die automatische Notiz. Das Diktat bleibt zur Zielwahl bereit. Die Prüfung vergleicht zwei Zeitpunkte. Ein zwischenzeitlicher Wechsel mit Rückkehr zum unveränderten Ausgangszustand ist damit nicht erkennbar.

### Kontext und Zielwechsel

Bei einem erkannten Zielwechsel informiert Spokello den Kern über `targetChanged`. Der Kern verwirft noch nicht versandte Hinweise zum Ausgangsziel und entfernt den Projekt- und App-Bezug für die noch ausstehende Speicherung. Eine bereits fertige Speicherung ändert sich dadurch nicht mehr. Bereits übermittelte Gesprächsausschnitte lassen sich nicht zurückholen. In diesem Fall erfordert ein anderer Empfänger eine Bestätigung. Diktate aus der Einrichtung, erneut verarbeitete Aufnahmen und die eigene Notizeingabe folgen keinem externen Fokus.

Die Option **Aktuelles Gespräch berücksichtigen** ist zunächst aus. Im Privatmodus, bei ausgeschlossenen Apps und ohne aktive Textkorrektur entfällt der Ausschnitt. Der Entwurfsvergleich im fokussierten Feld schützt vor Fehleingaben. Mit Freigabe kann der gewählte Textanbieter nach Filterung insgesamt bis zu 480 Zeichen rund um den Cursor erhalten. Die gesonderte Option **Schreibweisen aus dem Chat** lässt bis zu sechs Begriffe aus sichtbaren Nachrichten eindeutig zugeordneter ChatGPT- und Claude-Webgespräche in dieses Budget einfließen. Die Begriffe können von anderen Personen stammen. Die App durchsucht keine weiteren Fenster, fotografiert den Bildschirm nicht und sendet den Ausschnitt weder im Datei-Upload noch in der Live-Sitzung an den Sprachanbieter. [Datenfluss und Grenzen](UEBERGABE.md)

Bei Web-Editoren können Chromium und WebKit eine DOM-Kennung über die Bedienungshilfen bereitstellen. Der Adapter berücksichtigt `AXDOMIdentifier` und `AXIdentifier` nur für die Feldprüfung und klar benannte Listen. Er liest keinen ganzen Chat aus. Bei zugelassenen Electron-Apps kann `AXManualAccessibility` helfen, das aktive Eingabefeld über die bereits freigegebenen Bedienungshilfen zu melden. Wiederholte Abfragen desselben laufenden Programms wiederholen einen erfolgreichen Aufruf nicht. Die Anfrage ändert keine macOS-Freigabe.

Als Dokumentkennung dienen Prüfsummen aus App- und Dokumentbezug. Bei Web- und Chat-Apps werden lokale Startdateien einer Oberfläche grundsätzlich ausgeschlossen. Nur direkte HTTPS-Gesprächsadressen der Form `chatgpt.com/c/<ID>`, `chat.openai.com/c/<ID>` oder `claude.ai/chat/<ID>` erhalten hier eine Kennung. Bei Web- und Chat-Apps erfordern allgemeine Fenstertitel ohne solche Zuordnung eine Bestätigung. Ausnahmen gelten für [Suchfelder in Browsern](#browser-und-andere-editoren) und [geprüfte Chatfelder](#chatgpt-auf-dem-mac). Eine Kennung für ein Gespräch liefert allein noch keine verlässliche Zuordnung zu einem Kundenprojekt.

Die [Mac-App](../macOS/App/Dictation.swift) prüft, ob der Text im vorgesehenen Feld ankommt. Sie lernt keine Wortkorrekturen aus späteren Änderungen. Die Datenübersicht erklärt, wie du [frühere Sprachdaten löschst](DATEN.md#wörterbuch-und-projektwissen).

## Einrichtung, Abbruch und Freigaben

Im ersten Schritt der Einrichtung erkennt Spokello das Tastenkürzel ohne Mikrofon. **Dein erstes Diktat** startet nur bei aktivem Fenster. Verlässt du während der Aufnahme die Seite oder verliert das Fenster den Fokus, verwirft die App diese Aufnahme und setzt die Gestenerkennung zurück. Ein gewöhnliches Diktat bleibt dagegen beim Fensterwechsel aktiv und prüft sein Ziel erneut. Bereits übertragene Live-Pakete lassen sich nicht zurückholen.

Bei einem erkannten Entzug der Mikrofonfreigabe bricht die App eine laufende Aufnahme ab. Sie prüft den Mikrofonstatus außerdem mit der Geräteprüfung alle 500 ms und unmittelbar vor der Übergabe des letzten Tonblocks. Ein ausdrücklich gestarteter Wiederholungsversuch aus einer erlaubten lokalen Aufnahme benötigt kein Mikrofon.

Solange du das geschützte Schlüsselfeld bearbeitest, ist der nächste Einrichtungsschritt bis zur Prüfung oder zum Abbruch gesperrt. Die Einrichtung erfährt nur, ob die Eingabe läuft. Bei einer fehlgeschlagenen Zugangsprüfung prüft die App den lokalen Eintrag erneut. Ein Netzwerkfehler entfernt keinen Schlüssel.
