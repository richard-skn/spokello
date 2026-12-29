[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/TECHNIK.md)

# Wie Spokello auf dem Desktop arbeitet

Für eine kurze Nachricht genügt das aktive Textfeld. Einen Gedanken kannst du direkt als Notiz festhalten. Bei einem Gespräch brauchst du zunächst Ton und Mitschrift und entscheidest später über die Transkription. Für diese drei Aufgaben lassen sich verschiedene Modelle wählen. Sie teilen sich ein Audioformat und die Sprachbibliothek.

## Was das Betriebssystem übernimmt

| Plattform | Bedienung und Aufnahme | Ziel für den Text |
| --- | --- | --- |
| [macOS](MAC-SYSTEM.md) | SwiftUI und AppKit verwalten Fenster, Menüleiste und globale Tastenkürzel. AVFoundation erfasst das Mikrofon. Für ein Meeting kann ScreenCaptureKit den Ton einer ausgewählten App hinzufügen. | Die Bedienungshilfen liefern das fokussierte Feld und ermöglichen eine erneute Prüfung. Nur im Vordergrund kann der Einsetzen-Befehl im App-Menü die direkte Eingabe ergänzen. |
| [Linux](LINUX.md) | Die GTK-4-App verwendet PipeWire. In unterstützten Sitzungen vermitteln das Desktop-Portal oder Hyprland globale Kurzbefehle. | Die [Desktop-Anbindung](../linux/src/desktop/editable.rs) prüft das bearbeitbare Feld über AT-SPI. Die verfügbaren Angaben hängen von Desktop und Ziel-App ab. |
| [Windows](WINDOWS.md) | Dieselbe GTK-Oberfläche verwendet native Kurzbefehle und WinMM für das Mikrofon. Manuelle Meetings können über WASAPI zusätzlich die Systemausgabe aufnehmen. | Die [Windows-Anbindung](../linux/src/windows.rs) prüft Unicode- und RichEdit-Felder sowie eindeutig erkennbare, leere Chatfelder über UI Automation. Bei unklarer Zuordnung bleibt die [manuelle Übernahme](UEBERGABE.md). |

