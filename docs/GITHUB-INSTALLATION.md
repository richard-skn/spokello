[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/GITHUB-INSTALLATION.md)

# Spokello direkt von GitHub installieren

**[0.1.2 · alle Downloads](https://github.com/richard-skn/spokello/releases/tag/v0.1.2)** · Die Dateien sind öffentlich. Für den Download im Browser und für [Updates in der Desktop-App](UPDATES.md) brauchst du weder ein GitHub-Konto noch die GitHub CLI.

**Umstieg von Whisperless** · Sichere wichtige Notizen und beende die bisherige App. Installiere [Spokello 0.1.2](https://github.com/richard-skn/spokello/releases/tag/v0.1.2) einmal von Hand über die vorhandene Installation. Die Alpha-Versionen kennen noch die alten Paketnamen. Auf dem Mac übernimmt der Installer im DMG den Wechsel nach deiner Bestätigung. Unter Windows und Linux nimmst du das Paket für dein bisheriges System, unter Android die [signierte APK 0.1.2](ANDROID.md). Lass die bisherigen Datenordner bestehen.

**Linux bis 0.1.1** · Installiere das [umbenannte Desktop-Paket](LINUX.md#paketname-ab-012) einmal über die Paketverwaltung. Lass das bisherige Paket bis zum Wechsel installiert.

## Download im Browser

| System | Für die Installation |
| --- | --- |
| Arch, Omarchy, Debian 13 oder Fedora 44 · x86_64 | [Linux-ZIP](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2-Linux.zip) entpacken, im entpackten Ordner `bash install.sh` ausführen |
| macOS ab 14 · Apple Silicon | [DMG](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2.dmg) öffnen und **Spokello installieren** starten |
| Windows 10 oder 11 · x64 | [Setup](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2-windows-x86_64.exe) starten |
| Android ab 12 | [APK 0.1.2 für Android](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2.apk) und [zugehörige Prüfsumme](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2.apk.sha256) laden. [Anleitung für Android](ANDROID.md) |

[Installationsanleitung](INSTALLATION.md) · [Prüfsummen](https://github.com/richard-skn/spokello/releases/download/v0.1.2/SHA256SUMS) · [Updates](UPDATES.md)

Die Mac-App ist lokal signiert. Die Apple-Notarisierung steht aus. Das Windows-Setup hat keine Authenticode-Signatur, die Linux-Pakete haben keine eigene Distributionssignatur. Prüfe den Download vor der Installation und lass die Schutzfunktionen deines Systems aktiv.

Unter **Assets** stehen die Installationsdateien. Die beiden Einträge **Source code** enthalten den Quelltext. Für eine normale Installation genügt das Paket deines Systems.

## Arch Linux oder Omarchy

Lade auf x86_64 das [Pacman-Paket mit GTK](https://github.com/richard-skn/spokello/releases/download/v0.1.2/spokello-desktop-0.1.2-1-x86_64.pkg.tar.zst) herunter. Öffne ein Terminal im Download-Ordner. Der folgende Befehl prüft zuerst die Datei und fragt dann über Pacman nach deiner Bestätigung.

```sh
echo '92741ca2d7e7c5a6c65495afff4d73e75d947ec24a91acbe238594f7843c8165  spokello-desktop-0.1.2-1-x86_64.pkg.tar.zst' | sha256sum -c - && sudo pacman -U ./spokello-desktop-0.1.2-1-x86_64.pkg.tar.zst
```

Starte **Spokello** im App-Menü oder über `/usr/bin/whisperless-gtk`. Richte Mikrofon, Anbieter und Tastenkürzel ein. Mit **Allgemein → Im Hintergrund aktiv** bleibt die App nach Schließen des Fensters verfügbar. [Hyprland und Autostart](ARCH-PAKET.md#bei-der-anmeldung-starten)

## Optional mit der GitHub CLI

Mit einer eingerichteten [GitHub CLI](https://cli.github.com/manual/gh_release_download) kannst du eine einzelne Datei in einen neuen Ordner laden. Das Beispiel lädt das Linux-ZIP. Für andere Systeme ersetzt du den Dateinamen durch den Namen unter **Assets**.

```sh
gh release download v0.1.2 -R richard-skn/spokello -p Spokello-0.1.2-Linux.zip --dir Spokello-Download
gh release download v0.1.2 -R richard-skn/spokello -p SHA256SUMS --dir Spokello-Download
```

Vergleiche die Summe vor dem Entpacken gemäß [Installationsanleitung](INSTALLATION.md). Bei einer fehlenden Datei prüfe Tag und Schreibweise. Verlangt die CLI eine Anmeldung, kannst du den öffentlichen Download direkt im Browser öffnen.

### Mit einem Befehl installieren

**Linux oder macOS** · Für eine Erstinstallation kannst du diesen Befehl in Bash oder Zsh verwenden. Er setzt OpenSSL und eine angemeldete GitHub CLI voraus. Das Skript wird in eine temporäre Datei geladen und anhand der hinterlegten SHA-256-Summe geprüft. Erst danach lädt und prüft es das passende Paket.

```sh
(f=$(mktemp) && trap 'rm -f "$f"' EXIT && gh release download v0.1.2 -R github.com/richard-skn/spokello -p install.sh -O - > "$f" && test "$(openssl dgst -sha256 -r "$f" | cut -d' ' -f1)" = 866db402b7acef112e30ff69aa416b09f6831b1f6d582ccd75b9c44152d7d48a && bash "$f" --github)
```

**Windows x64** · In PowerShell im eigenen Benutzerkonto. Der Befehl lädt nur das Setup, prüft es und wartet auf den Abschluss. Öffne Spokello danach im Startmenü.

```powershell
& { $ErrorActionPreference='Stop'; $f=Join-Path ([IO.Path]::GetTempPath()) ("Spokello-"+[guid]::NewGuid()+".exe"); gh release download v0.1.2 -R github.com/richard-skn/spokello -p Spokello-0.1.2-windows-x86_64.exe -O $f; if ($LASTEXITCODE -ne 0) { throw 'Download fehlgeschlagen' }; try { if ((Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash -ne '9c24b4cfa440ca0f30ed56bc9944054c24f3577821bde0f4d6fea9b22dbbc350') { throw 'SHA-256 stimmt nicht' }; if ((Start-Process -FilePath $f -ArgumentList '/S' -Wait -PassThru).ExitCode -ne 0) { throw 'Setup fehlgeschlagen' } } finally { Remove-Item -LiteralPath $f } }
```
