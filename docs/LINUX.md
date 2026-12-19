# Whisperless für Linux

**[Linux-ZIP mit GTK herunterladen · Alpha 8](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.8/Whisperless-0.1.0-alpha.8-Linux.zip)** · Für ein Fenster mit Diktat, Notizen, Verlauf und Meetings sowie den Hintergrunddienst wähle das Desktop-Paket `whisperless`. Die Kommandozeile `whisperless-cli` ist darin enthalten. Das gleichnamige separate CLI-Paket brauchst du nur für den Terminalbetrieb. Die Paketverwaltung behandelt die beiden Varianten als Alternativen.

Für **Arch Linux und Omarchy** mit OpenSSL 4 gilt die [Anleitung für Pacman und Hyprland](ARCH-PAKET.md), einschließlich des direkten Starts in Hyprland. Die folgenden DEB- und RPM-Pakete verwenden OpenSSL 3.

## Desktop auf Debian oder Fedora installieren

Die Pakete sind für **x86_64** mit GTK ab 4.12 und GTK4 Layer Shell ab 1.0 gebaut. Der hier geprüfte Build braucht glibc ab 2.39. Prüfe die Architektur mit `uname -m` und die Version mit `getconf GNU_LIBC_VERSION`. Die Pakete enthalten keine Kopien der Systembibliotheken.

