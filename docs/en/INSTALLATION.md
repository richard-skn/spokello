# Install Spokello

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Spokello](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../INSTALLATION.md)

[Download Spokello 0.1.2](https://github.com/richard-skn/spokello/releases/tag/v0.1.2) · [Checksums](https://github.com/richard-skn/spokello/releases/download/v0.1.2/SHA256SUMS) · [Android 0.1.2](ANDROID.md)

**Upgrading from Whisperless** · Back up important notes and quit your previous copy. Install [Spokello 0.1.2](https://github.com/richard-skn/spokello/releases/tag/v0.1.2) once by hand. The Alpha updater expects the old package names. Use the installer in the Mac disk image and confirm the replacement, run the Windows installer, upgrade the existing Linux package or install the [signed Android 0.1.2 APK](ANDROID.md) in place. Keep your existing data folders.

**Linux 0.1.1 or earlier** · Install the [renamed desktop package](LINUX.md#package-names-in-012) once through your package manager. Keep the old package installed until the replacement is confirmed. On Arch and Omarchy, Pacman asks whether to remove `whisperless`. Confirm only when the same transaction installs `spokello`.

| System | Single installer or package | ZIP with installation script |
| --- | --- | --- |
| [macOS](#macos) 14 or later on Apple Silicon | [DMG](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2.dmg) | [macOS ZIP](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2-macOS.zip) |
| [Windows](#windows) 10 or 11 on x64 | [Setup EXE](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2-windows-x86_64.exe) | [Windows ZIP](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2-Windows.zip) |
| [Linux](#linux) on x86_64 | [Arch or Omarchy](#arch-linux-and-omarchy), [Debian 13](#debian-13), [Fedora 44](#fedora-44) | [Linux ZIP](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2-Linux.zip) |
| [Android](#android) 12 or later | [0.1.2 APK](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2.apk) | No ZIP needed |

## Before you start

Back up important notes and quit any running copy, including background instances. Avoid installing an older build over a newer one. Obtain the file from a trusted source and compare its SHA-256 digest with an independently trusted value **before opening or extracting it**. Stop if the digest differs or your system blocks installation. Keep system protections enabled.

For a ZIP, open a terminal in your download directory and use the command for your system.

| System | Command |
| --- | --- |
| macOS | `shasum -a 256 Spokello-0.1.2-macOS.zip` |
| Windows PowerShell | `Get-FileHash .\Spokello-0.1.2-Windows.zip -Algorithm SHA256` |
| Linux | `sha256sum Spokello-0.1.2-Linux.zip` |

Extract the **entire ZIP** into a new directory. Keep its contents together. Open a terminal in the extracted folder and use your regular account. The bundled script verifies the enclosed installer or package before running it. The steps below use the English labels. If you are upgrading an existing German profile, change the [app language](../GETTING-STARTED.md#change-the-app-language) under **Allgemein**.

## macOS

Spokello is locally signed and has not been notarized by Apple. The DMG is the simplest route for a first install or a manual update.

### Install with Finder

1. Download the [DMG](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2.dmg) or the [Installer ZIP](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2-Installer.zip). Check it with `shasum -a 256 Spokello-0.1.2.dmg` or `shasum -a 256 Spokello-0.1.2-Installer.zip`.
2. Open the disk image or extract the Installer ZIP. Double-click **Install Spokello**. Drag the app icon onto **Applications** or click the folder. Confirm replacement if updating an older copy.
3. Close the installer, eject the disk image if applicable and open **Spokello** from Applications.

### Install from Terminal

For a first installation, extract `Spokello-0.1.2-macOS.zip`. Leave the inner `-macos-arm64.zip` intact. That inner ZIP is also used by the updater. Run this in the folder containing `install.sh`.

```sh
bash install.sh
```

The script verifies the archive and app signature, then installs into `~/Applications`. In Finder press Shift–Command–G and enter `~/Applications`. An existing copy in either Applications folder is left in place. To update it, use the app or the Finder installer.

### Make your first Mac dictation

Allow microphone access. For direct insertion, check **System Settings → Privacy & Security → Accessibility → Spokello**. During setup select **Tiny → Download & use** to download and activate the model. In the main app, **Providers → Local · Open source** separates download and assignment. The local helper is included.

Click in a blank text field, hold **Control–Option–2** (⌃⌥2), speak and release the keys. Review the result before sending. For removal, quit from the menu bar and move the installed app to the Trash in Finder. The library stays on your Mac. See [Mac settings and permissions](MAC-SYSTEM.md).

## Windows

0.1.2 has no Authenticode signature. Setup installs for your account in `%LOCALAPPDATA%\Programs\Whisperless`.

- **Setup wizard.** In PowerShell, check the EXE with `Get-FileHash .\Spokello-0.1.2-windows-x86_64.exe -Algorithm SHA256`. Double-click the verified installer and follow the wizard.
- **ZIP.** Choose **Extract All** for `Spokello-0.1.2-Windows.zip`. In PowerShell, open the folder containing both `install.cmd` and the EXE. Run the command below. The script checks the EXE with [Get-FileHash](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/get-filehash?view=powershell-5.1), runs setup silently and waits for it to finish.

```powershell
.\install.cmd
```

Open **Spokello** from the Start menu. Allow desktop apps to use the microphone, then follow [Desktop setup on Windows and Linux](#desktop-setup-on-windows-and-linux). The GTK runtime and local helper are included.

If setup reports the app is still running, select **Quit Spokello** and retry. To uninstall, quit and select **Installed apps → Spokello → Uninstall** in Windows settings. Your profile remains. See [Windows installation and recovery](WINDOWS.md).

## Linux

Check your architecture and distribution from a terminal in your graphical session.

```sh
grep -E '^(PRETTY_NAME|ID|VERSION_ID)=' /etc/os-release
uname -m
getconf GNU_LIBC_VERSION
```

All three desktop packages require x86_64 (amd64), glibc 2.39 or later, GTK 4.12 or later and GTK4 Layer Shell. Arch and Omarchy use OpenSSL 4. Debian and Fedora use OpenSSL 3. 0.1.2 provides no supported desktop package for Ubuntu, Mint, Alpine, ARM64 or other distribution versions. Older `.tar.gz` archives contain CLI tools only.

### Let the Linux ZIP choose a package

In the extracted `Spokello-0.1.2-Linux` folder, check that `install.sh` and all three packages are present. Run the script as your regular user.

```sh
bash install.sh
```

The script selects one package, verifies it and invokes Pacman, APT or DNF through `sudo`. Review the proposed changes before confirming. The package manager may download dependencies. Continue with [desktop setup](#desktop-setup-on-windows-and-linux).

### Install one Linux package manually

If you prefer a single download, choose only your distribution below. Leave the package intact. Run the first line and compare the digest before running the second line. These local packages lack distribution signatures. If your system requires them, keep that policy in place.

#### Arch Linux and Omarchy

[Download the Pacman package](https://github.com/richard-skn/spokello/releases/download/v0.1.2/spokello-desktop-0.1.2-1-x86_64.pkg.tar.zst)

```sh
sha256sum ./spokello-desktop-0.1.2-1-x86_64.pkg.tar.zst
sudo pacman -U ./spokello-desktop-0.1.2-1-x86_64.pkg.tar.zst
```

#### Debian 13

[Download the DEB](https://github.com/richard-skn/spokello/releases/download/v0.1.2/spokello-desktop_0.1.2-1_amd64.deb)

```sh
sha256sum ./spokello-desktop_0.1.2-1_amd64.deb
sudo apt install ./spokello-desktop_0.1.2-1_amd64.deb
```

#### Fedora 44

[Download the RPM](https://github.com/richard-skn/spokello/releases/download/v0.1.2/spokello-desktop-0.1.2-1.x86_64.rpm)

```sh
sha256sum ./spokello-desktop-0.1.2-1.x86_64.rpm
sudo dnf install ./spokello-desktop-0.1.2-1.x86_64.rpm
```

### Start and troubleshoot on Linux

Open **Spokello** from the application menu or run `/usr/bin/whisperless-gtk` without `sudo`. Use `/usr/bin/whisperless-gtk --version` to confirm 0.1.2. The package includes `whisperless-cli` and `/usr/lib/whisperless/whisper-cli`. Run `whisperless-cli models` to check helper availability.

- **No window or only an old CLI.** Try the absolute GTK path above. Use `command -v whisperless` to look for an earlier copy in `~/.local/bin`. If libraries are missing, check your distribution and its normal package sources. Do not force installation.
- **No input level.** Use an unlocked graphical session with a user D-Bus, logind, PipeWire and a running session manager. With WirePlumber, inspect `wpctl status` and choose a microphone instead of an output monitor. Run `whisperless-cli mic test` for a five-second local level check.
- **Background startup.** `whisperless-gtk --background` starts without a window. Automatic startup is off by default. Choose one method in the [Hyprland and autostart guide](ARCH-PAKET.md#start-at-sign-in). `whisperless-gtk --quit` exits fully.
- **Removal.** Disable automatic startup and quit. Use `sudo pacman -R spokello`, `sudo apt remove spokello` or `sudo dnf remove spokello` as appropriate. For 0.1.1 and earlier, use the [previous package name](LINUX.md#package-names-in-012) `whisperless` instead. Review the proposed changes. Personal files and credentials remain separate.

See [Linux](LINUX.md) for package requirements, CLI use and source builds.

## Desktop setup on Windows and Linux

1. Under **Audio & Language**, choose your microphone and check its level.
2. For [local recognition](LOKAL.md), choose **Providers → Local & Open Source → Dictations**. Select **Tiny** (about 32 MB), click **Download**, then **Use**. The assignment changes only after verification.
3. Alternatively, configure a [cloud provider](ANBIETER.md) under **Providers** with your own key. It receives the recording and may charge you. On Linux you need an unlocked Secret Service keyring.
4. Dictate in the window, choose an unused shortcut under **Shortcuts** and try it in an empty field. On Linux, global shortcuts need Hyprland or a compatible GlobalShortcuts portal. If insertion fails, copy the result from **Overview**.
5. Enable **General → Run in the background** if you want shortcuts to keep working after closing the window.

## Android

Install the [signed Android APK](ANDROID.md) for Android 12 or later. Open the APK over the previous installation to keep your data.

## Updates

Spokello checks for [signed updates](UPDATES.md) in **General**. Public downloads work without a GitHub account.
