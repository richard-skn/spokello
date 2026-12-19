[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/WINDOWS.md)

# Whisperless für Windows

**[Windows-Setup für Alpha 9 herunterladen](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.9/Whisperless-0.1.0-alpha.9-windows-x86_64.exe)** · [Windows-ZIP](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.9/Whisperless-0.1.0-alpha.9-Windows.zip) · [Prüfsummen](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.9/SHA256SUMS)

Beide Downloads sind ohne GitHub-Anmeldung verfügbar. Für **Windows 10 oder 11 auf x64** enthält das Setup die GTK-App, die Laufzeit und den CPU-Helfer für lokale Diktate. Es installiert für dein Benutzerkonto unter `%LOCALAPPDATA%\Programs\Whisperless` und legt einen Eintrag im Startmenü an. Du brauchst keine Administratorrechte.

## Installieren und starten

**Alpha 9 hat keine Authenticode-Signatur.** Lade die Datei nur aus einer vertrauenswürdigen Quelle. Vergleiche vor dem Öffnen ihre SHA-256-Summe mit einem unabhängig erhaltenen Wert. Die mitgelieferte Prüfsumme allein belegt die Herkunft nicht. Belasse die Schutzfunktionen von Windows aktiviert.

Läuft Whisperless bereits, sichere offene Arbeit und wähle **Whisperless beenden**. Das gilt auch für den Hintergrundbetrieb. Wähle dann einen der beiden Wege.

### Mit dem Setup-Assistenten

Öffne PowerShell im Downloadordner und zeige die Prüfsumme an.

```powershell
Get-FileHash .\Whisperless-0.1.0-alpha.9-windows-x86_64.exe -Algorithm SHA256
```

Öffne die geprüfte EXE per Doppelklick und folge dem Assistenten. Wähle am Ende **Whisperless öffnen** oder öffne die App im Startmenü.

### Über das Windows-ZIP

Prüfe die ZIP-Datei mit `Get-FileHash .\Whisperless-0.1.0-alpha.9-Windows.zip -Algorithm SHA256`. Wähle **Alle extrahieren** und öffne PowerShell im entpackten Ordner mit `install.cmd` und der EXE.

```powershell
.\install.cmd
```

Das Skript prüft die EXE mit [Get-FileHash](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/get-filehash?view=powershell-5.1), führt das Setup ohne Assistenten aus und wartet auf den Abschluss. Öffne anschließend **Whisperless** im Startmenü.

## Diktate und Meetings einrichten

Erlaube in Windows den Mikrofonzugriff für Desktop-Apps. Wähle in Whisperless unter **Audio & Sprache** den Eingang und prüfe dort den Pegel.