Bei einem manuellen [Meeting in GTK](MEETINGS.md#meetings-in-gtk) kann die gesamte Standardausgabe mit anderen Apps und Benachrichtigungen enthalten sein. Prüfe vor dem Start, welche Quelle ausgewählt ist. Über die Analyse entscheidest du getrennt.

## Schnittstelle zum Kern

Auf dem Mac bindet die App die Rust-Bibliothek direkt ein. [Swift](../macOS/App/Bridge.swift) ruft sie über eine kleine [C-Schnittstelle](../macOS/Bridge.h) im selben Prozess auf. Ein lokaler Webserver ist dafür nicht erforderlich.

- `sp_call` überträgt einen Befehl und seine Parameter als JSON. Swift wertet Ergebnis oder Fehler aus und gibt den von Rust reservierten Speicher mit `sp_free` frei.
- `sp_append` erhält für die Dauer des Aufrufs die Aufnahme-ID und einen PCM-Datenblock. Die App übergibt die Tonblöcke direkt. Ein Diktat verwendet vorzeichenbehaftete 16-Bit-Werte in Little-Endian-Reihenfolge, mono mit 24 kHz.
- `sp_samples` liefert eine gespeicherte Aufnahme zum Anhören. Swift erzeugt daraus im Arbeitsspeicher ein WAV und gibt die Samples mit `sp_free_samples` frei.
- `sp_validate_key` nimmt den Zugangsschlüssel und die Modellkennung getrennt von den gewöhnlichen Einstellungen entgegen.

Die [GTK-App](../linux/src/capture.rs) und die [Linux-Kommandozeile](ARCH-LINUX.md) rufen den Rust-Kern direkt auf. Die [Android-App](ANDROID.md) hat eine eigene Implementierung und einen eigenen Veröffentlichungsstand.

## Vom Tastendruck zum Text

1. **Start.** Die [Mac-App](../macOS/App/Dictation.swift) oder die GTK-App legt Ziel und Modell fest. Der [Kern](../crates/core/src/engine.rs) vergibt für jeden Versuch ein eigenes Abbruchsignal und liest die Datenschutzeinstellungen, bevor er Ton annimmt. Pro Instanz ist nur ein Diktat gleichzeitig aktiv.
2. **Aufnahme.** Der Kern nimmt die Blöcke für die aktive Aufnahme-ID an. Bei neuen OpenAI-Diktaten wartet ein eigener Hintergrundauftrag auf die [Startprüfung](ANBIETER.md#verbindung-zu-beginn-eines-diktats). Währenddessen puffert der Kern den Ton. Sobald OpenAI die Live-Sitzung bestätigt, überträgt der Kern den gepufferten Anfang einmal und reicht die weiteren Blöcke direkt weiter. Zwischenstände sind vorläufig. Bei der Verarbeitung nach dem Diktat beginnt die Erkennung erst nach Aufnahmeende. Für ein geeignetes [lokales Modell](LOKAL.md) kann der Helfer bereits beim Sprechen starten. Bis zum Abschluss wartet er auf den Ton.
3. **Spracherkennung.** Die [Sprachbibliothek](../crates/speech/src/lib.rs) übergibt den Ton an den lokalen Helfer oder an den gewählten Dienst. Fehlt das lokale Modell oder ist es beschädigt, erscheint eine Fehlermeldung. Es gibt keinen automatischen Wechsel zu einem Cloud-Dienst.
4. **Nacharbeit.** Der Kern bewahrt die ursprünglich erkannte Fassung und kann den Text [lokal gliedern](SPRACHE.md). Aktivierte [Wörterbuchregeln](WOERTERBUCH.md) gelten für die erkannte Fassung und gegebenenfalls das überarbeitete Ergebnis. Das Textmodell erhält die erkannten Wörter ohne diese Ersetzungen. Automatisches Lernen bleibt aus. Ein separat gewähltes Textmodell kann eine Überarbeitung vorschlagen. Der Kern prüft sie vor der Übernahme. Bei einem erkannten Zielwechsel entfernt er noch nicht versandte Hinweise zum ersten Feld aus weiteren Anfragen. Bereits Übermitteltes lässt sich nicht zurückholen.
5. **Abschluss.** Vor dem Speichern prüft der Kern, ob der Versuch noch aktiv ist. Ein abgebrochener Auftrag kann auch bei verspäteter Antwort kein neueres Diktat überschreiben. Vor dem Einfügen prüft die App das Ziel erneut. Fehlt die Bestätigung nach einem Schreibbefehl, kontrolliere das Feld vor dem Kopieren, damit der Text nicht doppelt erscheint.

[Verlauf](OBERFLAECHE.md#verlauf) und Einfügen sind getrennte Vorgänge. Selbst wenn das Feld den Text ablehnt, kann ein gespeichertes Diktat im Verlauf verfügbar sein. Eine erneute Transkription verwendet denselben Eintrag. Dafür braucht sie eine gespeicherte Aufnahme oder den noch verfügbaren [Rettungsversuch im Arbeitsspeicher](UEBERGABE.md#wenn-ein-live-diktat-scheitert).

Für externe Diktate merken sich macOS und Windows standardmäßig das zuerst bestätigte Feld. Der [Mac-Adapter](../macOS/System/MacTextTarget.swift) behält die AX-Objekte für Fenster und Feld. Unter Windows prüft derselbe Arbeitsthread das ursprüngliche Steuerelement beim Start, beim Stopp und vor dem Schreiben. Dadurch bleibt auch ein [UI-Automation-Objekt](https://learn.microsoft.com/en-us/windows/win32/winauto/uiauto-threading) im selben COM-Apartment. Direkte Eingaben ändern das aktive Fenster nicht. Für die [Menüaktion auf dem Mac](MAC-SYSTEM.md#einsetzen-über-das-app-menü) kann Spokello das ursprüngliche Fenster kurz aktivieren und prüft dann den Feldfokus erneut. Die [Zielprüfung](UEBERGABE.md) gilt unabhängig vom Sprachmodell.

Unter Windows muss die erste Feldprüfung spätestens mit dem ersten erfassten Audioblock und vor dem Loslassen vorliegen. Sie läuft parallel zum Aufnahmeaufbau. Eine fehlende oder zu späte Zuordnung führt zum Entwurf. Im eigenen GTK-Notizeditor vergleichen Kurzbefehle den Zeitpunkt des Tastendrucks mit der letzten Änderung an Ziel und Auswahl. Eine alte Zuordnung darf nie das inzwischen aktive Feld übernehmen.

## Was das Gerät verlässt

[Lokales Whisper](LOKAL.md) verwendet ein separat geladenes Modell und den mitgelieferten Helfer `whisper-cli`. Die App reicht die Aufnahme über die Standardeingabe weiter. Der Helfer braucht keinen Server. Modelldownloads und die Suche nach Aktualisierungen sind eigene Netzwerkvorgänge.

[Cloud-Dienste](ANBIETER.md) werden über festgelegte Adressen angesprochen. Je nach Modell erhält der Sprachanbieter Ton, Sprachhinweise und gegebenenfalls einen freigegebenen Gesprächsausschnitt. Für die Live-Erkennung von OpenAI dient eine verschlüsselte WebSocket-Verbindung. Eine Korrektur, Notizzusammenfassung oder Meeting-Analyse ist eine eigene Textanfrage. Bei einem lokalen Diktat entfällt die Online-Korrektur. Für Notizen und Meetings kannst du auch nach lokaler Erkennung einen Textdienst auswählen.

Die [Zugangsdaten](../crates/core/src/vault.rs) liegen je nach System im macOS-Schlüsselbund, im Secret Service unter Linux oder in der Windows-Anmeldeinformationsverwaltung. Die [SQLite-Bibliothek](../crates/library/src/lib.rs) speichert Verlauf, lokale Notizen, Projekte und auf Wunsch Zähler. Im Privatmodus entfallen neue Verlaufseinträge und Statistiken. Eine bewusst angeforderte Notiz bleibt möglich. Die [Datenübersicht](DATEN.md) erläutert Aufbewahrung und Löschung.

## Vom Quellcode zum Update

Beim [Mac-Build](BUILD.md) entstehen aus Swift-App, Rust-Bibliothek, Sprachhelfer, [MCP-Helfer](WOERTERBUCH.md) und Lizenzhinweisen die Bestandteile des App-Pakets. Der [Updater](../crates/core/src/update.rs) prüft einen vom Herausgeber signierten Katalog aus GitHub Releases. Er kontrolliert Gültigkeitsdauer, Version, Größe und Prüfsumme des gewählten Pakets. Die Plattformen installieren jeweils auf eigenem Weg. Der [Mac-Updater](../macOS/App/Updates.swift) bereitet das geprüfte Paket vor und kontrolliert beim Beenden das Ziel erneut. Die [Update-Anleitung](UPDATES.md) erklärt die unterstützten Pakete und das Vorgehen bei Problemen.

[Gestaltung](DESIGN.md) · [Werkzeuge und Lizenzen](ABHAENGIGKEITEN.md) · [Versionsverwaltung](VERSIONIERUNG.md)
