# Whisperless für Linux

**Vorabversion 0.1.0-alpha.6 für das Terminal.** Du kannst direkt am Rechner oder mit einem Cloud-Dienst diktieren. Die Ausgabe geht in eine eigene Notiz oder in die Wayland-Zwischenablage. Du fügst den Text selbst ein. Die Linux-Version hat keine grafische Oberfläche.

## Das passende Paket

Prüfe mit `uname -m` die Architektur und mit `getconf GNU_LIBC_VERSION` die glibc-Version. Wähle **einen** Installationsweg. Vergleiche vor dem Entpacken oder Installieren den Wert von `sha256sum DATEI` mit einer separat erhaltenen vertrauenswürdigen Prüfsumme. Die Pakete sind privat und unsigniert.

| System | Paket | Verwendung |
| --- | --- | --- |
| GNU/Linux x86_64 oder aarch64 mit OpenSSL 3 | `Whisperless-…-Linux-x86_64.tar.gz` bzw. `…-Linux-aarch64.tar.gz` | Als normaler Benutzer entpacken. Im entpackten Ordner `./bin/whisperless --version` starten. |
| Debian oder Ubuntu mit OpenSSL 3 | `.deb` für amd64 oder arm64 | Über die lokale Paketverwaltung installieren, etwa mit `sudo apt install ./DATEI.deb`. |
| RPM-System mit OpenSSL 3 | `.rpm` für x86_64 oder aarch64 | Über die lokale Paketverwaltung installieren, etwa mit `sudo dnf install ./DATEI.rpm`. |
| Arch Linux oder Omarchy mit OpenSSL 4 | `.pkg.tar.zst` für x86_64 | Systemweit über `sudo pacman -U ./DATEI.pkg.tar.zst`. Für die Installation im Benutzerkonto gibt es das separate Arch-Archiv. |

Ersetze DATEI durch den tatsächlichen Namen. Die Paketverwaltung installiert `/usr/bin/whisperless` und die Hinweise unter `/usr/share/doc/whisperless/`. Falls deine Paketverwaltung eine Signatur verlangt, verwende das geprüfte Archiv und lasse die Signaturregeln unverändert. Für das Archiv ersetze unten `whisperless` jeweils durch `./bin/whisperless`.

