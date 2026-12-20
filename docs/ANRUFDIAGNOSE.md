[Dokumentation](README.md) · [Meetings](MEETINGS.md)

# Weshalb erschien kein Anrufhinweis?

Öffne **Meetings → Anruferkennung prüfen**. Dort siehst du, welches Signal Spokello zuordnen konnte und was du als Nächstes prüfen kannst. Das Aufklappen startet keine Aufnahme, öffnet keinen Browser und fordert keine Berechtigungen an. Falls du bereits eine einmalige Aufnahme freigegeben hast, deaktiviere sie vor einem Test.

- Schalte **Anrufe erkennen** ein. Im Privatmodus und bei gesperrter Sitzung ruht die Erkennung.
- Prüfe in der Anruf-App, ob sie das Mikrofon tatsächlich verwendet. Ein offenes Besprechungsfenster allein reicht nicht. Auch eine Sprachnachricht oder ein Mikrofontest kann einen Hinweis auslösen.
- Bei unklarer Zuordnung kannst du ein Meeting manuell vorbereiten. Hole vor einer Aufnahme die Zustimmung aller Beteiligten ein.

## macOS

Ab macOS 14.2 wertet die [Erkennung](../macOS/System/MeetingDetection.swift) den von Core Audio gemeldeten Mikrofonstatus aus. Die [Prüfansicht](../macOS/UI/MeetingInspection.swift) folgt diesen Ereignissen.

| Anzeige oder Beobachtung | Was du tun kannst |
| --- | --- |
| Beim Start bereits aktiv | Beim Einschalten und Entsperren gelten vorhandene Eingänge als Ausgangszustand. Bereite einen schon laufenden Anruf manuell vor. |
| Erstes Signal | Nach drei Sekunden prüft Spokello, ob dieselbe Quelle noch aktiv ist. |
| Gerade schon aktiv | Erst nach einer Pause von mindestens zwei Minuten kann für dieselbe App ein neuer Hinweis erscheinen. |
| Unbekannte App oder Ausnahme | Über **Apps auswählen** kannst du eine App ergänzen. **Datenschutz** zeigt die Ausnahmen. Bei einem gemeinsam genutzten Browserprozess können Ausnahmen die eindeutige Zuordnung verhindern. |
| Anruf-App oder Browser erkannt | Die Anzeige nennt auch Gründe für einen fehlenden Hinweis. Die Seite **Meetings** kann bereits offen oder Spokello mit einem anderen Vorgang beschäftigt sein. |
| Audiostatus nicht verfügbar | macOS lieferte keine verlässliche Zuordnung. Das belegt keine verweigerte Berechtigung. |

**Berechtigungen** führt zu den Freigaben. Zum Aufnehmen benötigt Spokello selbst Zugriff auf das Mikrofon. Die grundlegende Erkennung läuft unabhängig davon. Für den optionalen Plattformnamen im Browser braucht Spokello die Bedienungshilfen. Ohne diese Freigabe bleibt ein allgemeiner Browserhinweis möglich.

## Windows und Linux

Lass das Gespräch etwa acht Sekunden im Vordergrund und kehre dann zur Prüfansicht zurück. [GTK](../linux/src/capture/meetings.rs) prüft im normalen Sitzungstakt von etwa drei Sekunden. Für einen Hinweis müssen zwei aufeinanderfolgende Prüfungen dieselbe unterstützte App und denselben Mikrofonprozess bestätigen. Unter Windows nutzt Spokello dafür WASAPI, unter Linux PipeWire.

| Beobachtung | Was du tun kannst |
| --- | --- |
| Fenster nicht erkennbar, unbekannte App oder Wechsel | Hole das Gespräch selbst in den Vordergrund. Lass es dort, bis beide Prüfungen möglich waren. |
| App erkannt, kein Mikrofon zugeordnet | Prüfe die Mikrofonfreigabe in der App oder auf der Gesprächsseite. Ein fehlender Treffer allein beweist keine Berechtigungssperre. |
| Audiostatus nicht lesbar | Prüfe unter Windows die Mikrofoneinstellungen und unter Linux die Verfügbarkeit von PipeWire und `pw-dump`. |
| Zwei positive Prüfungen | Fehlt eine Mitteilung, prüfe die Systembenachrichtigungen. Spokello kann die sichtbare Zustellung durch das Betriebssystem nicht bestätigen. |

Die [Anzeige](../linux/src/capture/meetings/inspection.rs) behält die letzte Kategorie und den Prüfzeitpunkt im Arbeitsspeicher. Ohne neue Bestätigung verwirft sie das Ergebnis beim nächsten Prüftakt ab 30 Sekunden oder beim erneuten Aufbau der Ansicht. Solange die bereits bestätigte Mikrofonquelle aktiv bleibt, kann der Status auch im Spokello-Fenster aktualisiert werden. Das Öffnen der Diagnose und die Rückkehr zum selben Gespräch lösen keinen zweiten Hinweis aus. Bei Sperre, Privatmodus oder deaktivierter Erkennung wird die Anzeige zurückgesetzt.

## Browser und Daten

Die Diagnose zeigt keine Prozesskennungen, Fenstertitel, Adressen, Gesprächsinhalte oder Rohfehler und führt kein Protokoll. Sie verwendet die vorhandenen Prüfungen. Nur die separat aktivierte Option **Plattform im Browser erkennen** kann unter macOS und Windows bei einem regulären Mikrofonhinweis die aktive Seite lokal zuordnen. Der Tab mit dem Gespräch kann ein anderer sein. Unter Linux bleibt es beim Browserhinweis. Die Diagnose prüft keine Teilnahme am Gespräch. Browserhinweise starten keine Aufnahme.
