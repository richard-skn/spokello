# Whisperless direkt von GitHub installieren

**[Alle Downloads der Alpha 8](https://github.com/richard-skn/whisperless/releases/tag/v0.1.0-alpha.8)** · Die Dateien sind öffentlich verfügbar.

## Arch Linux oder Omarchy

Lade auf x86_64 das [Pacman-Paket mit GTK](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.8/whisperless-0.1.0alpha.8-1-x86_64.pkg.tar.zst) herunter. Öffne ein Terminal im Download-Ordner. Der folgende Befehl prüft zuerst die Datei und fragt dann über Pacman nach deiner Bestätigung.

```sh
echo '0ffed0b664faa553271f388d94db672b3349e8df6968a8a981ff5f44aeb5aab3  whisperless-0.1.0alpha.8-1-x86_64.pkg.tar.zst' | sha256sum -c - && sudo pacman -U ./whisperless-0.1.0alpha.8-1-x86_64.pkg.tar.zst
```

Starte **Whisperless** im App-Menü oder über `/usr/bin/whisperless-gtk`. Richte Mikrofon, Anbieter und Tastenkürzel ein. Mit **Allgemein → Im Hintergrund aktiv** bleibt die App nach Schließen des Fensters verfügbar. [Hyprland und Autostart](https://github.com/richard-skn/whisperless/blob/v0.1.0-alpha.8/docs/ARCH-PAKET.md#bei-der-anmeldung-starten)

## Download im Browser

| System | Für die Installation |
| --- | --- |
| Arch, Omarchy, Debian 13 oder Fedora 44 · x86_64 | [Linux-ZIP](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.8/Whisperless-0.1.0-alpha.8-Linux.zip) entpacken, im entpackten Ordner `bash install.sh` ausführen |
| macOS ab 14 · Apple Silicon | [DMG](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.8/Whisperless-0.1.0-alpha.8.dmg) öffnen und **Whisperless installieren** starten |
| Windows 10 oder 11 · x64 | [Setup](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.8/Whisperless-0.1.0-alpha.8-windows-x86_64.exe) starten |
| Android ab 12 | [APK](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.8/Whisperless-0.1.0-alpha.8.apk) auf dem Gerät öffnen |

[Installationsanleitung](INSTALLATION.md) · [Prüfsummen](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.8/SHA256SUMS) · [Privaten Updater einrichten](https://github.com/richard-skn/whisperless/blob/v0.1.0-alpha.8/docs/UPDATES.md)


## Installation über die Kommandozeile

Die [aktuelle Anleitung](https://github.com/richard-skn/whisperless/blob/main/docs/GITHUB-INSTALLATION.md) beschreibt die neueste Desktop-Ausgabe. Für die frühere Alpha 8 gelten folgende SHA-256-Prüfsummen.

- `install.sh` — `d1eda66914a58dbea00992741c7c9115d41206654322ab5985edacbd1aa479c9`
- `Whisperless-0.1.0-alpha.8-windows-x86_64.exe` — `d0575f66071bcfd0ea0daa1a00e9323ec39917458a3f3fc9164545a5aecb127e`
