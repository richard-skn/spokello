[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/ARCH-LINUX.md)

# Spokello auf Arch Linux

## Am einfachsten installieren

Das [Desktop-Paket für Arch und Omarchy](ARCH-PAKET.md) enthält GTK-App, Kommandozeile und den lokalen Whisper-Helfer. Für 0.1.3 auf x86_64 genügt der [Download mit Prüfsumme](GITHUB-INSTALLATION.md#arch-linux-oder-omarchy). Du brauchst dafür weder Rust noch die GitHub CLI.

Wenn du aus dem Quellcode installieren willst, kannst du im Projektordner `./scripts/install.sh` als normaler Benutzer starten. Das Skript fragt Pacman nach fehlenden Abhängigkeiten und bittet vor der Installation um Bestätigung. Der folgende Weg trennt den Paketbau von der Installation.

## Desktop-Paket selbst bauen

Baue im vertrauenswürdigen Checkout als normaler Benutzer. Du brauchst einen aktuellen Arch-Rechner mit [Rust und Cargo](https://archlinux.org/packages/extra/x86_64/rust/), GCC, `pkgconf`, `binutils`, Python 3, `zstd`, OpenSSL 4, [GTK 4](https://archlinux.org/packages/extra/x86_64/gtk4/) ab 4.12 und [gtk4-layer-shell](https://archlinux.org/packages/extra/x86_64/gtk4-layer-shell/). Cargo kann fehlende Quellarchive im ersten Lauf laden. Bei einem vollständigen lokalen Cache kannst du `CARGO_NET_OFFLINE=true` setzen.

```sh
python3 scripts/package-desktop-arch.py
sudo pacman -U ./target/arch-desktop/spokello-desktop-0.1.3-1-x86_64.pkg.tar.zst
```

Der [Paketierer](../scripts/package-desktop-arch.py) baut die GTK-App und die CLI im Release-Profil für `x86_64-unknown-linux-gnu` mit `--locked`. Er verwendet [linux/Cargo.lock](../linux/Cargo.lock) für GTK und [Cargo.lock](../Cargo.lock) für die CLI. [desktop-notices.py](../scripts/desktop-notices.py) sammelt die Hinweise beider Bäume aus dem lokalen Cargo-Cache. Es gelten die [Spokello-Lizenz](../LICENSE) und die [Bedingungen der eingebundenen Komponenten](ABHAENGIGKEITEN.md).

**Lokale Erkennung bei Eigenbauten.** Ohne zusätzliche Option enthält das selbst gebaute Paket keinen Whisper-Helfer. Du kannst [whisper-cpp](https://archlinux.org/packages/extra/x86_64/whisper-cpp/files/) separat installieren. Alternativ übergibst du beim Paketbau `--local-whisper target/arch-helper`. Der Ordner muss den statischen x86_64-Helfer `whisper-cli` aus whisper.cpp 1.9.6, `WhisperNotices.txt` und `SHA256SUMS` enthalten. Auf einem Mac mit Apple Silicon kann [build-local-whisper-desktop.sh](../scripts/build-local-whisper-desktop.sh) diese Dateien aus den im Skript festgelegten lokalen Archiven erzeugen. Der Ausgabeordner darf noch nicht existieren.

```sh
./scripts/build-local-whisper-desktop.sh linux target/arch-helper
```

### Vorbereitete Dateien in der CI paketieren

Zur Paketierung der fertigen Dateien brauchst du Python 3.9 oder neuer, `/usr/bin/objdump` und `zstd`. Lege die beiden geprüften Arch-Programme und die zusammengehörigen Hinweise in einem eigenen Arbeitsverzeichnis ab. Erzeuge die Hinweise dort, wo die Cargo-Archive beider Builds vorliegen. Die folgenden Befehle verwenden beispielhaft `target/arch-input/`.

```sh
python3 scripts/desktop-notices.py --target x86_64-unknown-linux-gnu --out target/arch-input/ThirdPartyNotices.txt
python3 scripts/package-desktop-arch.py \
    --gtk target/arch-input/spokello-gtk \
    --cli target/arch-input/spokello \
    --notices target/arch-input/ThirdPartyNotices.txt \
    --out target/arch-desktop
```

Für die CI gehören `target/arch-desktop/spokello-desktop-0.1.3-1-x86_64.pkg.tar.zst` und die gleichnamige `.sha256`-Datei zusammen. Der Paketierer führt die vorbereiteten ELF-Dateien nicht aus. Er prüft unter anderem Architektur, Programmversion, dynamischen Lader, OpenSSL und die GTK-Bibliotheken. Die höchste importierte glibc-Symbolversion beider Programme ergibt die Paketuntergrenze. Die übrigen Laufzeitabhängigkeiten stehen in [PKGINFO.in](../linux/packaging/arch/PKGINFO.in).

Für wiederholbare Paketläufe dieselben Eingaben und Werkzeugversionen verwenden. `SOURCE_DATE_EPOCH` setzt die Zeitstempel. Ohne diese Angabe gilt der Zeitstempel von Git-HEAD, ohne Git der Unix-Zeitpunkt 0. Der Paketierer schreibt eine [PKGINFO](https://alpm.archlinux.page/specifications/PKGINFO.5.html), eine `.MTREE` mit SHA-256 und prüft nach dem Komprimieren die enthaltenen Dateien. Bereits abweichend belegte Ziele bleiben erhalten. Für den nächsten Arbeitsstand einen neuen `--out`-Ordner wählen. Der Befehl signiert und veröffentlicht nichts.

[package-linux.py](../scripts/package-linux.py) erzeugt separate Pakete für die Kommandozeile. Verwende [`spokello`](LINUX.md#paketname-ab-012) für die grafische App mit CLI. Das eigenständige Paket `spokello-cli` ist für reine Terminalinstallationen gedacht.

### Installierte Dateien und Dienststart

| Pfad | Aufgabe |
| --- | --- |
| `/usr/bin/spokello` | Ohne Argumente das GTK-Fenster öffnen. Explizite GTK-Optionen wie `--background` weiterreichen. Die bisherigen CLI-Befehle einschließlich `--help` und `--version` bleiben erhalten. |
| `/usr/bin/whisperless-gtk` und `/usr/bin/whisperless-cli` | GTK und Kommandozeile gezielt aufrufen. |
| `/usr/share/applications/app.whisperless.Desktop.desktop` | App-Menü mit Aktionen für Notizen und Meetings. |
| `/usr/share/icons/hicolor/scalable/apps/app.whisperless.Desktop.svg` | Symbol für den Menüeintrag und die GTK-Anwendungs-ID. |
| `/usr/lib/systemd/user/whisperless.service` | Freiwilliger Hintergrundstart in der grafischen Benutzersitzung. |
| `/usr/share/doc/whisperless/` | Kurzanleitung, Build-Angaben und Rust-Hinweise. |
| `/usr/share/licenses/whisperless/LICENSE` | Nutzungsbedingungen von Spokello. |
| `/usr/lib/whisperless/whisper-cli` | Lokale Spracherkennung bei Paketen mit integriertem Helfer. |

Der [Benutzerdienst](../linux/packaging/common/spokello.service) startet `whisperless-gtk --background`. `Type=dbus` bindet seinen [Status an den Busnamen](https://man.archlinux.org/man/systemd.service.5.en) `app.whisperless.Desktop`. Das [Sitzungs-Target](https://man.archlinux.org/man/systemd.special.7.en) bestimmt Startreihenfolge und Sitzungsende. Eine manuell gestartete Instanz behält ihren bisherigen Besitzer. Vor `--quit` prüft die Unit, ob die Hauptprozess-ID noch zum Inhaber des Namens gehört. Im Paket gibt es weder eine D-Bus-Aktivierungsdatei noch eine global aktive Autostart-Datei. Ein direkt gestarteter Client kann auch dann laufen, wenn die Unit inaktiv ist.

Für Aufnahmen braucht die Sitzung [`pw-dump` aus PipeWire](https://archlinux.org/packages/extra/x86_64/pipewire/files/) und [`pw-record` aus pipewire-audio](https://archlinux.org/packages/extra/x86_64/pipewire-audio/files/). Für direktes Einfügen prüft der [Desktop-Adapter](../linux/src/desktop/editable.rs) über [AT-SPI](https://archlinux.org/packages/extra/x86_64/at-spi2-core/) das bearbeitbare Zielfeld. Bei unklarer Zuordnung die manuelle Ausgabe verwenden. Die Desktop-App lädt [öffentliche Updates](UPDATES.md) ohne GitHub-Anmeldung. Für die Installation aus der App braucht die Sitzung [Polkit](https://archlinux.org/packages/extra/x86_64/polkit/files/) mit einem Authentifizierungsagenten.

## Separate Kommandozeile

Die folgenden Bau- und Installationswege betreffen nur die CLI. Die Bedienbeispiele funktionieren auch mit dem Befehl `spokello` aus dem Desktop-Paket.

## Vor dem Bauen

Für die CLI brauchst du die in [rust-toolchain.toml](../rust-toolchain.toml) angegebene Rust-Version, Cargo, einen C-Compiler, `pkgconf` und die OpenSSL-4-Entwicklungsdateien. Das [Installationsskript](../scripts/install.sh) nutzt `/usr/bin/cargo`. Eine Rust-Installation nur im persönlichen Suchpfad genügt hier nicht. Die [SQLite-Bibliothek](../crates/library/Cargo.toml) wird mitgebaut.

### Was auf dem Zielrechner gebraucht wird

Die [Laufzeitabhängigkeiten](ARCH-PAKET.md#benötigte-pakete) unterscheiden sich je nach Ausgabe. Für die CLI brauchst du weder GTK noch AT-SPI. Für Aufnahmen muss PipeWire in deiner Benutzersitzung laufen. Für Cloud-Schlüssel kommt ein entsperrbarer Secret Service hinzu. `--copy` setzt Wayland und `wl-clipboard` ab Version 2.3 voraus.

### Quellcode bauen und installieren

Das Installationsskript baut die Anwendung aus dem Checkout. Es ist kein API-Schlüssel zum Bauen nötig. Cargo kann beim ersten Build fehlende Pakete herunterladen.

```sh
./scripts/install.sh --cli
```

Die Anwendung startest du über `$HOME/.local/bin/spokello`. Mit `"$HOME/.local/bin/spokello" --version` und `"$HOME/.local/bin/spokello" --help` lassen sich Version und Befehle ohne Mikrofon- oder Schlüsselzugriff prüfen. Falls das Verzeichnis nicht im Suchpfad liegt, in den folgenden Aufrufen `spokello` durch `"$HOME/.local/bin/spokello"` ersetzen.

### Aktualisieren und entfernen

Die Datei `$HOME/.local/bin/.whisperless.sha256` enthält die Prüfsumme der installierten Programmdatei. Für ein Update zuerst das Diktat beenden und im gewünschten Quellstand ausführen.

```sh
./scripts/install.sh --cli --update
```

Das Skript baut diesen Quellstand. Vor dem Bau und vor dem Austausch prüft es bei einer bestehenden Installation, dass Programm und Prüfsummendatei dem aktuellen Benutzer gehören und zusammenpassen. Bei fehlender oder abweichender Prüfsumme bleibt die Installation erhalten. In diesem Fall zuerst die Herkunft der vorhandenen Dateien klären. Die lokale Prüfsumme schützt vor versehentlichem Überschreiben. Sie belegt keine externe Herkunft.

Zur Deinstallation zuerst ein laufendes Diktat beenden und dann die [eigenen Tastenbelegungen entfernen](ARCH-PAKET.md#prüfen-und-zurücknehmen). Bei Bedarf die [lokalen Schlüssel je Anbieter entfernen](#anbieter-und-schlüssel-einrichten). Anschließend die eigene Programmdatei und `.whisperless.sha256` aus `$HOME/.local/bin` entfernen. Entferne den Link `spokello` nur, wenn er auf die zugehörige Programmdatei `whisperless` zeigt. [Notizen und Statistik](#was-lokal-bleibt) liegen separat.

Falls `--copy` nicht funktioniert, kontrolliere die installierte Version mit `pacman -Q wl-clipboard`. Verwende bei Bedarf die vollständige [Systemaktualisierung](https://man.archlinux.org/man/pacman.8.en). Ersetze keine Bibliotheken durch symbolische Links auf andere Versionen.

### Linux-Pakete auf dem Mac bauen

[package-linux.py](../scripts/package-linux.py) erzeugt die [Linux-Pakete für die Kommandozeile](LINUX.md#nur-die-kommandozeile-verwenden) mit dem vorhandenen Rust-Werkzeugsatz auf einem Mac mit Apple Silicon. Benötigt werden die beiden Rust-Ziele `x86_64-unknown-linux-gnu` und `aarch64-unknown-linux-gnu`, lokal verfügbare Cargo-Archive gemäß `Cargo.lock`, die Apple Command Line Tools und Python 3.9 oder neuer.

```sh
./scripts/package-linux.py --release
```

Standardmäßig arbeitet das Skript offline. Ergänze `--fetch`, wenn die festgelegten Werkzeugarchive fehlen. Die [Werkzeugliste](../scripts/linux-tools.py) enthält die Downloadadressen und SHA-256-Werte für Zig, nFPM und OpenSSL. Die temporären Werkzeuge liegen in `target/arch-cross` und `target/linux-tools`. Der Paketierer legt Archive, DEB-, RPM- und Pacman-Pakete mit einzelnen Prüfsummen in `dist/` ab. Er erwartet einen unveränderten Git-Stand, überschreibt keine abweichenden Dateien und veröffentlicht nichts.

### Arch-Archiv einzeln erzeugen

[package-arch.py](../scripts/package-arch.py) erzeugt ein eigenständiges Archiv für die CLI. Voraussetzung sind ein unveränderter Git-Stand, lokal vorhandene Cargo-Archive, Python 3 und die passende Linux-Toolchain.

```sh
./scripts/package-arch.py
```

Das Skript baut offline für `x86_64-unknown-linux-gnu`. Auf einem anderen Betriebssystem brauchst du außerdem einen passenden Cross-Linker, die Rust-Zielbibliotheken sowie Header und Bibliotheken für OpenSSL 4. Unter `dist/` entstehen `Spokello-0.1.3-Arch-x86_64.tar.gz` und die zugehörige Prüfsumme. Das Archiv enthält das Programm, Informationen zum Build, [Lizenzhinweise](ABHAENGIGKEITEN.md) und die [Installationsanleitung für das CLI-Archiv](ARCH-PAKET.md#arch-archiv-ohne-compiler).

## Einrichtung und Bedienung

### Mikrofon lokal testen

`spokello mic test` zeigt fünf Sekunden lang den Pegel an. Mit `--input NODE` wählst du eine [bestimmte PipeWire-Quelle](ARCH-PAKET.md#erst-das-mikrofon-testen). Der Aufruf braucht keinen API-Schlüssel.

### Lokal ohne Schlüssel diktieren

Wähle aus der [Modellübersicht](LOKAL.md) die passende Größe und lade das Modell vor dem ersten Offline-Diktat. [Beispiel mit local/tiny](ARCH-PAKET.md#lokal-und-ohne-schlüssel-diktieren).

### Anbieter und Schlüssel einrichten

Richte den [gewählten Anbieter](ANBIETER.md) über die verdeckte Eingabe von `spokello key set` ein. Ohne Modellangabe gilt OpenAI. Gib Schlüssel niemals als Argument oder in einer Tastenbelegung an. Beim [Entfernen eines Schlüsseleintrags](ARCH-PAKET.md#lokale-daten-und-entfernen) verlieren alle Modelle dieses Anbieters den lokalen Zugriff.

### Diktieren

Die [Terminalanleitung](ARCH-PAKET.md#ein-cloud-diktat-im-terminal) beschreibt Aufnahme, Kopieren und Abbruch. `spokello cancel` beendet ein CLI-Diktat. Für die GTK-App verwende `spokello --cancel`.

### Sprachen, Modelle und Privatmodus

Die [Optionen für ein einzelnes Diktat](ARCH-PAKET.md#optionen-für-ein-einzelnes-diktat) gelten ab Aufnahmestart. `--private` schaltet die Statistik aus. Eine Cloud-Auswahl, das Kopieren und das Speichern als Notiz bleiben wirksam.

## Tastenkürzel unter Omarchy und Hyprland

Die [Beispiele für Lua und Hyprlang](ARCH-PAKET.md#tastenkürzel-unter-omarchy-und-hyprland) verwenden das Pacman-Paket. Belege pro Modus nur eine Halte-Taste und vermeide Konflikte mit dem Desktop oder der GTK-App. Lege Tasten ohne Wiederholung und ohne Ausführung bei gesperrtem Bildschirm fest.

Für eine feste Quelle `--input NODE` bei jedem `press` und `toggle` angeben. Bei `release` und `cancel` entfallen die Aufnahmeoptionen. Auf anderen Desktops zuerst `toggle` ausprobieren. Halten erfordert zwei verlässlich zugestellte Ereignisse. Ohne Wayland steht nur die bewusst dauerhafte Ablage über `--note` zur Verfügung.

### Wenn Loslassen oder Abbrechen zuerst ankommt

Manchmal startet der Desktop den Prozess für `release` vor dem zugehörigen `press`. Der [Steuerkanal](../crates/arch-cli/src/control.rs) wartet dann rund 250 ms auf den Empfänger. Ist danach kein Diktat aktiv und der Kanal frei, meldet `release` einen Fehler und hinterlegt für diesen Modus einen kurzen Sperrvermerk. Das nächste passende `press` innerhalb von zwei Sekunden verbraucht ihn und startet keine Aufnahme. Andere Modi und `toggle` bleiben davon unberührt. Ist der Startprozess bereits mit der Schlüsselprüfung beschäftigt, beendet ein passendes Loslassen die Vorbereitung vor der Aufnahme.

Auch `cancel` wartet zunächst auf den Empfänger. Ohne Bestätigung und bei freiem Steuerkanal blockiert es zwei Sekunden lang sämtliche neuen Diktate, einschließlich `toggle`. Der lokale Mikrofontest hat einen eigenen Startweg. Bei belegtem Kanal kann die Ausgabe bereits laufen. Ein fehlgeschlagener Stopp erscheint im Terminal und bei eingerichtetem Benachrichtigungsdienst auch auf dem Desktop. In diesem Fall mit `spokello status` die Aktivität prüfen.

### Bildschirmsperre und Abbruch

Vor jedem Diktat und Mikrofontest prüft Spokello die Sitzung über [`loginctl show-session auto`](https://man.archlinux.org/man/core/systemd/loginctl.1.en). Das berücksichtigt die eigene Sitzung und bei einem Start aus einem Benutzerdienst gegebenenfalls die grafische Sitzung. [`LockedHint`](https://www.freedesktop.org/software/systemd/man/latest/org.freedesktop.login1.html) hängt davon ab, ob der Desktop die Sperre an logind meldet.

Sobald `HYPRLAND_INSTANCE_SIGNATURE` gesetzt ist oder `XDG_CURRENT_DESKTOP` bzw. `XDG_SESSION_DESKTOP` Hyprland nennt, verlangt die CLI zusätzlich eine nicht leere Instanzkennung und die Antwort `false` von [`/usr/bin/hyprctl locked`](https://wiki.hypr.land/configuring/core/advanced-configuration/using-hyprctl/). Bei Problemen beide Befehle direkt in der eigenen entsperrten Omarchy-Sitzung prüfen. Die zweite Zeile gilt nur für Hyprland.

```sh
loginctl show-session auto -p Id -p Active -p LockedHint --no-pager
hyprctl locked
```

| Antwort beim Start | Verhalten der [Aufnahmesteuerung](../crates/arch-cli/src/record.rs) |
| --- | --- |
| `Active=no`, `LockedHint=yes` oder unter Hyprland `true` | Die Aufnahme startet nicht. |
| Kennung, `Active=yes`, `LockedHint=no` und unter Hyprland `false` | Die Prüfung wiederholt sich etwa alle zwei Sekunden. Beim Diktieren wird zusätzlich vor der abschließenden Verarbeitung und vor der Ausgabe geprüft. Bei Sperre, inaktiver oder anderer Sitzung und bei Ausfall der Abfrage bricht der Vorgang ab. |
| Fehlende Instanz unter Hyprland, fehlende Sitzungsabfrage oder keine verwertbare Antwort | Die Aufnahme startet nicht. Beide Abfragen haben zusammen höchstens 300 ms Zeit. |

**Vor dem Sperren oder Schlafen das Diktat abbrechen und den Stillstand prüfen.** Ein verpasstes Loslassen, ein veralteter Sperrhinweis oder Standby können die Erkennung beeinträchtigen. `spokello cancel` kann bereits übertragene Daten oder eine schon begonnene Ausgabe nicht zurückholen. Sobald der Steuerkanal vor der Ausgabe geschlossen ist, bestätigt er keinen Abbruch mehr.

## Was lokal bleibt

- **Zugang.** Das [Linux-Schlüsselmodul](../crates/core/src/vault_linux.rs) spricht über `secret-tool` mit dem Secret Service. Das Geheimnis fließt über eine Pipe. [Suchattribute](https://specifications.freedesktop.org/secret-service/latest/lookup-attributes.html) können unverschlüsselt gespeichert werden. Sie enthalten lediglich feste Dienst- und Kontokennungen. Der gewählte Schlüsselbund bestimmt Zugriff, Entsperrung und mögliche Synchronisierung. [secret-tool clear](https://man.archlinux.org/man/core/libsecret/secret-tool.1.en) entfernt passende entsperrte Einträge. Eine abgebrochene Entsperrung ist kein Löschbeleg.
- **Bibliothek.** Die [SQLite-Datei](DATEN.md#schutz-und-grenzen) liegt bei absolutem [`XDG_DATA_HOME`](https://specifications.freedesktop.org/basedir-spec/latest/) unter `$XDG_DATA_HOME/whisperless/library.sqlite3`, sonst unter `$HOME/.local/share/whisperless/library.sqlite3`. Sie ist nicht zusätzlich verschlüsselt. Der Ordner `whisperless` muss dem aktuellen Benutzer gehören und Rechte `0700` haben.
- **Ersteinrichtung.** Der erste Zugriff über `models`, `stats`, `notes` oder ein Diktat legt die Datenbank und daneben [`.arch-library`](../crates/arch-cli/src/storage.rs) an. Die Markierung enthält die Inode-Nummer der Datenbank. Eine bestehende Datei ohne passende Markierung wird vor dem Öffnen abgewiesen. Eine verwaiste Markierung oder übrig gebliebene SQLite-Journaldateien verhindern eine automatische Neuanlage. Bei dieser Meldung die vorhandenen Dateien bewahren und für einen Neustart mit leerer Bibliothek ein eigenes absolutes `XDG_DATA_HOME` verwenden. Keine Kennzeichnung von Hand nachbauen.
- **Aufbewahrung.** Bei der Ersteinrichtung setzen Desktop und CLI `historyDays=0`, `audioMode=off`, `learning=false` und `stats=true`. Bei der späteren Nutzung der CLI werden diese Vorgaben und ein leerer Verlauf geprüft. In der GTK-App lassen sich Aufbewahrung und Datenschutz bewusst ändern. Die Desktop-Einstellungen liegen daneben in `desktop.json`. Bei Abweichungen verweigert die CLI den Zugriff. Sie setzt die Regeln nicht zurück. Bei einer zugeordneten Datenbank gelten schon beim Öffnen die [gespeicherten Fristen](DATEN.md#einstellungen-und-aufbewahrung). Tageswerte und Diktat-IDs zur Vermeidung von Doppelzählungen bleiben erhalten. Bei `--copy` entsteht kein Textverlauf in Spokello. Mit `--note` bleibt der Text als eigenständige Notiz bestehen.
- **Steuerung.** Das lokale Diktat nutzt `$XDG_RUNTIME_DIR/whisperless/control.sock` mit Dateirechten `0600`. Das Sitzungsverzeichnis und sein Unterordner müssen dem angemeldeten Nutzer gehören und Rechte `0700` haben. Der Kanal überträgt nur Steuerbefehle. Die Dateien `.release-standard`, `.release-raw`, `.release-corrected`, `.release-prompt` und `.release-cancel` können nach einem frühen Stopp bis zur nächsten passenden Aktion bestehen bleiben. Sie enthalten keinen Diktattext. Ein eigener Hintergrunddienst ist dafür nicht nötig.
- **Zwischenablage.** `--copy` ersetzt die bisherige Zwischenablage. Der Text gelangt über die Standardeingabe zu `wl-copy`. Andere Apps und Zwischenablageverwalter können ihn danach lesen. [`--sensitive`](https://man.archlinux.org/man/extra/wl-clipboard/wl-copy.1.en) ist nur ein Hinweis an diese Programme. Eine automatische Löschung aller Kopien ist nicht zugesichert. Die [Benachrichtigungen](https://man.archlinux.org/man/extra/libnotify/notify-send.1.en) enthalten nur feste Statusmeldungen.
