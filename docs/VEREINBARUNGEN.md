# Vereinbarungen aus einem Meeting prüfen

Öffne ein transkribiertes oder gespeichertes Meeting und wähle **Termin …**. Die Suche nach Aufgaben und Terminen läuft lokal. Eine KI-Analyse ist dafür nicht nötig. Im Privatmodus ist der Kalenderweg gesperrt.

1. **Im Transkript zeigen** öffnet den aktuellen Meetingtext an der markierten Aussage. Bei „Abschnitt ab 03:00“ beginnt der Aufnahmeabschnitt bei Minute drei. Das ist keine wortgenaue Zeit. Fehlt eine gültige Abschnittsmarke, bleibt die Zeitangabe weg.
2. Lies auch die Sätze danach. Auf „Wir treffen uns nächsten Freitag um drei“ kann „Freitag geht doch nicht“ folgen. Erkennt Spokello den Widerruf, bleiben beide Stellen lesbar. Den zurückgenommenen Vorschlag kannst du nicht auswählen. Bei mehreren Möglichkeiten prüfst du selbst, was gelten soll.
3. **Auswählen** übernimmt die einzelne Aussage in die bearbeitbare Zusammenfassung. Eine Aufgabe kannst du so als Termin einplanen. Prüfe Titel und Wortlaut. Das Feld **Verantwortlich** ist optional. Ein vorgeschlagener Name stammt aus dem Text. Es gibt keine Sprechererkennung. Wenn du die Person änderst, prüfe auch den Namen im Wortlaut.
4. Wähle Datum und Uhrzeit. Eine einzelne eindeutige künftige Angabe mit Jahr und Uhrzeit kann die Felder vorbelegen. Aus „nächsten Freitag um drei“ entsteht keine geschätzte Uhrzeit. Ohne Angabe gilt die Ortszeit des Geräts. Du kannst eine feste Abweichung wie UTC+02:00 oder einen auf dem Gerät verfügbaren Zonennamen wie Europe/Berlin eingeben. Bei einer doppelten oder fehlenden Ortszeit wähle eine eindeutige Zeit. Prüfe auch die voreingestellte Dauer.

**Manuell eintragen …** startet mit leerer Zusammenfassung. **Mit Zusammenfassung …** übernimmt auf Wunsch die vorhandene Zusammenfassung. Ohne erkannte Stelle öffnet sich direkt der bearbeitbare Kalenderentwurf. Eine Zusammenfassung kann weitere Aussagen und frühere Vorschläge enthalten. Entferne alle Angaben, die du nicht weitergeben willst.

## Was gespeichert wird

**Als .ics sichern …** schreibt eine Kalenderdatei. **Für MCP sichern …** schreibt eine lokale JSON-Datei. Beide enthalten Titel, Zusammenfassung, eine Kennung sowie Beginn und Ende in UTC. Die angegebene verantwortliche Person steht am Anfang der Zusammenfassung. Der Beleg, die Abschnittsmarke und weitere Fundstellen werden nicht als eigene Felder angefügt. Spokello verschickt keine Einladung und bucht keinen Termin. Die Dateien sind unverschlüsselt und können mehrfach gelesen werden. Beachte die [Hinweise zur Kalenderübergabe](UEBERGABE.md).

Die Erkennung nutzt vor allem deutsche und englische Formulierungen. Bei indirekten Aussagen, unklaren Bezügen, Änderungen im gespeicherten Text oder Fehlern in der Transkription kann sie eine Absage übersehen oder falsch zuordnen. Zeitmarken beziehen sich auf den vorliegenden Text. Bis zu 64 Fundstellen werden angezeigt. Bei längeren Einzelpassagen oder mehr Treffern weist die Ansicht auf die unvollständige Prüfung hin.
