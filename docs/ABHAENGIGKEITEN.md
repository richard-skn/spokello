[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/ABHAENGIGKEITEN.md)

# Abhängigkeiten und Lizenzen

Die [Whisperless-Lizenz](../LICENSE) erlaubt die kostenlose Nutzung für eigene private Zwecke. Für berufliche oder kommerzielle Zwecke und für den Einsatz durch oder für Unternehmen ist eine vorherige Erlaubnis erforderlich. Die Erlaubnis zur privaten Nutzung umfasst keine Weitergabe. Für Bibliotheken, Modelle, Symbole und Dienste gelten die jeweiligen eigenen Bedingungen.

## Welche Komponenten gehören zu welcher Ausgabe?

| Ausgabe | Programme und Laufzeitbibliotheken | Quellen |
| --- | --- | --- |
| macOS ab 14 auf Apple Silicon | SwiftUI-App, Rust-Kern, SQLite und lokaler Whisper-Helfer | [Mac-Build](BUILD.md), [Rust-Pakete](../Cargo.lock) |
| Arch, Omarchy, Debian 13 und Fedora 44 auf x86_64 | GTK-App, CLI, Rust-Kern, SQLite und lokaler Whisper-Helfer | [Linux-Pakete](LINUX.md), [Arch-Paketbau](ARCH-LINUX.md), [GTK-Pakete](../linux/Cargo.lock) |
| Windows 10 und 11 auf x64 | GTK-App, Rust-Kern, SQLite, lokaler Whisper-Helfer und mitgelieferte GTK-Laufzeit | [Windows-Paket](WINDOWS.md), [GTK-Pakete](../linux/Cargo.lock) |
| Android ab 12 | Native Java-App mit Android-APIs für Erkennung, Aufnahme und Schlüsselspeicherung | [Android-Build](ANDROID.md#lokal-bauen), [Buildskript](../android/build.py) |

## Lizenztexte und Hinweise lokal sammeln

Der [Mac-Build](../scripts/build.sh) legt die eigene Lizenz und die Rust-Hinweise vor der Signierung im App-Bundle ab. Die [Arch-](../scripts/package-desktop-arch.py), [Debian- und Fedora-](../scripts/package-desktop-linux.py) sowie [Windows-Paketierer](../scripts/package-desktop-windows.py) erzeugen die Rust-Hinweise passend zum Ziel. Mit `--notices DATEI` lässt sich eine bereits zusammengestellte Datei für genau diesen Stand übergeben.

Sind die festgelegten Pakete im lokalen Cargo-Cache vorhanden, kannst du die [Hinweise für die GTK-Pakete](../scripts/desktop-notices.py) im Projektordner separat erzeugen. Verwende je Ziel einen freien Ausgabepfad.

```sh
python3 -I -B scripts/desktop-notices.py --target x86_64-unknown-linux-gnu --out target/linux-notices.txt
python3 -I -B scripts/desktop-notices.py --target x86_64-pc-windows-gnu --out target/windows-notices.txt
```

Die Sammlung liest die Cargo-Archive aus dem lokalen Cache und vergleicht ihre SHA-256-Werte mit den Lockdateien. Sie übernimmt reguläre UTF-8-Dokumente wie `LICENSE`, `COPYING`, `NOTICE` und `THIRD_PARTY` aus dem Paketverzeichnis. Die Hinweise enthalten Paketname, Version, Quelle und Texte. Bei fehlenden oder ungültigen Nachweisen muss die Zusammenstellung geklärt werden.

Abweichend benannte Dateien, Unterverzeichnisse, Quelltextkommentare, eingebetteter Fremdcode, Compiler-Laufzeiten und SDKs brauchen eine eigene Durchsicht. Welche Lizenzalternativen oder Pflichten für ein Paket gelten, ergibt sich aus den jeweiligen Bedingungen.

## Native Bestandteile

- **SQLite.** Das [Bibliotheksmodul](../crates/library/Cargo.toml) verwendet `rusqlite` mit `bundled`. Für die tatsächlich eingebaute Version sind die Lockdateien und das Quellarchiv von `libsqlite3-sys` maßgeblich.
- **Lokale Spracherkennung.** Die Desktop-Pakete verwenden [whisper.cpp 1.9.6](https://github.com/ggml-org/whisper.cpp/releases/tag/v1.9.6). Die [Modelle](LOKAL.md#modelle-und-speicherbedarf) werden separat geladen. Die Datei `WhisperNotices.txt` enthält Hinweise zum Helfer und zu den Modellgewichten. Auf dem Mac liegt sie in `Contents/Resources`. Beachte auch die Lizenzen von ggml, miniaudio und stb_vorbis.
- **Linux.** Die Distribution stellt unter anderem GTK, GTK4 Layer Shell, PipeWire, libsecret und OpenSSL bereit. Art und Version der Systembibliotheken hängen vom installierten Paket ab. Für die mitgelieferten Rust-Bindings gelten die eigenen Lizenzangaben.
- **Windows.** Der Paketierer ergänzt die Rust-Hinweise um Lizenztexte der ausgewählten Laufzeitbibliotheken. Halte die passende Laufzeit und ihre Lizenzdateien zusammen. Der Installer enthält `LICENSE.txt` und `ThirdPartyNotices.txt`.
- **Android.** Das APK-Buildskript verwendet die Java-Werkzeuge und das Android SDK. Für die lokale Erkennung ist ein kompatibler Erkennungsdienst des Geräts erforderlich.

## Symbole in der Mac-App

Die [Anbietersymbole](../macOS/Resources/Providers) werden beim Build lokal gebündelt. Quellen sind [Lobe Icons](https://github.com/lobehub/lobe-icons) und für Deepgram [Simple Icons](https://github.com/simple-icons/simple-icons). Quellenstand und Hinweise liegen in [Providers/LICENSE.txt](../macOS/Resources/Providers/LICENSE.txt). Die Marken gehören ihren jeweiligen Inhabern. Zur Darstellung kontaktiert die App keinen Bilderdienst.

Systemsymbole der Mac-Oberfläche stammen aus den Apple-Frameworks. Berücksichtige die jeweiligen Nutzungsbedingungen, wenn du Abbildungen oder eigene Installationsgrafiken veröffentlichen möchtest.
