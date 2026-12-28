[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/DATEN.md)

# Lokale Daten in Spokello

**Der Privatmodus steuert die lokale Ablage.** Bei einem [Cloud-Anbieter](ANBIETER.md) verlässt der Ton auch ohne Verlauf und im Privatmodus das Gerät. Für eine Erkennung ohne Übertragung wähle [lokales Whisper](LOKAL.md) für jede gewünschte Aufgabe. Prüfe getrennt, ob Korrekturen, Notizen und Meetinganalysen ebenfalls lokal bleiben. Sobald du ein Ergebnis in eine andere App einfügst, gelten deren Speicher- und Übertragungsregeln.

Die Desktop-Apps speichern Notizen, Projekte, Verlauf und Statistik in `library.sqlite3`. Die SQLite-Bibliothek selbst greift weder auf den Schlüsselbund noch auf das Netzwerk zu.

| System | Datenordner |
| --- | --- |
| [macOS](../macOS/App/Main.swift) | `~/Library/Application Support/Whisperless/` |
| [Linux](../linux/src/preferences.rs) | `$XDG_DATA_HOME/whisperless/`, normalerweise `~/.local/share/whisperless/` |
| [Windows](../linux/src/preferences.rs) | `%LOCALAPPDATA%\Whisperless\` |

Die GTK-App speichert ihre Programmeinstellungen in `desktop.json` im selben Ordner. **Beende die App vor der Sicherung vollständig, auch im Hintergrund.** Kopiere den ganzen Ordner an einen geschützten Ort. Er enthält auch heruntergeladene Modelle und gegebenenfalls gespeicherte Aufnahmen. Die im System hinterlegten Zugangsdaten gehören nicht dazu.

**Besonderheit unter Linux.** Der [Schutz der Bibliothek](../crates/arch-cli/src/storage.rs) vergleicht die Dateinummer (Inode) von `library.sqlite3` mit der Markierung `.arch-library`. Eine Kopie erhält in der Regel eine andere Nummer und lässt sich dann nicht direkt öffnen. Bewahre das Original unverändert auf. Für normale Updates bleibt der Ordner an seinem bisherigen Ort. Die Markierung weder löschen noch von Hand ändern.

## Sprache und Rückkehr zu Alpha 9

Die Oberflächensprache liegt im Mac-Profil oder unter Windows und Linux in `desktop.json`. Beim Öffnen eines alten Profils bleibt die App auf Deutsch. Die Übersetzungen liegen im Programm. Für den Sprachwechsel werden keine Texte hochgeladen.

**Vor einer Rückkehr zur GTK-App aus Alpha 9** wähle ausdrücklich **Deutsch** unter **Allgemein → App-Sprache**. Beende anschließend auch den Hintergrundbetrieb und sichere den gesamten Datenordner. Für Deutsch lässt die neue App das Feld `ui_language` weg. Bei allen anderen Einstellungen, auch bei „Systemsprache“, erkennt der ältere Client das Feld nicht und lehnt die Einstellungsdatei ab. Öffne sie dann wieder mit der neueren Version und wähle Deutsch. Lösche die Datei nicht.

## Modellordner

[Lokale Modelle](../crates/core/src/models.rs) liegen in `models/` neben der Datenbank.

Die Dateien enthalten Modellgewichte. Das Löschen von Verlauf oder Aufnahmen entfernt sie nicht. Unter **Anbieter → Lokal · Open Source** auf dem Mac oder **Anbieter → Lokal & Open Source** in GTK kannst du ein einzelnes Modell entfernen, ohne gespeicherte Texte anzutasten. Während eines Downloads kann eine [Teildatei mit der Endung `.part`](LOKAL.md) im Modellordner liegen. Wer den ganzen Datenordner sichert, kopiert auch die Modelle.

## Datenbanken aus älteren Versionen

**Spokello und die Alpha 9 verwenden Datenbankschema 4.** Beim direkten Wechsel von Alpha 4 oder älter wird die Datenbank beim ersten Öffnen aktualisiert. Alpha 4 kann sie anschließend nicht mehr öffnen. Wenn du dir eine Rückkehr offenhalten möchtest, beende die App vollständig und sichere den Datenordner vor dem Update an einem privaten Ort. Spätere Änderungen sind in dieser Sicherung nicht enthalten.

Die [Migration](../crates/library/src/lib.rs) ergänzt die erkannte Wortfolge `alias`, ihren Vergleichsschlüssel `alias_key` und einen eindeutigen Index pro Bereich. Bestehende Begriffe erhalten eine leere Wortfolge. Aus bisherigen Lernbelegen entstehen keine Ersetzungen. Für Schema 1 und 2 laufen zuvor die älteren Anpassungen. Alle Schritte liegen in einer Transaktion. Scheitert eine Änderung, bleibt das alte Schema erhalten. Beim erfolgreichen Öffnen gelten weiterhin die eingestellten Löschfristen.

## Favoriten, Archiv und Notizen

Beim Öffnen ergänzt die Bibliothek die Tabelle `history_flags` mit Favorit und Archivstatus. Die Änderung ist additiv zu Schema 4. Der Fremdschlüssel entfernt Markierungen beim Löschen des zugehörigen Eintrags. **Archivieren und Favorisieren verlängern die Aufbewahrung nicht.** Wenn du einen Text dauerhaft getrennt behalten möchtest, sichere ihn als Notiz.

Die ebenfalls additive Tabelle `note_favorites` hält nur die IDs favorisierter Notizen. Das Setzen oder Entfernen des Sterns ändert das Bearbeitungsdatum nicht. Beim Löschen der Notiz entfernt die Datenbank auch den Stern. Der Stern im Verlauf und der Stern an einer daraus gespeicherten Notiz sind unabhängig.

Die Notizliste lädt nur die ersten 220 Zeichen jeder Notiz. Die Suche berücksichtigt den gesamten Text. Öffnen und Kopieren holen die vollständige Fassung. Bei der aktiven Notiz erfasst das Kontextmenü auch ungesicherte Änderungen. Besteht eine Notiz nur aus dem Titel, wird dieser kopiert.

Beim Bearbeiten eines Diktats ändert sich sein aktueller Text. Die ursprüngliche Erkennung, die Aufnahmezeit und die Zähler bleiben erhalten. Die Bibliothek weist veraltete Änderungen zurück. Die Suche berücksichtigt beide Fassungen. In **Meetings** erscheinen die Notizen mit Herkunft `meeting`. Der gespeicherte App-Bezug dient der Zuordnung des Symbols. Beim Löschen der Meetingnotiz verschwindet auch der zugehörige Listeneintrag.

**Schnelle Notiz** sichert das Diktat als eigenständige Notiz. Ist der Textverlauf aktiv, erscheint es zusätzlich dort. Für diesen Eintrag gilt deine eingestellte Frist. Beim Löschen der Notiz bleibt der Verlaufseintrag bestehen und umgekehrt.

**Zwischenablage bei Einfügeproblemen.** Kann Spokello das aktuelle Diktat in einer anderen App nicht einfügen oder die Übergabe nicht bestätigen, kopiert es den fertigen Text automatisch. Es ersetzt dafür den bisherigen Inhalt der Zwischenablage. Eine neue Kopie, die du während des Diktats oder der Prüfung anlegst, hat Vorrang. Der Entwurf bleibt auch dann verfügbar. Auf dem Mac bleibt die Ersatzkopie auf diesem Gerät, wenn du das reguläre Kopieren ausgeschaltet hast.

**Allgemein → Auch nach erfolgreichem Einfügen kopieren** ist zunächst aus. Für diese zusätzliche Kopie muss der Schalter beim Start und bei der Ausgabe aktiv sein. Die Kopie bei Einfügeproblemen funktioniert unabhängig davon.

In beiden Fällen gelten Ausnahmen für den Privatmodus, erkannte Zugangsdaten, Diktate aus der Einrichtung, erneute Transkriptionen, Notizziele und zur Prüfung zurückgehaltene Ergebnisse. Auf dem Mac unterbleibt die automatische Kopie auch bei ausgeschlossenen Apps und bei erkannter geschützter Eingabe. Scheitert die Erkennung ganz, wird kein früheres Diktat kopiert. Andere Apps können die Zwischenablage lesen. Das Löschen des Verlaufs entfernt eine vorhandene Kopie nicht. Die Erkennung von Zugangsdaten bietet keinen vollständigen Schutz.

## Einstellungen und Aufbewahrung

Die Tabelle zeigt die [Vorgaben der Bibliothek](../crates/library/src/lib.rs). Unter [Linux](../crates/arch-cli/src/storage.rs) beginnt eine neue Bibliothek mit ausgeschaltetem Textverlauf und deaktiviertem Lernen. Die GTK-App und die Kommandozeile verwenden standardmäßig denselben Ordner. Für die Kommandozeile muss der Verlauf leer sein, die Ablage von Text und Ton sowie das Lernen ausgeschaltet und die Statistik eingeschaltet sein. Für eine getrennte Bibliothek kannst du der Kommandozeile ein eigenes absolutes `XDG_DATA_HOME` zuweisen.

| Einstellung | Vorgabe | Wirkung |
| --- | --- | --- |
| `historyDays` | 30 | Frist für Rohtext, Ergebnis und App-Name |
| `audioMode` | `off` | `failures` bewahrt nur fehlgeschlagene Aufnahmen auf, `all` auch erfolgreiche |
| `audioDays` | 1 | Eigene Frist für Ton, unabhängig von der Textfrist |
| `learning` | an | Einstellung für ältere Aufrufer. Die Desktop-Apps lernen unabhängig davon keine Begriffe. |
| `stats` | an | Tageswerte und die bereits gezählten Diktat-IDs fortschreiben |
| `typingWpm` | 45 | Eigene Tippgeschwindigkeit von 1 bis 500 Wörtern pro Minute, manuell oder per [Tipptest](TIPPTEST.md) |
| `privateMode` | aus | Automatische Speicherung, Lernen und Vorschläge aussetzen. Ausdrücklich gesicherte Notizen bleiben möglich. |

Eine Frist von `0` schaltet die jeweilige Ablage aus, `-1` hebt die Zeitgrenze auf. Positive Werte gelten für 1 bis 36.500 Tage zu je 24 Stunden ab der ursprünglichen Aufnahme. **Eine kürzere Frist oder ein Wechsel des Audiomodus kann bereits beim Speichern Inhalte löschen.** Die Datenbank prüft Fristen beim Öffnen, vor jedem Zugriff und auf Anforderung mit `purge`. Es gibt keinen separaten Löschdienst. Auch bei geschlossenem Fenster kann die App im Hintergrund auf die Bibliothek zugreifen.

Bei abgelaufenem Text kann ein Eintrag mit Audio verbleiben. Er enthält dann die Aufnahme, ID, Zeit, Dauer, Modus, Modell, Abtastrate, Fehlerstatus und gegebenenfalls die Projektzuordnung. Im Modus `failures` entfernt ein erfolgreicher Wiederholungsversuch den Ton. Diktate aus der Einrichtung werden weder gespeichert noch gezählt. Die Aufnahme-ID bleibt bei einem erneuten Versuch dieselbe.

Der Index `history_chronological` ordnet Einträge nach Zeit und bei Gleichstand nach Einfügereihenfolge. Die [Schnellkopie](UEBERGABE.md) überspringt fehlgeschlagene, archivierte und textlose Einträge. Für die erste ungefilterte Verlaufsseite genügt es, die chronologisch ersten Treffer und die Favoriten gemeinsam zu sortieren. `assistant_handoffs` verknüpft bestätigte KI-Ziele, gesprochene Wortzahl und Wartezeit mit dem Verlauf und der Statistik. `assistant_edits` enthält dazu optional die Summe der ausdrücklich einbezogenen Bearbeitungszeit je Diktat. Löschen des Texts, Löschen des Eintrags oder Zurücksetzen der Statistik entfernt die Zuordnung samt Bearbeitungszeit. `dictation_failures` speichert bei neuen Fehlern eine feste Kategorie. Der Eintrag entfällt bei Erfolg, beim Entfernen des Texts oder beim Löschen des zugehörigen Diktats. [Tabellen und Löschregeln](../crates/library/src/flags.sql)

Das [lokale Protokoll](UEBERGABE.md#lokales-protokoll) liegt in der Tabelle `diagnostic_log` der vorhandenen Bibliothek. Es enthält bis zu 50 Einträge. Beim Öffnen und bei Bibliothekszugriffen verfallen Einträge nach sieben Tagen oder der kürzeren Frist des Textverlaufs. Bei ausgeschaltetem Verlauf bleibt das Protokoll leer. Im Privatmodus ist es gesperrt und erhält keine neuen Einträge. Erfolgreiche Verarbeitungen erscheinen nur bei aktivierter Statistik. Ausschalten oder Zurücksetzen der Statistik entfernt diese Erfolgseinträge. Das Löschen des Textverlaufs oder des gesamten Verlaufs leert auch das Protokoll.

Gespeichert werden Zeitpunkt, Version, technische Kürzel, Verarbeitungsweg, Anbieter, Dauer und vorgegebene Schritte oder Fehlerkategorien. Diktattext, Audio, Ziel-App, Schlüssel, Adressen und freie Antworttexte der Dienste gehören nicht zum Protokoll. Die Einträge sind keinem Diktat zugeordnet. Das Protokoll lässt sich separat löschen und wird dem Fehlerbericht nicht beigefügt.

Die in der Datenbank und in Diagnoseprotokollen verwendeten Fehlerkürzel beginnen mit **SP-**. Beim ersten Öffnen aktualisiert Spokello die Regel für die Fehlerkategorie und stellt bestehende Kürzel in derselben Transaktion um. Ältere Versionen können weiterhin Kategorien speichern. Neue Wörterbuch-, Termin- und Statistikexporte verwenden den Schlüssel `spokello`. Frühere Dateien bleiben lesbar und beim Einlesen unverändert.

Bei ausgeschalteter Tonablage kann ein noch verfügbares Live-Diktat für [einen manuellen Rettungsversuch](UEBERGABE.md) höchstens zwei Minuten im Arbeitsspeicher bleiben. Die Option ist zunächst aktiv. Sie lässt sich unter **Audio & Sprache** abschalten. Es gibt keine Rettungskopie im Privatmodus oder ohne zulässigen Textverlauf. Die App räumt sie unter anderem beim Sperren, Beenden und beim nächsten Diktat ab.

Eine erneute Transkription verlängert keine Frist. Der ursprüngliche App-Name bleibt nur mit dem vorhandenen Verlaufstext erhalten und wird nicht als Kontext übermittelt. Gelöschte oder abgelaufene Texte und App-Namen werden nicht wiederhergestellt. Wird die Aufnahme währenddessen gelöscht oder läuft sie ab, steht das Ergebnis nur vorübergehend zur Verfügung. Dabei entstehen weder ein neuer Verlaufseintrag noch eine Notiz, Lernbelege oder zusätzliche Statistikwerte.

Im globalen und im einmaligen Privatmodus entfernt eine erfolgreiche Transkription im Modus `failures` auch den zugehörigen Fehlereintrag. Im Modus `all`, bei Abbruch oder bei einem weiteren Transkriptionsfehler bleibt die Quelle unverändert. Die Prüfung der Aufnahme, das Entfernen der Fehleraufnahme und das Speichern einer ausdrücklich angeforderten Notiz laufen in einer Transaktion. Scheitert das Speichern der Notiz, bleibt die Aufnahme erhalten.

Während eines Diktats und der anschließenden Verarbeitung ist das Löschen von Projekten gesperrt. So bleibt die Projektzuordnung bis zum Speichern gültig. Die Suche der Bibliothek in Verlauf und Notizen nimmt bis zu 512 UTF-8-Bytes an. Ungültige Eingaben werden verworfen. Scheitert das Nachladen nach einer bereits gespeicherten Änderung, wird die betroffene Liste geleert. Die Meldung unterscheidet diesen Fall von einer fehlgeschlagenen Speicherung.

### Flüchtige Entwürfe

Fehlt auf dem Mac ein sicheres Ziel oder bleibt die Einfügung unbestätigt, hält Spokello den Text vorübergehend im Arbeitsspeicher bereit. Öffne die [Zielwahl über die Menüleiste](MAC-SYSTEM.md#text-am-richtigen-ort-einfügen). Das automatische Einfügefenster ist anfangs aus. Unter **Tastenkürzel → Diktat bereithalten** wählst du zwischen 30 Sekunden, 90 Sekunden, drei und fünf Minuten. Voreingestellt sind 90 Sekunden. Liegen bereits fünf ungeöffnete Diktate bereit, verdrängt das nächste den ältesten Entwurf. Bereits geöffnete Entwürfe bleiben davon unberührt.

Unter Windows und Linux bleiben bis zu fünf Diktate je 90 Sekunden in der Übersicht. Das sechste ersetzt den ältesten Entwurf. Mit **Zurück** und **Weiter** wechselst du zwischen den Texten. **Kopieren** lässt den Entwurf bis zum Ablauf bestehen. **Als Notiz** speichert ihn dauerhaft und entfernt ihn aus der Liste.

Für direktes Einfügen in ein klassisches Windows-Textfeld prüft Spokello den Inhalt lokal. Die App liest bis zu 65.535 UTF-16-Einheiten je Prüfung, vergleicht Länge, Cursorposition und einen nur im laufenden Prozess gültigen Prüfwert und löscht den temporären Textpuffer. Diese Prüfung übermittelt den gelesenen Text weder an die Spracherkennung noch an ein Textmodell. Bei Chatfeldern über UI Automation prüft sie die Feldkennung und vor dem Schreiben den Leerzustand. Mit **Im ursprünglichen Textfeld einfügen** muss das Feld bereits zu Beginn leer sein.

Um nach einem App-Wechsel das Feld zu erkennen, hält Spokello während des Diktats und der Übergabe auf dem Mac die Verweise auf Fenster und Textfeld, unter Windows Prozess-, Fenster- und Feldkennungen sowie gegebenenfalls das UI-Automation-Element. Unter Windows vergleicht es zusätzlich einen flüchtigen Prüfwert des Fenstertitels. Diese Zielprüfung speichert die Titel und Feldinhalte nicht im Verlauf und sendet sie an keinen Anbieter. Die getrennten Einstellungen für Mac-Gesprächskontext und automatisches Kopieren gelten weiterhin.

Die Entwürfe bleiben auch im Privatmodus oder ohne Textverlauf flüchtig. Beim Wechsel in den oder aus dem Privatmodus fragt die App, ob du offene Entwürfe verwerfen möchtest. **Abbrechen** erhält Modus und Entwürfe. Ist ein Diktat dazugekommen, gilt eine ältere Bestätigung nicht mehr. Sperren, Benutzerwechsel und Beenden verwerfen die Entwürfe. Bereits gesicherte Notizen bleiben vom Löschen der Verlaufstexte unberührt.

## Gespräche unter Linux und Windows

Bei [manuellen Meetings in GTK](MEETINGS.md#manuell-aufnehmen) kann zusätzlich zum Mikrofon die gesamte Systemausgabe aufgenommen werden, einschließlich anderer Apps und Benachrichtigungen. Die einmalige Automatik verwendet ausschließlich das Mikrofon. Die Freigabe für eine Aufnahme und die Freigabe für die spätere Übermittlung an einen Cloud-Anbieter sind getrennt.

## Meetings auf dem Mac

Im Privatmodus sind [Meetings](MEETINGS.md) ausgeschaltet. Vor jeder Aufnahme bestätigst du, dass alle Beteiligten zustimmen. Die [App-Auswahl](../macOS/System/MeetingCapture.swift) startet noch keine Aufnahme. Ab macOS 15.2 kannst du zusätzlich zum Mikrofon den Ton **einer App** freigeben. Das kann auch andere Tabs oder Benachrichtigungen dieser App einschließen. Spokello übernimmt aus der Freigabe nur Ton. Das Mikrofon kann weitere Geräusche im Raum erfassen.

Der [Meeting-Entwurf](../macOS/App/Meetings.swift) hält bis zu 60 Minuten Ton im Arbeitsspeicher. Erst nach dem Stoppen wählst du die Transkription. Bei einem lokalen Modell bleibt der Ton auf dem Mac. Für einen Cloud-Dienst musst du die Übermittlung an den angezeigten Anbieter [gesondert bestätigen](../macOS/UI/MeetingPage.swift), auch beim Fortsetzen. Der Anbieter erhält die noch offenen hörbaren Abschnitte nacheinander, jeweils etwa drei Minuten. Deine Mitschrift und der Chatkontext werden nicht mitgeschickt.

Stille überspringt die App vor der Übertragung. Ein hörbarer Abschnitt kann bereits beim Anbieter sein, wenn die Erkennung „keine Sprache“ meldet. In beiden Fällen geht es ohne Text für diesen Abschnitt weiter. Bei einem Fehler oder Abbruch bleiben der bisherige Text und noch offene Abschnitte vorläufig erhalten. **Fortsetzen** kann den zuletzt begonnenen Abschnitt erneut übertragen und weitere Kosten verursachen.

Der [Kern](../crates/core/src/engine.rs) verarbeitet Meeting-Abschnitte ohne Live-Modus, zusätzliche Textbearbeitung, Diktatverlauf, Audioablage, Lernbelege oder Statistik. Die App gibt verarbeitete Tonabschnitte frei. Erst **Als Notiz sichern** speichert deine Einträge und das bisherige Transkript dauerhaft als Text. Ausstehender Ton geht dabei nach Bestätigung verloren. Die Notiz bleibt unabhängig von den Diktatfristen erhalten.

Die gesondert freigegebene **Analyse** kann das Transkript an einen Textanbieter übermitteln. Das gilt auch für die Automatik nach lokaler Erkennung. Wenn du ein gespeichertes Meeting später noch einmal auswertest, kann der vollständige gespeicherte Text einschließlich deiner Mitschrift an den gewählten Dienst gehen.

Das Schließen des Fensters beendet die Aufnahme nicht. Beim Sperren, Benutzerwechsel, Ruhezustand von Mac oder Bildschirm und Beenden der App [verfällt der ungesicherte Entwurf](../macOS/App/AppModel.swift). Das gilt auch beim bestätigten Wechsel in den Privatmodus. Bereits übertragene Daten kann die App nicht zurückholen.

## Was beim Löschen erhalten bleibt

Auf dem Mac findest du die Auswahl unter **Datenschutz → Daten löschen → Auswählen**. Die verfügbaren Aktionen unterscheiden sich je nach Plattform. Die Tabelle beschreibt die Befehle der [Bibliothek](../crates/library/src/lib.rs). Für das [gesamte Wörterbuch](#wörterbuch-und-projektwissen) gibt es auf dem Mac eine eigene Löschaktion.

| Aktion | Wirkung |
| --- | --- |
| `clearText` oder `clearAudio` | Entfernt ausschließlich die jeweilige Inhaltsart. Einträge ohne verbleibenden Inhalt verschwinden. |
| `clearHistory` | Löscht alle Verlaufstexte und Aufnahmen. Notizen, Wissen und Zähler bleiben erhalten. |
| `deleteHistory` mit `id` | Löscht ein Diktat samt Ton. Mit `forget: true` fallen zusätzlich seine Lernbelege weg. Ein ausschließlich aus dieser Quelle gelernter Begriff kann dadurch entfallen. |
| `deleteNote` mit `id` | Entfernt nur diese Notiz und ihre Suchtreffer. Eigenständig gespeicherte Zusammenfassungen und Prompts bleiben bestehen. |
| `deleteProject` mit `id` | Entfernt das Projekt samt seinem Wissen und seinen Sperren. Notizen und Diktate verlieren die Zuordnung. Daraus entstehen keine globalen Vorschläge. |
| `deleteKnowledge` mit `id` | Entfernt auch manuell bearbeitete Begriffe samt Belegen. Der Befehl richtet keine Sperre ein. |
| `blockKnowledge` mit `id` | Behält den Begriff als Sperre und entfernt Ersetzung, Erklärung, Lernbelege und letzte Verwendung. `blocked: false` gibt den Begriff als manuellen Eintrag wieder frei. Die frühere Ersetzung bleibt gelöscht. |
| `blockKnowledge` mit `term` | Prüft, ob dieser persönliche Vorschlag noch zulässig ist, und legt ihn unmittelbar als globale Sperre an. |
| `clearKnowledge` | Löscht Wörterbuch, Sperren und Lernbelege. Optional auf `projectId` begrenzen. |
| `resetStats` | Löscht die Summen und alle zur Doppelzählungsprüfung gespeicherten IDs sowie die damit verknüpften KI-Übergaben. |

Über den Statistikschalter pausierst du die Erfassung. Die bisherigen Werte bleiben erhalten. Das Abschalten des Textverlaufs allein verhindert weder die Audioablage noch die Statistik. Der Privatmodus setzt die automatische Ablage aus und blendet frühere Zahlen in der Übersicht aus. Die bisherigen Einträge im Verlauf bleiben beim ausdrücklichen Öffnen lesbar.

## Wörterbuch und Projektwissen

Die Desktop-Apps wenden nur einzeln bestätigte, aktive [Wörterbuchregeln](WOERTERBUCH.md) lokal an. Sie schicken keine Liste an die Spracherkennung und lernen keine Begriffe aus Änderungen im Zielfeld. Projekte ordnen Notizen und können eine eigene Wortliste haben. Die Projektwahl für das Diktieren gilt nur für die aktuelle Sitzung. Der Hauptschalter, die ausdrücklich aktivierten Einträge und die Einstellung zur Korrekturprüfung werden getrennt von den bisherigen Einstellungen gespeichert.

Ältere Einträge bleiben ausgeschaltet, bis du sie ausdrücklich aktivierst. Eine Änderung durch eine frühere Version setzt die Freigabe zurück. Auf dem Mac entfernt **Datenschutz → Daten löschen → Auswählen → Wörterbuch leeren** nach Bestätigung alle allgemeinen und projektspezifischen Einträge einschließlich früherer Sprachdaten. Notizen, Projekte, Verlauf, Statistik und exportierte Dateien bleiben erhalten. Einzelne Einträge lassen sich im Wörterbuch auf allen Desktop-Plattformen löschen.

Bei `saveDictionaryWord` enthält `alias` bis zu acht durch Kommas getrennte Varianten. Die erste steht in `knowledge`, die übrigen liegen geordnet in `dictionary_variants`. Eine frühere App sieht nur die erste Variante. Bearbeitet sie die Schreibweise, entfallen die weiteren Formen und die Freigabe. Unveränderte Regeln behalten ihre Varianten. Nutze zum Bearbeiten mehrerer Formen den Wörterbucheditor. Eine alte frei formulierte Wortfolge mit Komma muss vor dem Aktivieren überprüft werden.

Die [Schnittstelle der Bibliothek](../crates/library/src/knowledge.rs) bleibt für den Altbestand verfügbar. Die Befehle zu Begriffen, Vorschlägen und Korrekturen im folgenden Abschnitt beschreiben diese Schnittstelle.

## Schnittstelle für den App-Kern

Mit `privateMode: true` in `begin` gilt der Privatmodus für genau dieses Diktat. Ein fehlender Wert oder `false` lässt den globalen Schutz bestehen. Die gespeicherten Einstellungen bleiben unverändert. Die gewählte Spracherkennung erhält weiterhin das Audio. Je nach Anbieter, Freigabe und Modus verarbeitet das Textmodell anschließend den Wortlaut. Chatkontext, Wörterbuch und lokale Ersetzungen bleiben aus. Lokal entfallen Verlauf, Fehleraufnahmen, Lernen und Zähler. Eine ausdrücklich angeforderte Notiz kann gespeichert werden, wenn das Ergebnis keine Überprüfung erfordert.

`rawText` ist das Ergebnis der Spracherkennung vor lokalen Ersetzungen und Textbearbeitung. Bei aktivem Verlauf stehen Rohtext und fertiger `text` getrennt zur Verfügung. Ist noch eine inhaltliche Prüfung nötig, verwendet der Kern für Verlauf und Wortzählung den Rohtext und legt keine Notiz an. Beim automatischen Rückgriff auf den Ausgangstext zählt die tatsächlich übernommene, gegebenenfalls lokal gegliederte Fassung. Ein lokaler Speicherfehler wird getrennt von der Textprüfung gemeldet. Er verhindert die direkte Eingabe in ein sicheres Feld nicht.

Meldet der Mac einen [Zielwechsel](SPRACHE.md#wechsel-des-eingabefelds) rechtzeitig vor dem Speichern, entfallen der bisherige App-Name, die Projektzuordnung und das Lernen für dieses Diktat. Die übrigen Speicherregeln bleiben gültig. Ein erst nach Abschluss der Verarbeitung erkannter Wechsel ändert den gespeicherten Eintrag nicht rückwirkend. Vor dem Einfügen prüft die App das aktuelle Ziel erneut.

`Library::open(path)` erwartet einen Dateipfad. `call(operation, data)` verarbeitet JSON-Objekte mit Zeichenketten als IDs, Unixzeiten in Sekunden und Dauern in Millisekunden. Die Operationen `settings` und `setSettings` liefern den vollständigen Einstellungsstand. Zum Ändern genügt ein Teilobjekt. Löschaktionen melden bei Erfolg `{"ok":true}`.

- `record(data, pcm)` erhält `id`, `text`, `rawText`, `mode`, `durationMs`, `sampleRate`, `model`, `sourceApp` und optional `projectId`. Zu den Schaltern gehören `failed`, `retry`, `learn`, `note` und `automatic`. Das Ergebnis enthält `id`, `words`, `counted`, `hasAudio` und gegebenenfalls `noteId`. Die App verwendet Mono-PCM mit 24 kHz und vorzeichenbehafteten 16-Bit-Werten in Little-Endian-Reihenfolge. `audio(id)` liefert die Samples. Der Verlauf enthält nur einen Verfügbarkeitshinweis.
- `finish_private(id, retry, note)` schließt ein erfolgreiches privates Diktat ab. Ohne ausdrücklich angeforderte Notiz übergibt der Kern bei einer Wiederholung nur die Aufnahme-ID und den Schalter `retry`. Für eine Notiz übergibt er zusätzlich den freigegebenen Text und gegebenenfalls das Projekt. Die Methode liefert die ID einer gesicherten Notiz oder `None`.
- `history`, `notes` und `knowledge` unterstützen `query`, `limit` (1–500, standardmäßig 100), `offset` und `projectId`. Ohne Projektfilter werden alle Einträge ausgewählt. Ein ausdrückliches `null` steht für Einträge ohne Projekt. Die Notizsuche verknüpft bis zu 20 Wortanfänge in Titel und Inhalt. Verlauf und Wörterbuch suchen nach Textteilen und gleichen Groß- und Kleinschreibung auch bei Umlauten an.
- `markHistory` setzt `favorite` oder `archived` über `field` und `enabled` für genau eine `id`. `editHistory` erfordert die bisherige Fassung in `previous` und die neue Fassung in `text`. `historyMonths` liefert die passenden Monatsgruppen und Größen mit denselben Filtern wie `history`. `notes` kennt zusätzlich `month` im Format `YYYY-MM`. `noteMonths` liefert die verfügbaren Monate und `meetings` filtert auf die Herkunft `meeting`.
- `projects` listet die Projekte. `saveProject` erhält `name`. `note` lädt eine Notiz per `id`. `saveNote` erhält `text`, optional `title`, `projectId`, `origin` und `sourceId`. Bei beiden Speicheraktionen dient eine mitgegebene `id` zum Bearbeiten. Als Herkunft gelten `manual`, `dictation`, `summary`, `prompt` und `meeting`. Der Herkunftsverweis kann nach dem Löschen der Quelle ins Leere zeigen.
- `saveKnowledge` erhält `term`, optional `alias`, `detail` und `projectId`. In `knowledge` ist `alias` eine Zeichenkette. Beim Bearbeiten per `id` behält ein weggelassenes Feld die Wortfolge bei, `"alias":""` entfernt sie. Mit `createOnly: true` verhindert die Bibliothek das versehentliche Überschreiben beim Anlegen.
- `learnCorrection` prüft `id`, `before`, `after` und den Bereich. Für Projektwissen dient `projectId`. Ohne Projekt sind `global: true`, `learn: true` und `sourceApp` nötig. Ein neuer persönlicher Vorschlag liefert `{"learned":false,"suggested":true}`. `learn: false` sperrt den Lernvorgang.
- `suggestions` liefert `term` und `hits`. Bei einer flüchtigen Korrektur kommen `correction: true` und genau ein Treffer zurück. `discardCorrections: true` verwirft diese Korrekturen und liefert eine leere Liste.
- `context` erhält optional `projectId`, `text`, `learn`, `privateMode` und `limit` (1–64, standardmäßig 24). `limit` begrenzt die `keywords`. Dazu kommen ein auf 600 Zeichen begrenzter `prompt` mit Erklärungen und die lokalen `aliases` als Liste von Paaren `[alias, term]`. Im Privatmodus bleiben `keywords` und `prompt` leer, `aliases` fehlt.
- `typingRate` berechnet aus dem festen Beispielsatz `sample` und der Testdauer `elapsedMs` einen Vorschlag. Erst nach Bestätigung setzt die App `typingWpm` über `setSettings`.
- `stats` enthält `dictations`, `words`, `durationMs`, `typingWpm`, `savedSeconds`, die heutigen Werte in `today` und die erfassten lokalen Kalendertage der letzten 30 Tage in `daily`. Für Gesamt und Heute beträgt die geschätzte Ersparnis `max(0, Wörter des fertigen Texts × 60 / Tippgeschwindigkeit − Aufnahmesekunden)`, auf ganze Sekunden gerundet.
- Für bestätigte KI-Übergaben verwendet `stats.assistants` die gesprochene Wortzahl und zieht zusätzlich Wartezeit und optional Bearbeitungszeit ab. `editHistory` zählt `editMs` nur bei erfolgreicher Textänderung mit aktiver Statistik und bestätigtem KI-Ziel. Die Summe ist auf 24 Stunden pro Diktat begrenzt. `stats.assistantEditMs` liefert die Gesamtdauer, falls vorhanden. Der Export `usage/1` gibt nur die bisherigen Felder mit angepasster Schätzung aus.

## Schutz und Grenzen

OpenAI, Anthropic, Groq, Mistral, Deepgram, ElevenLabs und xAI haben jeweils einen eigenen Eintrag außerhalb der Bibliothek. Alle Modelle eines Anbieters teilen sich diesen Eintrag. Ein Anbieterwechsel löscht keine Schlüssel. Wenn du einen Eintrag auf dem Gerät entfernst, betrifft das nur diesen Dienst. Widerrufe den Schlüssel bei Bedarf zusätzlich beim Anbieter.

| System | Speicher für Zugangsdaten |
| --- | --- |
| macOS | Dateibasierter Anmeldeschlüsselbund mit deaktivierter Synchronisierung |
| Linux | Secret Service der Desktop-Sitzung |
| Windows | Windows-Anmeldeinformationsverwaltung |

Vor dem Speichern stellt die App eine [anbieterabhängige Leseanfrage](ANBIETER.md) ohne Ton oder Diktattext. Bei ElevenLabs belegt die Antwort nur den Abruf der Modellliste. Die Gültigkeit des Schlüssels und der Zugriff auf Scribe bleiben offen. Nach dem Speichern erhält die Oberfläche nur den Status zurück. Scheitert der [Zugriff auf den Schlüsselbund](../crates/core/src/vault.rs), weicht die App weder auf eine Datei noch auf einen anderen Anbieter aus.

Bei jedem neuen OpenAI-Diktat stellt die Desktop-App schon beim Start eine [Verbindung](ANBIETER.md#verbindung-zu-beginn-eines-diktats) her. Im Dateimodus fragt sie dabei nur das Modell ab. Bei Live-Diktaten beginnt die Tonübertragung nach Bestätigung der Sitzung. Unter **Audio & Sprache** kannst du für die [zusätzliche Textverarbeitung](ANBIETER.md) den Anbieter festlegen. Der ausgewählte Textdienst erhält das Transkript und bei aktivierter Kontextfreigabe gegebenenfalls Hinweise. Die Wahl des Textmodells gibt keinen zusätzlichen Sprachversand frei. Der Privatmodus verhindert keine bewusst gewählte Cloud-Erkennung. Für eine vollständig lokale Verarbeitung müssen auch die Textaktionen auf lokale Vorschläge eingestellt bleiben.

Die Ad-hoc-Signatur von 0.1.4 ist an den jeweiligen Build gebunden. Beim ersten Wechsel zu einer [Developer ID](BUILD.md#developer-id-für-mac-releases) kann macOS erneut nachfragen. Folgeupdates mit derselben App-Kennung und demselben Apple-Team behalten die Signieridentität. Eine Bildschirmsperre garantiert keine Sperre des Anmeldeschlüsselbunds. Spokello bricht beim Sperren das laufende Diktat ab und verwirft flüchtige Entwürfe und Texte aus der Einrichtung.

Auf macOS und Linux legt die Bibliothek neue Unterordner mit Modus `0700` und die Datenbank mit `0600` an. Dort weist sie Datenbankdateien mit symbolischen Links, zusätzlichen Hardlinks oder fremdem Eigentümer ab. [Unter Windows](../crates/library/src/windows.rs) prüft sie lokale Laufwerkspfade, weist Umleitungen über Reparse Points ab und hält Verzeichniszugriffe während des Öffnens fest. Neue Ordner erben die Rechte des Profils. Die SQLite-Datei ist **nicht separat verschlüsselt**. Ein anderer Prozess mit denselben Benutzerrechten kann grundsätzlich auf sie zugreifen.

SQLite verwendet `secure_delete` und den Löschmodus des FTS5-Indexes. Die App garantiert kein physisches Überschreiben auf SSDs. Löschaktionen erfassen keine Sicherungskopien, Dateisystem-Snapshots oder bereits übermittelten Daten.

### Was der Filter für Zugangsdaten erkennt

Gib API-Schlüssel nur in das Schlüsselfeld des passenden Anbieters ein. Die [gemeinsame Musterprüfung](../crates/credentials/src/lib.rs) erkennt typische Präfixe von OpenAI, Groq, ElevenLabs und xAI sowie mehrere Arten von GitHub- und GitLab-Zugängen. Die [Anbieterprüfung](../crates/speech/src/providers.rs) weist erkennbare Verwechslungen, Administrationsschlüssel von OpenAI und Einmaltoken von ElevenLabs vor dem Versand ab. Die Auswahl des Anbieters bestimmt das Ziel. Ein Schlüsselpräfix leitet die Anfrage nie um.

Bei Freitext achtet der Filter auf die Kennung privater Schlüssel und auf bekannte Präfixe in zusammenhängenden Zeichenfolgen ab 20 Zeichen. Geprüft werden Folgen aus ASCII-Buchstaben, Ziffern, Bindestrichen und Unterstrichen.

- Die [Bibliothek](../crates/library/src/lib.rs) weist auffällige Texte beim Speichern ab, etwa in Notizen, Verlauf oder Wörterbuch. Die [Auswahl der Hinweise](../crates/library/src/knowledge.rs) überspringt auch ältere Begriffe mit auffälliger Schreibweise oder Erklärung. Bei Ersetzungen prüft sie beide Seiten. Das bereinigt keine bereits gespeicherten Daten.
- Der [Filter für Chatkontext](../crates/core/src/safety.rs) lässt ganze verdächtige Zeilen weg. Dazu zählen auch Zeilen mit E-Mail-Adressen, langen Zahlenfolgen und bestimmten Passwortbezeichnungen.
- Erkennt der [Diktatkern](../crates/core/src/engine.rs) Zugangsdaten im Rohtext oder nach einer Ersetzung, entfällt die zusätzliche Textanfrage an den gewählten Textanbieter. Eine separate Notizaktion mit einem solchen Text lehnt er ebenfalls ab.

**Der Filter prüft keine Audiodaten.** Bei Cloud-Erkennung ist der Ton schon übertragen, bevor der Rohtext vorliegt. Ein Speicherfehler verhindert auch nicht grundsätzlich das Einfügen in ein anderes Programm. Kurze, unbekannte, aufgeteilte oder frei formulierte Geheimnisse können unbemerkt bleiben. Auch harmlose Texte können einen Treffer auslösen.

## Wiederholtes Sichern

Ein erneut gesichertes Diktat mit derselben Quellen-ID, demselben Projekt und demselben Text verweist auf die vorhandene Notiz. Ist der Text inzwischen geändert oder das Ziel ein anderes Projekt, entsteht eine eigenständige Fassung. Vorhandene Notizen bleiben erhalten. Prüfung und Speichern laufen innerhalb einer Schreibtransaktion.