| Paketformat und Ziel | Benötigte Systempakete, Auszug |
| --- | --- |
| DEB für Debian 13 (Trixie, amd64) | [libgtk-4-1](https://packages.debian.org/trixie/libgtk-4-1), [libgtk4-layer-shell0](https://packages.debian.org/trixie/libgtk4-layer-shell0), [libssl3t64](https://packages.debian.org/trixie/libssl3t64), [pipewire-bin](https://packages.debian.org/trixie/amd64/pipewire-bin/filelist), [systemd](https://packages.debian.org/trixie/amd64/systemd/filelist) |
| RPM für Fedora 44 (x86_64) | [gtk4](https://packages.fedoraproject.org/pkgs/gtk4/gtk4/fedora-44.html), [gtk4-layer-shell](https://packages.fedoraproject.org/pkgs/gtk4-layer-shell/gtk4-layer-shell/fedora-44.html), [openssl-libs](https://packages.fedoraproject.org/pkgs/openssl/openssl-libs/fedora-44.html), [pipewire-utils](https://packages.fedoraproject.org/pkgs/pipewire/pipewire-utils/fedora-44.html), [systemd](https://packages.fedoraproject.org/pkgs/systemd/systemd/fedora-44.html) |

Die lokalen Pakete sind unsigniert. Vergleiche die SHA-256-Summe mit einem unabhängig erhaltenen, vertrauenswürdigen Wert. Die mitgelieferte Prüfsumme allein bestätigt die Herkunft nicht. Behalte die Signaturregeln deines Systems bei. Prüfe die Dateiliste vor der Installation. Sie muss unter anderem `/usr/bin/whisperless-gtk` und `/usr/lib/systemd/user/whisperless.service` enthalten. Ältere CLI-Pakete trugen ebenfalls den Namen `whisperless`.

Auf Debian im Verzeichnis der geprüften Datei ausführen.

```sh
sha256sum 'whisperless_0.1.0-alpha.8-1_amd64.deb'
dpkg-deb --contents 'whisperless_0.1.0-alpha.8-1_amd64.deb'
sudo apt install './whisperless_0.1.0-alpha.8-1_amd64.deb'
```

Das RPM für Fedora 44 hat keine eigene OpenPGP-Paketsignatur. Systeme mit [verpflichtender RPM-Signaturprüfung](https://rpm.org/docs/6.0.x/man/rpm-config.5) können es ablehnen. Belasse deine Sicherheitsrichtlinie unverändert und verwende in diesem Fall ein über eine vertrauenswürdige Paketquelle signiertes Paket, sobald es verfügbar ist. Für Fedora 44 mit der üblichen Digest-Prüfung gelten folgende Befehle.

```sh
sha256sum 'whisperless-0.1.0-alpha.8-1.x86_64.rpm'
rpm -qpl 'whisperless-0.1.0-alpha.8-1.x86_64.rpm'
sudo dnf install './whisperless-0.1.0-alpha.8-1.x86_64.rpm'
```

Öffne **Whisperless** im App-Menü oder starte `/usr/bin/whisperless` als normaler Benutzer. Schließe die Einrichtung ab und teste unter **Audio & Sprache** das Mikrofon. Für die Aufnahme brauchst du eine entsperrte grafische Sitzung mit Benutzer-D-Bus, logind und laufendem PipeWire samt Sitzungsmanager. Für lokale Erkennung brauchst du zusätzlich [whisper-cli und ein Modell](#lokal-und-ohne-api-schlüssel-diktieren). Ein Cloud-Anbieter kann Kosten verursachen und benötigt einen entsperrbaren Secret Service. Prüfe unter **Datenschutz**, wie lange Verlauf und Audio gespeichert werden sollen.

## Ohne offenes Fenster arbeiten

Unter **Allgemein → Im Hintergrund aktiv** kannst du festlegen, dass die Kürzel nach dem Schließen des Fensters verfügbar bleiben. Beende oder verwerfe ein laufendes Meeting zuerst. Das App-Menü oder `whisperless-gtk` zeigt dieselbe Instanz wieder an. `whisperless-gtk --background` startet sie direkt ohne Hauptfenster. Aufnahmen starten erst auf Anforderung. **Whisperless beenden**, Strg+Q oder `whisperless-gtk --quit` beendet auch den Hintergrundbetrieb. Mit `whisperless-gtk --cancel` brichst du eine Desktop-Aufnahme ab.

Der Dienst gehört zur grafischen Benutzersitzung. Die Installation aktiviert keinen Autostart. Wähle bei Bedarf **einen** der folgenden Wege.

- **In der App** unter **Allgemein → Bei Anmeldung starten** einschalten. Auf Desktops mit [XDG-Autostart](https://specifications.freedesktop.org/autostart/latest/) verwaltet die App dafür `app.whisperless.Background.desktop` im persönlichen Autostartordner. Der Schalter steuert ausschließlich diesen Eintrag.
- **Mit systemd** zuerst über `systemctl --user is-active graphical-session.target` prüfen, ob deine Sitzung das Ziel aktiviert. Der Benutzermanager muss die Anzeige der Sitzung kennen. Eine manuell gestartete Instanz vollständig beenden, dann ohne `sudo` ausführen.

```sh
systemctl --user daemon-reload
systemctl --user enable --now whisperless.service
systemctl --user is-active whisperless.service
```

Für einen einmaligen Start genügt nach dem Neuladen `systemctl --user start whisperless.service`. Die Unit übernimmt keinen bereits manuell gestarteten Prozess. Deshalb kann die App auch bei inaktiver Unit laufen. Bei Problemen prüfe `systemctl --user status whisperless.service`. Schalte den Autostart über den gewählten Weg wieder ab, bei systemd mit `systemctl --user disable --now whisperless.service`.

Unter Hyprland benötigt Whisperless `hyprctl` und die aktuelle Sitzungskennung. Andere Desktops benötigen für globale Kürzel ein Backend mit dem [GlobalShortcuts-Portal](https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.GlobalShortcuts.html). Falls der Desktop keine Kürzel bestätigt, kannst du direkt im Fenster diktieren. Die [Layer-Shell-Bibliothek](https://github.com/wmww/gtk4-layer-shell) wird zum Start benötigt. Die schwebende Aufnahmeanzeige erscheint nur bei Unterstützung des Wayland-Protokolls. Direktes Einfügen erfordert ein über AT-SPI eindeutig zugeordnetes, bearbeitbares Textfeld. Prüfe bei Unsicherheit zuerst das Zielfeld und kopiere bei Bedarf aus der Übersicht.

**[GitHub-Updates](UPDATES.md)** sind ab dieser Ausgabe verfügbar. Zur Deinstallation verwende den Paketmanager deiner Distribution.

## Nur die Kommandozeile verwenden

Die separaten Pakete heißen `whisperless-cli`. Für DEB und RPM gibt es x86_64 und ARM64, für Pacman x86_64. Sie installieren `/usr/bin/whisperless-cli` und Hinweise unter `/usr/share/doc/whisperless-cli/`. Die folgenden Beispiele funktionieren auch mit der CLI des Desktop-Pakets. Ein Archiv `Whisperless-…-Linux-x86_64.tar.gz` bzw. `…-Linux-aarch64.tar.gz` kannst du nach dem Prüfsummenvergleich als normaler Benutzer entpacken. Verwende darin `./bin/whisperless` anstelle von `whisperless-cli`.

Die portablen CLI-Builds setzen glibc ab 2.31 und OpenSSL 3 voraus. Die Systembibliotheken können eine neuere glibc benötigen. So setzt [Debians libssl3 für Bookworm](https://packages.debian.org/bookworm/libssl3) glibc ab 2.34 voraus. Das Arch-Archiv verwendet glibc ab 2.39 und OpenSSL 4. Für musl-Systeme wie Alpine gibt es keinen vorgebauten Client.

### Vor dem ersten Diktat

1. Öffne ein Terminal auf deinem entsperrten Desktop. Die Aufnahme braucht eine aktive Sitzung mit logind, `/usr/bin/loginctl`, ein privates `XDG_RUNTIME_DIR`, PipeWire mit Sitzungsmanager und `/usr/bin/pw-record`. Unter Hyprland wird auch `/usr/bin/hyprctl` benötigt.
2. Prüfe mit `whisperless-cli --help` die verfügbaren Befehle. Sprich bei `whisperless-cli mic test` fünf Sekunden lang. Der Pegeltest bleibt lokal. Für ein bestimmtes Mikrofon verwende jeweils `--input NODE` mit dem PipeWire-Namen oder der Seriennummer der Quelle.
3. Wähle für jedes Diktat genau ein Ziel. `--note` legt den Text dauerhaft in deiner lokalen Bibliothek ab. `--copy` ersetzt die Zwischenablage und benötigt Wayland sowie `/usr/bin/wl-copy` mit der [Option --sensitive](https://github.com/bugaevc/wl-clipboard/releases/tag/v2.3.0). Fehlt diese Option, nutze bei gewünschter Speicherung `--note`. Andere Apps können kopierte Inhalte aufbewahren.

Unter Debian liefert [pipewire-bin](https://packages.debian.org/trixie/amd64/pipewire-bin/filelist) das Aufnahmeprogramm. Whisperless prüft die verfügbaren Optionen vor dem Start. Das [wl-clipboard 2.2.1 von Debian 13](https://packages.debian.org/trixie/wl-clipboard) bietet noch kein `--sensitive`. Deshalb nutzt das Beispiel unten eine Notiz. Für Desktopmeldungen benötigst du `/usr/bin/notify-send` und einen laufenden Benachrichtigungsdienst.

### Lokal und ohne API-Schlüssel diktieren

Installiere den Helfer [whisper-cli aus whisper.cpp](https://github.com/ggml-org/whisper.cpp/releases/tag/v1.9.6) aus einer vertrauenswürdigen Quelle. Er muss als ausführbare Datei unter `/usr/bin/whisper-cli` oder `/usr/local/bin/whisper-cli` liegen. Whisperless prüft die Pfade in dieser Reihenfolge. Der Helfer und die Modelle sind separat erhältlich.

```sh
whisperless-cli models
whisperless-cli models download local/tiny
whisperless-cli dictate --model local/tiny --languages de --note
whisperless-cli notes
```

`models` zeigt die Verfügbarkeit des Helfers und der Modelle. Der erste Download lädt rund 32 MB von [Hugging Face](https://huggingface.co/ggerganov/whisper.cpp). Die Dateigröße und die SHA-256-Prüfsumme werden geprüft. Mit Strg+C kannst du das Laden abbrechen. Zusätzlich stehen `local/base`, `local/small`, `local/medium` und `local/turbo` zur Wahl. Mit `whisperless-cli models remove local/tiny` entfernst du nur diese Modelldatei.

**Gib bei jedem lokalen Diktat wieder `--model local/tiny` oder dein anderes lokales Modell an.** Ohne Modellangabe gilt OpenAI. Nach dem Download kann die lokale Erkennung offline arbeiten. Die Optionen `--live` und `--text-model` sind dabei ausgeschlossen. Bei einem Fehler bleibt Whisperless lokal.

Warte auf **Aufnahme läuft.** Sprich einen kurzen Satz und bestätige mit Enter auf leerer Zeile. Strg+C bricht ab. Bei `dictate` bleiben Ein- und Ausgabe am aktiven Terminal. Vor dem Sperren oder Zuklappen die Aufnahme beenden.

### Cloud als eigene Wahl

Cloud-Diktate übertragen Ton und können Kosten verursachen. Für den Zugang brauchst du Systemzertifikate, einen entsperrbaren Secret Service und `/usr/bin/secret-tool` aus [libsecret-tools unter Debian](https://packages.debian.org/trixie/amd64/libsecret-tools/filelist) bzw. `libsecret` unter Arch. Gib den Schlüssel nur in die verdeckte Eingabe ein.

```sh
whisperless-cli key set deepgram/nova-3
whisperless-cli dictate --model deepgram/nova-3 --note
```

`whisperless-cli --help` zeigt die Modell-IDs. Ein Anbieter hat einen gemeinsamen Schlüssel für seine Modelle. Bei ElevenLabs bestätigt der Abruf der Modellliste lediglich, dass diese erreichbar ist. Erst ein kostenpflichtiges Diktat prüft den Schlüssel für Scribe.

Der Standardmodus gliedert den Text. Bei OpenAI ist standardmäßig auch die Textbearbeitung aktiv. Bei anderen Cloud-Anbietern bleibt die Gliederung lokal, bis du ausdrücklich mit `--text-model` zusätzlich das Transkript an OpenAI sendest. Für den erkannten Wortlaut nutze `dictate raw`. Prüfe vor der Weitergabe Zahlen, Namen und Verneinungen.

### Daten und Entfernen

`--private` schaltet die Statistik für dieses Diktat ab. Eine ausdrücklich gewählte Notiz bleibt gespeichert. Die CLI führt keinen automatischen Textverlauf. Die SQLite-Datei mit Notizen und Statistik liegt mit den Modellen unter `$XDG_DATA_HOME/whisperless/` oder `~/.local/share/whisperless/`. Die Dateirechte schützen den Zugriff. Die Datenbank ist nicht zusätzlich verschlüsselt.

Beende ein laufendes Diktat mit `whisperless-cli cancel`. Entferne bei Bedarf Modelle und gespeicherte Schlüssel vor der Deinstallation, etwa mit `whisperless-cli key remove --model deepgram/nova-3`. Das löscht den lokalen Eintrag für alle Modelle des Anbieters. Einen Schlüssel bei Bedarf auch beim Anbieter widerrufen. Entferne das Paket über dieselbe Paketverwaltung oder bei der portablen Version nur den entpackten Ordner. Die eigenen Daten bleiben separat erhalten.

## Desktop-Pakete selbst bauen

Im vertrauenswürdigen Checkout als normaler Benutzer auf einem x86_64-Linux mit OpenSSL 3 bauen. Du brauchst Python ab 3.9, [Rust und Cargo gemäß Projekt](../rust-toolchain.toml), einen C-Compiler, pkg-config, binutils mit `objdump`, [nFPM 2.48.0](https://github.com/goreleaser/nfpm/releases/tag/v2.48.0) sowie `bsdtar` im Suchpfad.

- Debian 13 benötigt [libgtk-4-dev](https://packages.debian.org/trixie/libgtk-4-dev), [libgtk4-layer-shell-dev](https://packages.debian.org/trixie/libgtk4-layer-shell-dev), `libssl-dev` und [libarchive-tools](https://packages.debian.org/trixie/libarchive-tools).
- Fedora 44 benötigt [gtk4-devel](https://packages.fedoraproject.org/pkgs/gtk4/gtk4-devel/fedora-44.html), [gtk4-layer-shell-devel](https://packages.fedoraproject.org/pkgs/gtk4-layer-shell/gtk4-layer-shell-devel/fedora-44.html), [openssl-devel](https://packages.fedoraproject.org/pkgs/openssl/openssl-devel/fedora-44.html) und [bsdtar](https://packages.fedoraproject.org/pkgs/libarchive/bsdtar/fedora-44.html).

```sh
./scripts/package-desktop-linux.py
```

Der [Paketierer](../scripts/package-desktop-linux.py) baut GTK und CLI aus den gesperrten Cargo-Abhängigkeiten. Cargo kann im ersten Lauf fehlende Archive laden. Bei vollständigem Cache ist `CARGO_NET_OFFLINE=true` möglich. Alternativ akzeptiert das Skript zwei vorgebaute Programme mit `--gtk PFAD --cli PFAD`. Lizenzhinweise werden für beide Programme ermittelt. `--notices DATEI` übernimmt bereits geprüfte Hinweise aus demselben Build.

Das Skript schreibt beide Formate und SHA-256-Dateien nach `target/linux-desktop/`. Für einen neuen Arbeitsstand einen freien Ordner mit `--out VERZEICHNIS` wählen. `SOURCE_DATE_EPOCH` setzt die Paketzeit, sonst gilt der letzte Git-Zeitstempel. Die minimale glibc-Version folgt aus den tatsächlich importierten Symbolen. Ein nativer Build auf einem neueren System kann neuere Bibliotheken benötigen. Prüfe das Paket auf der vorgesehenen Distribution. [package-linux.py](../scripts/package-linux.py) erzeugt getrennt die CLI-Archive und CLI-Pakete.

## Prüfstand

Für den lokalen Cross-Build auf einem Mac wurden ELF-Architektur, OpenSSL- und glibc-Anforderungen, die direkten Symbolimporte gegen Debian-13-Bibliotheken sowie Dateiinhalte und Rechte in DEB und RPM geprüft. Für Fedora wurden die Paketnamen und Abhängigkeiten mit den Paketlisten abgeglichen. Installation, grafische Anmeldung, Dienststart, Mikrofon, Tastenkürzel und Diktat auf Debian und Fedora sind noch am Zielsystem zu prüfen.
