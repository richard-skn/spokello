# Whisperless installieren · Alpha 8

**Version 0.1.0-alpha.8 · Build 8 · Vorabversion.** Wähle dein System und **einen** der beiden Wege. Alle Pakete sind fertig kompiliert. Die App braucht beim ersten Start noch deine Auswahl für Mikrofon und Spracherkennung.

| Dein System | A · Ein Befehl nach dem Entpacken | B · Einzelne Installationsdatei |
| --- | --- | --- |
| [Linux](#linux) · x86_64 | `Whisperless-0.1.0-alpha.8-Linux.zip` → `bash install.sh` | Arch oder Omarchy **.pkg.tar.zst**, Debian 13 **.deb**, Fedora 44 **.rpm** |
| [Windows](#windows) · 10 oder 11, x64 | `Whisperless-0.1.0-alpha.8-Windows.zip` → `.\install.cmd` | **.exe** mit Setup-Fenster |
| [macOS](#macos) · ab 14, Apple Silicon | `Whisperless-0.1.0-alpha.8-macOS.zip` → `bash install.sh` | **.dmg** oder **-Installer.zip** |

**Vor dem Start** beende eine laufende Ausgabe vollständig und sichere wichtige Notizen. Installiere keine ältere Version über eine neuere. Nutze Dateien aus einer vertrauenswürdigen Quelle. Prüfe vor dem Entpacken die SHA-256-Summe des ZIPs oder vor der Einzelinstallation die des Pakets anhand eines separat erhaltenen Vergleichswerts. Bei Abweichungen oder einer Systemsperre brich ab. Lass die Sicherheitsregeln eingeschaltet.

Für Weg A entpackst du das **gesamte System-ZIP** in einen neuen Ordner und öffnest dort ein Terminal. Lass die Dateien nebeneinander liegen. Das Skript prüft die enthaltene Programmdatei vor der Installation. Du brauchst dafür weder GitHub-Anmeldung noch Compiler. Unter Linux kann die Paketverwaltung Abhängigkeiten aus dem Netz laden. Bei Weg B reicht die passende einzelne Datei.

So zeigst du die ZIP-Prüfsumme vor dem Entpacken an. Öffne das Terminal im Download-Ordner und verwende die Zeile für dein System.

| System | Befehl |
| --- | --- |
| Linux | `sha256sum Whisperless-0.1.0-alpha.8-Linux.zip` |
| Windows PowerShell | `Get-FileHash .\Whisperless-0.1.0-alpha.8-Windows.zip -Algorithm SHA256` |
| macOS | `shasum -a 256 Whisperless-0.1.0-alpha.8-macOS.zip` |

## Linux

### Welches Paket passt?

Öffne ein Terminal in deiner grafischen Sitzung. Prüfe System und Prozessor, wenn du unsicher bist.

```sh
grep -E '^(PRETTY_NAME|ID|VERSION_ID)=' /etc/os-release
uname -m
getconf GNU_LIBC_VERSION
```

Die drei Desktop-Pakete benötigen **x86_64** (auch amd64), glibc ab 2.39, GTK ab 4.12 und GTK4 Layer Shell. Arch und Omarchy verwenden OpenSSL 4, die anderen beiden Pakete OpenSSL 3. Für Ubuntu, Mint, andere Versionen, ARM64 und Alpine gibt es in dieser Ausgabe kein geprüftes Desktop-Paket. Die älteren Linux-Archive mit `.tar.gz` sind reine Terminalprogramme.

### A · Automatische Auswahl

Öffne den entpackten Ordner **Whisperless-0.1.0-alpha.8-Linux**. In vielen Dateimanagern geht das mit Rechtsklick auf die freie Fläche und **Im Terminal öffnen**. Prüfe mit `ls`, ob du `install.sh` und die drei Paketdateien siehst. Starte als normaler Benutzer.

```sh
bash install.sh
```

Das Skript wählt anhand von System und Architektur genau ein Paket, prüft die Datei und ruft Pacman, APT oder DNF mit `sudo` auf. Prüfe den Vorschlag der Paketverwaltung und bestätige ihn. Das Passwort ist beim Tippen normalerweise unsichtbar. Die beiden übrigen Paketdateien brauchst du nicht. Weiter mit [Start und erstem Diktat](#start-und-erstes-diktat).

### B · Ein Paket von Hand installieren

Öffne das Terminal im Ordner mit dem Download. Wähle **nur den Block deiner Distribution**. Die erste Zeile zeigt die Prüfsumme. Vergleiche sie vor der zweiten Zeile. Die Paketdateien bleiben gepackt. Falls dein grafischer Paketmanager das Format unterstützt, kannst du das geprüfte Paket auch darin öffnen und **Installieren** wählen. Die Alpha-Pakete haben keine eigene Distributionssignatur.

**Arch Linux oder Omarchy** · `whisperless-0.1.0alpha.8-1-x86_64.pkg.tar.zst`

```sh
sha256sum ./whisperless-0.1.0alpha.8-1-x86_64.pkg.tar.zst
sudo pacman -U ./whisperless-0.1.0alpha.8-1-x86_64.pkg.tar.zst
```

**Debian 13** · `whisperless_0.1.0-alpha.8-1_amd64.deb`

```sh
sha256sum ./whisperless_0.1.0-alpha.8-1_amd64.deb
sudo apt install ./whisperless_0.1.0-alpha.8-1_amd64.deb
```

**Fedora 44** · `whisperless-0.1.0-alpha.8-1.x86_64.rpm`

```sh
sha256sum ./whisperless-0.1.0-alpha.8-1.x86_64.rpm
sudo dnf install ./whisperless-0.1.0-alpha.8-1.x86_64.rpm
```

### Start und erstes Diktat

1. Öffne **Whisperless** im App-Menü oder starte `/usr/bin/whisperless-gtk` ohne sudo. Mit `/usr/bin/whisperless-gtk --version` prüfst du die Installation. Die Ausgabe soll **Whisperless 0.1.0-alpha.8 · GTK 4** enthalten. Die Kommandozeile `whisperless-cli` ist schon dabei.
2. Prüfe unter **Audio & Sprache** dein Mikrofon. Ein unabhängiger fünfsekündiger Pegeltest ist mit `/usr/bin/whisperless-cli mic test` möglich. Du brauchst eine entsperrte grafische Sitzung mit Benutzer-D-Bus, logind und laufendem PipeWire samt Sitzungsmanager.
3. **Für lokale Erkennung** brauchst du zusätzlich den Helfer `whisper-cli` aus [whisper.cpp](https://github.com/ggml-org/whisper.cpp/releases/tag/v1.9.6). Auf Arch und Omarchy liefert ihn [whisper-cpp](https://archlinux.org/packages/extra/x86_64/whisper-cpp/files/) über `sudo pacman -S --needed whisper-cpp`. Auf Debian und Fedora installiere einen vertrauenswürdigen, kompatiblen Build nach `/usr/bin/whisper-cli` oder `/usr/local/bin/whisper-cli`. Falls er fehlt, siehe [Helfer für Debian und Fedora](#helfer-für-debian-und-fedora). Mit `/usr/bin/whisperless-cli models` prüfst du die Erkennung. Wähle **Anbieter → Lokal → Tiny → Laden** (rund 32 MB), anschließend **Verwenden** und **Prüfen**.
4. **Alternativ** kannst du unter **Anbieter** einen Cloud-Dienst mit deinem eigenen Schlüssel einrichten. Dafür muss ein Secret Service entsperrt sein. Der Dienst erhält die Aufnahme und kann Kosten berechnen.
5. Diktiere einen kurzen Beispielsatz im Fenster. Richte anschließend unter **Tastenkürzel** eine freie Kombination ein und teste sie in einem leeren Textfeld. Falls das direkte Einfügen nicht gelingt, kopiere den Text aus der Übersicht.

### Hyprland, Hintergrundbetrieb und Fehlerhilfe

- **Ohne offenes Fenster** schalte **Allgemein → Im Hintergrund aktiv** ein und schließe das Fenster. Alternativ startet `whisperless-gtk --background` die App direkt im Hintergrund. Unter Hyprland prüfe bei **Tastenkürzel**, ob die globalen Kürzel aktiv sind. Auf anderen Desktops hängt das vom GlobalShortcuts-Portal ab.
- **Beim Anmelden** ist kein Autostart voreingestellt. In Sitzungen mit XDG-Autostart kannst du **Bei Anmeldung starten** aktivieren. Bei Hyprland kannst du stattdessen `/usr/bin/whisperless-gtk --background` in deiner persönlichen Startkonfiguration verwenden. Nutze nur einen Startweg. Mit `whisperless-gtk --quit` beendest du die App ganz.
- **Kein Fenster** oder nur die alte CLI? Starte `/usr/bin/whisperless-gtk` im Terminal. Prüfe mit `command -v whisperless`, ob eine alte Kopie unter `~/.local/bin` Vorrang hat. Fehlt die GTK-Datei, prüfe Paket und Version.
- **Kein Pegel?** Kontrolliere bei WirePlumber mit `wpctl status` die Eingänge. Wähle in Whisperless das Mikrofon anstelle eines Monitors für den Systemton. Bei fehlenden Bibliotheken prüfe die Distribution und die regulären Paketquellen. Erzwinge keine Installation.
- **Entfernen** schalte den gewählten Autostart aus und beende die App. Verwende je nach System `sudo pacman -R whisperless`, `sudo apt remove whisperless` oder `sudo dnf remove whisperless`. Prüfe die vorgeschlagenen Änderungen. Persönliche Daten und Schlüssel bleiben separat gespeichert.

### Helfer für Debian und Fedora

Dieser optionale Schritt betrifft nur die lokale Spracherkennung, wenn noch kein `whisper-cli` vorhanden ist. Das [Fedora-44-Paket whisper-cpp](https://packages.fedoraproject.org/pkgs/whisper-cpp/whisper-cpp/fedora-44.html) listet Bibliotheken, aber keine ausführbare `whisper-cli`. Falls dir ein fertiger Helfer fehlt, kannst du **nur den Helfer** aus dem festgelegten Quellarchiv bauen. Dieser Zusatzweg wurde auf den beiden Distributionen noch nicht ausgeführt.

Installiere bei Bedarf unter Debian `sudo apt install build-essential cmake curl ca-certificates` oder unter Fedora `sudo dnf install gcc-c++ make cmake curl ca-certificates`. Öffne ein Terminal in einem neuen, leeren Ordner. Die Befehle stoppen bei einem Fehler. Prüfe, dass die letzte Zeile Version 1.9.6 meldet.

```sh
curl --fail --location --proto '=https' --proto-redir '=https' -o whisper.tar.gz https://codeload.github.com/ggml-org/whisper.cpp/tar.gz/refs/tags/v1.9.6 &&
echo '7ab15dc88022d2425ad94dcffd8abbf1b6d7018089b4e48d6b40780738e0b445  whisper.tar.gz' | sha256sum -c - &&
tar -xzf whisper.tar.gz &&
cmake -S whisper.cpp-1.9.6 -B build -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DWHISPER_CURL=OFF -DWHISPER_BUILD_SERVER=OFF -DWHISPER_BUILD_TESTS=OFF &&
cmake --build build --target whisper-cli --parallel 2 &&
./build/bin/whisper-cli --version
```

Nur wenn beide Zielpfade frei sind, installiere den Helfer. Starte Whisperless anschließend neu und wähle das lokale Modell.

```sh
test ! -e /usr/bin/whisper-cli && test ! -L /usr/bin/whisper-cli &&
test ! -e /usr/local/bin/whisper-cli && test ! -L /usr/local/bin/whisper-cli &&
sudo install -D -m 755 ./build/bin/whisper-cli /usr/local/bin/whisper-cli
```

## Windows

### A · Ein Befehl in PowerShell

Entpacke **Whisperless-0.1.0-alpha.8-Windows.zip** mit **Alle extrahieren**. Öffne den Ordner mit `install.cmd` und der EXE im Terminal. Verwende dein normales Benutzerkonto.

```powershell
.\install.cmd
```

Das Skript prüft die EXE mit [Get-FileHash](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/get-filehash?view=powershell-5.1), führt das Setup ohne Assistenten aus und wartet auf das Ergebnis. Bei einem Fehler beende auch eine eventuell im Hintergrund laufende App. Der manuelle Weg zeigt den Installationsdialog.

### B · Setup per Doppelklick

1. Lade **Whisperless-0.1.0-alpha.8-windows-x86_64.exe**. Prüfe in PowerShell im Download-Ordner die Summe mit `Get-FileHash .\Whisperless-0.1.0-alpha.8-windows-x86_64.exe -Algorithm SHA256`.
2. Öffne die geprüfte EXE und folge dem Assistenten. Ziel ist `%LOCALAPPDATA%\Programs\Whisperless`. Diese Vorabversion hat keine Authenticode-Signatur.

**Nach beiden Wegen** öffne **Whisperless** im Startmenü. Prüfe den Mikrofonzugriff für Desktop-Apps und die Eingabe unter **Audio & Sprache**. Die GTK-Laufzeit und der lokale Helfer sind enthalten. Wähle **Anbieter → Lokal → Tiny → Laden**, dann **Verwenden** und **Prüfen**. Teste ein Diktat in einem leeren Textfeld. Zur Deinstallation beende die App und wähle unter **Installierte Apps** den Eintrag **Whisperless → Deinstallieren**. Das Benutzerprofil bleibt erhalten.

## macOS

### A · Ein Befehl im Terminal

Entpacke **Whisperless-0.1.0-alpha.8-macOS.zip**. Lass das darin liegende **-macos-arm64.zip** geschlossen. Öffne ein Terminal im Ordner mit `install.sh`.

```sh
bash install.sh
```

Das Skript prüft Archiv und App-Signatur und installiert die App in **~/Applications** in deinem Benutzerordner. Öffne im Finder mit **⇧⌘G** den Ordner `~/Applications`. Falls in einem der beiden Programme-Ordner bereits eine App liegt, bleibt sie erhalten. Nutze zum Aktualisieren Weg B.

### B · DMG oder Installer-ZIP im Finder

1. Wähle **Whisperless-0.1.0-alpha.8.dmg** oder **Whisperless-0.1.0-alpha.8-Installer.zip**. Im Download-Ordner prüfst du die Datei mit `shasum -a 256 Whisperless-0.1.0-alpha.8.dmg` beziehungsweise `shasum -a 256 Whisperless-0.1.0-alpha.8-Installer.zip`. Die App ist lokal signiert, die Apple-Notarisierung steht aus.
2. Öffne die DMG oder entpacke das Installer-ZIP. Doppelklicke auf **Whisperless installieren**. Ziehe das Symbol auf **Programme** oder klicke auf den Ordner. Bestätige bei einer älteren Installation den Austausch.
3. Schließe den Installer und wirf gegebenenfalls die DMG aus. Starte **Whisperless** aus dem Programme-Ordner.

**Nach beiden Wegen** erlaube den Mikrofonzugriff. Für direktes Einfügen prüfe **Systemeinstellungen → Datenschutz & Sicherheit → Bedienungshilfen → Whisperless**. Der lokale Helfer ist enthalten. Wähle **Anbieter → Lokal · Open Source → Tiny → Laden & nutzen**. Klicke in ein leeres Textfeld, halte standardmäßig **⌃⌥2**, sprich und lass los. Zum Entfernen beende die App über die Menüleiste und verschiebe die installierte App im Finder in den Papierkorb. Deine Bibliothek bleibt erhalten.


## Aktualisieren

Öffne **Allgemein** und prüfe die [verfügbaren Updates](UPDATES.md).
