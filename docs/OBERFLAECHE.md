[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/OBERFLAECHE.md)

# Whisperless auf dem Desktop bedienen

Auf dem Mac setzt du den Cursor ins Textfeld, hältst **⌃ ⌥ 2** gedrückt, sprichst und lässt los. Prüfe das Ergebnis, bevor du es abschickst. Für einen Gedanken, der nur in deine Notizen gehört, aktiviere **Schnelle Notiz** und verwende **⌃ ⌥ 4**.

Die sieben weißen Streben auf dunklem Grund kennzeichnen die App. Während eines Diktats zeigen dreizehn Streben den Pegel. Rechts daneben steht das Symbol der aktuellen App. Der [Gestaltungsleitfaden](DESIGN.md) beschreibt Farben, Maße und Bewegung.

## Unter Linux und Windows

Die GTK-App für [Linux](LINUX.md) und [Windows](WINDOWS.md) kann ohne offenes Fenster laufen. Aktiviere dazu **Allgemein → Im Hintergrund aktiv**. Für den automatischen Start gibt es den eigenen Schalter **Bei Anmeldung starten**. Öffne Whisperless erneut, um das Fenster wieder einzublenden. **Whisperless beenden** beendet auch den Hintergrundbetrieb.

Unter **Audio & Sprache** prüfst du den Pegel und wählst für Diktate, Notizen und Meetings getrennte Einstellungen. **Anbieter** verwaltet die Zugänge und die [lokalen Modelle](LOKAL.md). Unter **Tastenkürzel** kannst du **Schnelle Notiz** aktivieren. Die Standardkombination dafür ist Strg+Alt+4. Mit **Allgemein → Automatisch kopieren** legst du fest, ob reguläre Diktate zusätzlich in die Zwischenablage gelangen.

**Direktes Einfügen.** Wenn du mit einem globalen Kürzel diktierst, merkt sich Whisperless beim Aufnahmeende das aktive Textfeld, seine Cursorposition und Textlänge. Das geschieht nur für ein externes Ziel. Bei einem Wechsel der Sitzung, des Fensters oder des Felds sowie bei erkannter Änderung landet der Text zur Prüfung in der Übersicht. Die App liest den Feldinhalt dafür nicht aus. Eine Änderung, die genau dieselbe Länge und Cursorposition hinterlässt, kann unentdeckt bleiben.

Unter [Hyprland](ARCH-PAKET.md) kannst du nach der ersten Einrichtung im Fenster mit `whisperless-gtk --background` direkt im Hintergrund starten. Wähle nur einen Autostartweg. Der Schalter in der App setzt voraus, dass deine Sitzung XDG-Autostart verarbeitet.

## Der erste Start auf dem Mac

Die [Einrichtung](../macOS/UI/Setup.swift) führt durch fünf Schritte. Mit **Zurück** und **Weiter** wechselst du zwischen ihnen. **Überspringen** öffnet die Übersicht. Über **Allgemein → Einrichtung öffnen** kannst du jederzeit zurückkehren.

1. **Diktieren per Tastendruck** zeigt die belegten Tasten. Drücke die Kombination oder klicke auf die abgebildeten Tasten. Die App erkennt das Kürzel und die Bedienart. Das Mikrofon bleibt aus. Unter **Tastenkürzel und Bedienung** kannst du die Belegung ändern.
2. **Berechtigungen** führt zur Mikrofonfreigabe für die Aufnahme und zu den Bedienungshilfen für die Texteingabe. Klappe **Mikrofon und Sprachen** auf, um das Gerät und die gesprochenen Sprachen zu wählen. **Systemstandard** folgt der aktuellen Eingabequelle. Nach dem Anschließen eines Mikrofons kannst du die Liste aktualisieren.
3. **Spracherkennung wählen** trennt **API** und **Lokal · Open Source**. Bei [Cloud-Anbietern](ANBIETER.md) prüfst du den Zugang mit einem eigenen Schlüssel. Wie gut die Erkennung funktioniert, siehst du beim ersten Diktat. [Lokale Modelle](LOKAL.md) lädst du einmal herunter und kannst sie danach ohne Internet verwenden.
4. **Dein erstes Diktat** bietet den Satz „Hast du morgen Zeit für einen Kaffee?“ an. Halte **Zum Sprechen halten** gedrückt, lies den Satz vor oder sage etwas Eigenes und lass los. Das Ergebnis bleibt in der Einrichtung. Ein gewählter Cloud-Dienst erhält auch bei diesem Diktat den Ton.
5. **In deiner Menüleiste** zeigt die aktuelle Speicherung von Text und Ton. Hier kannst du **Privatmodus** und **Beim Anmelden starten** einstellen. Klicke auf **Whisperless öffnen**. Auch bei geschlossenem Fenster erreichst du die App über das Wellensymbol in der Menüleiste.

