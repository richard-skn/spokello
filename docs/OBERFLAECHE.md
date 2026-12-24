[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/OBERFLAECHE.md)

# Spokello auf dem Desktop bedienen

Auf dem Mac setzt du den Cursor ins Textfeld, hältst **⌃ ⌥ 2** gedrückt, sprichst und lässt los. Prüfe das Ergebnis, bevor du es abschickst. Für einen Gedanken, der nur in deine Notizen gehört, aktiviere **Schnelle Notiz** und verwende **⌃ ⌥ 4**.

Die sieben weißen Streben auf dunklem Grund kennzeichnen die App. Während eines Diktats zeigen dreizehn Streben den Pegel. Rechts daneben steht das Symbol der aktuellen App. Der [Gestaltungsleitfaden](DESIGN.md) beschreibt Farben, Maße und Bewegung.

## Sprache der App

Die Sprachauswahl findest du gleich beim ersten Schritt der Einrichtung. Später erreichst du sie auf dem Mac unter **Allgemein → Sprache der App** und auf Windows und Linux unter **Allgemein → App-Sprache**. In der englischen Oberfläche heißt die Einstellung **General → App language**. Zur Auswahl stehen die Systemsprache, Deutsch, Englisch, Spanisch, Französisch, Italienisch, Portugiesisch (Brasilien), vereinfachtes Chinesisch und Japanisch.