Für [lokales Diktieren](LOKAL.md#in-der-gtk-app) ist `whisper-cli.exe` enthalten. Wähle unter **Anbieter → Lokal & Open Source** die Aufgabe, etwa **Diktate**, und dann ein Modell. Klicke auf **Laden** und anschließend auf **Verwenden**. Das kleinste Modell **Tiny** benötigt rund 32 MB Speicherplatz. Die Modelle lädst du einzeln.

Probiere das Diktieren in einem leeren Textfeld aus. Whisperless kann in geeignete klassische Windows-Textfelder direkt einfügen. Bei unklarem Ziel bleibt der Text zum Kopieren in der App.

Hole vor der Aufnahme eines [Meetings](MEETINGS.md#meetings-in-gtk) die Zustimmung aller Beteiligten ein. **Systemton** nimmt bei einer manuellen Aufnahme auch die Standardausgabe auf. Darüber können Benachrichtigungen, andere Apps und weitere Windows-Sitzungen zu hören sein. Automatische Aufnahmen bleiben auf das freigegebene Mikrofon beschränkt.

### Hintergrundbetrieb und Autostart

Unter **Allgemein** steuerst du zwei Funktionen getrennt.

- **Im Hintergrund aktiv** hält die App nach dem Schließen des Fensters verfügbar. Über das Startmenü öffnest du sie erneut. **Whisperless beenden** beendet auch den Hintergrundbetrieb.
- **Bei Anmeldung starten** registriert die installierte Programmdatei mit `--background` unter `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`.

## Aktualisieren und entfernen

Öffne **Allgemein** und lass **Privater GitHub-Zugriff** ausgeschaltet. In Alpha 8 heißt der Schalter **Privates GitHub-Repository**. [Öffentliche Updates](UPDATES.md#ohne-anmeldung-aktualisieren) funktionieren ohne GitHub-Konto und ohne GitHub CLI. Mit **Prüfen** startest du die Suche sofort. Bei aktivierter Option **Updates automatisch laden** prüft die App beim Start und danach etwa alle sechs Stunden.

Der gemeinsame [Update-Code](../crates/core/src/update.rs) prüft die P-256-Signatur des Manifests und die Prüfsumme des Pakets. Vor dem Start lässt [die GTK-App](../linux/src/updates.rs) die lokale Kopie erneut prüfen. Sichere offene Arbeit und wähle **Installieren**. Bei eingeschalteter Automatik kann ein vorbereitetes Update auch beim regulären Beenden starten, wenn die App nicht beschäftigt ist. Beide Wege verwenden `/S /UPDATE` und akzeptieren nur eine höhere Buildnummer.

### Wenn die Installation unterbrochen wird

Das [Setup](../linux/packaging/windows/setup.nsi) entpackt die neue Version zunächst in den benachbarten Ordner `Whisperless.new` und prüft den Programmstart mit `--version`. Danach wartet es bis zu 30 Sekunden, bis Windows die installierte EXE freigibt. Es beendet keine Prozesse zwangsweise. Bei **Whisperless ist noch aktiv** beende die App über das App-Menü und versuche es erneut.

Das Setup benennt den bisherigen Ordner vor dem Austausch in `Whisperless.previous.<Build>` um. Scheitert der Austausch oder die Registrierung, versucht es die vorherige Version wiederherzustellen. Nach Erfolg entfernt es aus der Sicherung nur bekannte Paketdateien. Hinzugefügte Dateien können dort zurückbleiben.

Bei einem Stromausfall, einer gesperrten Datei oder einer fehlgeschlagenen Wiederherstellung können Arbeitsordner übrig bleiben.

1. Beende Whisperless und sichere die beteiligten Ordner unter `%LOCALAPPDATA%\Programs`.
2. Vergleiche `Whisperless.version` der vorherigen Kopie mit `DisplayVersion` und die Buildnummer mit `Build` unter `HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\app.whisperless.Desktop`. Kontrolliere, ob `InstallLocation` auf den ursprünglichen Installationsordner zeigt.
3. Nur wenn der Zielordner fehlt und die Zuordnung stimmt, verschiebe die vorherige Installation zurück nach `%LOCALAPPDATA%\Programs\Whisperless`. Überschreibe keinen belegten Ordner. Bei unklarer Zuordnung bewahre die Sicherungen auf.

### Deinstallieren

Entferne bei Bedarf gespeicherte Anbieterzugänge vorab in der App. Beende Whisperless und wähle in Windows **Installierte Apps → Whisperless → Deinstallieren**.

Die Deinstallation entfernt die registrierte Installation, den zugehörigen Startmenüeintrag und den exakt passenden Autostartwert. Sie bewahrt zusätzliche Dateien sowie das Profil unter `%LOCALAPPDATA%\Whisperless` mit Bibliothek, Einstellungen, Modellen und Updates. Gespeicherte Anbieterzugänge bleiben in der Windows-Anmeldeinformationsverwaltung.

## Paket bauen

Baue die [GTK-App](../linux/Cargo.toml) im Release-Profil für `x86_64-pc-windows-gnu`. [GTK für Windows](https://www.gtk.org/docs/installations/windows/) und [MSYS2 UCRT64](https://packages.msys2.org/packages/mingw-w64-ucrt-x86_64-gtk4) liefern die Laufzeit. Alpha 9 nutzt GTK 4.24.2, GLib 2.90.2, Adwaita und hicolor, Fontconfig, libthai und die deutschen Übersetzungskataloge. Die Laufzeit muss auch die Lizenztexte unter `share/licenses` enthalten.

Der Paketbau benötigt Python 3, Cargo für den lokalen Lizenzbericht, `objdump` mit PE-Unterstützung, `glib-compile-schemas`, `7zz` oder `7z` und `rsvg-convert` beziehungsweise auf macOS `sips`. Für das Setup den Compiler und die x64-Module aus demselben [MSYS2-NSIS-Paket](https://packages.msys2.org/packages/mingw-w64-ucrt-x86_64-nsis) verwenden. Für Alpha 9 kam NSIS 3.13-2 mit `amd64-unicode`, `NSIS_MAX_STRLEN=8192` und `NSIS_CONFIG_LOG=yes` zum Einsatz. Unterschiedliche Puffergrößen von Compiler und Modulen können einen Installer erzeugen, der erst beim Start abstürzt. Beim Cross-Build muss der Host-Compiler dieselben Einstellungen haben und `NSISDIR` auf die passenden NSIS-Ressourcen zeigen.

Führe die Befehle in einer eingerichteten UCRT64-Umgebung im Projektordner mit dem [vorbereiteten Helfer](#lokalen-helfer-mitliefern) aus. Für Cargo müssen die Buildpfade wie im [Arch-Paketbau](../scripts/package-arch.py) anonymisiert werden.

```sh
export CARGO_TARGET_DIR="$PWD/target/windows-build"
export RUSTFLAGS="--remap-path-prefix=$HOME=~ --remap-path-prefix=$PWD=."
cargo build --locked --release --manifest-path linux/Cargo.toml \
  --target x86_64-pc-windows-gnu --bin whisperless-gtk
python3 scripts/package-desktop-windows.py \
  --gtk "$CARGO_TARGET_DIR/x86_64-pc-windows-gnu/release/whisperless-gtk.exe" \
  --local-whisper target/windows-whisper \
  --runtime /ucrt64 --out target/windows-desktop
```

Der [Paketbau](../scripts/package-desktop-windows.py) akzeptiert mit `--notices` auch einen für das Windows-Ziel vorab erzeugten Bericht aus [desktop-notices.py](../scripts/desktop-notices.py). Er prüft die Architektur und rekursiven DLL-Importe, kompiliert GTK-Schemas, übernimmt die im Quellcode verwendeten Symbole und erzeugt `ThirdPartyNotices.txt`. Das Ergebnis wird mit 7-Zip erneut entpackt und mit den Eingabedateien verglichen. Bei abweichenden vorhandenen Artefakten ein neues Ausgabeverzeichnis verwenden.

Vor externer Verteilung die Lizenz- und Quelltextpflichten sämtlicher mitgelieferter Bibliotheken prüfen. Dies betrifft unter anderem die über Cairo und TIFF eingebundenen Komponenten LZO und JBIG-KIT. Windows-Signierung, Freigabe des Update-Manifests und Veröffentlichung sind getrennte Schritte.

### Lokalen Helfer mitliefern

Auf einem Mac mit Apple Silicon und den Command Line Tools baut [build-local-whisper-windows.sh](../scripts/build-local-whisper-windows.sh) den x64-Helfer offline. Dafür müssen die beiden Archive aus dem [Mac-Build](LOKAL.md#mac-helfer-bauen-und-prüfen) in `target/local-whisper/` liegen und das [Zig-Archiv 0.17.1](../scripts/linux-tools.py) in `target/arch-cross/zig.tar.xz`. Das Skript prüft jedes Archiv per SHA-256 und entpackt es temporär. Whisper, ggml und die C++-Laufzeit sind statisch eingebunden. Die Erkennung läuft auf der CPU und setzt weder AVX noch eine GPU voraus.

```sh
./scripts/build-local-whisper-windows.sh target/windows-whisper
```

Das Ziel muss neu sein. Bei getrennten Build-Rechnern den erzeugten Ordner vollständig auf den Paketbau-Rechner übertragen. Mit `--local-whisper` vergleicht der Paketbau die Dateien mit `SHA256SUMS` und prüft Architektur, Programmtyp, Versionsmerkmale, DLL-Importe und Lizenzhinweise. Das Setup installiert `whisper-cli.exe` und `WhisperNotices.txt` neben der GTK-App. Es enthält keine Modelle. Lass die Option nur weg, wenn der Build bewusst auf lokale Erkennung verzichten soll.
