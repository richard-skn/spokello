# Whisperless for Windows

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Whisperless](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../WINDOWS.md)

[Download the Alpha 9 installer](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.9/Whisperless-0.1.0-alpha.9-windows-x86_64.exe) · [Download the Windows ZIP](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.9/Whisperless-0.1.0-alpha.9-Windows.zip)

Both downloads are public. You need **Windows 10 or 11 on x64**. Setup includes the GTK runtime and installs Whisperless for the current user in `%LOCALAPPDATA%\Programs\Whisperless`. It adds a Start menu shortcut and requires no administrator rights. The installer and app in Alpha 9 use German labels.

## Install and start

**Alpha 9 has no Windows Authenticode signature.** Get your first installer from a source you trust. Compare the SHA-256 digest of your download with an independently trusted value. A checksum bundled with the file cannot establish the publisher's identity.

Save your work and choose **Whisperless beenden** if an earlier copy is running, including in the background. Use one of the following methods.

### Run the setup wizard

Open PowerShell in the download directory to calculate the file digest.

```powershell
Get-FileHash .\Whisperless-0.1.0-alpha.9-windows-x86_64.exe -Algorithm SHA256
```

After verifying the file, double-click the EXE. Follow the wizard and select **Whisperless öffnen** to launch the app. You can also open **Whisperless** from the Start menu.

### Install from the ZIP

Check the ZIP digest with `Get-FileHash .\Whisperless-0.1.0-alpha.9-Windows.zip -Algorithm SHA256`. Use **Extract All** and open PowerShell in the extracted folder containing both `install.cmd` and the EXE.

```powershell
.\install.cmd
```

The script checks the EXE with [Get-FileHash](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/get-filehash?view=powershell-5.1), runs setup without the wizard and waits for it to finish. Open **Whisperless** from the Start menu.

## Set up dictation

1. Allow desktop apps to use the microphone in Windows settings. Choose the input and check its level under **Audio & Sprache** in Whisperless.
2. For [local recognition](LOKAL.md), open **Anbieter → Lokal & Open Source**. Select **Diktate** for dictation, then choose a model. **Tiny** needs about 32 MB. Click **Laden** to download it and **Verwenden** to select it. The installer includes the `whisper-cli.exe` CPU helper. Models download separately.
3. Try a short dictation in an empty text field. Whisperless can insert text directly into compatible standard Windows controls. If the target is unclear, copy the text from the app.

For [meetings](MEETINGS.md), obtain everyone's consent before recording. The **Systemton** switch adds system audio to a manual recording. This can capture notifications, audio from other apps and even other Windows sessions. Automatic recordings use only the approved microphone.

### Keep shortcuts active

Under **Allgemein**, two switches control separate behaviors.

- **Im Hintergrund aktiv** keeps the app running when you close its window. Open Whisperless from the Start menu to show it again. Choose **Whisperless beenden** to quit completely.
- **Bei Anmeldung starten** starts the installed executable with `--background` at sign-in. It registers the current user's entry under `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`.

## Update the app

Open **Allgemein** and leave **Privater GitHub-Zugriff** off. In Alpha 8 this setting is called **Privates GitHub-Repository**. Public updates require no GitHub account or CLI. Select **Prüfen** for a manual check. With **Updates automatisch laden** enabled, Whisperless checks at startup and every six hours.

The [updater](../../crates/core/src/update.rs) verifies the P-256 signature on the manifest and checks the package digest. The [GTK app](../../linux/src/updates.rs) verifies the cached copy again before launching setup. Save your work and choose **Installieren**. With automatic updates enabled, a ready update can also run when you quit normally and the app is idle. Both paths run setup with `/S /UPDATE` and require a higher build number.

Only private repositories need the optional GitHub CLI integration. On Windows it uses an existing sign-in at `C:\Program Files\GitHub CLI\gh.exe`. See [Updates](UPDATES.md) for verification and access details.

## Recover from an interrupted installation

[Setup](../../linux/packaging/windows/setup.nsi) first unpacks into `Whisperless.new` next to the installed app and runs `whisperless-gtk.exe --version` there. It waits up to 30 seconds for Windows to release the installed executable. It never forces the app to quit. If you see **Whisperless ist noch aktiv**, quit from the app menu and try again.

Before switching versions, setup renames the old directory to `Whisperless.previous.<Build>`. If the switch or registration fails, setup attempts to restore the previous installation. After a successful update it removes only known package files from the backup. Files you added can remain there.

