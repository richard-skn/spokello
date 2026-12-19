[Dokumentation](README.md) · [Einstieg](INSTALLATION.md) · [Projekt](../README.md) · [English](en/GITHUB-INSTALLATION.md)

# Whisperless direkt von GitHub installieren

**[Alpha 9 · alle Downloads](https://github.com/richard-skn/whisperless/releases/tag/v0.1.0-alpha.9)** · Die Dateien sind öffentlich. Für den Download im Browser und für [Updates in der Desktop-App](UPDATES.md) brauchst du weder ein GitHub-Konto noch die GitHub CLI.

Sichere vor einem Wechsel deine Notizen. Für das Update von Desktop Alpha 8 öffne **Allgemein** und starte die [Updatesuche](UPDATES.md#ohne-anmeldung-aktualisieren). Für die manuelle Installation beende die alte App vollständig.

## Download im Browser

| System | Für die Installation |
| --- | --- |
| Arch, Omarchy, Debian 13 oder Fedora 44 · x86_64 | [Linux-ZIP](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.9/Whisperless-0.1.0-alpha.9-Linux.zip) entpacken, im entpackten Ordner `bash install.sh` ausführen |
| macOS ab 14 · Apple Silicon | [DMG](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.9/Whisperless-0.1.0-alpha.9.dmg) öffnen und **Whisperless installieren** starten |
| Windows 10 oder 11 · x64 | [Setup](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.9/Whisperless-0.1.0-alpha.9-windows-x86_64.exe) starten |
| Android ab 12 | [APK der Alpha 8](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.8/Whisperless-0.1.0-alpha.8.apk) und [zugehörige Prüfsumme](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.8/Whisperless-0.1.0-alpha.8.apk.sha256) laden. [Anleitung für Android](ANDROID.md) |

[Installationsanleitung](INSTALLATION.md) · [Prüfsummen](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.9/SHA256SUMS) · [Updates](UPDATES.md)

Die Mac-App ist lokal signiert. Die Apple-Notarisierung steht aus. Das Windows-Setup hat keine Authenticode-Signatur, die Linux-Pakete haben keine eigene Distributionssignatur. Prüfe den Download vor der Installation und lass die Schutzfunktionen deines Systems aktiv.

Unter **Assets** stehen die Installationsdateien. Die beiden Einträge **Source code** enthalten den Quelltext. Für eine normale Installation genügt das Paket deines Systems.

## Arch Linux oder Omarchy

Lade auf x86_64 das [Pacman-Paket mit GTK](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.9/whisperless-0.1.0alpha.9-1-x86_64.pkg.tar.zst) herunter. Öffne ein Terminal im Download-Ordner. Der folgende Befehl prüft zuerst die Datei und fragt dann über Pacman nach deiner Bestätigung.

```sh
echo '03a0bef02da623ebdd5ffc254973b35937b69ba0512c60a3b794300043cb4028  whisperless-0.1.0alpha.9-1-x86_64.pkg.tar.zst' | sha256sum -c - && sudo pacman -U ./whisperless-0.1.0alpha.9-1-x86_64.pkg.tar.zst
```

Starte **Whisperless** im App-Menü oder über `/usr/bin/whisperless-gtk`. Richte Mikrofon, Anbieter und Tastenkürzel ein. Mit **Allgemein → Im Hintergrund aktiv** bleibt die App nach Schließen des Fensters verfügbar. [Hyprland und Autostart](ARCH-PAKET.md#bei-der-anmeldung-starten)

## Optional mit der GitHub CLI

Mit einer eingerichteten [GitHub CLI](https://cli.github.com/manual/gh_release_download) kannst du eine einzelne Datei in einen neuen Ordner laden. Das Beispiel lädt das Linux-ZIP. Für andere Systeme ersetzt du den Dateinamen durch den Namen unter **Assets**.

```sh
gh release download v0.1.0-alpha.9 -R richard-skn/whisperless -p Whisperless-0.1.0-alpha.9-Linux.zip --dir Whisperless-Download
gh release download v0.1.0-alpha.9 -R richard-skn/whisperless -p SHA256SUMS --dir Whisperless-Download
```

Vergleiche die Summe vor dem Entpacken gemäß [Installationsanleitung](INSTALLATION.md). Bei einer fehlenden Datei prüfe Tag und Schreibweise. Verlangt die CLI eine Anmeldung, kannst du den öffentlichen Download direkt im Browser öffnen.

### Mit einem Befehl installieren

**Linux oder macOS** · Für eine Erstinstallation kannst du diesen Befehl in Bash oder Zsh verwenden. Er setzt OpenSSL und eine angemeldete GitHub CLI voraus. Das Skript wird in eine temporäre Datei geladen und anhand der hinterlegten SHA-256-Summe geprüft. Erst danach lädt und prüft es das passende Paket.

```sh
(f=$(mktemp) && trap 'rm -f "$f"' EXIT && gh release download v0.1.0-alpha.9 -R github.com/richard-skn/whisperless -p install.sh -O - > "$f" && test "$(openssl dgst -sha256 -r "$f" | cut -d' ' -f1)" = 3725cb0985c041c51e74a3cd705589f173a9ce5c285e79518970e9a78c223ab5 && bash "$f" --github)
```

**Windows x64** · In PowerShell im eigenen Benutzerkonto. Der Befehl lädt nur das Setup, prüft es und wartet auf den Abschluss. Öffne Whisperless danach im Startmenü.

```powershell
& { $ErrorActionPreference='Stop'; $f=Join-Path ([IO.Path]::GetTempPath()) ("Whisperless-"+[guid]::NewGuid()+".exe"); gh release download v0.1.0-alpha.9 -R github.com/richard-skn/whisperless -p Whisperless-0.1.0-alpha.9-windows-x86_64.exe -O $f; if ($LASTEXITCODE -ne 0) { throw 'Download fehlgeschlagen' }; try { if ((Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash -ne 'e49fbde1efbf91303597969b4490a32192a18aaf3afe79cd757efcfaad7c44c5') { throw 'SHA-256 stimmt nicht' }; if ((Start-Process -FilePath $f -ArgumentList '/S' -Wait -PassThru).ExitCode -ne 0) { throw 'Setup fehlgeschlagen' } } finally { Remove-Item -LiteralPath $f } }
```
