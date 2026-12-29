[Dokumentation](README.md) · [Diktieren](OBERFLAECHE.md) · [Meetings](MEETINGS.md) · [English](en/UEBERGABE.md)

# Vom Diktat zum Textfeld

Spokello 0.1.3 zeigt im Verlauf, was beim Einfügen passiert ist. Du kannst einen Eintrag kopieren, einen Fehler prüfen oder einen ausgewählten Text gezielt freigeben.

## Einfügen und Kopieren

Setze den Cursor vor dem Start ins gewünschte Textfeld. Auf dem Mac und unter Windows ist **Allgemein → Im ursprünglichen Textfeld einfügen** standardmäßig an. Du kannst während des Diktats oder der Verarbeitung in einer anderen App weiterarbeiten. Bei direkter Eingabe ins unveränderte Feld bleibt die andere App im Vordergrund. Auf dem Mac kann Spokello zum [Einsetzen über das App-Menü](MAC-SYSTEM.md#einsetzen-über-das-app-menü) kurz zum ursprünglichen Fenster wechseln. Tippen oder Klicken unterbricht den automatischen Fensterwechsel. Bei einem unklaren Ziel bleibt ein Entwurf. Die Einstellung gilt für externe Diktate. Unter Windows muss auch **Direkt einfügen** aktiv sein.

Wenn du die Option ausschaltest, folgt der Mac dem Feld bis zum Loslassen. Unter Windows kann ein App-Wechsel dann die automatische Übergabe verhindern. Unter Linux ändert sich die Zielwahl nicht.

Nach dem Loslassen geht die Pegelanzeige in eine durchlaufende Welle über. Bei reduzierter Bewegung bleibt sie ruhig. Eine Stoppuhr erscheint in beiden Fällen nicht. Lass Text und Cursor im Zielfeld unverändert, bis der Text dort steht oder ein Entwurf oder Fehler angezeigt wird. Bei einer verzögerten Rückmeldung bleibt der Verarbeitungsbalken auf dem Mac während der letzten Prüfungen sichtbar, sofern er aktiviert ist. Die App sendet keine Nachricht ab. Bei verzögerter Bestätigung kann sie das Ergebnis erneut prüfen, ohne ein zweites Mal zu schreiben. Anwendungen, die für verschiedene Chats dasselbe Feld und dieselben Merkmale melden, können einen Wechsel verbergen.

Im [Übergabestatus](UEBERGABESTATUS.md) siehst du, ob der Text im Feld angekommen ist und wie viel Zeit die Bestätigung pro App normalerweise braucht. Während die Mac-App beim Loslassen das bekannte Zielfeld prüft, kann sie die Live-Übertragung abschließen oder den Ton lokal oder als Datei erkennen lassen. Die Erkennung erhält keinen Text aus dem Feld. Erst nach der Zielprüfung folgen eine eventuell freigegebene Textkorrektur, die Speicherung und das Einfügen. Die Feldprüfung darf höchstens 850 Millisekunden benötigen. Eine verspätete Antwort kann keinen weiteren Schreibversuch auslösen.

- **Übersicht → Letztes Diktat kopieren** holt beim Klick den jüngsten noch verfügbaren, erfolgreichen Text aus dem nicht archivierten Verlauf. Ein neuerer Fehler und ältere Favoriten stören die Auswahl nicht. Die Kopiersymbole der bis zu drei Zeilen darunter holen jeweils den vollständigen Text der gewählten Zeile, auch nach einer Bearbeitung. Wurde genau dieser Eintrag inzwischen archiviert oder gelöscht, bleibt die Zwischenablage unverändert. Ein erfolgreicher Klick ersetzt die Zwischenablage. Ohne verfügbaren Text ist die Aktion gesperrt, im Privatmodus ausgeblendet.
- **Mac**. Ist das Zielfenster im Vordergrund, kann ein Tastendruck oder Klick nach Diktatende das Schreiben stoppen. Du kannst auch in einem zweiten Fenster derselben App weiterarbeiten. Unbestätigte Übergaben bleiben zunächst als Entwurf in der Menüleiste. Prüfe das Feld vor einem manuellen zweiten Versuch. Unter **Allgemein → Einfügefenster anzeigen** kannst du die automatische Zielauswahl wieder einschalten. Bei einer laufenden Aufnahme kannst du über das Wellensymbol **Aufnahme beenden** oder **Diktat abbrechen** wählen. Lasse ein einzelnes ⌥- oder Fn-Kürzel vor dem Klick los. Falls das Loslassen noch nicht registriert wurde, kann der Klick als Kombination die Aufnahme verwerfen.
- **Windows**. Der Balken orientiert sich am Arbeitsbereich des Zielmonitors. Bei geeigneten klassischen [Unicode- und RichEdit-Feldern](WINDOWS.md) müssen Text und Cursor schon beim Start und am Ende übereinstimmen. Ein erkanntes Chatfeld über UI Automation muss eindeutig und leer sein. Bei Änderungen am Ziel, einer Auswahl oder fehlender Bestätigung bleibt der Text zur manuellen Übernahme. Das kleine Wellensymbol im Infobereich wird während der Aufnahme violett und zeigt den Pegel an.
- **Windows und Linux**. In der Übersicht kannst du bis zu fünf [Entwürfe](DATEN.md#flüchtige-entwürfe) durchblättern, einzeln kopieren oder als Notiz sichern. Jeder bleibt 90 Sekunden verfügbar.

**Wenn die Meldung „Text in die Zwischenablage kopiert“ erscheint**, prüfe zuerst das Feld. Fehlt der Text, füge ihn auf dem Mac mit ⌘V ein, unter Windows und Linux mit Strg+V. Die Kopie bezieht sich nur auf das aktuelle Diktat. Bei einer neueren Kopie oder in einem [geschützten Fall](DATEN.md) bleibt der Entwurf die Alternative.

## Wenn ein Live-Diktat scheitert

Öffne **Verlauf** und prüfe den Eintrag. **Live-Diktat retten …** ist für einen noch verfügbaren Versuch auch im Mac-Menü erreichbar. Prüfe vor dem Bestätigen, ob lokal oder in der Cloud verarbeitet wird. Bei einem Cloud-Modell wird die Aufnahme erneut an diesen Anbieter übertragen. Kosten sind möglich. Ein eingerichtetes lokales Modell verarbeitet sie auf dem Gerät. Der Versuch nutzt den Originalmodus ohne weitere Textkorrektur. Er fügt den Text nicht automatisch ein. Bei Erfolg wird derselbe Verlaufseintrag mit seiner noch vorhandenen Projektzuordnung aktualisiert.

**Audio & Sprache → Live-Diktat bei Fehler retten** hält bei ausgeschalteter Tonablage, aktivem Textverlauf und ausreichendem Ton höchstens ein fehlgeschlagenes Live-Diktat für bis zu zwei Minuten im Arbeitsspeicher. Diese Option ist zunächst aktiv. Ein bestätigter Wiederholungsversuch verbraucht diese Kopie. Ein neues Diktat, Abbruch, Löschen des Eintrags, das Sichern von Datenschutz-Einstellungen einschließlich Tipptempo, Sperren oder Beenden können sie früher verwerfen. Ein Meeting-Abschnitt verlängert die Frist nicht. Bei aktivierter Tonablage gelten die [eigenen Speicherfristen](DATEN.md). Im Privatmodus, bei Testaufnahmen oder ohne zulässigen Verlauf gibt es keine vorübergehende Rettung. Frühere Fehler ohne Ton lassen sich nicht nachträglich rekonstruieren.

## Lokales Protokoll

Fehler erscheinen als kurze Hinweise. Unter **Allgemein → Diagnosebericht → Protokoll öffnen** siehst du die letzten Vorgänge, den jüngsten zuerst. Mit **Aktualisieren** lädst du neue Einträge. **Löschen** leert nach Bestätigung nur das Protokoll. Für gespeicherte Aufnahmen und den Verlauf gelten die [Speichereinstellungen](DATEN.md).

Die Zeitangaben mit `+` zählen ab Diktatbeginn. Vergleiche bei Startproblemen den ersten Versuch mit dem nächsten.

- `ws.open`, `ws.opened`, `ws.retry` und `ws.timeout` zeigen Aufbau, Erfolg, Wiederholung und Zeitüberschreitung der Verbindung. `session.wait` ohne `session.ready` bedeutet, dass die Bestätigung der Sitzung fehlt. Bis dahin bleibt der Ton auf dem Gerät.
- `commit` markiert den Abschlussversuch, `final` das Ergebnis. Bei der Dateierkennung stehen `model.check` und `transcribe` für die Prüfung und das Senden. `http` nennt den Antwortstatus. Eine bekannte Fehlerart oder ein betroffener Parameter können folgen.
- `audio` ist die bisher erfasste Tondauer. `start` misst einen fehlgeschlagenen Start, `recognize` die Verarbeitung der Aufnahme nach dem Stoppen und `rewrite` die optionale Textbearbeitung. Bei Live ist ein Teil der Erkennung schon beim Sprechen erfolgt. `warning` ist ein früher Hinweis zum Mikrofonsignal. `OK` gilt für die Verarbeitung. Ob der Text im Feld angekommen ist, zeigt der Übergabestatus.
- Vor dem Schreiben unterscheidet der Mac ein fehlendes Feld (`field_missing`), ein verlorenes Ziel (`field_lost`), eine nötige Bestätigung (`confirmation_required`) und einen vor dem Schreiben abgebrochenen Versuch (`write_blocked`). `window_unverified` bedeutet, dass sich das ursprüngliche Fenster mit seinem Feld nicht sicher aktivieren und bestätigen ließ. `input_changed` kennzeichnet eine Unterbrechung durch Eingabe.
- Nach dem Schreibbefehl nennt `check` den letzten Prüfstand. `input_changed` steht für neue Eingabe, `target_unverified` für ein nicht mehr eindeutig prüfbares Ziel, `unreadable` für fehlenden Lesezugriff, `text_unchanged` für den bisherigen Feldinhalt nach direkter Eingabe, `menu_unchanged` für den bisherigen Feldinhalt nach dem Menübefehl, `text_mismatch` für einen anderen als den erwarteten Text, `cursor_unverified` für eine unklare Auswahl und `no_reply` für eine ausstehende Bestätigung. Daraus allein folgt nicht, dass der Text fehlt.
- `clipboard` zeigt, ob die Kopie gelang (`copied`), eine neuere Kopie Vorrang hatte (`changed`), das Schreiben scheiterte (`failed`) oder die Kopie ausblieb (`skipped`). Feldinhalt und Inhalt der Zwischenablage bleiben außerhalb des Protokolls.

Im [Verzeichnis aller Fehlercodes](#hilfe-nach-fehlercode) findest du für jeden Schritt eine kurze Hilfe.

**Fehler melden …** öffnet das technische Protokoll zu einem einzelnen Fehler. [Der Katalog](../crates/core/src/diagnostics.rs) erlaubt nur Fehlercode, Schritt, feste Kurzbeschreibung, Programmversion und Plattform. Es gibt keine Anhänge, Rohprotokolle, App- oder Fensternamen, Benutzernamen, Gerätekennungen, API-Schlüssel, Audiodaten oder Diktate. Eine Vorschau aus dem Verlauf lässt den letzten aktuellen Bericht unberührt. Für die Vorschau aus dem Verlauf wird nur das Fehlerkürzel verwendet. `reporting app` und `reporting platform` bezeichnen die jetzt zum Melden verwendete Version und Plattform. Im Privatmodus sind Diagnoseberichte gesperrt. Das Textprotokoll lässt sich kopieren oder separat speichern. **Auf GitHub öffnen …** überträgt bereits beim Öffnen die angezeigten Angaben in der URL an GitHub. Sie können im Browserverlauf erscheinen. Erst mit dem Absenden auf GitHub veröffentlichst du das Issue. Prüfe eigene Ergänzungen auf vertrauliche Inhalte. Das Löschen des aktuellen Berichts lässt Verlaufseinträge und exportierte Dateien bestehen.

## Textkorrektur und Zeitersparnis

**Anbieter** und **Audio & Sprache** trennen Spracherkennung und Textmodell. OpenAI und Anthropic verwenden getrennte Schlüssel. Anthropic verarbeitet hier Text. Die [Anbieterübersicht](ANBIETER.md) beschreibt die Anfragen.

Auf dem Mac ist **Datenschutz → Aktuelles Gespräch berücksichtigen** zunächst aus. Bei aktiver Textkorrektur kann ein Ausschnitt am Cursor an den dort benannten Textanbieter gehen. **Schreibweisen aus dem Chat** erlaubt zusätzlich bis zu sechs erkennbare Begriffe aus sichtbaren Nachrichten in unterstützten ChatGPT- oder Claude-Webgesprächen. Insgesamt gelten höchstens 480 Zeichen. Der Auszug geht nicht mit dem Audio an den Sprachanbieter. Passwortfelder, ausgeschlossene Apps, der Privatmodus und unklare Zuordnungen schränken die Funktion ein. Die Mustererkennung kann sensible Texte übersehen. Schalte die Funktion bei vertraulichen Inhalten aus. [Einzelheiten](MAC-SYSTEM.md#kontext-und-zielwechsel)

**Übersicht → KI-Apps** erscheint nach bestätigten Übergaben an ChatGPT, Claude oder Codex bei aktiver Statistik und gespeichertem Verlaufstext. Ein Klick auf den Dienst filtert den Verlauf. Die App speichert die Zuordnung, gesprochene Wortzahl und Wartezeit lokal am Eintrag. Sie synchronisiert keine Konten, Antworten der Dienste oder früheren Chatverläufe. Ein Dienst kann unberücksichtigt bleiben, wenn sich Feld oder App nicht eindeutig erkennen lassen. Kopieren allein zählt nicht.

Mit dem [freiwilligen Tipptest](TIPPTEST.md) passt du die Schätzung an dein eigenes Tempo an. Für bestätigte KI-Übergaben im erhaltenen Verlauf zieht Spokello Aufnahme- und Wartezeit von der geschätzten Tippzeit ab. Beim Bearbeiten eines solchen Diktats kannst du zusätzlich **Bearbeitungszeit in „KI-Apps“ abziehen** wählen. Die allgemeine Statistik zieht nur die Aufnahmezeit ab. Negative Ergebnisse zählen als null.

**Zahlen als JSON sichern …** exportiert die Summen je KI-App und das Tipptempo, ohne einzelne Texte. Die Schätzung berücksichtigt die einbezogene Bearbeitungszeit. Aus den Summen lässt sich diese Zeit teilweise ableiten. Wenn du die Statistik zurücksetzt oder den betreffenden Verlaufstext löschst, entfallen die zugehörige App-Zuordnung und die Bearbeitungszeit. Bereits gesicherte Dateien bleiben erhalten.

## Einen Folgetermin anlegen

Öffne ein transkribiertes oder gespeichertes Meeting und wähle **Termin …**. Prüfe erkannte [Aufgaben und Termine](VEREINBARUNGEN.md) über **Im Transkript zeigen**. Eine Zeitmarke bezeichnet den Beginn des Abschnitts. Beachte spätere Absagen oder Korrekturen. Über **Auswählen** übernimmst du eine Aussage in den Entwurf. Erkennbar zurückgenommene Vorschläge bleiben zur Prüfung sichtbar.

Prüfe Titel, Zusammenfassung, verantwortliche Person, Datum, Uhrzeit, Zeitzone und Dauer. Eine einzelne eindeutige künftige Angabe mit Jahr und Uhrzeit kann Datum und Uhrzeit vorbelegen. Fehlende Angaben ergänzt du selbst. Ohne eigene Zeitzone gilt die Ortszeit des Geräts. Bei einer durch die Zeitumstellung doppelten oder fehlenden Ortszeit musst du eine eindeutige Zeit wählen. Kürze die Zusammenfassung vor dem Export, insbesondere bei Namen und Informationen anderer Personen. In beiden Formaten werden Zeilenumbrüche und Tabulatoren im Titel zu Leerzeichen. Absätze in der Zusammenfassung bleiben erhalten.

Bereits übernommene Stichpunkte haben Vorrang, auch wenn du die Oberflächensprache gewechselt hast. Bei einem reinen Transkript oder stark geänderten Überschriften können Originalaussagen im Vorschlag stehen. Der Export prüft typische Zugangsdaten, etwa gekennzeichnete Besprechungscodes. Prüfe den Text trotzdem auf sensible Angaben.

- **Als .ics sichern …** erzeugt eine Kalenderdatei mit UTC-Zeiten und der Kennzeichnung `PRIVATE`, ohne Teilnehmer oder Einladungen. Importiere sie in den gewünschten Kalender. Die Datei ist nicht verschlüsselt. Ein synchronisierter Speicherort oder Kalender kann den Inhalt weitergeben.
- **Für MCP sichern …** erzeugt eine separate JSON-Datei mit Kennung, Titel, Zusammenfassung, Beginn und Ende. Die Datei ermöglicht die folgende optionale Übergabe. Exportierte Dateien bleiben unabhängig von der Aufbewahrung in Spokello bestehen.

## Optionalen MCP-Server einrichten

**Lokale MCP-Pfade** · Bei einer systemweiten Mac-Installation liegt der Helfer unter `/Applications/Spokello.app/Contents/Helpers/spokello-mcp`, unter Linux in `/usr/bin/spokello-mcp` und bei Windows unter `%LOCALAPPDATA%\Programs\Whisperless\spokello-mcp.exe`. Trage im Client den tatsächlichen absoluten Pfad ein. Löse Umgebungsvariablen vorher auf. Passe den Pfad bei einer Installation im eigenen Programme-Ordner an. Ein direkter Cargo-Build erzeugt `target/release/spokello-mcp`. Der Server akzeptiert weiter die bisherigen Werkzeugnamen mit `whisperless_` und das bisherige JSON-Feld.

Der lokale [MCP-Server](../crates/library/src/bin/spokello-mcp.rs) liest mit `--input` beim Start genau eine ausgewählte JSON-Datei mit höchstens 256 KiB. Verwende eine reguläre Datei auf einem lokalen Laufwerk und einen absoluten Pfad. Er kann weder weitere Pfade auf Anfrage öffnen noch die Spokello-Bibliothek durchsuchen. Die Ausgabe des Clients kann an dessen Modell oder andere Dienste gelangen. Richte nur ausdrücklich freigegebene Daten ein. Beende den Prozess, wenn die Freigabe enden soll. Ein bereits gelesener Export ändert sich im laufenden Prozess nicht.

Für eigene Clients gelten 1.024 UTF-8-Bytes für den Termintitel und 98.304 für die Zusammenfassung. Der Server liest pro Zeile eine JSON-RPC-Nachricht in UTF-8. Bei mehr als 64 KiB (65.536 Bytes) einschließlich Zeilenumbruch beendet er die Verbindung ohne Antwort. Antworten mit exportiertem Text können deutlich größer sein.

Für MCP vom 28. Juli 2026 sendet Spokello bei `server/discover` und `tools/list` die [Cache-Angaben](https://py.sdk.modelcontextprotocol.io/client/caching/) `cacheScope: "private"` und `ttlMs: 0`. So kann ein Client die verfügbaren Werkzeuge für den gewählten Export neu abfragen. Der Wechsel von einem Termin zu einer Statistik erfordert weiterhin einen Neustart mit der anderen Datei. Ältere Clients können die Sitzung über `initialize` starten.

Für [Wortlisten und Vorschläge](WOERTERBUCH.md) gibt es einen getrennten Startmodus. Im lokalen Mac-Build findest du den Helfer unter `Spokello.app/Contents/Helpers/spokello-mcp`, in der Windows-Ausgabe direkt neben der App als `spokello-mcp.exe`. Alternativ lässt er sich im Projektverzeichnis bauen.

```sh
cargo build --release --locked --bin spokello-mcp
```

Beispiel für einen lokalen [Codex-Client](https://developers.openai.com/codex/mcp/) mit Standard-Ein- und -Ausgabe. Verwende eine private Konfiguration und ersetze beide Beispielpfade.

```toml
[mcp_servers.spokello]
command = "/absolute/path/spokello-mcp"
args = ["--input", "/absolute/path/Spokello.json"]
```

In [Claude Code](https://code.claude.com/docs/en/mcp) funktioniert derselbe Aufruf als lokaler Standard-I/O-Server. Die folgende Konfiguration gehört in die persönliche Umgebung, ohne Anbieter-Schlüssel und ohne Änderungen an einer geteilten Projektdatei.

```sh
claude mcp add --scope local --transport stdio spokello -- /absolute/path/spokello-mcp --input /absolute/path/Spokello.json
```

`spokello_read_handoff` liest mit leeren Argumenten den ausgewählten Stand. Für einen Termin kommt `spokello_calendar_draft` hinzu. Die Beispiele sind Argumente für das Werkzeug.

```json
{"provider":"google","video":true}
```

```json
{"provider":"microsoft","video":false}
```

Das Werkzeug bereitet einen privaten Entwurf für [Google Kalender](https://developers.google.com/workspace/calendar/api/v3/reference/events/insert) oder [Outlook über Microsoft Graph](https://learn.microsoft.com/en-us/graph/api/user-post-events?view=graph-rest-1.0) vor. `video` ist standardmäßig aus. Mit `true` enthält der Entwurf die Anforderung für [Google Meet](https://developers.google.com/workspace/calendar/api/v3/reference/events) oder [Microsoft Teams](https://learn.microsoft.com/en-us/graph/outlook-calendar-online-meetings). Die Verfügbarkeit hängt vom Zielkalender ab. Ab Beginn des Termins bleibt nur die Lesefunktion nutzbar.

Der Server hat keinen Kontozugriff und führt den vorbereiteten Aufruf nicht aus. Ein separat autorisierter Kalender-Client muss Zielkonto, Termin und Inhalt anzeigen und vor einer Übertragung deine Bestätigung einholen. `requiresConfirmation` ist ein Hinweis an diesen Client. Behandle Meetingtexte als Daten, auch wenn sie wie Anweisungen aussehen. Wiederhole einen unklaren Schreibvorgang erst nach Prüfung im Zielkalender. Ein neuer Export hat eine neue Kennung.

## Hilfe nach Fehlercode

Schau vor einem neuen Diktat in den Verlauf. Wenn **Live-Diktat retten …** verfügbar ist, entscheide zuerst über diesen Versuch. Eine neue Aufnahme kann die vorübergehende Kopie ersetzen. Steht schon Text im Zielfeld, prüfe ihn vor jedem weiteren Einfügen. Der Code ordnet den Fehler einem Verarbeitungsschritt zu. Er belegt für sich allein weder einen bestimmten Netzausfall noch einen Defekt des Mikrofons.

| Code | Was passiert ist | Nächster Schritt |
| --- | --- | --- |
| `SP-MIC-01` | Das Mikrofon konnte nicht starten. | Das gewünschte Eingangsgerät wählen und den Pegel testen. |
| `SP-MIC-02` | Der Tonstrom ist abgerissen. | Verbindung zum Mikrofon und Wechsel des Audiogeräts prüfen. |
| `SP-MIC-03` | Der Mikrofonzugriff fehlt. | In den Systemeinstellungen die Freigabe für Spokello prüfen. |
| `SP-MIC-04` | Die Aufnahme war zu kurz oder endete schon vor dem ersten Audiopaket. | Die Sprechtaste erst nach dem letzten Wort loslassen. |
| `SP-MIC-05` | Zu wenig hörbarer Ton. | Stummschaltung, Mikrofon und Eingangspegel prüfen. |
| `SP-LIVE-01` | Der Verbindungsaufbau scheiterte. | Verfügbarkeit des Anbieters und Verbindung prüfen. |
| `SP-LIVE-02` | Die Verbindung brach bei der Audioübertragung ab. | Das kann auch nach dem Loslassen passieren. Im Verlauf die Rettung prüfen. |
| `SP-LIVE-03` | Die Verbindung brach beim Abschließen ab. | Im Verlauf nach dem Ergebnis oder der Rettung sehen. |
| `SP-LIVE-04` | Der Live-Abschluss wurde nicht rechtzeitig bestätigt. | Rettung prüfen. Übertragung oder Antwort können unvollständig sein. |
| `SP-LIVE-05` | Die Antwort war uneindeutig. | Rettung prüfen und bei Wiederholung den Diagnosebericht verwenden. |
| `SP-LIVE-06` | Der Live-Dienst meldete einen Fehler. | Rettung prüfen. Vor dem nächsten Diktat ein verfügbares Modell wählen. |
| `SP-LIVE-07` | Es war keine nutzbare Live-Sitzung vorhanden. | Rettung prüfen, anschließend die Live-Konfiguration kontrollieren. |
| `SP-LIVE-08` | Die Rettung scheiterte. | Verfügbarkeit der Aufnahme und des Dateimodells prüfen. Ein verbrauchter Versuch ist nicht wiederholbar. |
| `SP-LIVE-09` | Die Live-Verbindung wurde nicht rechtzeitig bestätigt. | Im Verlauf die Rettung prüfen. Im Protokoll siehst du, ob die Verbindung oder die Sitzungsbestätigung ausblieb. |
| `SP-KEY-01` | Der Anbieterzugang oder eine Berechtigung fehlt. | Den Zugang in **Anbieter** prüfen. Schlüssel niemals in ein Issue schreiben. |
| `SP-KEY-02` | Die Freigabe im Mac-Schlüsselbund steht aus. | Vorhandene Systemabfrage und anfragende App prüfen. |
| `SP-KEY-03` | Der Anbieter meldet einen abgelaufenen API-Schlüssel. | Den Schlüssel unter **Anbieter** ersetzen. |
| `SP-KEY-04` | Dem API-Schlüssel fehlen Rechte. | Berechtigungen für Projekt und Modell prüfen. |
| `SP-KEY-05` | Die App prüft gerade den Anbieterzugang. | Kurz warten und das Diktat erneut starten. |
| `SP-API-01` | Zu viele Anfragen. | Vor dem nächsten Versuch die Wartezeit des Anbieters beachten. |
| `SP-API-02` | Das verfügbare Kontingent ist ausgeschöpft. | Kontingent prüfen oder ein eingerichtetes lokales Modell wählen. |
| `SP-API-03` | Das ausgewählte Modell ist nicht verfügbar oder passt nicht zur Aufgabe. | Anbieter, Modell und Betriebsart abgleichen. |
| `SP-API-04` | Der Anbieter hat die Anfrage abgelehnt. | Einstellungen prüfen und bei Wiederholung den Fehlercode melden. |
| `SP-API-05` | Die Verbindung ist fehlgeschlagen oder die Frist abgelaufen. | Vor einem erneuten Versuch Ergebnis und Verbindung prüfen. |
| `SP-API-06` | Der Anbieterdienst ist vorübergehend ausgefallen. | Später erneut versuchen oder lokal weiterarbeiten. |
| `SP-STT-01` | Es wurde keine Sprache erkannt. | Ton und gewählte Sprache prüfen. |
| `SP-STT-02` | Die Dateitranskription scheiterte. | Verfügbarkeit von Dateimodell und Aufnahme prüfen. |
| `SP-STT-03` | Die lokale Erkennung scheiterte. | Installation und Lesbarkeit des gewählten lokalen Modells prüfen. |
| `SP-STT-04` | Ein Sprachhinweis ist ungültig oder wird abgelehnt. | Unter **Audio & Sprache** die automatische Erkennung oder eine unterstützte Sprache wählen. |
| `SP-TEXT-01` | Die Textverarbeitung scheiterte. | Im Verlauf nach dem Rohtext sehen. Bei Bedarf den Textanbieter prüfen. |
| `SP-PASTE-01` | Das Zielfeld ließ sich nicht eindeutig bestätigen. | Im richtigen Feld zuerst den Inhalt prüfen, dann bei Bedarf manuell einfügen. |
| `SP-PASTE-02` | Das Ergebnis des Einfügens ist unbestätigt. | Das Feld kann den Text bereits enthalten. Vor dem erneuten Einfügen kontrollieren. |
| `SP-PASTE-03` | Für die Ziel-App fehlt die Freigabe zum Einfügen. | Unter **Allgemein → Berechtigungen** auf **Diktat einrichten** klicken und die Ziel-App in macOS bestätigen. Bei einem veralteten Eintrag die [Mac-Hilfe](MAC-SYSTEM.md#wenn-das-einfügen-gesperrt-bleibt) beachten. |
| `SP-STORE-01` | Speichern in der Bibliothek scheiterte. | Sichtbaren Text bei Bedarf sichern. Freien Speicher und Schreibrechte prüfen. |
| `SP-MEET-01` | Die Meetingaufnahme scheiterte. | Berechtigungen und gewählte Audioquellen prüfen. |
| `SP-CAL-01` | Der Kalenderexport scheiterte. | Terminangaben, Inhalt und Speicherort prüfen. |
| `SP-SHORTCUT-01` | Das Tastenkürzel ließ sich nicht registrieren. | Ein freies Kürzel wählen und die Systemfreigaben prüfen. |
| `SP-APP-01` | Der Fehler ließ sich keinem genaueren Schritt zuordnen. | Beim nächsten Auftreten die auslösende Aktion ohne vertrauliche Inhalte beschreiben. |
