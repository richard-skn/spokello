# Spokello for Windows

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Spokello](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../WINDOWS.md)

[Download the 0.1.3 installer](https://github.com/richard-skn/spokello/releases/download/v0.1.3/Spokello-0.1.3-windows-x86_64.exe) · [Download the Windows ZIP](https://github.com/richard-skn/spokello/releases/download/v0.1.3/Spokello-0.1.3-Windows.zip)

Both downloads are public. You need **Windows 10 or 11 on x64**. Setup includes the GTK runtime and installs Spokello for the current user in `%LOCALAPPDATA%\Programs\Whisperless`. It adds a Start menu shortcut and requires no administrator rights. The installer follows your system language. Change the app language in General.

## Install and start

**0.1.3 has no Windows Authenticode signature.** Get your first installer from a source you trust. Compare the SHA-256 digest of your download with an independently trusted value. A checksum bundled with the file cannot establish the publisher's identity.

Save your work and choose **Quit Spokello** if an earlier copy is running, including in the background. Use one of the following methods.

### Run the setup wizard

Open PowerShell in the download directory to calculate the file digest.

```powershell
Get-FileHash .\Spokello-0.1.3-windows-x86_64.exe -Algorithm SHA256
```

After verifying the file, double-click the EXE. Follow the wizard and select **Open Spokello** to launch the app. You can also open **Spokello** from the Start menu.

### Install from the ZIP

Check the ZIP digest with `Get-FileHash .\Spokello-0.1.3-Windows.zip -Algorithm SHA256`. Use **Extract All** and open PowerShell in the extracted folder containing both `install.cmd` and the EXE.

```powershell
.\install.cmd
```

The script checks the EXE with [Get-FileHash](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/get-filehash?view=powershell-5.1), runs setup without the wizard and waits for it to finish. Open **Spokello** from the Start menu.

## Set up dictation

1. Allow desktop apps to use the microphone in Windows settings. Choose the input and check its level under **Audio & Language** in Spokello.
2. For [local recognition](LOKAL.md), open **Providers → Local & Open Source**. Select **Dictations** for dictation, then choose a model. **Tiny** needs about 32 MB. Click **Download** to download it and **Use** to select it. The installer includes the `whisper-cli.exe` CPU helper. Models download separately. If you have already selected a local dictation model, the app starts verifying its file in the background without opening the microphone. It checks that the file still matches the verified version when you dictate.
3. Place the caret before recording. Under **General**, **Insert directly** and **Insert in the original text field** are on by default. You can work in a different app while recording or processing. Spokello rechecks the first window and field and leaves your current app in front. With the second option off, keep the target in front.

- In supported Unicode Edit and RichEdit controls, Spokello checks text and caret at the start, stop and just before [insertion](https://learn.microsoft.com/en-us/windows/win32/controls/em-replacesel). Existing text is fine. A selection, a protected field or a late initial check prevents direct entry.
- Recognized UI Automation chat composers must be empty because [SetValue](https://learn.microsoft.com/en-us/windows/win32/api/uiautomationclient/nf-uiautomationclient-iuiautomationvaluepattern-setvalue) replaces the entire value. When retaining the original field, Spokello checks this at the start as well. It keeps the original object and also checks its [runtime ID](https://learn.microsoft.com/en-us/windows/win32/api/uiautomationclient/nf-uiautomationclient-iuiautomationelement-getruntimeid). Switching windows within the same app or a changed window caption can prevent delivery.

For a foreground destination, the final check also compares the [last input tick](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-getlastinputinfo). For a background destination, changes to the target matter. A reported session interruption blocks direct entry. No key values or coordinates are needed. UI Automation [batches](https://learn.microsoft.com/en-us/windows/win32/winauto/uiauto-cachingforclients) metadata without caching text or history. Changes between the final check and the write may go undetected. The direct write itself does not use the clipboard. If it fails or cannot be confirmed, Spokello may then [copy the text automatically](DATEN.md#drafts-and-clipboard).

After insertion, Spokello checks the entire dictation and the surrounding text in the same field. If the insertion point is unambiguous, moving the caret or selecting text afterwards is fine. Some multiline RichEdit controls can count line breaks in two different ways. In that case, the final caret position also needs to match the result.

If a chat composer takes time to show the text, Spokello checks the empty field up to four times. The last check is scheduled for about 300 milliseconds after writing. Slow responses can take longer. Spokello never repeats the insertion or sends the message. You may also see **Couldn’t confirm insertion** if you have already typed more text or changed fields. Check the destination first and [copy the draft only if needed](UEBERGABE.md).

Spokello reads the [DPI for each window](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-getdpiforwindow). The bundled [GTK 4.24.2](https://github.com/GNOME/gtk/blob/4.24.2/gdk/win32/gdkdisplay-win32.c#L1258-L1301) uses integer surface scales on Windows. The app supplies the missing fraction for content and pointer targets at settings such as 125%, 150% and 175%. It checks again when changing monitors.

The initial window size takes the available work area into account. If the minimum window including borders would not fit, Spokello opens maximized. You can resize it afterwards. The app can lower its minimum size when the window [enters a smaller display](https://docs.gtk.org/gdk4/signal.Surface.enter-monitor.html) or the scale factor changes. The recording strip sits centered near the bottom of the target monitor’s work area. At 100% scaling it measures 164 × 58 pixels, 24 pixels above the edge. Both measurements follow Windows display scaling. A repeating wave replaces the meter after release, without a timer. The app checks the work area of the target window about once per second, including after undocking. It does not follow a different foreground window.

The miniature waveform in the notification area turns violet while recording. Its five bars follow the input level at up to eight frames per second. With animations disabled, the violet icon remains still. Selecting it during recording or handoff leaves focus in the editor. If the notification area is unavailable at startup, registration is retried after five seconds. The app restores the icon when the [taskbar restarts](https://learn.microsoft.com/en-us/windows/win32/shell/taskbar). The recording strip works independently of the notification area.

**Quick taps to stop.** Windows can deliver a [registered shortcut](https://learn.microsoft.com/en-us/windows/win32/inputdev/wm-hotkey) after the physical key is up. With recent input, this can stop a matching hands-free recording. It cannot start a new one. A detected lock invalidates prior presses. The app also rejects new recording commands delayed by more than half a second. If a longer system stall leaves the strip in recording mode, press the shortcut again or choose **Stop** in the open main window. Clicking the waveform opens the app only while idle. In the local window, release follows the original physical key even if Shift changes its symbol. Losing focus releases only a key held locally in that window.

Spokello checks the Windows session at launch. A detected lock or disconnect cancels capture, removes temporary drafts, test results and recovery audio, and invalidates pending insertions. Unlocking requires a fresh session check. Queued shortcut events from an earlier session cannot finish a new dictation. A press during a key check or transcription retry does not toggle the next dictation off.

The app subscribes to [Windows session notifications](https://learn.microsoft.com/en-us/windows/win32/termserv/wm-wtssession-change) to catch brief locks. If the service is unavailable at login, registration is retried even in the background. A short lock between polls can go undetected without a notification. If session status is unavailable at launch, the local library remains accessible. Recording and insertion require a verified active session.

For [meetings](MEETINGS.md), obtain everyone's consent before recording. The **System audio** switch adds system audio to a manual recording. This can capture notifications, audio from other apps and even other Windows sessions. Automatic recordings use only the approved microphone.

### Keep shortcuts active

Under **General**, two switches control separate behaviors.

- **Run in the background** keeps the app running when you close its window. When idle, select the waveform in the notification area or the Start menu shortcut. Windows may place the waveform among the hidden icons. Choose **Quit Spokello** to quit completely.
- **Start at login** starts the installed executable with `--background` at sign-in. It registers the current user's entry under `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`.

## Update the app

Before returning to a version without **Insert in the original text field**, turn this option back on under **General**. Its default state omits the extra entry in `desktop.json`. Older versions cannot load settings containing the new entry.

Open **General** and leave **Private GitHub access** off. Public updates require no GitHub account or CLI. Select **Check** for a manual check. With **Download updates automatically** enabled, Spokello checks at startup and every six hours.

The [updater](../../crates/core/src/update.rs) verifies the P-256 signature on the manifest and checks the package digest. The [GTK app](../../linux/src/updates.rs) verifies the cached copy again before launching setup. Save your work and choose **Install**. With automatic updates enabled, a ready update can also run when you quit normally and the app is idle. Both paths run setup with `/S /UPDATE` and require a higher build number.

Only private repositories need the optional GitHub CLI integration. On Windows it uses an existing sign-in at `C:\Program Files\GitHub CLI\gh.exe`. See [Updates](UPDATES.md) for verification and access details.

## Recover from an interrupted installation

[Setup](../../linux/packaging/windows/setup.nsi) first unpacks into `Whisperless.new` next to the installed app and runs `whisperless-gtk.exe --version` there. It waits up to 30 seconds for Windows to release the installed executable. It never forces the app to quit. If you see **Spokello is still running**, quit from the app menu and try again.

Before switching versions, setup renames the old directory to `Whisperless.previous.<Build>`. If the switch or registration fails, setup attempts to restore the previous installation. After a successful update it removes only known package files from the backup. Files you added can remain there.

If a power failure, locked file or rollback error leaves working directories behind, proceed carefully.

1. Quit Spokello and back up all the affected directories in `%LOCALAPPDATA%\Programs`.
2. Check the previous copy's `Whisperless.version` against `DisplayVersion` and its build against `Build` under `HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\app.whisperless.Desktop`. Verify that `InstallLocation` points to the original directory.
3. Only if that directory is missing and the previous copy matches the registration, move the verified previous directory back to `%LOCALAPPDATA%\Programs\Whisperless`. Never overwrite an occupied directory. If you cannot identify the correct copy, preserve the backups.

## Uninstall

Remove any saved provider keys in Spokello first if you no longer want them stored. Quit the app and choose **Installed apps → Spokello → Uninstall** in Windows settings, or **Installierte Apps → Spokello → Deinstallieren** on a German system.

The uninstaller removes the registered installation, its Start menu shortcut and the matching startup entry. It preserves additional files and the profile in `%LOCALAPPDATA%\Whisperless`, including your library, settings, models and updates. Saved provider credentials remain in Windows Credential Manager.

## Build the installer

Build the [GTK app](../../linux/Cargo.toml) in release mode for `x86_64-pc-windows-gnu`. Use [GTK for Windows](https://www.gtk.org/docs/installations/windows/) and a matching [MSYS2 UCRT64 runtime](https://packages.msys2.org/packages/mingw-w64-ucrt-x86_64-gtk4). The 0.1.3 configuration uses GTK 4.24.2, GLib 2.90.3, Adwaita and hicolor icons, Fontconfig, libthai and the MSYS2 message catalogs. Include the runtime license files under `share/licenses`.

Install Python 3, Cargo for the local license report, `objdump` with PE support, `glib-compile-schemas`, `7zz` or `7z` and `rsvg-convert`. On macOS the packager uses `sips` for the icons.

The update notice uses the Adwaita icon `share/icons/Adwaita/symbolic/ui/window-close-symbolic.svg` from the GTK runtime. Setup only cleans this path from backups of build 12 or later. From build 13 the same rule applies to the log icon `share/icons/Adwaita/symbolic/status/dialog-information-symbolic.svg`.

**Match the NSIS compiler and x64 modules.** Use the same [MSYS2 NSIS package](https://packages.msys2.org/packages/mingw-w64-ucrt-x86_64-nsis) for both. 0.1.3 uses NSIS 3.13-2 with `amd64-unicode`, `NSIS_MAX_STRLEN=8192` and `NSIS_CONFIG_LOG=yes`. A mismatch in buffer sizes can produce an installer that builds successfully but crashes on launch. When cross-compiling, build the host compiler with the same settings and point `NSISDIR` to the matching NSIS resources.

Before compiling, point `WINDRES` at the MinGW resource compiler and `SPOKELLO_ICON` at the absolute path of a regular `Spokello.ico`. The resource script in [build.rs](../../linux/build.rs) embeds the file description and build number. The packager checks them before it builds the installer. Generate the same seven icon sizes as the installer with [the icon exporter](../../scripts/package-desktop-windows.py).

The following example assumes a configured UCRT64 development shell at the repository root and a [prepared local helper](#bundle-the-local-helper). Remap build paths for Cargo as in [the Arch packager](../../scripts/package-arch.py). Use the path format seen by your compiler and include custom Cargo and Rustup locations if needed.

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

The [packager](../../scripts/package-desktop-windows.py) verifies the architecture and follows DLL imports recursively. It compiles GTK schemas, gathers the icons referenced by the app and creates `ThirdPartyNotices.txt`. You can supply a matching Windows report from [desktop-notices.py](../../scripts/desktop-notices.py) with `--notices FILE`. After building the installer, the script extracts it with 7-Zip and compares its contents with the inputs. Use a new output directory if an existing build differs.

Before distributing a build, review the license and source distribution requirements for every bundled library, including LZO and JBIG-KIT pulled in through Cairo and TIFF. Windows code signing, approval of the update manifest and publication are separate steps.

### Bundle the local helper

On an Apple Silicon Mac with Command Line Tools, [build-local-whisper-windows.sh](../../scripts/build-local-whisper-windows.sh) builds the x64 helper offline. Prepare the [whisper.cpp and CMake archives](LOKAL.md) in `target/local-whisper/` and the [Zig 0.17.1 archive](../../scripts/linux-tools.py) at `target/arch-cross/zig.tar.xz`. The script verifies each archive by SHA-256 and extracts it into temporary storage.

```sh
./scripts/build-local-whisper-windows.sh target/windows-whisper
```

Use a new output directory. If you build the installer elsewhere, transfer the entire directory to the packaging host. Whisper, ggml and the C++ runtime are linked statically. Recognition runs on the CPU and requires neither AVX nor a GPU.

With `--local-whisper`, the packager compares the files with `SHA256SUMS` and checks the helper's architecture, executable type, version markers, DLL imports and license notices. Setup installs `whisper-cli.exe` and `WhisperNotices.txt` alongside the GTK app. Omit the option only if you intend to build without local recognition.
