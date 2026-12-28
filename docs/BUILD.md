[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/BUILD.md)

# Spokello auf dem Mac bauen

Spokello 0.1.5 läuft auf einem Mac mit **Apple Silicon und macOS 14 oder neuer**. Für eine fertige App folge der [Installationsanleitung](INSTALLATION.md). Zum Selbstbauen brauchst du die Apple Command Line Tools mit Swift, macOS-SDK und Python 3 sowie Rust über `rustup` in `$HOME/.cargo/bin`. Die [Toolchain](../rust-toolchain.toml) legt Rust 1.100.1 fest. Der Mac-Build verwendet Swift 6.4.2 im Sprachmodus Swift 5.

Führe die Befehle im Projektverzeichnis aus. Behalte die mitgelieferte `Cargo.lock` bei. Cargo lädt fehlende Pakete beim ersten Build. Zum Bauen brauchst du weder einen API-Schlüssel noch Mikrofonzugriff.

## Lokale App

```sh
./scripts/build.sh debug
./scripts/build.sh release
```

Ohne Argument entsteht der Debug-Build. Die Ausgaben liegen getrennt unter `dist/debug/Spokello.app` und `dist/release/Spokello.app`. Das Skript baut den Rust-Kern mit `cargo build --locked`, bindet ihn über [Bridge.h](../macOS/Bridge.h) an Swift und prüft die Signatur einschließlich der Hilfsprogramme. Der neue Build ersetzt erst nach der Prüfung die bisherige Projektkopie. Eine installierte App in `Programme` bleibt unberührt.

Die Paketversion stammt aus [crates/core/Cargo.toml](../crates/core/Cargo.toml). In der App enthält der Schlüssel `WhisperlessVersion` die volle Version, `CFBundleShortVersionString` die drei numerischen Teile. Die separate Buildnummer `CFBundleVersion` steht in [Info.plist](../macOS/Resources/Info.plist). Das App-Symbol erzeugt `scripts/icon.swift` im Buildverzeichnis.

`SPOKELLO_LOCAL_REVISION=2 ./scripts/build.sh release` kennzeichnet einen lokalen Build zusätzlich mit `+local.2`. Gültig sind ganze Zahlen von 1 bis 999 ohne führende Nullen. Die veröffentlichte Paketversion und `CFBundleVersion` bleiben dabei unverändert. Ohne Variable entfällt der Zusatz.

Für den Release-Build erzeugt das [Inventarskript](ABHAENGIGKEITEN.md) vor dem Signieren die Datei `Contents/Resources/ThirdPartyNotices.txt`. Es verwendet Python 3 und die zugehörigen Cargo-Archive aus dem lokalen Cache. Über **Spokello → Hinweise zu den Rust-Paketen …** öffnest du diese Datei. Die Paketprüfung vergleicht sie mit einem frisch erzeugten Bericht. Für die fertige App sind keine Entwicklerwerkzeuge erforderlich.

Die App enthält [UI-Texte](../macOS/Resources/Localization), gemeinsame [Meldungen](../locales/errors) sowie `InfoPlist.strings` für macOS. Die [Installertexte](../scripts/installer-locales) liefern den Fenstertitel und über `CFBundleDisplayName` auch den Namen im Finder. Auf Englisch heißt die Installationshilfe **Install Spokello**. Der Dateipfad `Spokello installieren.app` bleibt für Skripte gleich. Die Paketprüfung vergleicht die lokalisierten Namen im entpackten Installer mit den Übersetzungen.

### Developer ID für Mac-Releases

