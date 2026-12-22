[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/LINUX.md)

# Spokello für Linux

**[Linux-ZIP für 0.1.2 herunterladen](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2-Linux.zip)** · [Prüfsummen](https://github.com/richard-skn/spokello/releases/download/v0.1.2/SHA256SUMS)

Du kannst die Dateien ohne GitHub-Anmeldung herunterladen. Das Desktop-Paket für 0.1.2 enthält die GTK-App für Diktate, Notizen, Verlauf und Meetings, den Hintergrunddienst und den Befehl `whisperless-cli`. Das separate CLI-Paket ist für den reinen Terminalbetrieb gedacht. Die Paketverwaltung lässt nur eine der beiden Varianten zu.

Für **Arch Linux und Omarchy** mit OpenSSL 4 gilt die [Anleitung für Pacman und Hyprland](ARCH-PAKET.md), einschließlich des direkten Starts in Hyprland. Die folgenden DEB- und RPM-Pakete verwenden OpenSSL 3.

## Paketname ab 0.1.2

Die Paketverwaltung zeigt für die Desktop-App jetzt **`spokello 0.1.2-1`** an. Die letzte `1` ist die Paketrevision. Bis einschließlich 0.1.1 hieß das Paket `whisperless`. Das separate Terminalpaket heißt `spokello-cli`.

**Einmaliger Wechsel** · Sichere offene Arbeiten und beende Spokello. Prüfe das neue Desktop-Paket aus dem Release und installiere es einmal direkt mit `sudo apt install ./DATEI.deb`, `sudo dnf install ./DATEI.rpm` oder `sudo pacman -U ./DATEI.pkg.tar.zst`. Ersetze den Platzhalter durch den tatsächlichen Dateinamen mit dem Anfang `spokello-desktop`. Kontrolliere, dass die Paketverwaltung nur den bisherigen Vorgänger ersetzt. Deinstalliere ihn nicht vorab. Die alte App akzeptiert ausschließlich den bisherigen Paketnamen. Anschließend funktioniert der integrierte Updater wieder.

Prüfe die Installation mit `dpkg-query -W spokello`, `rpm -q spokello` oder `pacman -Q spokello`. Unter „Ersetzt“, „Konflikte“ oder „Stellt bereit“ kann [auf Debian](https://www.debian.org/doc/debian-policy/ch-relationships.html#replacing-whole-packages-forcing-their-removal) und [auf Arch](https://man.archlinux.org/man/PKGBUILD.5.en) weiter `whisperless` stehen. Starte die App mit `/usr/bin/spokello`. Bestehende Befehle, Dienst, Daten und Schlüssel bleiben erhalten.

## Desktop auf Debian oder Fedora installieren

Die Pakete sind für **x86_64** mit GTK ab 4.12 und GTK4 Layer Shell ab 1.0 gebaut. 0.1.2 benötigt glibc ab 2.39. Prüfe die Architektur mit `uname -m` und die Version mit `getconf GNU_LIBC_VERSION`. Die Pakete enthalten keine Kopien der Systembibliotheken.

| Paketformat und Ziel | Benötigte Systempakete, Auszug |
| --- | --- |
| [DEB für Debian 13 (Trixie, amd64)](https://github.com/richard-skn/spokello/releases/download/v0.1.2/spokello-desktop_0.1.2-1_amd64.deb) | [libgtk-4-1](https://packages.debian.org/trixie/libgtk-4-1), [libgtk4-layer-shell0](https://packages.debian.org/trixie/libgtk4-layer-shell0), [libssl3t64](https://packages.debian.org/trixie/libssl3t64), [pipewire-bin](https://packages.debian.org/trixie/amd64/pipewire-bin/filelist), [systemd](https://packages.debian.org/trixie/amd64/systemd/filelist) |
| [RPM für Fedora 44 (x86_64)](https://github.com/richard-skn/spokello/releases/download/v0.1.2/spokello-desktop-0.1.2-1.x86_64.rpm) | [gtk4](https://packages.fedoraproject.org/pkgs/gtk4/gtk4/fedora-44.html), [gtk4-layer-shell](https://packages.fedoraproject.org/pkgs/gtk4-layer-shell/gtk4-layer-shell/fedora-44.html), [openssl-libs](https://packages.fedoraproject.org/pkgs/openssl/openssl-libs/fedora-44.html), [pipewire-utils](https://packages.fedoraproject.org/pkgs/pipewire/pipewire-utils/fedora-44.html), [systemd](https://packages.fedoraproject.org/pkgs/systemd/systemd/fedora-44.html) |

Vergleiche vor dem Öffnen die SHA-256-Summe deines Downloads mit einem unabhängig erhaltenen, vertrauenswürdigen Wert. Die mitgelieferte Prüfsumme allein belegt die Herkunft nicht. Die lokalen Pakete haben keine Distributionssignatur. Behalte die Signaturregeln deines Systems bei.

### Automatische Auswahl im Linux-ZIP

Entpacke das gesamte ZIP in einen neuen Ordner und öffne darin ein Terminal. Lass `install.sh` und die drei Pakete nebeneinander liegen. Starte das Skript als normaler Benutzer.

```sh
bash install.sh
```

Das Skript wählt ein Paket für dein System aus, überprüft die Datei und ruft die Paketverwaltung über `sudo` auf. Prüfe die vorgeschlagenen Änderungen, bevor du sie bestätigst. Für fehlende Abhängigkeiten kann eine Internetverbindung nötig sein. Weiter mit [Einrichtung und erstem Diktat](#einrichtung-und-erstes-diktat).

### Ein Paket von Hand installieren

Führe für deine Distribution die ersten beiden Zeilen im Downloadordner aus. Vergleiche die Prüfsumme und kontrolliere die Dateiliste, bevor du mit der dritten Zeile installierst. Achte auf `/usr/bin/whisperless-gtk` und `/usr/lib/systemd/user/whisperless.service`. Ältere CLI-Pakete trugen ebenfalls den Namen `whisperless`.

**Debian 13**

```sh
sha256sum 'spokello-desktop_0.1.2-1_amd64.deb'
dpkg-deb --contents 'spokello-desktop_0.1.2-1_amd64.deb'
sudo apt install './spokello-desktop_0.1.2-1_amd64.deb'
```

**Fedora 44**

Das RPM hat keine eigene OpenPGP-Paketsignatur. Systeme mit [verpflichtender RPM-Signaturprüfung](https://rpm.org/docs/6.0.x/man/rpm-config.5) können die Installation ablehnen. Warte dann auf ein signiertes Paket aus einer vertrauenswürdigen Quelle. Die folgenden Befehle gelten für Systeme, auf denen eine gültige Prüfsumme genügt.

```sh
sha256sum 'spokello-desktop-0.1.2-1.x86_64.rpm'
rpm -qpl 'spokello-desktop-0.1.2-1.x86_64.rpm'
sudo dnf install './spokello-desktop-0.1.2-1.x86_64.rpm'
```

## Einrichtung und erstes Diktat

1. Öffne **Spokello** im App-Menü oder starte `/usr/bin/whisperless` als normaler Benutzer. Falls nur eine alte CLI erscheint, kontrolliere mit `command -v whisperless` den Suchpfad und öffne die App direkt mit `/usr/bin/whisperless-gtk`.
2. Wähle unter **Audio & Sprache** das Mikrofon und prüfe den Pegel. Die Aufnahme benötigt eine entsperrte grafische Sitzung mit Benutzer-D-Bus, logind und laufendem PipeWire samt Sitzungsmanager. Bei WirePlumber zeigt `wpctl status` die Eingänge. Wähle ein Mikrofon und vermeide Monitorquellen des Systemtons.
3. Für die [lokale Erkennung](LOKAL.md#in-der-gtk-app) wähle unter **Anbieter → Lokal & Open Source** die Aufgabe, zum Beispiel **Diktate**. Klicke beim gewünschten Modell auf **Laden**, dann auf **Verwenden**. Der CPU-Helfer ist im Desktop-Paket enthalten. Ein Cloud-Anbieter erhält die Aufnahme, kann Kosten verursachen und benötigt einen entsperrbaren Secret Service.
4. Diktiere einen kurzen Satz im Fenster. Wähle unter **Tastenkürzel** eine freie Kombination und probiere sie in einem leeren Feld aus. Lege unter **Datenschutz** fest, wie lange die App Verlauf und Audio aufbewahren soll. [Diktat kopieren, Live-Fehler behandeln und einen Bericht prüfen](UEBERGABE.md)

## Sprache, Erscheinungsbild und Notizen

Die GTK-App bietet die [Sprachauswahl](OBERFLAECHE.md#sprache-der-app) unter **Allgemein → App-Sprache** an. Vor einer [Rückkehr zu Alpha 9](DATEN.md#sprache-und-rückkehr-zu-alpha-9) wähle ausdrücklich Deutsch.

Unter **Allgemein → Erscheinungsbild → System** übernimmt die App Wechsel zwischen Hell und Dunkel, sobald GTK sie meldet. Ab GTK 4.20 hat das vom Desktop gemeldete Farbschema Vorrang. Auf älteren Systemen nutzt die App den GTK-Themennamen und die GTK-Dunkeleinstellung. Eine feste Auswahl von **Hell** oder **Dunkel** bleibt bestehen.

**Kopieren** im Notizmenü übernimmt den vollständigen Text mit Einrückungen und Zeilenumbrüchen. Bei offenem Entwurf gilt der aktuelle Text. Ist er leer oder besteht er nur aus Leerraum, übernimmt die App den Titel.

## Ohne offenes Fenster arbeiten

Schalte **Allgemein → Im Hintergrund aktiv** ein, damit die Kürzel nach dem Schließen des Fensters verfügbar bleiben. Sichere oder verwirf ein laufendes Meeting zuerst. Über das App-Menü oder `whisperless-gtk` kehrst du zur selben Instanz zurück.

- `whisperless-gtk --background` startet die App ohne Hauptfenster. Eine Aufnahme beginnt erst auf deine Anforderung.
- `whisperless-gtk --cancel` bricht die laufende Desktop-Aufnahme ab.
- Mit **Spokello beenden**, Strg+Q oder `whisperless-gtk --quit` beendest du auch den Hintergrundbetrieb.

Der Dienst gehört zur grafischen Benutzersitzung. Die Installation aktiviert keinen Autostart. Wähle bei Bedarf **einen** der folgenden Wege.

- **In der App** unter **Allgemein → Bei Anmeldung starten** einschalten. Auf Desktops mit [XDG-Autostart](https://specifications.freedesktop.org/autostart/latest/) verwaltet die App dafür `app.whisperless.Background.desktop` im persönlichen Autostartordner. Der Schalter steuert ausschließlich diesen Eintrag.
- **Mit systemd** zuerst über `systemctl --user is-active graphical-session.target` prüfen, ob deine Sitzung das Ziel aktiviert. Der Benutzermanager muss die Anzeige der Sitzung kennen. Eine manuell gestartete Instanz vollständig beenden, dann ohne `sudo` ausführen.

```sh
systemctl --user daemon-reload
systemctl --user enable --now whisperless.service
systemctl --user is-active whisperless.service
```

Für einen einmaligen Start genügt nach dem Neuladen `systemctl --user start whisperless.service`. Die Unit übernimmt keinen bereits manuell gestarteten Prozess. Deshalb kann die App auch bei inaktiver Unit laufen. Bei Problemen prüfe `systemctl --user status whisperless.service`. Schalte den Autostart über den gewählten Weg wieder ab, bei systemd mit `systemctl --user disable --now whisperless.service`.

Unter Hyprland benötigt Spokello `hyprctl` und die aktuelle Sitzungskennung. Andere Desktops benötigen für globale Kürzel ein Backend mit dem [GlobalShortcuts-Portal](https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.GlobalShortcuts.html). Falls der Desktop keine Kürzel bestätigt, kannst du direkt im Fenster diktieren. Die [Layer-Shell-Bibliothek](https://github.com/wmww/gtk4-layer-shell) wird zum Start benötigt. Die schwebende Aufnahmeanzeige erscheint nur bei Unterstützung des Wayland-Protokolls. Direktes Einfügen erfordert ein über AT-SPI eindeutig zugeordnetes, bearbeitbares Textfeld. Prüfe bei Unsicherheit zuerst das Zielfeld und kopiere bei Bedarf aus der Übersicht.

## Aktualisieren und entfernen

Öffne **Allgemein** und lass **Privater GitHub-Zugriff** ausgeschaltet. Für [öffentliche Updates](UPDATES.md#ohne-anmeldung-aktualisieren) brauchst du keine GitHub-Anmeldung.

Mit **Updates automatisch laden** sucht Spokello beim Start und ungefähr alle sechs Stunden nach signierten Updates für dein Paketformat. Mit **Prüfen** startest du die Suche sofort. Sichere offene Arbeit, wähle **Installieren** und bestätige die Installation im Systemdialog. Fehlt der grafische Polkit-Agent, installiere das nächste geprüfte DEB oder RPM über die Paketverwaltung. Nach der Installation wähle unten links **Jetzt neu starten**. In Version 0.1.1 und älter beendest du die App und öffnest sie wieder.

Zum Entfernen schalte den gewählten Autostart aus und beende die App. Verwende auf Debian `sudo apt remove spokello` oder auf Fedora `sudo dnf remove spokello`. Bis einschließlich 0.1.1 verwende stattdessen den Paketnamen `whisperless`. Prüfe die vorgeschlagenen Änderungen. Persönliche Daten und Zugangsdaten bleiben separat erhalten.

## Nur die Kommandozeile verwenden

Das Desktop-Paket enthält bereits `/usr/bin/whisperless-cli`. Die [separaten CLI-Pakete](../scripts/package-linux.py) lassen sich für DEB und RPM auf x86_64 und ARM64 sowie für Pacman auf x86_64 bauen. Sie installieren denselben Befehl und Hinweise unter `/usr/share/doc/spokello-cli/`. Für die CLI gibt es keinen eigenen Updater.

Wenn du ein Archiv `Spokello-…-Linux-x86_64.tar.gz` oder `…-Linux-aarch64.tar.gz` verwendest, entpacke es nach dem Prüfsummenvergleich als normaler Benutzer. Ersetze in den folgenden Beispielen `whisperless-cli` jeweils durch `./bin/whisperless`.

Die portablen CLI-Builds setzen glibc ab 2.31 und OpenSSL 3 voraus. Die Systembibliotheken können eine neuere glibc benötigen. So setzt [Debians libssl3 für Bookworm](https://packages.debian.org/bookworm/libssl3) glibc ab 2.34 voraus. Das Arch-Archiv verwendet glibc ab 2.39 und OpenSSL 4. Für musl-Systeme wie Alpine gibt es keinen vorgebauten Client.

### Vor dem ersten Diktat

1. Öffne ein Terminal auf deinem entsperrten Desktop. Die Aufnahme braucht eine aktive Sitzung mit logind, `/usr/bin/loginctl`, ein privates `XDG_RUNTIME_DIR`, PipeWire mit Sitzungsmanager und `/usr/bin/pw-record`. Unter Hyprland wird auch `/usr/bin/hyprctl` benötigt.
2. Prüfe mit `whisperless-cli --help` die verfügbaren Befehle. Sprich bei `whisperless-cli mic test` fünf Sekunden lang. Der Pegeltest bleibt lokal. Für ein bestimmtes Mikrofon verwende jeweils `--input NODE` mit dem PipeWire-Namen oder der Seriennummer der Quelle.
3. Wähle für jedes Diktat genau ein Ziel. `--note` legt den Text dauerhaft in deiner lokalen Bibliothek ab. `--copy` ersetzt die Zwischenablage und benötigt Wayland sowie `/usr/bin/wl-copy` mit der [Option --sensitive](https://github.com/bugaevc/wl-clipboard/releases/tag/v2.3.0). Fehlt diese Option, nutze bei gewünschter Speicherung `--note`. Andere Apps können kopierte Inhalte aufbewahren.

Unter Debian liefert [pipewire-bin](https://packages.debian.org/trixie/amd64/pipewire-bin/filelist) das Aufnahmeprogramm. Spokello prüft die verfügbaren Optionen vor dem Start. Das [wl-clipboard 2.2.1 von Debian 13](https://packages.debian.org/trixie/wl-clipboard) bietet noch kein `--sensitive`. Deshalb nutzt das Beispiel unten eine Notiz. Für Desktopmeldungen benötigst du `/usr/bin/notify-send` und einen laufenden Benachrichtigungsdienst.

### Lokal und ohne API-Schlüssel diktieren

Das Desktop-Paket enthält [whisper.cpp 1.9.6](https://github.com/ggml-org/whisper.cpp/releases/tag/v1.9.6). Spokello sucht zuerst unter `/usr/lib/whisperless/whisper-cli`. Bei einem eigenen Build oder einer separaten CLI-Ausgabe ohne Helfer muss eine vertrauenswürdige Installation unter `/usr/bin/whisper-cli` oder `/usr/local/bin/whisper-cli` liegen. Die Datei und ihre übergeordneten Ordner müssen root gehören und vor Schreibzugriffen durch Gruppe und andere Benutzer geschützt sein. Die Modelle lädst du nach Bedarf.

```sh
whisperless-cli models
whisperless-cli models download local/tiny
whisperless-cli dictate --model local/tiny --languages de --note
whisperless-cli notes
```

`models` zeigt die Verfügbarkeit des Helfers und der Modelle. Der erste Download lädt rund 32 MB von [Hugging Face](https://huggingface.co/ggerganov/whisper.cpp). Die Dateigröße und die SHA-256-Prüfsumme werden geprüft. Mit Strg+C kannst du das Laden abbrechen. Zusätzlich stehen `local/base`, `local/small`, `local/medium` und `local/turbo` zur Wahl. Mit `whisperless-cli models remove local/tiny` entfernst du nur diese Modelldatei.

**Gib bei jedem lokalen Diktat wieder `--model local/tiny` oder dein anderes lokales Modell an.** Ohne Modellangabe gilt OpenAI. Nach dem Download kann die lokale Erkennung offline arbeiten. Die Optionen `--live` und `--text-model` sind dabei ausgeschlossen. Bei einem Fehler bleibt Spokello lokal.

Warte auf **Aufnahme läuft.** Sprich einen kurzen Satz und bestätige mit Enter auf leerer Zeile. Strg+C bricht ab. Bei `dictate` bleiben Ein- und Ausgabe am aktiven Terminal. Vor dem Sperren oder Zuklappen die Aufnahme beenden.

### Über einen Cloud-Anbieter diktieren

Cloud-Diktate übertragen Ton und können Kosten verursachen. Für den Zugang brauchst du Systemzertifikate, einen entsperrbaren Secret Service und `/usr/bin/secret-tool` aus [libsecret-tools unter Debian](https://packages.debian.org/trixie/amd64/libsecret-tools/filelist) bzw. `libsecret` unter Arch. Gib den Schlüssel nur in die verdeckte Eingabe ein.

```sh
whisperless-cli key set deepgram/nova-3
whisperless-cli dictate --model deepgram/nova-3 --note
```

`whisperless-cli --help` zeigt die Modell-IDs. Ein Anbieter hat einen gemeinsamen Schlüssel für seine Modelle. Bei ElevenLabs bestätigt der Abruf der Modellliste lediglich, dass diese erreichbar ist. Erst ein kostenpflichtiges Diktat prüft den Schlüssel für Scribe.

Der Standardmodus gliedert den Text. Bei OpenAI ist standardmäßig auch die Textbearbeitung aktiv. Bei anderen Cloud-Anbietern bleibt die Gliederung lokal, bis du ausdrücklich mit `--text-model` zusätzlich das Transkript an OpenAI sendest. Für den erkannten Wortlaut nutze `dictate raw`. Prüfe vor der Weitergabe Zahlen, Namen und Verneinungen.

### CLI-Daten und Zugangsdaten verwalten

`--private` schaltet die Statistik für dieses Diktat ab. Eine ausdrücklich gewählte Notiz bleibt gespeichert. Die CLI führt keinen automatischen Textverlauf. Die SQLite-Datei mit Notizen und Statistik liegt mit den Modellen unter `$XDG_DATA_HOME/whisperless/` oder `~/.local/share/whisperless/`. Die Dateirechte schützen den Zugriff. Die Datenbank ist nicht zusätzlich verschlüsselt. Die GTK-App und die CLI verwenden dieselbe Linux-Bibliothek. Bei vorhandenem Verlauf oder abweichender Aufbewahrung verweigert die CLI den Zugriff und lässt die Einstellungen unverändert.

Beende ein laufendes Diktat mit `whisperless-cli cancel`. Entferne bei Bedarf Modelle und gespeicherte Schlüssel vor der Deinstallation, etwa mit `whisperless-cli key remove --model deepgram/nova-3`. Das löscht den lokalen Eintrag für alle Modelle des Anbieters. Einen Schlüssel bei Bedarf auch beim Anbieter widerrufen. Entferne das Paket über dieselbe Paketverwaltung oder bei der portablen Version nur den entpackten Ordner. Die eigenen Daten bleiben separat erhalten.

## Desktop-Pakete selbst bauen

Baue als normaler Benutzer in einem vertrauenswürdigen Quellverzeichnis auf x86_64-Linux mit OpenSSL 3. Du brauchst Python ab 3.9, [Rust und Cargo gemäß Projekt](../rust-toolchain.toml), einen C-Compiler, pkg-config, binutils mit `objdump`, [nFPM 2.49.2](https://github.com/goreleaser/nfpm/releases/tag/v2.49.2) sowie `bsdtar` im Suchpfad.

- Debian 13 benötigt [libgtk-4-dev](https://packages.debian.org/trixie/libgtk-4-dev), [libgtk4-layer-shell-dev](https://packages.debian.org/trixie/libgtk4-layer-shell-dev), `libssl-dev` und [libarchive-tools](https://packages.debian.org/trixie/libarchive-tools).
- Fedora 44 benötigt [gtk4-devel](https://packages.fedoraproject.org/pkgs/gtk4/gtk4-devel/fedora-44.html), [gtk4-layer-shell-devel](https://packages.fedoraproject.org/pkgs/gtk4-layer-shell/gtk4-layer-shell-devel/fedora-44.html), [openssl-devel](https://packages.fedoraproject.org/pkgs/openssl/openssl-devel/fedora-44.html) und [bsdtar](https://packages.fedoraproject.org/pkgs/libarchive/bsdtar/fedora-44.html).

```sh
./scripts/package-desktop-linux.py
```

Der [Paketierer](../scripts/package-desktop-linux.py) baut GTK und CLI mit den in den Cargo-Lockdateien festgelegten Abhängigkeiten. Eigene Desktop-Builds enthalten `/usr/bin/spokello-mcp` für die [Wörterbuchfreigabe](WOERTERBUCH.md). Bei vorgebauten Programmen gib `--gtk` und `--cli` gemeinsam an und ergänze bei Bedarf `--mcp`. Der Helfer startet erst beim Aufruf durch dich oder einen Client. Cargo kann im ersten Lauf fehlende Archive laden. Bei vollständigem Cache ist `CARGO_NET_OFFLINE=true` möglich. Alternativ akzeptiert das Skript zwei vorgebaute Programme mit `--gtk PFAD --cli PFAD`. Lizenzhinweise werden für beide Programme ermittelt. `--notices DATEI` übernimmt bereits geprüfte Hinweise aus demselben Build.

Für einen Build mit integriertem CPU-Helfer erzeugst du auf einem Mac mit Apple Silicon mit [build-local-whisper-desktop.sh](../scripts/build-local-whisper-desktop.sh) das Verzeichnis `target/linux-whisper`. Verwende `./scripts/build-local-whisper-desktop.sh linux target/linux-whisper` mit den [geprüften Quellarchiven](LOKAL.md#mac-helfer-bauen-und-prüfen) und dem [Zig-Archiv](../scripts/linux-tools.py). Übergib das vollständige Verzeichnis beim DEB-, RPM- oder Arch-Paketbau mit `--local-whisper target/linux-whisper`. Die Prüfung umfasst die Helferdatei, ihre Prüfsumme und den Lizenzhinweis.

Das Skript schreibt beide Formate und SHA-256-Dateien nach `target/linux-desktop/`. Für einen neuen Arbeitsstand einen freien Ordner mit `--out VERZEICHNIS` wählen. `SOURCE_DATE_EPOCH` setzt die Paketzeit, sonst gilt der letzte Git-Zeitstempel. Die minimale glibc-Version folgt aus den tatsächlich importierten Symbolen. Ein nativer Build auf einem neueren System kann neuere Bibliotheken benötigen. Prüfe das Paket auf der vorgesehenen Distribution. [package-linux.py](../scripts/package-linux.py) erzeugt getrennt die CLI-Archive und CLI-Pakete.