## Mikrofon, Sprache und Einfügen

Unter **Audio & Sprache** wählst du das Mikrofon und für jede Aufgabe das Modell. **Pegel testen** zeigt bis zu zwölf Sekunden lang den lokalen Eingang. Die App legt dafür keine Aufnahme an und sendet keinen Ton. **Allgemein → Aufnahmeleiste → Vorschau** zeigt die Leiste drei Sekunden lang mit einem künstlichen Pegel.

Unter **Berechtigungen** zeigt Whisperless den Stand für Mikrofon, Einfügen und optionale Eingabeüberwachung. Die App aktualisiert ihn bei Rückkehr ins Fenster und bei sichtbarer Berechtigungsseite regelmäßig. Für das Diktieren in andere Apps braucht Whisperless Zugriff auf die Bedienungshilfen. Unter **Eingabeüberwachung** kann bei Bedarf eine einzelne Sondertaste freigegeben werden. Hinweise zur [Fehlersuche](MAC-SYSTEM.md#wenn-das-einfügen-gesperrt-bleibt).

### Wann die Erkennung beginnt

- Ein [lokales Modell](LOKAL.md) verarbeitet die fertige Aufnahme auf deinem Mac.
- **Nach dem Diktat** überträgt den Ton erst nach dem Loslassen an den gewählten Dienst. **Esc** bricht vor dem Versand ab.
- **Live** beginnt bei den unterstützten [OpenAI-Modellen](ANBIETER.md) bereits beim Sprechen. Bereits übertragener Ton lässt sich durch Abbrechen nicht zurückholen.

Der **Privatmodus** pausiert die automatische Speicherung, Statistik, Kontexthinweise und das Lernen. Die gewählte Erkennung bleibt aktiv. Wenn der Ton das Gerät nicht verlassen soll, wähle ein lokales Modell. Prüfe zusätzlich die Textverarbeitung für Korrekturen oder Zusammenfassungen. [Speicherung und Übermittlung](DATEN.md) sind getrennte Entscheidungen.

## Bedienung im Alltag

Die **Übersicht** zeigt Tages- oder Gesamtwerte, die letzten sieben Tage, aktive Tastenkürzel und so viele der letzten Diktate, wie in das Fenster passen. Bei fehlenden Freigaben führt eine kurze Meldung zur passenden Einstellung. Alle Einträge findest du im **Verlauf**.

| Kürzel | Standardbelegung | Verfügbar |
| --- | --- | --- |
| ⌃ ⌥ 2 | Diktieren | Standard |
| ⌃ ⌥ 1 | Originalgetreu | Erweitert |
| ⌃ ⌥ 2 | Intelligent korrigiert | Erweitert |
| ⌃ ⌥ 3 | KI-Prompt | Erweitert |
| ⌃ ⌥ 4 | Schnelle Notiz | Beide, anfangs ausgeschaltet |

Unter **Tastenkürzel** wählst du die Bedienart. Bei **Halten** sprichst du bis zum Loslassen. Bei **Umschalten** drückst du zum Start und Stopp jeweils einmal. **Kombiniert** erlaubt Halten oder einen Doppeldruck für freihändiges Diktieren. Drücke erneut, um es zu beenden. **Erweitert** trennt die drei Diktiermodi. Die Belegungen bleiben beim Wechsel erhalten. **Esc** bricht ab. Ein Diktat dauert höchstens acht Minuten.

**Zielwahl.** Das Symbol in der Aufnahmeleiste folgt der aktiven App. Bei einem eindeutig bestätigten Feld setzt Whisperless den Text ein. Wenn sich das Ziel ändert oder das Schreiben unsicher ist, findest du den Entwurf über die Menüleiste. Über **Allgemein → Einfügefenster anzeigen** öffnet sich bei Bedarf die Zielwahl. [Details zur Zielprüfung](MAC-SYSTEM.md#text-am-richtigen-ort-einfügen).

**Automatisch kopieren** ersetzt auf Wunsch die Zwischenablage nach einem Diktat. Der Schalter ist zunächst aus. Ausgenommen sind Diktate aus der Einrichtung, erneute Transkriptionen, direkte Notizen, zur Prüfung zurückgehaltene Texte und der Privatmodus. Andere Apps können die Zwischenablage lesen.

## Verlauf

Suche mit ⌘F auf dem Mac oder Strg+F in GTK nach Text, ursprünglicher Erkennung oder App-Name. Der Stern hält einen Eintrag oben. Wähle **Neueste zuerst** oder **Älteste zuerst**. Die rechte Leiste markiert den Monat beim Scrollen und springt direkt in den gewählten Monat eines Jahres.

Ein Klick auf den gekürzten Text öffnet die **Details**. Mit dem Stift kannst du ihn bearbeiten. **Kopieren** übernimmt die aktuelle Fassung. **Als Notiz sichern** legt eine unabhängige Kopie an. Auf dem Mac über **… → Archivieren**, in GTK über das Archivsymbol verschiebst du einen Eintrag ins Archiv. Im Archiv holst du ihn über **Zurück in den Verlauf** wieder hervor. Für Favoriten und Archiv gilt weiterhin die [Aufbewahrungsfrist](DATEN.md#einstellungen-und-aufbewahrung).

## Notizen auf dem Mac und in GTK

Links stehen Suche, Projektfilter und Notizen, rechts Titel und Text. Auf dem Mac wählst du im Sortiermenü die Reihenfolge und einen Monat. In GTK sitzen Monatsauswahl und Sortierknopf über der Notizliste. Das Datum bezieht sich auf die letzte Bearbeitung.

| Aktion | [Mac](../macOS/UI/NotesView.swift) | [GTK](../linux/src/library/notes.rs) |
| --- | --- | --- |
| Neue Notiz | ⌘N | Strg+N |
| Suche | ⌘F | Strg+F |
| Jetzt sichern | ⌘S | Strg+S |

Auf dem Mac erfasst **Schnelle Notiz** einen Gedanken direkt als Notiz. Im eigenen Editor kannst du am Cursor diktieren oder eine Auswahl ersetzen. Bei einer zwischenzeitlichen Änderung bleibt das Ergebnis zur Prüfung erhalten.

**Zusammenfassen** verwendet die Auswahl oder den ganzen Notiztext. Unter **Audio & Sprache → Notizen** stehen lokale Stichpunkte oder ein verbundenes Textmodell zur Wahl. Lokal werden markante Sätze und mögliche Aufgaben aus dem Text übernommen. Mit einem Textmodell ist zusätzlich **KI-Prompt** verfügbar. Vor dem Versand zeigt die App den Text und das Ziel. Prüfe das Ergebnis, bevor du es kopierst, anhängst oder separat sicherst. In GTK gibt es für die Zusammenfassung ebenfalls lokale Stichpunkte und Textmodelle. Gesicherte Meetings lassen sich direkt als Meeting analysieren.

[Meetings](MEETINGS.md) haben eine eigene Übersicht und können als Notizen gesichert werden.

[Kurzanleitung zum Diktieren auf dem Mac](ablauf.svg)