Die beiden portablen Builds sind für glibc ab 2.31 sowie `libssl.so.3` und `libcrypto.so.3` ausgelegt. Die Systembibliotheken deiner Distribution können eine neuere glibc erfordern. So setzt [Debians libssl3 für Bookworm](https://packages.debian.org/bookworm/libssl3) glibc ab 2.34 voraus. Der separate Arch-Build setzt glibc ab 2.39 und OpenSSL 4 voraus. Die Pakete enthalten keine dieser Systembibliotheken. Verwende passende Pakete deiner Distribution. Für musl-Systeme wie Alpine gibt es keinen vorgebauten Client.

## Vor dem ersten Diktat

1. Öffne ein Terminal auf deinem entsperrten Desktop. Die Aufnahme braucht eine aktive Sitzung mit logind, `/usr/bin/loginctl`, ein privates `XDG_RUNTIME_DIR`, PipeWire mit Sitzungsmanager und `/usr/bin/pw-record`. Unter Hyprland wird auch `/usr/bin/hyprctl` benötigt.
2. Prüfe mit `whisperless --help` die verfügbaren Befehle. Sprich bei `whisperless mic test` fünf Sekunden lang. Der Pegeltest bleibt lokal. Für ein bestimmtes Mikrofon verwende jeweils `--input NODE` mit dem PipeWire-Namen oder der Seriennummer der Quelle.
3. Wähle für jedes Diktat genau ein Ziel. `--note` legt den Text dauerhaft in deiner lokalen Bibliothek ab. `--copy` ersetzt die Zwischenablage und benötigt Wayland sowie `/usr/bin/wl-copy` mit der [Option --sensitive](https://github.com/bugaevc/wl-clipboard/releases/tag/v2.3.0). Fehlt diese Option, nutze bei gewünschter Speicherung `--note`. Andere Apps können kopierte Inhalte aufbewahren.

Unter Debian liefert [pipewire-bin](https://packages.debian.org/bookworm/amd64/pipewire-bin/filelist) das Aufnahmeprogramm. Whisperless prüft die verfügbaren Optionen vor dem Start. Das [wl-clipboard 2.1 von Debian 12](https://packages.debian.org/bookworm/wl-clipboard) bietet noch kein `--sensitive`. Deshalb nutzt das Beispiel unten eine Notiz. Für Desktopmeldungen benötigst du `/usr/bin/notify-send` und einen laufenden Benachrichtigungsdienst.

## Lokal und ohne API-Schlüssel diktieren

Installiere den Helfer [whisper-cli aus whisper.cpp](https://github.com/ggml-org/whisper.cpp/releases/tag/v1.9.6) aus einer vertrauenswürdigen Quelle. Er muss als ausführbare Datei unter `/usr/bin/whisper-cli` oder `/usr/local/bin/whisper-cli` liegen. Whisperless prüft die Pfade in dieser Reihenfolge. Der Helfer und die Modelle sind separat erhältlich.

```sh
whisperless models
whisperless models download local/tiny
whisperless dictate --model local/tiny --languages de --note
whisperless notes
```

`models` zeigt die Verfügbarkeit des Helfers und der Modelle. Der erste Download lädt rund 32 MB von [Hugging Face](https://huggingface.co/ggerganov/whisper.cpp). Die Dateigröße und die SHA-256-Prüfsumme werden geprüft. Mit Strg+C kannst du das Laden abbrechen. Zusätzlich stehen `local/base`, `local/small`, `local/medium` und `local/turbo` zur Wahl. Mit `whisperless models remove local/tiny` entfernst du nur diese Modelldatei.

**Gib bei jedem lokalen Diktat wieder `--model local/tiny` oder dein anderes lokales Modell an.** Ohne Modellangabe gilt OpenAI. Nach dem Download kann die lokale Erkennung offline arbeiten. Die Optionen `--live` und `--text-model` sind dabei ausgeschlossen. Bei einem Fehler bleibt Whisperless lokal.

Warte auf **Aufnahme läuft.** Sprich einen kurzen Satz und bestätige mit Enter auf leerer Zeile. Strg+C bricht ab. Bei `dictate` bleiben Ein- und Ausgabe am aktiven Terminal. Vor dem Sperren oder Zuklappen die Aufnahme beenden.

## Cloud als eigene Wahl

Cloud-Diktate übertragen Ton und können Kosten verursachen. Für den Zugang brauchst du Systemzertifikate, einen entsperrbaren Secret Service und `/usr/bin/secret-tool` aus [libsecret-tools unter Debian](https://packages.debian.org/bookworm/amd64/libsecret-tools/filelist) bzw. `libsecret` unter Arch. Gib den Schlüssel nur in die verdeckte Eingabe ein.

```sh
whisperless key set deepgram/nova-3
whisperless dictate --model deepgram/nova-3 --copy
```

`whisperless --help` zeigt die Modell-IDs. Ein Anbieter hat einen gemeinsamen Schlüssel für seine Modelle. Bei ElevenLabs bestätigt der Abruf der Modellliste lediglich, dass diese erreichbar ist. Erst ein kostenpflichtiges Diktat prüft den Schlüssel für Scribe.

Der Standardmodus gliedert den Text. Bei OpenAI ist standardmäßig auch die Textbearbeitung aktiv. Bei anderen Cloud-Anbietern bleibt die Gliederung lokal, bis du ausdrücklich mit `--text-model` zusätzlich das Transkript an OpenAI sendest. Für den erkannten Wortlaut nutze `dictate raw`. Prüfe vor der Weitergabe Zahlen, Namen und Verneinungen.

## Daten und Entfernen

`--private` schaltet die Statistik für dieses Diktat ab. Eine ausdrücklich gewählte Notiz bleibt gespeichert. Die CLI führt keinen automatischen Textverlauf. Die SQLite-Datei mit Notizen und Statistik liegt mit den Modellen unter `$XDG_DATA_HOME/whisperless/` oder `~/.local/share/whisperless/`. Die Dateirechte schützen den Zugriff. Die Datenbank ist nicht zusätzlich verschlüsselt.

Beende ein laufendes Diktat mit `whisperless cancel`. Entferne bei Bedarf Modelle und gespeicherte Schlüssel vor der Deinstallation, etwa mit `whisperless key remove --model deepgram/nova-3`. Das löscht den lokalen Eintrag für alle Modelle des Anbieters. Einen Schlüssel bei Bedarf auch beim Anbieter widerrufen. Entferne das Paket über dieselbe Paketverwaltung oder bei der portablen Version nur den entpackten Ordner. Die eigenen Daten bleiben separat erhalten.

## Prüfstand

Die Programme wurden auf einem Mac für Linux gebaut. Architektur, dynamische Bibliotheken und Paketinhalt lassen sich dabei prüfen. Installation, Start und Diktat auf einem Linux-Rechner stehen noch aus. Prüfe vor der Nutzung auch Mikrofon, Sitzungsverriegelung, Abbruch, Zwischenablage und gegebenenfalls den Schlüsselbund am Zielgerät.