Neue Profile übernehmen die erste unterstützte Systemsprache, sonst Englisch. Bestehende Profile bleiben auf Deutsch. Ein Wechsel ändert die Bedienelemente, Datumsangaben und Meldungen. Deine Texte und die Spracherkennung unter **Audio & Sprache** bleiben unverändert. Die Sprache von Systemdialogen bestimmt das Betriebssystem. Beim [Rückwechsel zu 0.1.0](DATEN.md#sprache-und-rückkehr-zu-alpha-9) unter Windows und Linux gibt es eine Besonderheit.

## Unter Linux und Windows

Die GTK-App für [Linux](LINUX.md) und [Windows](WINDOWS.md) kann ohne offenes Fenster laufen. Aktiviere dazu **Allgemein → Im Hintergrund aktiv**. Für den automatischen Start gibt es den eigenen Schalter **Bei Anmeldung starten**. Öffne Spokello erneut, um das Fenster wieder einzublenden. **Spokello beenden** beendet auch den Hintergrundbetrieb.

Unter **Audio & Sprache** prüfst du den Pegel und wählst für Diktate, Notizen und Meetings getrennte Einstellungen. **Anbieter** verwaltet die Zugänge und die [lokalen Modelle](LOKAL.md). Unter **Tastenkürzel** kannst du **Schnelle Notiz** aktivieren. Die Standardkombination dafür ist Strg+Alt+4. Bei Einfügeproblemen wird der fertige Text automatisch kopiert. Unter **Allgemein → Auch nach erfolgreichem Einfügen kopieren** kannst du die Kopie für erfolgreiche Diktate einschalten.

**Direktes Einfügen.** Bei globalen Kürzeln prüft die GTK-App Sitzung und Zielfeld. Unter Linux vergleicht sie Cursor und Textlänge ohne Inhaltsabfrage. Unter Windows hält sie mit **Im ursprünglichen Textfeld einfügen** das beim Start erfasste Feld auch beim Wechsel der App fest, prüft bei unterstützten klassischen Feldern auch den Text und vergleicht das Ergebnis nach dem Schreiben. Eindeutige, leere Chatfelder können über UI Automation erreichbar sein. Bleibt die Zuordnung offen, kannst du den Entwurf in der Übersicht prüfen. [Ziele und Grenzen](UEBERGABE.md)

Unter [Hyprland](ARCH-PAKET.md) kannst du nach der ersten Einrichtung im Fenster mit `spokello --background` direkt im Hintergrund starten. Wähle nur einen Autostartweg. Der Schalter in der App setzt voraus, dass deine Sitzung XDG-Autostart verarbeitet.

## Der erste Start auf dem Mac

In der [Einrichtung](../macOS/UI/GuidedSetup.swift) wechselst du mit **Weiter**, dem Zurückpfeil oder durch horizontales Wischen die Seite. **Später einrichten** öffnet die Übersicht und merkt sich deinen Fortschritt. Dein Kürzel bringt dich zur offenen Einrichtung zurück. Über **Allgemein → Einrichtung öffnen** kannst du von vorne beginnen. Ein bereits eingerichtetes Profil bleibt beim Verlassen einsatzbereit.

1. Wähle die Sprache der App.
2. Entscheide dich für **Auf diesem Mac** oder **Bei einem Anbieter**. Für die Diktatsprache ist bei neuen Profilen **Automatisch** voreingestellt.
3. Klicke auf **Mikrofon erlauben** und bei Bedarf **Einfügen erlauben**. Bestätige die Zugriffe in macOS. Die [Mac-Anleitung](MAC-SYSTEM.md#wenn-das-einfügen-gesperrt-bleibt) erklärt die Freigabe einzelner Ziel-Apps.
4. Wähle ein [lokales Modell](LOKAL.md), prüfe die Dateigröße und klicke auf **Laden & nutzen**. Bei einem [Cloud-Anbieter](ANBIETER.md) wählst du ein Modell, gibst deinen API-Schlüssel ein und klickst auf **Verbinden**.
5. Probiere dein Kürzel aus oder drücke die abgebildeten Tasten. Der erkannte Text erscheint nur im Fenster und kommt nicht in den Verlauf. Ein gewählter Cloud-Dienst erhält bei der Probe den Ton. Unter **Tastenkürzel und Mikrofon** kannst du die Belegung und das Gerät anpassen.
6. Prüfe **Privatmodus** und **Beim Anmelden starten**. **Spokello öffnen** führt in die Übersicht. Das Wellensymbol in der Menüleiste bleibt erreichbar, wenn du das Fenster schließt.

## Eigene Wörter und Zeitvergleich

Unter [Wörterbuch](WOERTERBUCH.md) hinterlegst du Schreibweisen und testest sie mit einem Beispielsatz. Der [Tipptest](TIPPTEST.md) hilft, die geschätzte Ersparnis in der Übersicht an dein Tempo anzupassen. Im Verlauf stehen der [Einfügestatus](UEBERGABESTATUS.md) und, falls verfügbar, das Original zum Vergleich.

## Mikrofon, Sprache und Einfügen

Unter **Audio & Sprache** wählst du das Mikrofon und für jede Aufgabe das Modell. **Pegel testen** zeigt bis zu zwölf Sekunden lang den lokalen Eingang. Die App legt dafür keine Aufnahme an und sendet keinen Ton. **Allgemein → Aufnahmeleiste → Vorschau** zeigt die Leiste drei Sekunden lang mit einem künstlichen Pegel.

Unter **Allgemein → Berechtigungen** zeigt Spokello die für deine Kürzel benötigten Freigaben. **Diktat einrichten** fragt fehlende Rechte der Reihe nach an. Der Status aktualisiert sich automatisch. Hinweise zur [Fehlersuche](MAC-SYSTEM.md#wenn-das-einfügen-gesperrt-bleibt).

### Wann die Erkennung beginnt

Auf dem Mac bleiben die Startprüfungen im Hintergrund. Erkennt Spokello in den ersten fünf Sekunden kaum ein Mikrofonsignal oder keine Stimme, erscheint einmal kurz ein Hinweis in Worten. Technische Kürzel stehen im [lokalen Protokoll](UEBERGABE.md#lokales-protokoll). Du kannst direkt weitersprechen. Beim Loslassen verschwindet der Hinweis. Ein erfolgreich eingefügtes Diktat braucht keine Bestätigung, auch wenn die App auf den erkannten Wortlaut zurückgreift. Die gewählte Prüfung unsicherer Korrekturen bleibt aktiv.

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

**Zielwahl.** Das Symbol in der Aufnahmeleiste zeigt die Ziel-App. **Allgemein → Diktate → Im ursprünglichen Textfeld einfügen** ist standardmäßig aktiv. So bleibt das anfangs gewählte Feld auch bei einem App-Wechsel das Ziel. Bei einem eindeutig bestätigten Feld setzt Spokello den Text ein. Wenn sich das Ziel ändert oder das Schreiben unsicher ist, findest du den Entwurf über die Menüleiste. Über **Allgemein → Einfügefenster anzeigen** öffnet sich bei Bedarf die Zielwahl, solange du im Zielprogramm bleibst. [Details zur Zielprüfung](MAC-SYSTEM.md#text-am-richtigen-ort-einfügen).

**Auch nach erfolgreichem Einfügen kopieren** ist zunächst aus. Bei fehlgeschlagener oder unbestätigter Übergabe kopiert Spokello den Text automatisch. Achte auf den Hinweis und prüfe zuerst das Zielfeld. Der Text kann dort bereits stehen. Du findest das Diktat auch als Entwurf. Die [Ausnahmen für die Zwischenablage](DATEN.md) gelten weiterhin.

## Verlauf

**[Letztes Diktat kopieren](UEBERGABE.md)** steht oben rechts in der Übersicht. Je nach Fensterhöhe stehen bis zu drei verfügbare Texte darunter. Ein Klick auf das Kopiersymbol einer Zeile holt den vollständigen aktuellen Text. Archivierte, gelöschte oder fehlgeschlagene Diktate werden übersprungen. Die Sprechzeit zeigt bei weniger als einer Stunde auch die übrigen Sekunden. Über **KI-Apps** öffnest du die bestätigten Übergaben an den jeweiligen Dienst. Bei einem Fehler findest du je nach Eintrag die [Wiederherstellung und Diagnose](UEBERGABE.md#wenn-ein-live-diktat-scheitert).

Suche mit ⌘F auf dem Mac oder Strg+F in GTK nach Text, ursprünglicher Erkennung oder App-Name. Der Stern hält einen Eintrag oben. Wähle **Neueste zuerst** oder **Älteste zuerst**. Die rechte Leiste markiert den Monat beim Scrollen und springt direkt in den gewählten Monat eines Jahres.

Auf dem Mac stehen Suche, Sortierung und Archiv nebeneinander. Die Monatsleiste fasst die Einträge nach Jahren zusammen. In schmalen Fenstern kürzt sie die Monatsnamen ab. Der Stern springt zu den Favoriten.

Ein Klick auf den gekürzten Text öffnet die **Details**. Mit dem Stift kannst du ihn bearbeiten. **Kopieren** übernimmt die aktuelle Fassung. **Als Notiz sichern** legt eine unabhängige Kopie an. Auf dem Mac über **… → Archivieren**, in GTK über das Archivsymbol verschiebst du einen Eintrag ins Archiv. Im Archiv holst du ihn über **Zurück in den Verlauf** wieder hervor. Für Favoriten und Archiv gilt weiterhin die [Aufbewahrungsfrist](DATEN.md#einstellungen-und-aufbewahrung).

## Notizen auf dem Mac und in GTK

Links stehen Suche, Projektfilter und Notizen, rechts Titel und Text. Beide passen sich der Fensterbreite an. Der Titel bricht um, längere Inhalte scrollen innerhalb des Editors. Über der Liste kannst du einen Monat auswählen und die Sortierrichtung wechseln. Das Datum bezieht sich auf die letzte Bearbeitung.

Per Rechtsklick auf eine Notiz kannst du den vollständigen Text kopieren, den Stern setzen oder entfernen und das Löschen anfordern. Vor dem Löschen fragt die App nach. Favoriten stehen innerhalb der gewählten Filter oben. Der Stern ändert weder den Text noch das Bearbeitungsdatum.

![Englische Mac-Ansicht mit einer favorisierten Notiz und der Checkliste für ein Interview.](readme/notes.svg)

| Aktion | [Mac](../macOS/UI/NotesView.swift) | [GTK](../linux/src/library/notes.rs) |
| --- | --- | --- |
| Neue Notiz | ⌘N | Strg+N |
| Suche | ⌘F | Strg+F |
| Jetzt sichern | ⌘S | Strg+S |

Mit **Schnelle Notiz** hältst du einen Gedanken als eigene Notiz fest. Im Notiztext kannst du direkt am Cursor diktieren. Auf dem Mac kannst du auch eine Auswahl ersetzen. Rückgängig bezieht sich beim Wechsel auf die geöffnete Notiz. In Windows und Linux muss die Einfügemarke ohne Markierung im Notiztext stehen. Bei einem Wechsel des Fokus, der Notiz, des Texts oder der Cursorposition bleibt das Ergebnis dort als Entwurf in der Übersicht. Wechselst du schon vor dem Start des verzögerten Kurzbefehls die Ansicht, musst du das Diktat unter Umständen neu starten.

Im Standardmodus und mit Textkorrektur ergänzt der Editor bei Bedarf ein Leerzeichen an Wortgrenzen. Diktierst du „Welt“ vor dem Punkt in `Hier.`, steht anschließend `Hier Welt.` im Text. Innerhalb eines Wortes, vor der Endung in `a.txt` oder in `5,50` bleibt der Abstand unverändert. Im Original- und Promptmodus ergänzt der Editor keine Leerzeichen.

**Zusammenfassen** verwendet die Auswahl oder den ganzen Notiztext. Unter **Audio & Sprache → Notizen** stehen lokale Stichpunkte oder ein verbundenes Textmodell zur Wahl. Lokal werden markante Sätze und mögliche Aufgaben aus dem Text übernommen. Mit einem Textmodell ist zusätzlich **KI-Prompt** verfügbar. Vor dem Versand zeigt die App den Text und das Ziel. Prüfe das Ergebnis, bevor du es kopierst, anhängst oder separat sicherst. In GTK gibt es für die Zusammenfassung ebenfalls lokale Stichpunkte und Textmodelle. Gesicherte Meetings lassen sich direkt als Meeting analysieren.

[Meetings](MEETINGS.md) haben eine eigene Übersicht und können als Notizen gesichert werden.

[Kurzanleitung zum Diktieren auf dem Mac](ablauf.svg)
