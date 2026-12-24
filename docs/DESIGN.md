[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/DESIGN.md)

# Spokello gestalten

## Mac-Einrichtung

Die [geführte Einrichtung](../macOS/UI/GuidedSetup.swift) der Mac-App nutzt dieselben Freigaben, Downloads, Schlüsselbundzugriffe und Diktatfunktionen wie die übrige App. [Spokello Dev](BUILD.md#spokello-dev) teilt das Layout und simuliert diese Aktionen. Das Menü **Entwicklung** bietet dort auch die bisherige Ansicht zum Vergleich an.

### Eine Entscheidung pro Ansicht

In der Einrichtung gibt es weder Seitenleiste noch Schrittliste, Zähler oder Vorschau auf kommende Aufgaben. Eine zentrierte Gruppe aus Überschrift, Auswahl und Aktion führt durch den aktuellen Schritt. Die erste Ansicht zeigt direkt, was nach dem Sprechen im Textfeld steht. Das Üben mit einem Beispielsatz orientiert sich am [Einstieg in Wispr Flow](https://docs.wisprflow.ai/articles/3152211871). Wellenform, Bedienung und die Wahl zwischen Mac und Anbieter stammen aus Spokello.

| Ansicht | Sichtbar und bedienbar | Was wir prüfen |
| --- | --- | --- |
| Sprache | Die Welle, ein Satz am Cursor und **Sprache der App**. Die Systemsprache ist der Ausgangspunkt. | Ein Sprachwechsel ändert auch Beispiel, Navigation und **Später einrichten** sofort. Die Diktatsprache bleibt unabhängig. |
| Spracherkennung | **Auf diesem Mac** und **Bei einem Anbieter** erklären Offlinebetrieb, Übertragung und mögliche Kosten. **Diktatsprache** startet mit **Automatisch**. | Beim Wechsel die zuletzt gewählte Option des jeweiligen Wegs erhalten. Modellnamen, Schlüssel und Download erst nach den Freigaben zeigen. |
| Freigaben | Mikrofon und je nach Ziel Einfügen oder Eingabeüberwachung. Jeweils ein Grund und ein lesbarer Status. Die Aktion benennt den nächsten offenen Zugriff. | Bereits erlaubte Zugriffe überspringen. Die Anleitung zum Einfügen nur auf Wunsch zeigen. Eine reine Notiz braucht keinen Zugriff auf fremde Textfelder. |
| Modell oder API-Schlüssel | Lokal das Modell mit Dateigröße und Eignung für den Mac zeigen. Extern nur den Anbieter, seine Modelle und den Schlüssel anzeigen. | Vor dem Laden die Größe nennen. Beim Anbieterwechsel die Modellliste aktualisieren. In der Vorschau ist der Beispielschlüssel unveränderlich. |
| Ausprobieren | Die aktive Tastenkombination und das Ergebnis im Fenster. **Tastenkürzel und Mikrofon** öffnet die zugehörigen Einstellungen. | Halten, Umschalten und Leertaste prüfen. Das Beispiel ist freiwillig. Fehlende Voraussetzungen führen zum passenden Schritt zurück. |
| Abschluss | Das Wellensymbol in der Menüleiste, Privatmodus mit der tatsächlichen Speicherregel und Start bei der Anmeldung. | **Spokello öffnen** führt in die Übersicht. Die Hauptnavigation erscheint erst dort. |

### Layout, Glas und Bewegung

- Unter den Fensterknöpfen stehen der runde Zurückpfeil links und **Später einrichten** rechts auf derselben Höhe. Beide sind 35 Punkte hoch, mit je 24 Punkten Abstand zum Fensterrand. Die Mitte bleibt frei. ⌘[ geht zurück. **Später einrichten** behält die Auswahl bei. Die Statuszeile der Übersicht setzt den Ablauf fort.
- Die 46 Punkte hohe [Fußzeile](../macOS/UI/GuidedSetup.swift) zeigt rechts die Kurzversion der App mit 25 Punkten Abstand zum Fensterrand. Nur die Dev-App trägt links den Vorschauhinweis.
- **Weiter** bleibt mittig unter dem Inhalt und beim Scrollen erreichbar. Return führt die Hauptaktion aus. Bei der [Tastenprobe](../macOS/UI/SetupVisuals.swift) sinken die Tasten leicht ein. Ein Mausklick hinterlässt weder Farbe noch Rahmen. Bei Tastaturfokus folgt die Kontur den einzelnen Tasten. Die Leertaste löst die Probe aus.
- Die Inhaltsgruppe ist höchstens 480 Punkte breit. Systemschrift mit 31 Punkten für den Titel, 15 für die Erklärung und 14 für die Hauptaktion. Die Iris-Farben aus [Design.swift](../macOS/UI/Design.swift) beibehalten. Status und Auswahl über Text, Schriftgewicht und Symbole kenntlich machen. Die Bedienelemente brauchen verständliche Namen für VoiceOver.
- [Liquid Glass](https://developer.apple.com/design/human-interface-guidelines/materials) bleibt auf der Navigation. Die [Navigation](../macOS/UI/SetupAppearance.swift) nutzt ab macOS 26 reguläres Glas für die Navigation oben und die Seitenleiste der Hauptansicht. Die [Tönung folgt macOS](https://developer.apple.com/videos/play/wwdc2026/102/?id=206). Texte und Felder liegen auf ruhigen Flächen. Auf älteren Systemen das bestehende Seitenleistenmaterial verwenden. Bei reduzierter Transparenz oder erhöhtem Kontrast deckende Flächen mit Kontur zeigen.
- Die [Welle](../macOS/UI/SetupAppearance.swift) gehört zum Beispielsatz auf der ersten Seite. Sie läuft beim Wischen weiter und verlässt mit dem Satz das Bild. Die Kopfzeile bleibt auf allen Seiten ohne Logo. Die kleine Bildmarke in der [Seitenleiste](../macOS/UI/Shell.swift) übernimmt den Rhythmus von 2,4 Sekunden. Core Animation skaliert nur die Balken. Die Welle zeigt keinen Mikrofonpegel an.
- Die Seitenleiste liegt mit 5 Punkten Abstand auf der einheitlichen Fensterfarbe `page`. Nur das Systemmaterial tönt die Glasfläche. Die untere linke Ecke bleibt auch in der Einrichtung frei von Farbverläufen. Glas und Kontur folgen derselben Form mit 20 Punkten Eckenradius. Die geraden Kanten enden an den Rundungen.
- Die [native Fensterleiste](../macOS/UI/Shell.swift) reserviert dieselbe Zeile wie [Spokello Dev](../macOS/Developer/DevApp.swift). macOS platziert die drei Fensterknöpfe. Beim Wechsel zur Übersicht bleiben sie stehen. Im Referenzfenster liegen zwischen dem Schließknopf und dem Glasrand oben und links je 14 Punkte. Bis zum Logo bleiben darunter 25 Punkte. Beim Prüfen den gesamten Fensterrahmen einbeziehen.
- Beim [Seitenwechsel](../macOS/UI/SetupMotion.swift) folgt der Inhalt horizontal dem Finger. Beim Loslassen in höchstens 280 ms wechseln, bei Abbruch in 220 ms zurückgleiten. Der alte Text verblasst vor dem neuen. Die Hauptaktion bleibt an ihrem Platz. Vertikales Scrollen, Nachlauf und eine aktive Tastenprobe dürfen keine Seite wechseln. Freigaben, Laden, Verbinden und Abschließen verlangen immer eine bewusste Aktion.
- **Spokello öffnen** schiebt den Inhalt der letzten Seite nach oben. Der Zurückpfeil blendet an seinem Platz aus. Die [Übersicht](../macOS/UI/Shell.swift) folgt von unten im selben Tempo und kommt nach 380 ms zum Stehen. Der letzte Knopf behält dabei seinen Text. **Später einrichten** wechselt mit einer kurzen Überblendung zur Übersicht.
- Bei **Bewegung reduzieren** bleiben Welle und Logo still. Der Satz steht sofort da, auch der Abschluss wechselt ohne Bewegung. Tastaturbefehle wirken unmittelbar. Bei verdeckter App pausiert die Welle. Die Bedienung wartet nie auf die Animation.
- Für jede Änderung denselben Zustand in Hell und Dunkel vergleichen. Bei 858 × 575, 960 × 680 und 1120 × 794 Punkten Umbrüche, Fokus, Rückweg und erreichbare Aktionen prüfen. Lange Übersetzungen, reduzierte Effekte und ein eingerichtetes Profil einbeziehen. Die Glaswirkung im echten Fenster beurteilen.

Bei neuen Profilen sind Whisper Small und automatische Spracherkennung vorausgewählt. Der Download beginnt erst nach Bestätigung. Bestehende Profile behalten ihre Einstellungen. **Später einrichten** merkt sich die Position und lässt fertig eingerichtete Profile einsatzbereit.

## Spokello auf dem Mac

| Bereich | Bezug und Änderung | Sichtprüfung |
| --- | --- | --- |
| Übersicht | Die [Zeitraumwahl](../macOS/UI/Overview.swift) behält die Iris-Fläche. Der Fokus hebt die Fläche hervor, der Unterstrich entfällt. | Gesamt und Heute per Klick und Pfeiltaste wechseln. Die Auswahl muss sichtbar und für VoiceOver markiert bleiben. |
| Verlauf | Suche, Reihenfolge und Archiv folgen der Höhe des [Suchfelds](../macOS/UI/Design.swift). Die rechte Leiste bündelt Monate unter dem jeweiligen Jahr. | Monatswechsel, Favoriten und beide Richtungen bei 858 und 1120 Punkten Fensterbreite prüfen. |
| Notizen | Die [Notizliste](../macOS/UI/NotesView.swift) trennt Projekt, Monatsfilter und Reihenfolge. Der Rechtsklick öffnet das macOS-Kontextmenü der jeweiligen Notiz. | Eine andere als die geöffnete Notiz favorisieren oder löschen. Entwürfe und Auswahl im Editor müssen erhalten bleiben. |
| Allgemein | Die benötigten [Freigaben](../macOS/UI/Permissions.swift) stehen oben. Ein Knopf startet die Einrichtung. | Kein zusätzlicher Seitenleisteneintrag. Fehlende Zugriffe bleiben über die Übersicht und das Menü erreichbar. |

Die [Steuerelemente](../macOS/UI/Motion.swift) orientieren sich an Apples [Bewegungsprinzipien](https://developer.apple.com/design/human-interface-guidelines/motion) und [Schaltern](https://developer.apple.com/design/human-interface-guidelines/toggles). Schalter behalten ihre Systemdarstellung. Beim Auswahlwechsel wandert die Markierung in 180 ms, die neue Seite blendet in 140 ms ein. Die neue Auswahl ist sofort bedienbar. Schnelle Wechsel, Tastaturbedienung, reduzierte Bewegung und Sperren während des Wechsels gehören zur Sichtprüfung.

Im [Wörterbuch](WOERTERBUCH.md) stehen die erkannte Form und die gewünschte Schreibweise nebeneinander. Die gerade betrachtete Liste und das beim Diktieren aktive Projekt bleiben getrennt. Bei langen Projektnamen müssen sowohl die Auswahl als auch **Testen** erreichbar bleiben.

## Iris auf dem Mac

Drei sichtbare Signale begleiten ein Diktat. Das App-Symbol kennzeichnet Spokello, die bewegten Streben zeigen den Pegel und das Symbol daneben zeigt die Ziel-App. Bei festem Eingabefeld bleibt dieses Symbol auch nach einem App-Wechsel stehen. Ob diese App Text empfangen kann, entscheidet die gesonderte [Prüfung des Eingabefelds](MAC-SYSTEM.md). In der Mac-Menüleiste zeigen fünf Streben des Spokello-Logos den Mikrofonpegel an. Bei reduzierter Bewegung bleibt das Aufnahmesymbol ruhig.

Die Mac-App verwendet SwiftUI, AppKit, Systemschriften und native Menüs. Die Zielsymbole stammen aus macOS. Für die Darstellung sind weder eine Webansicht noch externe Schriften oder ein Animationsdienst erforderlich. [GTK unter Linux und Windows](#gtk-unter-linux-und-windows) übernimmt die Gewichtung der Inhalte mit den Bedienelementen der jeweiligen Plattform.

| Bereich | Direkt sichtbar | Auf Wunsch |
| --- | --- | --- |
| Übersicht | Schnellkopie des letzten Diktats, Bereitschaft, Wortzahl, Wochenbalken, Diktate, Sprechzeit, geschätzte Zeitersparnis und aktive Kürzel | Direkter Weg zur fehlenden Voraussetzung und letzte Diktate bei ausreichend Platz |
| Verlauf | Suche, Reihenfolge, Favoriten, Archiv, App, Datum und passender Textausschnitt | Volltext, Original, Bearbeiten, Kopieren, als Notiz sichern und bei vorhandener Aufnahme erneut erkennen |
| Notizen | Suche, Projektfilter und Liste links, eine zusammenhängende Schreibfläche rechts | Projekte verwalten, Text auswählen und Weitergabe bestätigen |
| Meetings | Anruferkennung, manuelle Aufnahme und gesicherte Gespräche | Quellen, Zustimmung, getrennte Pegel, Dauer, Transkription und Analyse |
| Einstellungen | Zusammengehörige Optionen auf einer Fläche, Aktionen rechts | Modelldetails, Hilfe zu Freigaben und Auswirkungen der jeweiligen Aktion |

Der Name in der Seitenleiste genügt als Seitenüberschrift. Wenn eine Voraussetzung fehlt, führt die nächste Aktion direkt zur Lösung. Fehlt etwa das lokale Modell, öffnet die App dessen Download. Lange Modellnamen oder Fehlermeldungen dürfen die Aktion nicht verdecken. Die [Bedienungsanleitung](OBERFLAECHE.md) beschreibt die einzelnen Abläufe.

## Fenster und Abstände

Das [Hauptfenster](../macOS/App/Main.swift) misst einschließlich der transparenten Titelleiste mindestens **858 × 575 Punkte**. Beim ersten Öffnen sind bis zu 1.120 × 794 Punkte vorgesehen, für die Einrichtung bis zu 874 × 724 Punkte. Verfügbarer Platz und gespeicherte Fenstermaße haben Vorrang.

- Die [Seitenleiste](../macOS/UI/Shell.swift) ist 206 Punkte breit. Die Navigation scrollt unabhängig vom Status. Die Zeilen sind 34 Punkte hoch, bei einer Fensterhöhe unter 650 Punkten nur 30. Die Auswahl erhält eine getönte Fläche mit zehn Punkten Radius und halbfette Schrift. Beim Darüberfahren ist die Tönung schwächer.
- `PageColumn` zentriert höchstens 930 Punkte breite Inhalte mit 30 Punkten seitlichem Rand. Die Übersicht nutzt bis zu 1.090 Punkte Breite und kommt ohne vertikales Scrollen aus.
- Die [Übersicht](../macOS/UI/Overview.swift) verkleinert unter 635 Punkten Inhaltshöhe die Abstände. Ab 880 × 735 Punkten wachsen Hauptzahl, Diagramm und Kennzahlen. Für die letzten Diktate bleiben null bis drei vollständige Zeilen. Ohne Zeile entfällt auch deren Überschrift. Im Privatmodus bleibt der Text verborgen.
- Die [Einrichtung](../macOS/UI/GuidedSetup.swift) hat sechs Ansichten. Der Inhalt ist bis zu 480 Punkte breit, der Titel 31 Punkte groß. Die Hauptaktion bleibt unter dem scrollbaren Inhalt erreichbar.

## Farben und Materialien

Die sRGB-Werte stammen aus `InterfaceTone` in [Design.swift](../macOS/UI/Design.swift). `whisper` markiert einzelne Symbole, ausgewählte Texte und kleine Aktionen. Eine Hauptaktion kombiniert `whisperAction` mit `actionLabel` für Schrift und Symbol. Im dunklen Fenster kehrt sich die Helligkeit um.

| Rolle | Hell | Dunkel | Kontrast erhöht, hell / dunkel |
| --- | --- | --- | --- |
| `whisper` · Akzent | `#6546AC` | `#DACBFF` | `#442780` / `#E4DBFF` |
| `whisperAction` · Hauptaktion | `#2D233E` | `#E9E1FF` | `#000000` / `#FFFFFF` |
| `actionLabel` · Beschriftung der Hauptaktion | `#FFFFFF` | `#171324` | `#FFFFFF` / `#000000` |
| `supportingText` · Hinweise und Untertitel | `#4E4B5D` | `#C1BECF` | `#303034` / `#EAE9EF` |
| `page` · Arbeitsfläche | `#F7F6FD` | `#17161E` | `#FAFAFA` / `#0A0A0C` |
| `navigation` · Seitenleiste | `#EBE9FA` | `#1F1D2A` | `#F6F6F7` / `#161617` |
| `surface` · Gruppen | `#FEFEFF` | `#26242F` | `#FFFFFF` / `#1C1C1F` |
| `selectedRow` · Auswahl | `#E6DFFF` | `#393152` | `#E6DFFF` / `#393152` |
| `edge` · Konturen | `#DAD7E8` | `#43414F` | `#838189` / `#93929A` |

Für normalen Text auf deckenden Flächen einschließlich der Auswahl gilt ein Kontrastziel von mindestens 4,5 zu 1. Bei transparenten Flächen, Systemtext und deaktivierten Elementen hängt der Eindruck auch vom tatsächlichen Hintergrund ab.

[Einrichtung und Seitenleiste](../macOS/UI/SetupAppearance.swift) nutzen die Fensterfarbe und auf unterstützten Systemen Glas. Bei reduzierter Transparenz und erhöhtem Kontrast bleibt die Fläche deckend. Der Arbeitsbereich behält sein natives Material.

## Flächen, Aktionen und Status

- **Gruppen.** `panelSurface()` zeichnet durchgehende Kurven mit 14 Punkten Radius und eine 0,7 Punkte breite Innenkante mit 78 % Deckkraft. Zwei schwarze Schatten liegen nur an der äußeren Fläche. Der nahe Schatten hat 5,5 % Deckkraft, 1,5 Punkte Radius und einen Punkt Versatz nach unten. Der diffuse Schatten verwendet 4 %, neun Punkte Radius und vier Punkte Versatz. Gruppenzeilen haben seitlich 16 und vertikal 13 Punkte Innenabstand. Trennlinien beginnen 16 Punkte eingerückt.
- **Auswahl.** `ChoiceStrip` teilt die Breite gleichmäßig auf. Abstände und Innenrand betragen drei Punkte. Die Standardauswahl ist mindestens 32 Punkte hoch, die kompakte Variante 26. Zu den Außenradien 12 und 10 passen Innenradien von neun und sieben Punkten. Eine ausgewählte Option hat eine angehobene Fläche, halbfette Akzentschrift und das Auswahlmerkmal für VoiceOver. Im hellen Modus gilt `surface`, im dunklen `selectedRow`. Der Tastaturfokus hebt die Fläche hervor. Die Pfeiltasten wechseln die Auswahl. Es gibt keinen violetten Auswahlrahmen.
- **Aktionen.** `PrimaryButton` hat zehn Punkte Radius und mindestens 36 Punkte Höhe. Die Sprechtaste der Einrichtung misst 188 × 38 Punkte bei elf Punkten Radius. `SecondaryButton` trägt einen feinen Rand. `TextAction` hat eine rechteckige Klickfläche, beim Drücken 62 % und im deaktivierten Zustand 50 % Deckkraft. Native Menüs behalten ihre Systemdarstellung.
- **Suche und Hilfe.** Suchfelder haben neun Punkte Radius. Die Fokuslinie in `supportingText` ist einen Punkt breit. `HelpButton` öffnet eine 360 Punkte breite Erklärung auf der aktuellen Seite. Hinweise auf Aufnahme, Übertragung, Löschung und geänderte Fristen stehen unmittelbar bei der auslösenden Aktion.
- **Status.** Die Anzeige nennt den Zustand auch als Text. Violett steht für Aktivität, Grün für Bereitschaft und Orange für eine fehlende Voraussetzung. Ein Warnsymbol markiert fehlenden Zugriff, ein Schloss den Privatmodus. Die Menüleiste unterscheidet die Aufnahme mit einem roten Symbol von Verarbeitung und Pegelanzeige.
- **Modelldownload.** Nur das Zeichen im [Statusfeld](../macOS/UI/Shell.swift) wechselt. Für Punkt, neutralen Pfeil mit Fortschrittsring und Haken sind immer 18 Punkte reserviert. Bis zum Text bleiben zehn Punkte. Beide Zeilen beschreiben weiterhin das aktive Modell und seine Bereitschaft. Die Prozentzahl gehört in die Modellkarte. Nach erfolgreicher Prüfung erscheint kurz ein grüner Haken mit einer Meldung. Bei reduzierter Bewegung entfällt die Federanimation. Laufende Aufnahmen haben Vorrang.

## Bedienung in den einzelnen Ansichten

**Einrichtung und Freigaben.** Mikrofon und Einfügen werden getrennt bestätigt. Die [Diktatprobe](../macOS/UI/Audio.swift) läuft im aktiven Fenster und zeigt dort den erkannten Text. Die Dev-App bietet an dieser Stelle eine simulierte Tastenübung.

**Audio und Anbieter.** Bei **Systemstandard** steht das tatsächlich aktive Gerät. Eine fehlende feste Auswahl bleibt als **Nicht verbunden** sichtbar. Im Leerlauf zeigt der Pegel Punkte. Unter **Audio & Sprache** steht die lokale Pegelanzeige, in der Einrichtung das erste Diktat. Beim Aufnehmen wechseln Text und Symbol der Taste. Ergebnis oder Fehler erscheinen unter dem Satz. Modelle und [Zeitangaben](SPRACHE.md) bleiben lesbar. **Original vergleichen** erscheint nur bei Abweichungen, ein Zeitbalken nur bei vollständigen und plausiblen Werten. Im [Modellkatalog](../macOS/UI/LocalModelsPanel.swift) stehen Größe und Geräteeignung vor der Downloadentscheidung.

**Verlauf und Notizen.** Bei einem späten Suchtreffer zeigt die Liste den passenden Ausschnitt. Ein ausschließlich im Original gefundener Treffer bekommt eine eigene Kennzeichnung. Monat und Jahr bleiben beim Scrollen erreichbar. Der [Notizeditor](../macOS/UI/NotesView.swift) verbindet Projekt, Titel, Text, Speicherzustand, Zeichenzahl und Textaktionen auf einer Fläche. Die App wartet nach der letzten Änderung rund 600 ms bis zum automatischen Speichern. Der Entwurf bleibt erhalten, bis das Sichern gelingt.

**Neue Notiz** steht im Seitenkopf, Aktionen für die Auswahl im Editor. Vor **Zusammenfassen** und **KI-Prompt** muss erkennbar sein, ob die Markierung oder der ganze Text an das ausgewählte Modell geht. Abbrechen bewahrt das Original.

**Meetings.** Der 408 Punkte breite Anrufhinweis übernimmt keinen Tastaturfokus und startet keine Aufnahme. Tonquelle, Zustimmung und spätere Übertragung bleiben getrennt. Die drei Schreibbereiche teilen sich einen Titel und behalten beim Wechsel ihre Einträge. Erst nach Zustimmung werden [Analyseergebnisse](MEETINGS.md) übernommen.

**Allgemein und Datenschutz.** Darstellung, Anmeldestart, Kopieren und Prüfung unsicherer Korrekturen haben eigene Schalter. Bei Aktualisierungen unterscheidet die App automatische Suche, vorbereitete Installation beim Beenden und manuellen Download. Bei Änderungen an Textfristen, Ton und Statistik stehen die jeweiligen [Folgen](DATEN.md) vor der Bestätigung.

## Bewegung und Energiebedarf

Das App-Symbol trägt sieben weiße Streben mit runden Enden auf dunklem Verlauf. Kleine [Symbole](../scripts/icon.swift) bis 32 Pixel verwenden fünf Streben. Die Menüleiste nutzt eine monochrome Vorlage und zustandsabhängige Symbole. Der Menükopf misst 322 × 104 Punkte. Bei einer Sperre blendet er persönliche Angaben aus. Verdeckte geschützte Ansichten reagieren dann nicht und sind für Bedienungshilfen ausgeblendet.

| Signal | Dauer und Verhalten |
| --- | --- |
| Öffnen | Nach 110 ms ändern die Streben ihre Höhe in jeweils 200 ms mit 38 ms Abstand. Nach 310 ms beginnt die Rückkehr. Anschließend endet die Bewegung ohne laufenden Timer. |
| Tastendruck | Die Kappen bewegen sich in 110 ms und übernehmen die Farben der Hauptaktion. Text bestätigt Modus und Geste. |
| Pegel | Die [Aufnahmeleiste](../macOS/App/Overlay.swift) misst 164 × 58 Punkte. Dreizehn Streben liegen auf einem symmetrischen Bogen mit 7,2 Punkten Mittenabstand. Ein neuer Pegelwert trägt beim Anstieg 68 % und beim Abfall 20 % bei. |
| Ziel | Das 32 Punkte große Symbol wechselt, ohne den Pegel zurückzusetzen. Bei unbekannter App erscheint ein Fragezeichen, bei einer Notiz ein Notizsymbol. VoiceOver nennt die App und unterscheidet ein noch offenes Feld von einem bestätigten Ziel. |
| Verarbeitung | Die letzte Pegelform geht in 160 ms in eine Welle aus 13 Streben über. Eine Bewegung dauert 1,3 Sekunden und wiederholt sich ohne Ziffern bis zum Ende der Verarbeitung. Bei reduzierter Bewegung bleibt die Anzeige ruhig. **Allgemein → Aufnahmeleiste → Vorschau** zeigt zwei Sekunden künstlichen Pegel und eine Sekunde Verarbeitung ohne Mikrofon. |
| Diktatfehler | Die Startprüfung und ein übernommener Originaltext bleiben still. Bei ausbleibendem Signal oder fehlender Stimme erscheint nach fünf Sekunden einmal ein Hinweis über der Leiste. Er nimmt keinen Fokus und verschwindet nach drei Sekunden oder beim Beenden der Aufnahme. Der rote Rand und die VoiceOver-Ansage bleiben auch bei reduzierter Bewegung erhalten. |

Die Leiste sitzt mittig mit 24 Punkten Abstand zur unteren Kante der nutzbaren Bildschirmfläche. Sie enthält keine Schalter und übernimmt keinen Fokus. Bei mehreren Bildschirmen erscheint sie dort, wo der größte Teil des Zielfensters liegt. Sind dessen Grenzen unbekannt oder außerhalb der sichtbaren Flächen, bleibt sie beim Mauszeiger. Die interaktive Zielwahl folgt nach einem Klick dem Zeiger.

Bei reduzierter Bewegung entfallen Öffnungsimpuls, Tastenbewegung und Seitenübergang. Aufnahme und Verarbeitung behalten unterscheidbare ruhige Formen. Keine Aktion wartet auf eine Animation. Beim Verlassen einer Ansicht enden ihre eigenen Aufgaben. Ein gewöhnliches Diktat läuft beim App-Wechsel weiter, das erste Diktat in der Einrichtung bricht beim Verlassen ab.

## Vom App-Symbol zum Programme-Ordner

Die [DMG](../scripts/dmg-art.swift) öffnet im Finder mit statischer Retina-Grafik und einem Installersymbol. Das Fenster misst 640 × 494 Punkte. Das Symbol liegt mit 112 Punkten Größe bei (320, 218), gemessen von links oben. Das Öffnen des Images allein startet kein Programm.

Ein Doppelklick auf **Spokello installieren** öffnet ein Fenster mit 640 × 380 Punkten. Die [Welle](../scripts/installer-art.swift) führt einen Impuls in 3,2 Sekunden von links nach rechts über 23 Streben. Beim Ziehen wächst die Welle und hebt „Programme“ hervor. Die Bewegung läuft mit bis zu 24 Bildern pro Sekunde, pausiert bei verdecktem Fenster und entfällt bei reduzierter Bewegung. Die Zielmarkierung bleibt sichtbar. Mikrofon und Netzwerk bleiben ungenutzt.

Ein Klick auf den Ordner, die Eingabetaste und das Ablegen der App lösen dieselbe Aktion aus. Abbrechen oder Wegziehen lässt das Ziel unverändert. Ein Update braucht eine Bestätigung und die beendete App. Mehr dazu unter [Bau und Installation](BUILD.md).

## GTK unter Linux und Windows

Die [GTK-App](../linux/src/main.rs) teilt [Bedienelemente](../linux/src/ui.rs) und [Darstellung](../linux/src/desktop.css) auf beiden Systemen. Die Gruppen haben 14 Pixel Radius, eine Kontur von einem Pixel und einen dezenten Schatten. Bei Tasten und Eingabefeldern sind es neun Pixel Radius. Eine getönte Fläche und kräftigere Schrift kennzeichnen den gewählten Navigationspunkt. Segmente unterscheiden aktive Fläche und Tastaturfokus.

Texteingabe, Fensterknöpfe und Kurzbefehle folgen [Linux](LINUX.md) und [Windows](WINDOWS.md). Systemabhängige Zugriffe stehen bei der betroffenen Funktion. Start bei Anmeldung und Hintergrundbetrieb bleiben getrennt. Monatswahl und Notizliste müssen auch im schmalen Fenster erreichbar bleiben. Vor einem Seitenwechsel sichert die App offene Änderungen. Auswahl und Speicherzustand bleiben beim erneuten Öffnen erkennbar.

## Android

Die [Android-App](ANDROID.md) hat eine eigene Oberfläche mit bearbeitbarem Entwurf, Kopieren und Teilen. Einstellungen, Modellwahl und Updates öffnen eigene Dialoge. Aufnahmen laufen im Vordergrund. Bei fehlender lokaler Erkennung bleibt die Entscheidung für einen Cloud-Dienst ausdrücklich beim Nutzer.
