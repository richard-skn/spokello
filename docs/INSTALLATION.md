[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/INSTALLATION.md)

# Whisperless installieren

**[Desktop Alpha 9 herunterladen](https://github.com/richard-skn/whisperless/releases/tag/v0.1.0-alpha.9) · Version 0.1.0-alpha.9 · Build 9.** Die Installationsdateien stehen unter **Assets**. Du brauchst im Browser kein GitHub-Konto. Die veröffentlichten Desktop-Pakete haben deutsche Menüs. Die Sprachauswahl für die Oberfläche gehört zum nächsten Build.

Nutzt du bereits Alpha 8, kannst du in **Allgemein** [nach Updates suchen](UPDATES.md#ohne-anmeldung-aktualisieren). Für [Android ab 12](ANDROID.md) gibt es eine eigene APK der Alpha 8.

| Dein System | A · Ein Befehl nach dem Entpacken | B · Einzelne Installationsdatei |
| --- | --- | --- |
| [Linux](#linux) · x86_64 | `Whisperless-0.1.0-alpha.9-Linux.zip` → `bash install.sh` | Arch oder Omarchy **.pkg.tar.zst**, Debian 13 **.deb**, Fedora 44 **.rpm** |
| [Windows](#windows) · 10 oder 11, x64 | `Whisperless-0.1.0-alpha.9-Windows.zip` → `.\install.cmd` | **.exe** mit Setup-Fenster |
| [macOS](#macos) · ab 14, Apple Silicon | `Whisperless-0.1.0-alpha.9-macOS.zip` → `bash install.sh` | **.dmg** oder **-Installer.zip** |

**Vor der Installation** sichere wichtige Notizen und beende die laufende App vollständig. Wähle pro System einen Weg. Vergleiche vor dem Entpacken oder Öffnen den SHA-256-Wert der gewählten Datei mit den [Prüfsummen des Releases](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.9/SHA256SUMS). Ein unabhängiger Vergleichswert gibt dir zusätzliche Sicherheit über die Herkunft. Bei einer Abweichung oder Systemsperre brich ab und lass die Schutzfunktionen aktiviert.

Für Weg A entpackst du das **gesamte System-ZIP** in einen neuen Ordner und öffnest dort ein Terminal. Lass die Dateien nebeneinander liegen. Das Skript prüft die enthaltene Programmdatei vor der Installation. Du brauchst dafür weder GitHub-Anmeldung noch Compiler. Unter Linux kann die Paketverwaltung Abhängigkeiten aus dem Netz laden. Bei Weg B reicht die passende einzelne Datei.

So zeigst du die ZIP-Prüfsumme vor dem Entpacken an. Öffne das Terminal im Download-Ordner und verwende die Zeile für dein System.

| System | Befehl |
| --- | --- |
| Linux | `sha256sum Whisperless-0.1.0-alpha.9-Linux.zip` |
| Windows PowerShell | `Get-FileHash .\Whisperless-0.1.0-alpha.9-Windows.zip -Algorithm SHA256` |
| macOS | `shasum -a 256 Whisperless-0.1.0-alpha.9-macOS.zip` |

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

Öffne den entpackten Ordner **Whisperless-0.1.0-alpha.9-Linux**. In vielen Dateimanagern geht das mit Rechtsklick auf die freie Fläche und **Im Terminal öffnen**. Prüfe mit `ls`, ob du `install.sh` und die drei Paketdateien siehst. Starte als normaler Benutzer.

```sh
bash install.sh
```

Das Skript wählt anhand von System und Architektur genau ein Paket, prüft die Datei und ruft Pacman, APT oder DNF mit `sudo` auf. Prüfe den Vorschlag der Paketverwaltung und bestätige ihn. Das Passwort ist beim Tippen normalerweise unsichtbar. Die beiden übrigen Paketdateien brauchst du nicht. Weiter mit [Start und erstem Diktat](#start-und-erstes-diktat).

### B · Ein Paket von Hand installieren

Öffne das Terminal im Ordner mit dem Download. Wähle **nur den Block deiner Distribution**. Die erste Zeile zeigt die Prüfsumme. Vergleiche sie vor der zweiten Zeile. Die Paketdateien bleiben gepackt. Falls dein grafischer Paketmanager das Format unterstützt, kannst du das geprüfte Paket auch darin öffnen und **Installieren** wählen. Die Alpha-Pakete haben keine eigene Distributionssignatur.

**Arch Linux oder Omarchy** · `whisperless-0.1.0alpha.9-1-x86_64.pkg.tar.zst`

```sh
sha256sum ./whisperless-0.1.0alpha.9-1-x86_64.pkg.tar.zst
sudo pacman -U ./whisperless-0.1.0alpha.9-1-x86_64.pkg.tar.zst
```

**Debian 13** · `whisperless_0.1.0-alpha.9-1_amd64.deb`

```sh
sha256sum ./whisperless_0.1.0-alpha.9-1_amd64.deb
sudo apt install ./whisperless_0.1.0-alpha.9-1_amd64.deb
```

**Fedora 44** · `whisperless-0.1.0-alpha.9-1.x86_64.rpm`

```sh
sha256sum ./whisperless-0.1.0-alpha.9-1.x86_64.rpm
sudo dnf install ./whisperless-0.1.0-alpha.9-1.x86_64.rpm
```

### Start und erstes Diktat

1. Öffne **Whisperless** im App-Menü oder starte `/usr/bin/whisperless-gtk` ohne sudo. Mit `/usr/bin/whisperless-gtk --version` prüfst du die Installation. Die Ausgabe soll **Whisperless 0.1.0-alpha.9 · GTK 4** enthalten. Die Kommandozeile `whisperless-cli` ist schon dabei.
2. Prüfe unter **Audio & Sprache** dein Mikrofon. Ein unabhängiger fünfsekündiger Pegeltest ist mit `/usr/bin/whisperless-cli mic test` möglich. Du brauchst eine entsperrte grafische Sitzung mit Benutzer-D-Bus, logind und laufendem PipeWire samt Sitzungsmanager.
3. Die Desktop-Pakete enthalten den CPU-Helfer für [lokale Erkennung](LOKAL.md#in-der-gtk-app). Unter **Anbieter → Lokal & Open Source** wählst du die Aufgabe, zum Beispiel **Diktate**. Lade **Tiny** (rund 32 MB) und klicke auf **Verwenden**. Die Auswahl wechselt erst nach erfolgreicher Prüfung.
4. **Alternativ** kannst du unter **Anbieter** einen Cloud-Dienst mit deinem eigenen Schlüssel einrichten. Dafür muss ein Secret Service entsperrt sein. Der Dienst erhält die Aufnahme und kann Kosten berechnen.
5. Sprich einen kurzen Satz im Fenster. Richte dann unter **Tastenkürzel** eine freie Kombination ein und probiere sie in einem leeren Textfeld aus. Falls die Ziel-App das Einfügen nicht unterstützt, kopiere den Text aus der Übersicht.

### Hyprland, Hintergrundbetrieb und Fehlerhilfe

- **Für den Hintergrundbetrieb** schalte **Allgemein → Im Hintergrund aktiv** ein und schließe das Fenster. Alternativ startet `whisperless-gtk --background` die App direkt im Hintergrund. Unter Hyprland prüfe bei **Tastenkürzel**, ob die globalen Kürzel aktiv sind. Auf anderen Desktops hängt das vom GlobalShortcuts-Portal ab.
- **Beim Anmelden** ist kein Autostart voreingestellt. In Sitzungen mit XDG-Autostart kannst du **Bei Anmeldung starten** aktivieren. Bei Hyprland kannst du stattdessen `/usr/bin/whisperless-gtk --background` in deiner persönlichen Startkonfiguration verwenden. Nutze nur einen Startweg. Mit `whisperless-gtk --quit` beendest du die App ganz.
- **Kein Fenster oder nur die alte CLI?** Starte `/usr/bin/whisperless-gtk` im Terminal. Mit `command -v whisperless` erkennst du, ob eine frühere Installation im Suchpfad Vorrang hat. Prüfe Paket und Version, falls die GTK-Datei fehlt.
- **Kein Pegel?** Kontrolliere bei WirePlumber mit `wpctl status` die Eingänge. Wähle in Whisperless das Mikrofon anstelle eines Monitors für den Systemton. Bei fehlenden Bibliotheken prüfe die Distribution und die regulären Paketquellen. Erzwinge keine Installation.
- **Zum Entfernen** schalte den gewählten Autostart aus und beende die App. Verwende je nach System `sudo pacman -R whisperless`, `sudo apt remove whisperless` oder `sudo dnf remove whisperless`. Prüfe die vorgeschlagenen Änderungen. Persönliche Daten und Schlüssel bleiben separat gespeichert.

### Helfer für Debian und Fedora

Die Desktop-Pakete der Alpha 9 installieren `/usr/lib/whisperless/whisper-cli`. Die Modelle lädst du separat. Mit `whisperless-cli models` kannst du prüfen, ob der Helfer verfügbar ist. Für eigene Builds ohne Helfer siehe [Linux-Paketbau](LINUX.md#desktop-pakete-selbst-bauen).

## Windows

### A · Ein Befehl in PowerShell

Entpacke **Whisperless-0.1.0-alpha.9-Windows.zip** mit **Alle extrahieren**. Öffne den Ordner mit `install.cmd` und der EXE im Terminal. Verwende dein normales Benutzerkonto.

```powershell
.\install.cmd
```

Das Skript prüft die EXE mit [Get-FileHash](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/get-filehash?view=powershell-5.1), führt das Setup ohne Assistenten aus und wartet auf das Ergebnis. Bei einem Fehler beende auch eine eventuell im Hintergrund laufende App. Der manuelle Weg zeigt den Installationsdialog.

### B · Setup per Doppelklick

1. Lade **Whisperless-0.1.0-alpha.9-windows-x86_64.exe**. Prüfe in PowerShell im Download-Ordner die Summe mit `Get-FileHash .\Whisperless-0.1.0-alpha.9-windows-x86_64.exe -Algorithm SHA256`.
2. Öffne die geprüfte EXE und folge dem Assistenten. Ziel ist `%LOCALAPPDATA%\Programs\Whisperless`. Die Alpha 9 hat keine Authenticode-Signatur.

**Nach beiden Wegen** öffne **Whisperless** im Startmenü. Prüfe den Mikrofonzugriff für Desktop-Apps und die Eingabe unter **Audio & Sprache**. Die GTK-Laufzeit und der lokale Helfer sind enthalten. Wähle **Anbieter → Lokal & Open Source → Diktate**. Lade **Tiny** und wähle **Verwenden**. Probiere ein Diktat in einem leeren Textfeld aus. Zur Deinstallation beende die App und wähle unter **Installierte Apps** den Eintrag **Whisperless → Deinstallieren**. Das Benutzerprofil bleibt erhalten.

## macOS

Für die erste Installation genügt die DMG aus dem [Release von Alpha 9](https://github.com/richard-skn/whisperless/releases/tag/v0.1.0-alpha.9). Das direkte ZIP mit der Endung `-macos-arm64.zip` dient dem Updater und dem Installationsskript. Die App ist lokal signiert und noch nicht von Apple notarisiert.

### A · Ein Befehl im Terminal

Entpacke **Whisperless-0.1.0-alpha.9-macOS.zip**. Lass das darin liegende **-macos-arm64.zip** geschlossen. Öffne ein Terminal im Ordner mit `install.sh`.

```sh
bash install.sh
```

Das Skript prüft Archiv und App-Signatur und installiert Whisperless im Ordner **Programme** deines Benutzerordners. Öffne im Finder mit **⇧⌘H** den Benutzerordner und wähle **Programme**. Falls im persönlichen oder systemweiten Programme-Ordner schon eine Kopie liegt, bleibt diese erhalten. Nutze zum Aktualisieren Weg B.

### B · DMG oder Installer-ZIP im Finder

1. Wähle **Whisperless-0.1.0-alpha.9.dmg** oder **Whisperless-0.1.0-alpha.9-Installer.zip**. Im Download-Ordner prüfst du die Datei mit `shasum -a 256 Whisperless-0.1.0-alpha.9.dmg` beziehungsweise `shasum -a 256 Whisperless-0.1.0-alpha.9-Installer.zip`. Die App ist lokal signiert, die Apple-Notarisierung steht aus.
2. Öffne die DMG oder entpacke das Installer-ZIP. Doppelklicke auf **Whisperless installieren**. Ziehe das Symbol auf **Programme** oder klicke auf den Ordner. Bestätige bei einer älteren Installation den Austausch.
3. Schließe den Installer und wirf gegebenenfalls die DMG aus. Starte **Whisperless** aus dem Programme-Ordner.

**Nach beiden Wegen** erlaube den Mikrofonzugriff. In Alpha 9 findest du die Übersicht unter **Berechtigungen**, im nächsten Build unter **Allgemein**. Für direktes Einfügen prüfe **Systemeinstellungen → Datenschutz & Sicherheit → Bedienungshilfen → Whisperless**. Der lokale Helfer ist enthalten. In der Einrichtung wählst du **Tiny → Laden & nutzen**. Im regulären Fenster unter **Anbieter → Lokal · Open Source** sind Download und Zuweisung getrennt. Klicke in ein leeres Textfeld, halte standardmäßig **⌃⌥2**, sprich und lass los. Zum Entfernen beende die App über die Menüleiste und verschiebe die installierte App im Finder in den Papierkorb. Deine Bibliothek bleibt erhalten.

## Spätere Updates

Ab Desktop Alpha 8 kann Whisperless [signierte Updates](UPDATES.md) ohne Anmeldung laden. Ältere Ausgaben aktualisierst du einmal manuell. Auf dem Mac kann die App ein vorbereitetes Update beim vollständigen Beenden installieren. Die separate Linux-Kommandozeile hat keinen eigenen Updater.