If a power failure, locked file or rollback error leaves working directories behind, proceed carefully.

1. Quit Whisperless and back up all the affected directories in `%LOCALAPPDATA%\Programs`.
2. Check the previous copy's `Whisperless.version` against `DisplayVersion` and its build against `Build` under `HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\app.whisperless.Desktop`. Verify that `InstallLocation` points to the original directory.
3. Only if that directory is missing and the previous copy matches the registration, move the verified previous directory back to `%LOCALAPPDATA%\Programs\Whisperless`. Never overwrite an occupied directory. If you cannot identify the correct copy, preserve the backups.

## Uninstall

Remove any saved provider keys in Whisperless first if you no longer want them stored. Quit the app and choose **Installed apps → Whisperless → Uninstall** in Windows settings, or **Installierte Apps → Whisperless → Deinstallieren** on a German system.

The uninstaller removes the registered installation, its Start menu shortcut and the matching startup entry. It preserves additional files and the profile in `%LOCALAPPDATA%\Whisperless`, including your library, settings, models and updates. Saved provider credentials remain in Windows Credential Manager.

## Build the installer

Build the [GTK app](../../linux/Cargo.toml) in release mode for `x86_64-pc-windows-gnu`. Use [GTK for Windows](https://www.gtk.org/docs/installations/windows/) and a matching [MSYS2 UCRT64 runtime](https://packages.msys2.org/packages/mingw-w64-ucrt-x86_64-gtk4). The Alpha 9 configuration uses GTK 4.24.2, GLib 2.90.2, Adwaita and hicolor icons, Fontconfig, libthai and the German message catalogs. Include the runtime license files under `share/licenses`.

Install Python 3, Cargo for the local license report, `objdump` with PE support, `glib-compile-schemas`, `7zz` or `7z` and `rsvg-convert`. On macOS the packager uses `sips` for the icons.

**Match the NSIS compiler and x64 modules.** Use the same [MSYS2 NSIS package](https://packages.msys2.org/packages/mingw-w64-ucrt-x86_64-nsis) for both. Alpha 9 uses NSIS 3.13-2 with `amd64-unicode`, `NSIS_MAX_STRLEN=8192` and `NSIS_CONFIG_LOG=yes`. A mismatch in buffer sizes can produce an installer that builds successfully but crashes on launch. When cross-compiling, build the host compiler with the same settings and point `NSISDIR` to the matching NSIS resources.

The following example assumes a configured UCRT64 development shell at the repository root and a [prepared local helper](#bundle-the-local-helper). Remap build paths for Cargo as in [the Arch packager](../../scripts/package-arch.py). Use the path format seen by your compiler and include custom Cargo and Rustup locations if needed.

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

The [packager](../../scripts/package-desktop-windows.py) verifies the architecture and follows DLL imports recursively. It compiles GTK schemas, gathers the icons referenced by the app and creates `ThirdPartyNotices.txt`. You can supply a matching Windows report from [desktop-notices.py](../../scripts/desktop-notices.py) with `--notices FILE`. After building the installer, the script extracts it with 7-Zip and compares its contents with the inputs. Use a new output directory if an existing build differs.

Before distributing a build, review the license and source distribution requirements for every bundled library, including LZO and JBIG-KIT pulled in through Cairo and TIFF. Windows code signing, approval of the update manifest and publication are separate steps.

### Bundle the local helper

On an Apple Silicon Mac with Command Line Tools, [build-local-whisper-windows.sh](../../scripts/build-local-whisper-windows.sh) builds the x64 helper offline. Prepare the [whisper.cpp and CMake archives](LOKAL.md) in `target/local-whisper/` and the [Zig 0.17.1 archive](../../scripts/linux-tools.py) at `target/arch-cross/zig.tar.xz`. The script verifies each archive by SHA-256 and extracts it into temporary storage.

```sh
./scripts/build-local-whisper-windows.sh target/windows-whisper
```

Use a new output directory. If you build the installer elsewhere, transfer the entire directory to the packaging host. Whisper, ggml and the C++ runtime are linked statically. Recognition runs on the CPU and requires neither AVX nor a GPU.

With `--local-whisper`, the packager compares the files with `SHA256SUMS` and checks the helper's architecture, executable type, version markers, DLL imports and license notices. Setup installs `whisper-cli.exe` and `WhisperNotices.txt` alongside the GTK app. Omit the option only if you intend to build without local recognition.