Für die direkte Verteilung brauchst du eine [Developer ID Application](https://developer.apple.com/de/help/account/certificates/create-developer-id-certificates/) mit privatem Schlüssel im macOS-Schlüsselbund. Lege eine Kopie des öffentlichen Apple-Zertifikats im DER-Format als `~/Library/Application Support/Spokello Build/DeveloperID.cer` ab. Verwende dafür ein eigenes Verzeichnis mit Zugriff nur für dein Benutzerkonto. Der private Schlüssel gehört weder in diesen Ordner noch ins Projekt.

`./scripts/build.sh release` und `./scripts/package.sh release` verwenden dann automatisch [diese Identität](../scripts/mac-signing.sh). Die Hilfsprogramme, die App, der grafische Installer und das fertige DMG erhalten jeweils einen sicheren Zeitstempel von Apple. Alle ausführbaren Programme nutzen die Hardened Runtime. Nur die Haupt-App erhält die [Berechtigung für Audioeingabe](../macOS/Resources/Spokello.entitlements). Die Mikrofonfreigabe erteilt weiterhin der Nutzer. Der Entwicklername ist in der Signatur sichtbar.

Fehlen im eingerichteten Profil das Zertifikat, der passende Schlüssel oder der Zeitstempel, bricht der Vorgang ab. Nach einer Erneuerung ersetze die öffentliche Datei durch das Zertifikat desselben Teams. Baue anschließend mit `./scripts/package.sh release` neu. Die beiden Repack-Befehle übernehmen die bestehende App unverändert und erwarten bereits die konfigurierte Signatur.

Auf Macs ohne diesen Profilordner bleiben lokale Ad-hoc-Builds möglich. Debug und Spokello Dev signieren immer ad hoc. Ein bestehender Developer-ID-Build ist vor dem Rückwechsel auf eine Ad-hoc-Signatur geschützt.

Beim ersten Wechsel von einer Ad-hoc-Signatur kann macOS erneut nach Zugriffsrechten fragen. Behalte für weitere Updates die App-Kennung `app.whisperless.macos` und dasselbe Apple-Team bei. Die [Notarisierung](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) und der [signierte Update-Katalog](UPDATES.md) bleiben eigene Schritte.

### Lokale Spracherkennung

[build-local-whisper.sh](../scripts/build-local-whisper.sh) holt beim ersten App-Build die festgeschriebenen Quell- bzw. Werkzeugarchive für whisper.cpp 1.9.6 und CMake 4.5.1. Das Skript prüft beide vor dem Entpacken per SHA-256. Vorhandene geprüfte Archive in `target/local-whisper/` ersparen weitere Downloads. CMake läuft nur im Buildverzeichnis.

Der [lokale MCP-Server](WOERTERBUCH.md) wird als `Contents/Helpers/spokello-mcp` gebaut, mit der App signiert und erst auf Anforderung eines Clients gestartet.

Der signierte Helfer `Contents/Helpers/whisper-cli` gehört zu beiden Varianten. Er nutzt Metal und verlinkt nur Systembibliotheken. Server und HTTP-Client von whisper.cpp bleiben ausgeschaltet. Die Audiodaten erreichen den Prozess über die Standardeingabe. Die Hinweise zu whisper.cpp, ggml und Whisper stehen in `Contents/Resources/WhisperNotices.txt`. [Modelldateien](LOKAL.md) lädst du separat herunter.

### Lokale Pfade im Release

Für `release` kürzt Rust mit `--remap-path-prefix` die Pfade zum Projekt, zum Benutzerordner und zu Cargo und Rustup. Swift erhält relative Quelldateinamen und `-file-prefix-map`. Relative Eingaben sind wichtig, weil Swift einen absoluten Dateinamen über `#filePath` übernehmen kann. Der Apple-Linker entfernt mit `-oso_prefix` zusätzlich den Projektpfad aus den Verweisen auf die Objektdateien der Rust-Bibliothek. Diese Verweise lassen sich vom Projektordner aus auflösen.

Vor dem Ersetzen der bisherigen App durchsucht das Skript das signierte Release-Bundle nach den lokalen Verzeichnissen und typischen macOS-Benutzer- und Temporärpfaden im Klartext. Bei einem Treffer oder einem Lesefehler bricht es ab. Die Prüfung erfasst keine beliebig codierten Daten oder isolierten Namen. Debug-Builds dürfen weiterhin lokale Pfade zur Fehlersuche enthalten. Für die Weitergabe nur den geprüften Release-Build verwenden.

## Spokello Dev

[Spokello Dev](../scripts/spokello-dev.sh) ist eine lokale Mac-App zum Durchgehen des [Einrichtungsablaufs](DESIGN.md#mac-einrichtung). Sie verwendet den Rust-Kern und die regulären SwiftUI-Ansichten mit einem eigenen [Einstieg](../macOS/Developer/DevApp.swift). Die normale App kann dabei weiterlaufen.

```sh
./scripts/spokello-dev.sh
```

Das Skript baut, signiert, prüft und öffnet `~/Applications/Spokello Dev.app` mit violettem Symbol. Vor dem nächsten Bau nur **Spokello Dev** beenden. Das Skript ersetzt ausschließlich eine erkannte, beendete Dev-Kopie. Bei einem fremden Ziel bricht es ab. Zum Entfernen die Dev-App beenden und nur diese Kopie im Finder in den Papierkorb legen.

| Menü **Entwicklung** | Wirkung |
| --- | --- |
| **Neuen Entwurf öffnen** · ⇧⌘1 | Am Anfang der geführten Einrichtung starten. |
| **Bisherige Einrichtung öffnen** · ⇧⌘2 | Dieselben Einstellungen im bisherigen Ablauf prüfen. |
| **Zur Übersicht** · ⇧⌘0 | Die reguläre Oberfläche mit dem Dev-Profil öffnen. |
| **Direkt zum Beispieldiktat** | Die benötigten Testfreigaben und das gewählte Modell bereitstellen. Auf die Tasten im Fenster klicken oder bei Tastaturfokus die Leertaste benutzen. |
| **Freigaben simulieren** / **Simulierte Freigaben zurücksetzen** | Den Zustand im Testprofil ändern. |
| **System**, **Hell**, **Dunkel** | Nur die Darstellung der Dev-App umstellen. |

Im Entwurf kannst du mit dem Trackpad horizontal wischen oder die freie Fläche mit der Maus nach links oder rechts ziehen. Für den nächsten Schritt geht es nach links. Ein kurzer Zug kehrt zur Ausgangsposition zurück. Return wählt die Hauptaktion, ⌘[ führt zurück. Wischen allein erteilt keine Freigabe, lädt kein Modell und verbindet keinen Anbieter.

Die lokale Datenbank liegt in `~/Library/Application Support/Spokello Dev/`. Einstellungen, letzter Einrichtungsschritt und simulierte Freigaben liegen bei regulärem Beenden in der eigenen Einstellungsdomäne `app.whisperless.macos.dev`. Sie bleiben beim Austausch des Programms erhalten. In der Vorschau verwenden wir Beispieldaten. Keine echten Schlüssel eingeben. Mikrofon, globales Kürzel, Einfügen in fremde Apps, Schlüsselbundzugriff für Anbieter, Modelltransfer, Anmeldeobjekt und Aktualisierung sind für die Einrichtung deaktiviert oder simuliert. Der normale Build bindet weder `macOS/Developer` noch die zusätzlichen Texte der Vorschau ein.

Unter **Anbieter → Lokal · Open Source** simuliert **Laden** den Fortschritt, die Prüfung und den Abschluss. **Abbrechen** beendet die Simulation ohne Erfolgsmeldung. Auch die Suche nach einem Modell im Bereich Hugging Face verwendet in dieser Vorschau nur den lokalen Katalog. In der Einrichtung wird das ausgewählte Modell sofort simuliert.

Für die [Ablauf- und Bildprüfung](../macOS/Developer/DevCheck.swift) ab macOS 14.4 genügt `./scripts/spokello-dev.sh --check`. Sie verwendet eine temporäre Datenbank und eine eigene Kennung, installiert keine App und legt PNGs unter `target/spokello-design/<ID>/` ab. Die Prüfung verwendet den [Fensterrahmen der regulären App](../macOS/UI/Shell.swift) und kontrolliert die Mindestgröße und den Abstand der Fensterknöpfe. Bei aktivem Bildschirm erfasst sie ausschließlich das eigene Testfenster über `SCShareableContent.currentProcess`. Bei gesperrtem oder schlafendem Bildschirm rendert sie die eigenen Ansichten mit deckender Navigation. Diese Bilder tragen das Präfix `deckend-` und eignen sich nicht zur Beurteilung von Glas.

## Installationspakete erstellen

Wirf eine bereits geöffnete DMG desselben Namens aus. Wenn du eine ältere Version behalten möchtest, sichere das Image zusammen mit Prüfsumme und Buildangaben außerhalb des Ausgabeordners. Für die reguläre Paketprüfung brauchst du einen unveränderten Quellstand.

```sh
./scripts/package.sh release
./scripts/verify-package.sh
(cd dist && shasum -a 256 -c Spokello-0.1.5.dmg.sha256)
```

Das Skript baut die Release-App erneut und erzeugt für Version `0.1.5` die folgenden Dateien.

| Datei unter `dist/` | Zweck |
| --- | --- |
| `Spokello-0.1.5.dmg` | Komprimiertes Image mit der App „Spokello installieren“ |
| `Spokello-0.1.5.dmg.sha256` | SHA-256 der exakten Image-Datei |
| `Spokello-0.1.5.dmg.build.txt` | Version, Buildprofil, Quellprüfsumme, Architektur, macOS-, SDK-, Rust- und Swift-Version |
| `installer/Spokello-0.1.5-Installer.zip` | Dieselbe animierte Installationshilfe wie in der DMG |
| `installer/Spokello-0.1.5-Installer.zip.sha256` | SHA-256 des Archivs |
| `installer/Spokello-0.1.5-macos-arm64.zip` | Direktes App-Paket mit `Spokello.app` im Stammverzeichnis, für den [Updater](UPDATES.md) |
| `installer/Spokello-0.1.5-macos-arm64.zip.sha256` | SHA-256 des direkten Pakets |

### Vorhandene App neu verpacken

Wenn du nur den Installer änderst, kannst du die unveränderte App aus `dist/release/` wiederverwenden. Die Quellprüfsumme muss zum sauberen Stand des lokalen Versions-Tags passen. Das Image und die Archive landen mit ihren Prüfsummen in `dist/installer/`. Die DMG im übergeordneten Verzeichnis bleibt erhalten.

```sh
./scripts/package.sh --repack
./scripts/verify-package.sh --repack
```

Für ein **lokales Neuverpacken** ohne erneuten App-Build sind die folgenden zwei Aufrufe vorgesehen. Sie verlangen die aktuelle Projektversion und den passenden Fingerabdruck der Build-Eingaben. Die DMG und das ZIP liegen zusammen unter `dist/installer/local/`. So bleiben die ursprünglichen Pakete im Hauptordner und in `dist/installer/` erhalten.

```sh
./scripts/package.sh --local-repack
./scripts/verify-package.sh --local-repack
```

[Die Packroutine](../scripts/package-installer.sh) kopiert das App-Bundle nach `Contents/Helpers/Spokello.app` im Installer. DMG und Installer-ZIP enthalten dieselbe Installationshilfe. Sie hat eine eigene Kennung, fordert keinen Mikrofonzugriff an und startet Spokello nicht.

Beim Paketbau hängt das Skript das Arbeitsimage kurz ohne Finder-Fenster ein. [dmg-art.swift](../scripts/dmg-art.swift) zeichnet die Grafik mit AppKit und speichert Fenstergröße und Symbolposition auf dem Image. Die Darstellung kann je nach Finder-Version und Ansicht variieren.

### Herkunft und Integrität

Die Buildangaben liegen im signierten Bundle unter `Contents/Resources/Build.txt`. [mac-build-id.py](../scripts/mac-build-id.py) bildet vor und nach dem Build eine SHA-256-Prüfsumme aus den relativen Pfaden und Inhalten der ausgewählten Build-Eingaben. Eine Änderung während des Builds bricht den Vorgang ab. Die Paketprüfsumme beschreibt die fertige Datei. Schon Zeitstempel und Volume-Daten können sie beim nächsten Build verändern.

Damit alle Konten die App aus dem gemeinsamen Programme-Ordner starten können, enthalten beide Mac-ZIPs Ordner und Programme mit den Rechten `0755`, Ressourcen mit `0644`.

Die [Paketprüfung](../scripts/verify-package.sh) vergleicht Prüfsummen und Buildangaben mit den aktuellen Eingaben, bei `--repack` zusätzlich mit dem Versions-Tag. Sie öffnet das Image schreibgeschützt, vergleicht die eingebettete App mit dem lokalen Release und wirft das Image wieder aus. Sie prüft dabei Kennungen, Codesign-Signaturen, Architektur, Lizenzhinweise und Finder-Metadaten wie Fenstermaße, Bildverweis und Symbolposition. Auch die beiden ZIPs werden entpackt, auf Struktur und Signaturen geprüft und mit dem lokalen Release verglichen. Die Prüfung startet und installiert keine App.

Vor dem Ersetzen eines gleichnamigen Images prüft das Skript, ob es noch eingebunden ist, und kontrolliert die Begleitdateien und die alte Prüfsumme. Bei Abweichungen bleibt das vorhandene Paket erhalten. Ein früheres Paket zum Aufheben zusammen mit beiden Begleitdateien außerhalb des Ausgabeordners sichern.

Für ein lokal gebautes Paket mit unveröffentlichten Änderungen vergleicht `./scripts/verify-package.sh --local` Projektversion, Fingerabdruck der Build-Eingaben und Paketdateien. Diese Variante bestätigt keinen unveränderten Quellstand.

Für den [signierten Katalog](UPDATES.md) von 0.1.5 benötigst du das direkte Mac-ZIP mit seiner SHA-256-Datei sowie `Spokello-Update-v1.json` und `Spokello-Update-v1.sig`. Setze PACKAGE_DIR auf den Paketordner. Die Prüfung kontrolliert Signatur, Ablaufdatum und Pakete.

```sh
python3 scripts/sign-updates.py --macos-only --verify "$PACKAGE_DIR"
```

Verwende `--macos-only` nur für einen Katalog, der allein für das direkte Mac-ZIP signiert wurde. Ein selbst gebautes ZIP kann sich vom veröffentlichten Paket unterscheiden.

## Installation im Finder

Öffne die DMG und doppelklicke auf **Spokello installieren**. Ziehe die App im eigenen Fenster über die animierte Welle auf **Programme**. Schließe danach das Fenster, wirf die DMG aus und öffne Spokello aus „Programme“. Für ein Update sichere vorab die bisherige App und beende sie mit ⌘Q.

Bei der ersten Installation ist `/Applications` das Ziel. Eine vorhandene gültige Installation in einem der beiden Programme-Ordner kann dort nach ausdrücklicher Bestätigung aktualisiert werden. Der Installer vergleicht Buildnummer, Signatur und die Identität der zuvor geprüften App vor dem Austausch. Der ältere Build muss beendet sein. Der Austausch erfolgt auf dem Zielvolume mit `RENAME_SWAP`. Scheitert die Kontrolle danach, versucht der Installer die Rückabwicklung und bewahrt bei einer Kollision die vorherige Kopie zur Wiederherstellung auf. Gleiche oder höhere Buildnummern, unbekannte Ziele und zwei Installationen werden nicht ersetzt. Der Installer fordert keine erhöhten Rechte an.

## Installation im Terminal

Aus einem vertrauenswürdigen Quellordner baut und installiert `./scripts/install.sh` in `~/Applications/Spokello.app`. Mit `--system` wird das beschreibbare Verzeichnis `/Applications` zum Ziel. Es gibt keine Rechteerhöhung. Liegt die App schon am anderen Ziel, verweist der Installer auf die vorhandene Kopie.

Für ein Update einer bereits nach Programme kopierten App über die eigene DMG-Datei beendest du zuerst Spokello mit ⌘Q. Das Skript erkennt die aktuelle Struktur und die klassische DMG mit zwei Symbolen. Bei einem lokal neu verpackten Build verwende den Pfad unter `dist/installer/local/`.

```sh
./scripts/install.sh --system --update --from-dmg dist/Spokello-0.1.5.dmg
```

Der Installer verlangt die passende SHA-256-Begleitdatei. Damit erkennt er eine beschädigte Kopie. Wer beide Dateien austauschen kann, kann eine neue Prüfsumme beilegen. Vergleiche sie vor der Weitergabe zusätzlich mit einem unabhängig erhaltenen, vertrauenswürdigen Wert.

Die Installation prüft Kennung, Version, Signatur, Architektur und Dateiinhalte, bevor sie das Ziel auf demselben Volume austauscht. Erst der Schalter `--update` erlaubt das Ersetzen einer erkannten App. Bei einem fehlgeschlagenen letzten Verschieben stellt das Skript den bisherigen Stand nach Möglichkeit wieder her. Sichere vorher die bisherige App, wenn du sie später wieder verwenden möchtest. Das Skript startet keine App und ändert keine persönlichen Daten, Anmeldeobjekte oder Zugriffsrechte der App.

Die veröffentlichte Version 0.1.5 ist mit einer Developer ID signiert. Die Apple-Notarisierung steht aus. Die regulären Buildskripte starten keine App, laden keine Pakete hoch und erteilen keine Berechtigungen.

Unter Arch Linux verwendet dasselbe [Skript](../scripts/install.sh) einen [eigenen Installationsweg](ARCH-LINUX.md).
