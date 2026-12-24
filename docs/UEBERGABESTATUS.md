# Einfügen im Verlauf

Unter **Verlauf** steht bei jedem gespeicherten Text, was Spokello über die Übergabe weiß. **Kopieren** liest den gewählten Eintrag anhand seiner Kennung und des Archivstatus erneut. Hat sich der Text inzwischen geändert oder wurde er gelöscht, bleibt die Zwischenablage unverändert. Kopieren löst keinen Einfügeversuch aus.

| Anzeige | Bedeutung |
| --- | --- |
| Einfügen bestätigt | Die Plattform hat das Ergebnis im Feld geprüft. Eine Nachricht wird dadurch nicht abgeschickt. |
| Einfügen nicht bestätigt | Ein Schreibversuch kann bereits angekommen sein. Prüfe zuerst das Feld. Spokello wiederholt den Versuch nicht automatisch. |
| Als Entwurf bereitgestellt | Spokello stellte einen Entwurf bereit. Eine zusätzliche Kopie in die Zwischenablage ändert den Status nicht. Die Zielauswahl kann inzwischen abgelaufen sein. |
| Entwurf manuell eingefügt | Du hast ein Ziel gewählt und die Feldprüfung war erfolgreich. Der gewählte Entwurf kann bearbeitet worden sein. |
| An Notiz übergeben | Der Text ging an den Notizeditor oder in eine neue Notiz. |
| Erneut transkribiert · kein Einfügeversuch | Eine Wiederholung oder Live-Rettung hat einen fehlgeschlagenen Eintrag ergänzt. Ein bereits fertiger Eintrag behält seinen bisherigen Status. |
| Übergabe nicht erfasst | Es fehlt ein verlässlicher Nachweis, etwa bei älteren Einträgen. Bereits dokumentierte KI-Übergaben bleiben erkennbar. |

macOS und Windows vergleichen den zurückgelesenen Feldinhalt. Unter Linux zählt die erfolgreiche AT-SPI-Antwort mit der erwarteten Zeichenzahl. Ein Terminal-Menübefehl auf dem Mac liefert keine solche Bestätigung. Die Anzeige beschreibt den damaligen Vorgang. Späteres Bearbeiten oder Kopieren des Verlaufstexts ändert ihn nicht.

## Einfügen nach App

Bei aktiviertem Textverlauf und aktivierter Statistik öffnet das Symbol neben der Verlaufsortierung den lokalen Bericht. Er umfasst den gesamten aufbewahrten Textverlauf einschließlich Archiv. Der Anteil zählt beim automatischen Einfügen bestätigte Übergaben im Verhältnis zu allen erfassten Entscheidungen für ein externes Feld, einschließlich unklarer Versuche und fehlender Ziele. Die mittlere Wartezeit umfasst nur gemessene Bestätigungen vom Loslassen bis zur Rückmeldung. Manuelle Aktionen, bewusst bereitgestellte Entwürfe, Prüfvorlagen, Notizen, Wiederholungen und Altbestände fließen nicht ein.

Spokello gruppiert nach der bereits im Verlauf gespeicherten App vom Beginn des Diktats. Fehlt diese Angabe, steht dort **Ohne App-Zuordnung**. Das betrifft derzeit auch Windows und Linux. Die separat gezählten bestätigten KI-Ziele allein ergäben eine irreführende Erfolgsquote.

Der Status ist an den lokal gespeicherten Text gebunden. Er enthält keine zweite Textkopie, Fenstertitel oder URLs. Im Privatmodus sind Status und Auswertung ausgeblendet. Beim Löschen des Texts verfällt die Zuordnung auch bei fortbestehender Audioaufnahme. **Statistik zurücksetzen** entfernt die Messzeiten und die Einträge aus dem Bericht. Die Statusangabe im Textverlauf bleibt erhalten.

Die Bibliothekstests nutzen ausschließlich temporäre Beispieldaten. Aus dem Projektverzeichnis laufen sie mit `cargo test -p spokello-library --locked --offline --test delivery --test handoff`.
