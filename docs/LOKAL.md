[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/LOKAL.md)

# Lokal diktieren mit Whisper

**Mit installiertem Helfer und geladenem Modell kannst du ohne Internet und ohne API-Schlüssel diktieren.** [whisper.cpp](https://github.com/ggml-org/whisper.cpp/releases/tag/v1.9.6) verarbeitet den Ton nach Aufnahmeende auf deinem Gerät. Bei einem fehlenden Modell, einer beschädigten Datei oder einem Erkennungsfehler wechselt Spokello nicht automatisch zu einem Cloud-Dienst.

**Wenn Tiny Wörter verwechselt**, vergleiche zuerst denselben Satz mit **Whisper Base** (rund 60 MB). Wenn du ausschließlich Deutsch diktierst, wähle unter **Audio & Sprache → Diktate** nur **Deutsch**. Die Auswahl heißt auf dem Mac **Sprachen** und unter Windows **Sprache**. So entfällt die automatische Bestimmung der Sprache. Größere Modelle können mehr Rechenzeit brauchen. Bei Sprachwechseln eignet sich die automatische Erkennung.

## Auf dem Mac

1. Öffne **Anbieter → Lokal · Open Source**. Dein bisheriges Modell bleibt aktiv. Für einen schnellen Einstieg mit wenig Speicher eignet sich **Tiny**. Mit mehr Speicher und Rechenzeit kannst du auch **Small** testen.
2. Drücke **Laden** und warte, bis die Datei geprüft ist. **Verwenden für** ordnet sie Diktaten, Notizen oder Meetings zu. Diese Wahl lässt sich auch unter **Audio & Sprache** treffen. In der Mac-Ersteinrichtung aktiviert **Laden & nutzen** das Modell nach bestandener Prüfung automatisch für das erste Diktat. Sobald **Aktiv** erscheint, kannst du weitergehen. Bei Abbruch oder Fehler bleibt die bisherige Wahl erhalten.
3. Nutze dein übliches Tastenkürzel. Eine begonnene Aufnahme behält ihr Modell. Bei einer bereits vorhandenen Datei kann vor der Zuweisung eine erneute Prüfung nötig sein.

Während des Downloads zeigt ein grauer Ring um den Pfeil unten links den Fortschritt. Die Prozentzahl steht beim Modell. Nach erfolgreicher Prüfung erscheint für vier Sekunden ein grüner Haken mit einer kurzen Meldung. Danach zeigt der Punkt wieder die aktuelle Bereitschaft an.

Mit **Abbrechen** stoppst du einen Download. Zum Entfernen eines aktiven Modells wähle zuerst für alle zugeordneten Aufgaben ein anderes Modell. Das Papierkorbsymbol löscht die Datei nach Bestätigung. Notizen und Verlauf bleiben erhalten.

### Suche und Geräteeignung

Die Eingabe filtert zunächst den lokalen Katalog. Erst **Suchen** oder die Eingabetaste sendet den Modellnamen an die [Hugging Face Hub API](https://huggingface.co/docs/hub/api). Die App zeigt bis zu zwölf öffentliche Treffer für Spracherkennung. Einen direkten Download bietet sie nur für passende, im Katalog hinterlegte mehrsprachige GGML-Dateien an. Bei anderen Formaten führt ein Link zur Modellseite. Die Suche führt keinen Modellcode aus.

Verwende nur öffentliche Modellnamen. Für die Suche brauchst du keinen Zugangsschlüssel. Erkennbare Schlüssel lehnt die App vor dem Abruf ab. Private Modelle und beliebige Downloadadressen aus den Treffern sind ausgeschlossen.

Die Hinweise beruhen auf dem physischen RAM, der Zahl der aktiven CPU-Kerne, dem freien Speicherplatz und [Richtwerten von whisper.cpp](https://github.com/ggml-org/whisper.cpp#memory-usage). Die App rechnet mit Platz für die Modelldatei und 100 MB Reserve. Ein großer geschätzter RAM-Anteil oder wenige Kerne können eine Warnung auslösen. Das ist eine Orientierung. Die Laufzeit hängt auch von Hintergrundlast, Dateivariante und Aufnahme ab.

Die vollständige Mac-App enthält den signierten Helfer `Contents/Helpers/whisper-cli`. Für die Nutzung brauchst du weder Homebrew noch CMake. Fehlt der Helfer, verwende die vollständige App. Die App startet keine andere ausführbare Datei aus deinem Suchpfad.

## In der GTK-App

Öffne [**Anbieter → Lokal & Open Source**](../linux/src/providers/local.rs) und wähle die Aufgabe. Beim Blättern oder Suchen bleibt das bisherige Sprachmodell aktiv. Wähle **Laden**, dann **Verwenden**. Mit **Aktiv · Prüfen** kontrollierst du die verwendete Datei erneut. Die Zuordnung lässt sich unter **Audio & Sprache** nach Aufgabe ändern. Die Eignungsempfehlung schätzt den Bedarf anhand von Arbeitsspeicher und CPU-Kernen. Soweit verfügbar, prüft die App den freien Speicherplatz vor dem Download.

Fehlt das zugewiesene Diktiermodell, zeigt die Übersicht **Modell fehlt**. Mit **Zum Modell** öffnest du direkt die zugehörige Karte. Sie steht auch dann vorn, wenn die Datei nicht zu den sechs Empfehlungen zählt. Du kannst die Datei dort laden oder eine andere geprüfte Datei wählen. Vor der Aufnahme prüft die App das Modell erneut.

Die [Desktop-Pakete von Spokello](INSTALLATION.md) für Linux und Windows enthalten den CPU-Helfer für x86_64. Er benötigt kein AVX. Die Modelle lädst du separat.

- **[Linux](LINUX.md)** prüft `/usr/lib/whisperless/whisper-cli`, danach `/usr/bin/whisper-cli` und `/usr/local/bin/whisper-cli`. Der Helfer und seine Pfade müssen root gehören und vor Schreibzugriffen durch Gruppe und andere Benutzer geschützt sein.
- **[Windows](WINDOWS.md)** verwendet [`whisper-cli.exe`](../crates/speech/src/local/windows.rs) direkt neben `whisperless-gtk.exe`. Bei einem fehlenden Helfer installiere das [vollständige Setup](INSTALLATION.md#windows).

## Modelle und Speicherbedarf

Der Katalog enthält 21 mehrsprachige Dateivarianten. Die sechs hervorgehobenen Modelle verwenden eine kompakte Quantisierung mit fünf Bit. Die weiteren Varianten, darunter Q8 und F16, stehen im [Modellkatalog](../crates/core/src/models.rs). Die Spalte Größe bezeichnet den Download. Die Erkennung braucht zusätzlich Arbeitsspeicher.

| Modell | ID | Datei | Größe in Byte |
| --- | --- | --- | ---: |
| Whisper Tiny | `local/tiny` | `ggml-tiny-q5_1.bin` | 32.152.673 |
| Whisper Base | `local/base` | `ggml-base-q5_1.bin` | 59.707.625 |
| Whisper Small | `local/small` | `ggml-small-q5_1.bin` | 190.085.487 |
| Whisper Medium | `local/medium` | `ggml-medium-q5_0.bin` | 539.212.467 |
| Whisper Large v3 Turbo | `local/turbo` | `ggml-large-v3-turbo-q5_0.bin` | 574.041.195 |
| Whisper Large v3 | `local/large-v3` | `ggml-large-v3-q5_0.bin` | 1.081.140.203 |

Der [Katalog im Rust-Kern](../crates/core/src/models.rs) legt die genaue Revision der [Modelle bei Hugging Face](https://huggingface.co/ggerganov/whisper.cpp) sowie Dateiname, Größe und SHA-256 fest. Hugging Face und gegebenenfalls der Auslieferungsdienst sehen die angeforderte Datei und die Verbindungsdaten. Die Anfrage enthält weder ein Diktat noch einen API-Schlüssel.

Im [Modellordner neben der Datenbank](DATEN.md#modellordner) entsteht zunächst eine Datei wie `.whisperless-ggml-tiny-q5_1.bin.part`. Erst wenn Größe und SHA-256 stimmen, erhält das Modell seinen endgültigen Namen. Solange die geprüften Dateimerkmale gleich bleiben, kann der laufende Prozess das Prüfergebnis wiederverwenden.

Bei Abbruch oder Fehler entfernt Spokello die Teildatei nach Möglichkeit. Nach einem Absturz [prüft die App](../crates/core/src/models.rs) beim Öffnen der Bibliothek und vor dem nächsten Download, ob Reste vorhanden sind. Ist der Modellordner frei, entfernt sie nur eigene Teildateien mit passendem Namen, passenden Rechten und zulässiger Größe. Symbolische Links bleiben unberührt. Ein neuer Download beginnt von vorn.

Für die Modellgewichte und die Laufzeit gelten die MIT-Lizenzen von [OpenAI Whisper](https://github.com/openai/whisper/blob/main/LICENSE) und [whisper.cpp](https://github.com/ggml-org/whisper.cpp/blob/v1.9.6/LICENSE).

## Was lokal geschieht

Bei normalen Diktaten mit einem lokalen Modell bis 512 MiB kann der [Kern](../crates/core/src/engine.rs) den Helfer bereits während des Sprechens starten. Er prüft etwa alle 250 ms einen kurzen Pegelausschnitt. Die Leitung zum Helfer bleibt bis nach Aufnahmeende und erneuter Modellprüfung leer. Bei einem Abbruch wird der Helfer beendet. Ein vor der Übergabe beendeter Prozess darf einmal neu starten. Sobald Daten übergeben werden, gibt es keine automatische Wiederholung. Für größere Modelle, Einrichtungstests, Wiederholungen und Meetingsegmente gilt der Start nach Aufnahmeende.

Bei weniger als 30 Sekunden verwendet der Helfer den kurzen Verarbeitungsweg. Ab 30 Sekunden nutzt whisper.cpp beim Erkennen interne Zeitmarken, um am letzten erkannten Abschnitt weiterzumachen. Spokello entfernt die vom Helfer vorangestellten Zeitmarken und behält den Text einschließlich gesprochener Uhrzeiten. Überschreitet eine laufende Aufnahme diese Grenze, wird ein bereits wartender Helfer vor der Tonübergabe ersetzt. Nur der letzte Helfer erhält die Aufnahme. Bei längeren Passagen kann die Erkennung dadurch mehr Zeit brauchen.

- **Audio** wird pro Diktat bis zu acht Minuten als 16-Bit-Mono-PCM mit 24 kHz aufgenommen. Der [lokale Aufruf](../crates/speech/src/local.rs) übergibt den Ton im WAV-Format über die Standardeingabe. Der Text kommt über die Standardausgabe zurück. Der Helfer benötigt dafür keine temporären Dateien. [Meetings](MEETINGS.md) werden abschnittsweise verarbeitet.
- **Sprache** kannst du auf dem Mac und in der GTK-App fest vorgeben, indem du genau ein [unterstütztes Kürzel](../crates/speech/src/local.rs) auswählst. Bei mehreren Sprachen oder leerer Auswahl erkennt Whisper die Sprache automatisch. Das gilt für Diktate, Notizen und Meetings. Die [gespeicherte Auswahl](../macOS/App/Preferences.swift) bleibt für einen späteren Wechsel zum API-Modell erhalten.
- **Text** kann durch [lokale Listen und Absätze](SPRACHE.md) gegliedert werden. Die lokale Spracherkennung arbeitet ohne Live-Übertragung und automatische Cloud-Korrektur. Für Notizen und Meetings kann ein eigenes externes Textmodell gewählt sein. Prüfe dafür die [Einstellungen pro Aufgabe](ANBIETER.md#eine-aufgabe-einrichten). Auch der getrennte Modus **KI-Prompt** führt lokal keine generative Umformulierung aus. Die Spracherkennung kann Wörter falsch verstehen. Prüfe insbesondere Zahlen, Verneinungen und Befehle vor dem Absenden.
- **Abbruch** beendet den laufenden Helfer. Nach spätestens 15 Minuten Verarbeitungszeit bricht Spokello den Prozess ab. Ein abgebrochenes oder unvollständiges Ergebnis wird verworfen.
- **Speicherung** folgt den [lokalen Datenregeln](DATEN.md). Auch ein Offline-Diktat kann im Verlauf, als Aufnahme oder als Notiz erhalten bleiben. Der Privatmodus unterbindet die automatische Ablage. Ausdrücklich gesicherte Notizen bleiben möglich.

## Mit der Linux-Kommandozeile

Für die [Kommandozeile](ARCH-LINUX.md) gelten dieselben Linux-Pfade für den Helfer wie in GTK. Bei installierten Paketen lautet der Befehl `spokello`.

```sh
spokello models
spokello models download local/small
spokello dictate --copy --model local/small
```

Mit **Strg+C** brichst du den [Download](../crates/arch-cli/src/main.rs) ab. Gib `--model local/small` bei jedem lokalen Diktat an. Ohne Modellauswahl nutzt die Kommandozeile OpenAI. `--live` und `--text-model` sind mit einem lokalen Modell ausgeschlossen. `--copy` ersetzt die Zwischenablage und benötigt [Wayland und ein geeignetes wl-copy](ARCH-PAKET.md#benötigte-pakete). Mit `spokello models remove local/small` entfernst du die Modelldatei.

## Mac-Helfer bauen und prüfen

Das [Buildskript](../scripts/build-local-whisper.sh) nutzt die Apple Command Line Tools, [CMake 4.5.1](https://github.com/Kitware/CMake/releases/tag/v4.5.1) und [whisper.cpp 1.9.6](https://github.com/ggml-org/whisper.cpp/releases/tag/v1.9.6). Der erste Build lädt die Archive nach `target/local-whisper`. Für spätere Builds kann das Skript sie nach erneuter SHA-256-Prüfung offline verwenden. CMake verbleibt im Buildordner.

Die Laufzeit wird für Apple Silicon ab macOS 14 mit eingebettetem ggml und Metal-Code gebaut. Das Skript prüft Architektur, dynamische Bibliotheken, lokale Buildpfade, Version und Signatur. Es legt die Lizenztexte in `Contents/Resources/WhisperNotices.txt` ab. Modelldateien gehören nicht zum App-Paket.

Für den vollständigen [Mac-Build](BUILD.md) führe im Projektordner folgenden Befehl aus.

```sh
./scripts/package.sh release
```

Öffne anschließend **Anbieter** und weise einer Aufgabe ein geladenes Modell zu. Kontrolliere unter **Audio & Sprache** den Mikrofonpegel und die Zuordnung. Du kannst jetzt auch ohne Netz in ein leeres Textfeld diktieren. Modell-Downloads und die separat aktivierte [Updatesuche](UPDATES.md) brauchen eine Verbindung.
