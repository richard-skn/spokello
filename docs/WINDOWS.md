[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/WINDOWS.md)

# Spokello für Windows

**[Windows-Setup für 0.1.3 herunterladen](https://github.com/richard-skn/spokello/releases/download/v0.1.3/Spokello-0.1.3-windows-x86_64.exe)** · [Windows-ZIP](https://github.com/richard-skn/spokello/releases/download/v0.1.3/Spokello-0.1.3-Windows.zip) · [Prüfsummen](https://github.com/richard-skn/spokello/releases/download/v0.1.3/SHA256SUMS)

Beide Downloads sind ohne GitHub-Anmeldung verfügbar. Für **Windows 10 oder 11 auf x64** enthält das Setup die GTK-App, die Laufzeit und den CPU-Helfer für lokale Diktate. Es installiert für dein Benutzerkonto unter `%LOCALAPPDATA%\Programs\Whisperless` und legt einen Eintrag im Startmenü an. Du brauchst keine Administratorrechte.

## Installieren und starten

**0.1.3 hat keine Authenticode-Signatur.** Lade die Datei nur aus einer vertrauenswürdigen Quelle. Vergleiche vor dem Öffnen ihre SHA-256-Summe mit einem unabhängig erhaltenen Wert. Die mitgelieferte Prüfsumme allein belegt die Herkunft nicht. Belasse die Schutzfunktionen von Windows aktiviert.

Läuft Spokello bereits, sichere offene Arbeit und wähle **Spokello beenden**. Das gilt auch für den Hintergrundbetrieb. Wähle dann einen der beiden Wege.

### Mit dem Setup-Assistenten

Öffne PowerShell im Downloadordner und zeige die Prüfsumme an.

```powershell
Get-FileHash .\Spokello-0.1.3-windows-x86_64.exe -Algorithm SHA256
```

Öffne die geprüfte EXE per Doppelklick und folge dem Assistenten. Wähle am Ende **Spokello öffnen** oder öffne die App im Startmenü.

### Über das Windows-ZIP

Prüfe die ZIP-Datei mit `Get-FileHash .\Spokello-0.1.3-Windows.zip -Algorithm SHA256`. Wähle **Alle extrahieren** und öffne PowerShell im entpackten Ordner mit `install.cmd` und der EXE.

```powershell
.\install.cmd
```

Das Skript prüft die EXE mit [Get-FileHash](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/get-filehash?view=powershell-5.1), führt das Setup ohne Assistenten aus und wartet auf den Abschluss. Öffne anschließend **Spokello** im Startmenü.

## Diktate und Meetings einrichten

Erlaube in Windows den Mikrofonzugriff für Desktop-Apps. Wähle in Spokello unter **Audio & Sprache** den Eingang und prüfe dort den Pegel.

Für [lokales Diktieren](LOKAL.md#in-der-gtk-app) ist `whisper-cli.exe` enthalten. Wähle unter **Anbieter → Lokal & Open Source** die Aufgabe, etwa **Diktate**, und dann ein Modell. Klicke auf **Laden** und anschließend auf **Verwenden**. Das kleinste Modell **Tiny** benötigt rund 32 MB Speicherplatz. Die Modelle lädst du einzeln. Bei eingerichtetem lokalem Diktatmodell beginnt die App bereits im Hintergrund mit der Prüfung der Datei. Das Mikrofon bleibt dabei aus. Beim Start des Diktats prüft die App erneut, ob die Datei noch zur geprüften Version passt.

Setze den Cursor vor dem Start in das gewünschte Textfeld. Unter **Allgemein** sind **Direkt einfügen** und **Im ursprünglichen Textfeld einfügen** standardmäßig an. Damit kannst du während der Aufnahme und Verarbeitung in eine andere App wechseln. Spokello prüft das zuerst erfasste Fenster und Feld erneut und lässt die aktuelle App im Vordergrund. Ist die zweite Option aus, muss das ursprüngliche Ziel im Vordergrund bleiben.

- Bei unterstützten Unicode- und RichEdit-Feldern vergleicht Spokello Text und Cursor zu Beginn, am Ende und direkt vor dem [Einfügen](https://learn.microsoft.com/en-us/windows/win32/controls/em-replacesel). Bereits eingegebener Text ist erlaubt. Eine Auswahl, ein geschütztes Feld oder eine zu späte erste Prüfung verhindert die direkte Eingabe.
- Eindeutige Chatfelder über UI Automation müssen leer sein, weil [SetValue](https://learn.microsoft.com/en-us/windows/win32/api/uiautomationclient/nf-uiautomationclient-iuiautomationvaluepattern-setvalue) den ganzen Wert ersetzt. Beim Festhalten des Felds prüft Spokello das auch zu Beginn. Es behält das ursprüngliche Objekt und vergleicht zusätzlich die [Feldkennung](https://learn.microsoft.com/en-us/windows/win32/api/uiautomationclient/nf-uiautomationclient-iuiautomationelement-getruntimeid). Ein Fensterwechsel innerhalb derselben App oder ein veränderter Fenstertitel kann die Übergabe verhindern.

Solange das Ziel im Vordergrund ist, vergleicht Spokello bei der letzten Prüfung auch den [Zeitpunkt der letzten Eingabe](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-getlastinputinfo). Im Hintergrund zählen Änderungen am Ziel. Eine Sitzungsunterbrechung stoppt die Übergabe. Die App liest dafür weder Tasten noch Koordinaten. UI Automation [bündelt](https://learn.microsoft.com/en-us/windows/win32/winauto/uiauto-cachingforclients) die Feldmerkmale ohne Text und Verlauf. Zwischen der letzten Prüfung und dem Schreibbefehl können stille Änderungen unbemerkt bleiben. Der Schreibbefehl selbst verwendet keine Zwischenablage. Bei einem Fehler oder unklarem Ergebnis kann Spokello danach den [Text automatisch kopieren](DATEN.md).

Nach dem Einfügen prüft Spokello im selben Feld das ganze Diktat und den Text davor und danach. Bei eindeutiger Einfügestelle darfst du den Cursor danach bewegen oder Text markieren. Bei manchen mehrzeiligen RichEdit-Feldern lassen sich Zeilenumbrüche auf zwei Arten zählen. Dann muss auch die Cursorposition zum Ergebnis passen.

Zeigt ein Chatfeld den Text verzögert an, prüft Spokello das noch leere Feld bis zu viermal. Die letzte Prüfung ist für etwa 300 Millisekunden nach dem Schreibvorgang vorgesehen. Langsame Antworten können länger dauern. Spokello unternimmt nur einen Einfügeversuch. Du sendest die Nachricht selbst ab. **Einfügen nicht bestätigt** kann auch bedeuten, dass du bereits weitergetippt oder das Feld gewechselt hast. Prüfe zuerst das Ziel und [kopiere den Entwurf nur bei Bedarf](UEBERGABE.md).

Für Fenster und Dialoge ermittelt Spokello den [DPI-Wert des jeweiligen Fensters](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-getdpiforwindow). Das mitgelieferte [GTK 4.24.2](https://github.com/GNOME/gtk/blob/4.24.2/gdk/win32/gdkdisplay-win32.c#L1258-L1301) verwendet unter Windows ganze Skalierungsstufen. Spokello ergänzt den fehlenden Anteil für Inhalt und Klickflächen, etwa bei 125 %, 150 % und 175 %. Bei einem Monitorwechsel prüft es die Skalierung erneut.

Beim ersten Öffnen richtet sich das Fenster nach der verfügbaren Arbeitsfläche. Wenn für das normale Fenster einschließlich Rand zu wenig Platz bleibt, öffnet es maximiert. Danach kannst du die Größe selbst ändern. Beim [Wechsel auf einen kleineren Bildschirm](https://docs.gtk.org/gdk4/signal.Surface.enter-monitor.html) oder bei einem Skalierungswechsel kann die App ihre Mindestgröße weiter absenken. Der Aufnahmebalken sitzt mittig über dem unteren Rand der Arbeitsfläche des Zielmonitors. Er ist bei 100 % Skalierung 164 × 58 Pixel groß und hält 24 Pixel Abstand zur Unterkante der Arbeitsfläche. Beide Maße folgen der Windows-Skalierung. Nach dem Loslassen läuft die Welle ohne Zeitanzeige weiter. Etwa einmal je Sekunde prüft die App die Arbeitsfläche des Zielfensters erneut, etwa beim Abdocken. Dabei wechselt er nicht zum neuen Vordergrundfenster.

Die Miniatur im Infobereich ist während der Aufnahme violett. Ihre fünf Balken folgen dem Pegel mit höchstens acht Bildern pro Sekunde. Bei deaktivierten Animationen bleibt die violette Welle ruhig. Ein Klick während der Aufnahme oder Übergabe zieht den Fokus nicht zum Hauptfenster. Wenn der Infobereich beim Start noch fehlt, versucht die App die Anmeldung nach fünf Sekunden erneut. Bei einem [Neustart der Taskleiste](https://learn.microsoft.com/en-us/windows/win32/shell/taskbar) stellt sie die Miniatur wieder her. Der Aufnahmebalken arbeitet unabhängig davon.

**Kurzer Tastendruck zum Beenden.** Windows kann ein [registriertes Kürzel](https://learn.microsoft.com/en-us/windows/win32/inputdev/wm-hotkey) erst melden, wenn du die Taste schon wieder losgelassen hast. Spokello berücksichtigt diese Meldung als Stopp, falls sie zur laufenden Freisprechaufnahme gehört und eine aktuelle Eingabe vorliegt. Daraus startet keine neue Aufnahme. Nach einer erkannten Sperre gelten frühere Tastenmeldungen nicht mehr. Die App verwirft neue Aufnahmebefehle nach mehr als einer halben Sekunde Wartezeit. Bleibt die Leiste bei einer längeren Systemblockade im Aufnahmemodus, drücke dein Kürzel noch einmal oder wähle **Stoppen** im geöffneten Hauptfenster. Ein Klick auf das Wellensymbol öffnet die App erst wieder im Leerlauf. Im lokalen Fenster ordnet die App das Loslassen der ursprünglich gedrückten Taste zu, auch wenn Umschalt inzwischen ein anderes Zeichen erzeugt. Verliert das Fenster den Fokus, wird nur eine dort lokal gehaltene Taste freigegeben.

Die App fragt die Windows-Sitzung beim Start ab. Eine erkannte Sperre oder Trennung stoppt die Aufnahme, verwirft flüchtige Entwürfe, räumt Testtexte und Rettungskopien auf und widerruft das Einfügeziel. Beim Entsperren prüft Spokello die Sitzung neu. Eine alte Tastenfreigabe darf kein neues Diktat beenden. Ein Tastendruck während einer Schlüsselprüfung oder erneuten Transkription schaltet das nächste Diktat nicht versehentlich aus.

Für kurze Sperren verwendet die App [Windows-Sitzungsmeldungen](https://learn.microsoft.com/en-us/windows/win32/termserv/wm-wtssession-change). Ist der Dienst beim Anmelden noch nicht bereit, versucht Spokello die Registrierung auch im Hintergrund erneut. Ohne Meldung kann eine kurze Sperre zwischen den regelmäßigen Prüfungen unentdeckt bleiben. Bei einem Start ohne ermittelbaren Sitzungsstatus bleibt die lokale Bibliothek zugänglich. Aufnehmen und Einfügen setzen eine bestätigte aktive Sitzung voraus.

Hole vor der Aufnahme eines [Meetings](MEETINGS.md#meetings-in-gtk) die Zustimmung aller Beteiligten ein. **Systemton** nimmt bei einer manuellen Aufnahme auch die Standardausgabe auf. Darüber können Benachrichtigungen, andere Apps und weitere Windows-Sitzungen zu hören sein. Automatische Aufnahmen bleiben auf das freigegebene Mikrofon beschränkt.

### Hintergrundbetrieb und Autostart

Unter **Allgemein** steuerst du zwei Funktionen getrennt.

- **Im Hintergrund aktiv** hält die App nach dem Schließen des Fensters verfügbar. Öffne sie im Leerlauf über das kleine Wellensymbol im Infobereich oder über das Startmenü. Windows kann das Symbol unter den ausgeblendeten Symbolen anzeigen. **Spokello beenden** beendet auch den Hintergrundbetrieb.
- **Bei Anmeldung starten** registriert die installierte Programmdatei mit `--background` unter `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`.

### Sprache des Installers und der App

Das [Setup](../linux/packaging/windows/languages.nsh) übernimmt die Windows-Sprache. In der App kannst du die Sprache anschließend unter **Allgemein → App-Sprache** wählen. Windows- und GTK-Standarddialoge können weiterhin der Systemsprache folgen. Wähle vor einer [Rückkehr zu Alpha 9](DATEN.md#sprache-und-rückkehr-zu-alpha-9) ausdrücklich Deutsch.

## Aktualisieren und entfernen

Wenn du zu einer Version ohne **Im ursprünglichen Textfeld einfügen** zurückkehrst, schalte die Option vorher unter **Allgemein** wieder ein. In der Standardeinstellung entfällt der zusätzliche Eintrag in `desktop.json`. Ältere Versionen können die Einstellungen sonst nicht laden.

Öffne **Allgemein** und lass **Privater GitHub-Zugriff** ausgeschaltet. [Öffentliche Updates](UPDATES.md#ohne-anmeldung-aktualisieren) funktionieren ohne GitHub-Konto und ohne GitHub CLI. Mit **Prüfen** startest du die Suche sofort. Bei aktivierter Option **Updates automatisch laden** prüft die App beim Start und danach etwa alle sechs Stunden.

Der gemeinsame [Update-Code](../crates/core/src/update.rs) prüft die P-256-Signatur des Manifests und die Prüfsumme des Pakets. Vor dem Start lässt [die GTK-App](../linux/src/updates.rs) die lokale Kopie erneut prüfen. Sichere offene Arbeit und wähle **Installieren**. Bei eingeschalteter Automatik kann ein vorbereitetes Update auch beim regulären Beenden starten, wenn die App nicht beschäftigt ist. Beide Wege verwenden `/S /UPDATE` und akzeptieren nur eine höhere Buildnummer.

### Wenn die Installation unterbrochen wird

Das [Setup](../linux/packaging/windows/setup.nsi) entpackt die neue Version zunächst in den benachbarten Ordner `Whisperless.new` und prüft den Programmstart mit `--version`. Danach wartet es bis zu 30 Sekunden, bis Windows die installierte EXE freigibt. Es beendet keine Prozesse zwangsweise. Bei **Spokello ist noch aktiv** beende die App über das App-Menü und versuche es erneut.

Das Setup benennt den bisherigen Ordner vor dem Austausch in `Whisperless.previous.<Build>` um. Scheitert der Austausch oder die Registrierung, versucht es die vorherige Version wiederherzustellen. Nach Erfolg entfernt es aus der Sicherung nur bekannte Paketdateien. Hinzugefügte Dateien können dort zurückbleiben.

Bei einem Stromausfall, einer gesperrten Datei oder einer fehlgeschlagenen Wiederherstellung können Arbeitsordner übrig bleiben.

1. Beende Spokello und sichere die beteiligten Ordner unter `%LOCALAPPDATA%\Programs`.
2. Vergleiche `Whisperless.version` der vorherigen Kopie mit `DisplayVersion` und die Buildnummer mit `Build` unter `HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\app.whisperless.Desktop`. Kontrolliere, ob `InstallLocation` auf den ursprünglichen Installationsordner zeigt.
3. Nur wenn der Zielordner fehlt und die Zuordnung stimmt, verschiebe die vorherige Installation zurück nach `%LOCALAPPDATA%\Programs\Whisperless`. Überschreibe keinen belegten Ordner. Bei unklarer Zuordnung bewahre die Sicherungen auf.

### Deinstallieren

Entferne bei Bedarf gespeicherte Anbieterzugänge vorab in der App. Beende Spokello und wähle in Windows **Installierte Apps → Spokello → Deinstallieren**.

Die Deinstallation entfernt die registrierte Installation, den zugehörigen Startmenüeintrag und den exakt passenden Autostartwert. Sie bewahrt zusätzliche Dateien sowie das Profil unter `%LOCALAPPDATA%\Whisperless` mit Bibliothek, Einstellungen, Modellen und Updates. Gespeicherte Anbieterzugänge bleiben in der Windows-Anmeldeinformationsverwaltung.

## Paket bauen

Baue die [GTK-App](../linux/Cargo.toml) im Release-Profil für `x86_64-pc-windows-gnu`. [GTK für Windows](https://www.gtk.org/docs/installations/windows/) und [MSYS2 UCRT64](https://packages.msys2.org/packages/mingw-w64-ucrt-x86_64-gtk4) liefern die Laufzeit. 0.1.3 nutzt GTK 4.24.2, GLib 2.90.3, Adwaita und hicolor, Fontconfig, libthai und die Übersetzungskataloge aus MSYS2. Die App-Texte sind im Programm enthalten. Zusätzlich übernimmt der [Paketierer](../scripts/package-desktop-windows.py) aus der Laufzeit die deutschen Kataloge und verfügbare Übersetzungen für GTK, GLib und GdkPixbuf. Ein lokaler Pfad im erkannten Übersetzer-Metadatenfeld `X-Poedit-Basepath` wird nur in der Paketkopie neutralisiert. Für die Datei gilt anschließend dieselbe Prüfung wie für die übrige Laufzeit. Die Laufzeit muss auch die Lizenztexte unter `share/licenses` enthalten.

Der Paketbau benötigt Python 3, Cargo für den lokalen Lizenzbericht, `objdump` mit PE-Unterstützung, `glib-compile-schemas`, `7zz` oder `7z` und `rsvg-convert` beziehungsweise auf macOS `sips`. Für das Setup den Compiler und die x64-Module aus demselben [MSYS2-NSIS-Paket](https://packages.msys2.org/packages/mingw-w64-ucrt-x86_64-nsis) verwenden. Für 0.1.3 kam NSIS 3.13-2 mit `amd64-unicode`, `NSIS_MAX_STRLEN=8192` und `NSIS_CONFIG_LOG=yes` zum Einsatz. Unterschiedliche Puffergrößen von Compiler und Modulen können einen Installer erzeugen, der erst beim Start abstürzt. Beim Cross-Build muss der Host-Compiler dieselben Einstellungen haben und `NSISDIR` auf die passenden NSIS-Ressourcen zeigen.

Für den Schließen-Button des Update-Hinweises braucht die GTK-Laufzeit das Adwaita-Symbol `share/icons/Adwaita/symbolic/ui/window-close-symbolic.svg`. Beim Bereinigen einer alten Installation berücksichtigt das Setup diesen Pfad erst ab Build 12. Ab Build 13 gilt derselbe Schutz für das Protokollsymbol `share/icons/Adwaita/symbolic/status/dialog-information-symbolic.svg`.

Setze vor dem Kompilieren `WINDRES` auf den MinGW-Ressourcencompiler und `SPOKELLO_ICON` auf den absoluten Pfad einer regulären `Spokello.ico`. Das [Buildskript](../linux/build.rs) bettet Dateibeschreibung und Buildnummer ein. Die Paketprüfung kontrolliert beide Angaben. Erzeuge die sieben Symbolgrößen wie im [Paketierer](../scripts/package-desktop-windows.py).

Führe die Befehle in einer eingerichteten UCRT64-Umgebung im Projektordner mit dem [vorbereiteten Helfer](#lokalen-helfer-mitliefern) aus. Für Cargo müssen die Buildpfade wie im [Arch-Paketbau](../scripts/package-arch.py) anonymisiert werden.

```sh
export CARGO_TARGET_DIR="$PWD/target/windows-build"
export RUSTFLAGS="--remap-path-prefix=$HOME=~ --remap-path-prefix=$PWD=."
cargo build --locked --release --manifest-path linux/Cargo.toml \
  --target x86_64-pc-windows-gnu --bin spokello-gtk
cargo build --locked --release --manifest-path crates/library/Cargo.toml \
  --target x86_64-pc-windows-gnu --bin spokello-mcp
python3 scripts/package-desktop-windows.py \
  --gtk "$CARGO_TARGET_DIR/x86_64-pc-windows-gnu/release/spokello-gtk.exe" \
  --mcp "$CARGO_TARGET_DIR/x86_64-pc-windows-gnu/release/spokello-mcp.exe" \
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
