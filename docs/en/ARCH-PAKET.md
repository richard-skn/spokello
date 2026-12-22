# Spokello on Arch Linux and Omarchy

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Spokello](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../ARCH-PAKET.md)

[Download the 0.1.2 Pacman package for x86_64](https://github.com/richard-skn/spokello/releases/download/v0.1.2/spokello-desktop-0.1.2-1-x86_64.pkg.tar.zst) · [Download and verify the package](GITHUB-INSTALLATION.md)

The public desktop package includes the GTK app, a background service for your graphical session and the command line. No GitHub account or compiler is required. For a source build or a standalone CLI package, see [Building and running on Arch](ARCH-LINUX.md).

Use `spokello` to open the desktop app. The Pacman package is called `whisperless` through 0.1.1 and [`spokello` after that](LINUX.md#package-names-in-012). The `whisperless` command stays available for scripts. The standalone CLI installer also creates `spokello` if the name is free.

## Install the desktop package

Use the **GTK desktop package** if you want a window. The older CLI packages and the archive for `~/.local/bin` have no window or systemd unit.

Open a terminal in the download directory. Check the digest against a trusted value obtained independently. A `.sha256` file from the same download cannot establish its origin by itself.

```sh
sha256sum ./spokello-desktop-0.1.2-1-x86_64.pkg.tar.zst
pacman -Qlp ./spokello-desktop-0.1.2-1-x86_64.pkg.tar.zst
```

Look for both `usr/bin/whisperless-gtk` and `whisperless.service` in the file list. If either is missing, stop and check which edition you downloaded. The local package has no distribution signature. Keep your system's signature policies in place.

```sh
sudo pacman -U ./spokello-desktop-0.1.2-1-x86_64.pkg.tar.zst
```

[Pacman](https://man.archlinux.org/man/pacman.8.en) installs 0.1.2 as `whisperless`. Automatic startup is off by default. Open **Spokello** from the application menu or run `/usr/bin/whisperless` as your regular user. If you see a terminal command instead of a window, run `command -v whisperless`. An earlier copy in `~/.local/bin` can take precedence. The menu launches `/usr/bin/whisperless-gtk` directly.

To install **from the full source tree**, run `./scripts/install.sh` as your regular user from the repository root. The script checks for missing packages and asks you to confirm installation through Pacman. If you installed Rustup through Pacman, it can [fetch the project's Rust toolchain](https://rust-lang.github.io/rustup/environment-variables.html). This source build needs a separate helper for local recognition. The published desktop package already includes it.

Own desktop builds include `/usr/bin/spokello-mcp` for [dictionary sharing](WOERTERBUCH.md). If you supply prebuilt programs, provide `--gtk` and `--cli` together and optionally add `--mcp`. The helper starts only when a client or user runs it.

## Dictate with the window closed

Finish setup in the window. Under **Audio & Language**, select and check your microphone. For local dictation, choose **Providers → Local & Open Source → Dictations**, download a model with **Download** and select **Use**. Choose unused shortcuts under **Shortcuts**. Try starting and canceling a recording before using them for anything sensitive.

Turn on **General → Run in the background** to keep shortcuts available when you close the window. Save or discard an active meeting first. The menu opens the same instance again. Choose **Quit Spokello** or press Ctrl+Q to quit fully.

`whisperless-gtk --background` starts the app without opening its main window. It leaves an already open window visible. This process belongs to the signed-in user's graphical session and needs the user D-Bus. Starting it does not start a recording. **Download updates automatically** applies in the background too.

| Action | Command |
| --- | --- |
| Show or reopen the window | `whisperless-gtk` |
| Open a note or the meetings view | `whisperless-gtk --note` or `whisperless-gtk --meetings` |
| Cancel a desktop recording | `whisperless-gtk --cancel` |
| Quit the desktop app | `whisperless-gtk --quit` |
| Check the CLI version or commands | `whisperless-cli --version` or `spokello --help` |

## Start at sign-in

Choose **one** method. Skip this section if you prefer to start the app manually.

### Use the app setting

Turn on **General → Start at login** if your session supports [XDG Autostart](https://specifications.freedesktop.org/autostart/latest/). This switch manages only `app.whisperless.Background.desktop` in your personal autostart directory, usually `~/.config/autostart/`. It leaves systemd and Hyprland settings alone. Turn the switch off to undo it.

### Use the systemd user service

[Hyprland with UWSM](https://wiki.hypr.land/configuring/extra/systemd/) can provide `graphical-session.target`. Run `systemctl --user is-active graphical-session.target` in your desktop session. Continue if it is active and the user manager knows the display and current Hyprland instance. Save your work, quit any manually started copy and run these commands without `sudo`.

```sh
systemctl --user daemon-reload
systemctl --user enable --now whisperless.service
systemctl --user is-active whisperless.service
```

`active` means the service started. For a single session, replace the enable command with `systemctl --user start whisperless.service`. The unit cannot take over an app you opened manually, so it can be inactive while Spokello is running.

If startup fails, inspect `systemctl --user status whisperless.service`. On Hyprland the service needs both `WAYLAND_DISPLAY` and `HYPRLAND_INSTANCE_SIGNATURE`. If the service lacks the session environment, start directly from Hyprland instead. To disable the unit, save your work and run `systemctl --user disable --now whisperless.service`.

### Start directly from Hyprland

For a [Lua configuration](https://wiki.hypr.land/configuring/core/autostart/), back up your personal startup file and add this block once. On [Omarchy configurations that load `hypr.autostart`](https://github.com/omacom/omarchy/blob/v4.6.1/config/hypr/hyprland.lua#L16-L23), the file is `~/.config/hypr/autostart.lua`.

```lua
hl.on("hyprland.start", function()
    hl.exec_cmd("/usr/bin/whisperless-gtk --background")
end)
```

Only for an older Hyprlang `.conf` configuration, use `exec-once = /usr/bin/whisperless-gtk --background` instead. Check `hyprctl configerrors`. The command runs at your next sign-in. To undo it, remove only your own entry. The package leaves Hyprland configuration files untouched.

## Update or remove the desktop app

With automatic updates enabled, Spokello checks GitHub at startup and roughly every six hours. Public downloads require no sign-in. If you previously enabled private access, turn off **Private GitHub access** under **General**. In Alpha 8 the switch is called **Privates GitHub-Repository**. Click **Check**. If a newer signed release is available, the app downloads the matching package.

Finish recordings and save open notes and meetings. Click **Install** and confirm the system prompt. This requires Polkit and a graphical authentication agent. Choose **Restart now** at the bottom left after installation. In earlier releases, quit and reopen Spokello. See [Updates](UPDATES.md) for details.

To update manually, quit the app, install the next verified desktop package with `sudo pacman -U ./FILE.pkg.tar.zst` and start the app as before. On the [first upgrade](LINUX.md#package-names-in-012), check that Pacman replaces `whisperless` with `spokello`.

To uninstall, disable your chosen startup method, quit the app and run `sudo pacman -R spokello` (use `sudo pacman -R whisperless` through 0.1.1). Your files and keyring entries remain separate.

## Use the CLI or a standalone archive

The desktop package ships both programs. Its `whisperless` launcher accepts existing CLI commands such as `spokello mic test`. **`spokello cancel` cancels CLI dictation. `whisperless-gtk --cancel` cancels desktop recording.** Add separate CLI shortcuts only if you need them and they do not conflict with desktop bindings.

The examples below use `whisperless`. If you installed only the separate `spokello-cli` Pacman package, use `whisperless-cli` in its place.

### Install the CLI archive without a compiler

1. Verify the archive against an independently trusted SHA-256 value before extracting it. Use only a trusted copy.
2. Extract it as your regular user, open a terminal in the extracted directory and review `Build.txt` and the two scripts. Rust dependency notices are in `ThirdPartyNotices.txt`.
3. Install without `sudo`. This path requires neither Rust nor Python.

```sh
./scripts/install.sh --prebuilt
```

The installer checks the system files and copies the executable to `~/.local/bin/whisperless`. If the directory is outside your search path, use `"$HOME/.local/bin/whisperless"` in place of `whisperless`. To use the archive in place, check prerequisites with `./scripts/check-arch.sh --prebuilt`, then run `./bin/whisperless`. The archive installer leaves system packages and key bindings unchanged.

### Check the runtime requirements

Use an up-to-date Arch system with glibc 2.39 or later and OpenSSL 4. If a library is missing, update your system normally or build from source. Never rename or symlink an older library to imitate a different version.

| Feature | Required components |
| --- | --- |
| Recording | `pipewire-audio`, a running PipeWire session and a session manager such as WirePlumber |
| Session state | `loginctl` from `systemd` and, on Hyprland, [`hyprctl`](https://archlinux.org/packages/extra/x86_64/hyprland/files/) |
| Network access | `openssl` and `ca-certificates` |
| Cloud credentials | `libsecret` and an accessible Secret Service keyring |
| Wayland clipboard | `wl-clipboard` 2.3 or later |
| Visible notifications | `libnotify` and a running notification service |

Before recording with `--copy`, Spokello checks for a Wayland socket and looks for [`--sensitive`](https://github.com/bugaevc/wl-clipboard/blob/v2.3.0/src/wl-copy.c#L104-L123) in `/usr/bin/wl-copy --help`. If copying subsequently fails, there is no CLI text history to recover from. Choose `--note` only if you want to save the result permanently.

## Check the microphone

```sh
spokello --version
spokello mic test
```

Speak for five seconds and watch the level. This stays local, writes no recording to disk and requires no key.

With WirePlumber, [`wpctl status --name`](https://man.archlinux.org/man/extra/wireplumber/wpctl.1.en) lists devices under **Audio → Sources**. Pick a microphone and avoid desktop audio monitors. The number at the start of the line is the ID for `wpctl inspect ID`. From that output, use `node.name` or `object.serial` in place of `NODE` in `spokello mic test --input NODE`. Use only ASCII letters, digits, periods, underscores, colons and hyphens. A name cannot start with a hyphen.

**If the session check fails**, open a terminal on your unlocked desktop and run the following. Use the second command only on Hyprland.

```sh
loginctl show-session auto -p Id -p Active -p LockedHint --no-pager
hyprctl locked
```

Expect a session ID, `Active=yes`, `LockedHint=no` and exactly `false` from [`hyprctl locked`](https://wiki.hypr.land/configuring/core/advanced-configuration/using-hyprctl/). Recording cannot start if the current Hyprland instance is missing or the combined checks exceed 300 ms. Spokello checks again roughly every two seconds during recording. Finish before locking the screen or closing the lid.

## Dictate locally without a key

The desktop package includes `/usr/lib/whisperless/whisper-cli`. For standalone or custom builds, use the [Arch whisper-cpp package](https://archlinux.org/packages/extra/x86_64/whisper-cpp/files/). Spokello also checks `/usr/bin/whisper-cli` and `/usr/local/bin/whisper-cli`.

```sh
spokello models
spokello models download local/tiny
spokello dictate --copy --model local/tiny --languages en
```

`models` lists the helper and model availability. The Tiny download is about 32 MB from [Hugging Face](https://huggingface.co/ggerganov/whisper.cpp). Spokello checks the size and SHA-256 digest. Ctrl+C cancels the download. Once installed, the model works offline. Wait for **Aufnahme läuft.** before speaking and press Enter on an empty line to finish.

**Specify `--model local/tiny` on every local invocation.** Other choices are `local/base`, `local/small`, `local/medium` and `local/turbo`. Local models exclude `--live` and `--text-model`. A failed local dictation stays local. Remove just Tiny with `spokello models remove local/tiny`.

## Dictate through a cloud provider

Cloud dictation sends audio to the selected provider and may incur charges. The CLI defaults to OpenAI if you omit the model. Enter your key only at the hidden terminal prompt. Press Enter to confirm or Esc to cancel.

```sh
spokello key set
```

Other providers include Groq, Mistral, Deepgram, ElevenLabs and xAI. Run `spokello --help` for model IDs. For Deepgram, use `spokello key set deepgram/nova-3`. Each provider has one shared Secret Service entry for all its models. A new key replaces that provider's stored key after a successful read request.

For **ElevenLabs**, even an invalid key may allow the model list to load. Only a billable dictation confirms access to Scribe. Spokello checks the key status for Deepgram and xAI, and queries the selected model for OpenAI, Groq and Mistral.

**The microphone choice lasts for one invocation.** Add `--input NODE` every time to keep using the source you checked. Otherwise the default source applies.

```sh
spokello dictate --copy
```

Wait for **Aufnahme läuft.** and say something like “Move the appointment to Friday at two in the afternoon. Do not delete the old entry.” Press **Enter on an empty line** to process, or **Ctrl+C** to cancel. After the copy confirmation, paste the result into a blank field. Check Friday, the time and the word “not”.

| Task | Command |
| --- | --- |
| Use Deepgram with local formatting | `spokello dictate --copy --model deepgram/nova-3` |
| Also send the Deepgram transcript to OpenAI | `spokello dictate --copy --model deepgram/nova-3 --text-model gpt-6-luna` |
| Preserve recognized wording | `spokello dictate raw --copy` |
| Save a prompt as a note | `spokello dictate prompt --note` |
| Stream while speaking | `spokello dictate --copy --live` |
| Check activity and the local OpenAI entry | `whisperless status` |
| Check activity and the local Deepgram entry | `whisperless status --model deepgram/nova-3` |
| Repeat the provider read request | `spokello key test` or `spokello key test deepgram/nova-3` |
| Cancel from a second terminal | `spokello cancel` |
| View notes or statistics | `whisperless notes` or `whisperless stats` |

Keep standard input, output and error attached to the active terminal when using `dictate`. Pressing Enter too early, submitting a nonempty line or waiting eight minutes without confirming cancels the recording. Switching graphical windows does not reliably stop it. Canceling live dictation cannot recall data already sent.

### Choose options for one dictation

`dictate`, `press`, `toggle` and `release` default to `standard` mode. If editing fails or might change the meaning, Spokello keeps the original dictation with possible local formatting. `raw` preserves the recognized wording. The `corrected` and `prompt` modes remain available.

Set your options when starting with `dictate`, `press` or `toggle`. You cannot enable private mode retroactively by adding it to the second toggle.

| Option | Effect |
| --- | --- |
| `--private` | Skip word and dictation counts. The chosen cloud processing still runs. `--copy` replaces the clipboard and `--note` still saves the text. |
| `--languages de,en` | German and English are the defaults. Pass a single code such as `en`, a comma-separated list without spaces or `auto` to detect the language. See `spokello --help` for all codes. |
| `--model MODEL` | Process the audio after release or confirmation. The default is OpenAI's `gpt-transcribe`. Other providers use prefixes such as `groq/` or `deepgram/`. |
| `--live` | Stream audio to OpenAI's `gpt-live-transcribe` as you speak. Incompatible with `--model`. |
| `--text-model MODEL` | For `standard`, `corrected` and `prompt` only. OpenAI defaults to `gpt-6-luna`. Alternatives are `gpt-6.2-sol` and `gpt-6.3-astra`. |

With other cloud providers, formatting stays local unless you add `--text-model`. Doing so sends the transcript to OpenAI as well and may cost extra. The CLI checks both saved keys before recording and leaves the microphone off if either is unavailable.

For a German dictation with a specific file model, original wording and no statistics, run the following.

```sh
spokello dictate raw --copy --private --languages de --model whisper-1
```

## Set up CLI shortcuts on Omarchy and Hyprland

First complete a terminal dictation with the installed version. Check existing bindings and confirm that [desktop notifications](https://man.archlinux.org/man/extra/libnotify/notify-send.1.en) are visible.

```sh
hyprctl binds
notify-send --transient --expire-time=2000 Spokello "Notifications are visible"
```

If there is no notification, stay with `dictate` for now. The following shortcuts are global and may override application functions such as F11 for full screen. Pick free keys, use only one configuration block and assign only one hold key per mode.

| Key | Action |
| --- | --- |
| F7 | Hold for standard dictation |
| F8 | Hold to preserve the recognized wording |
| F9 | Press to start hands-free dictation and press again to finish |
| F10 | Hold to dictate a prompt |
| F11 | Cancel |

**These examples copy the result and default to OpenAI.** For local shortcuts, set `options` to `" --copy --model local/tiny"` after downloading Tiny. In the older configuration, append `--model local/tiny` to every line containing `--copy`. If you installed the desktop package with Pacman, replace `$HOME/.local/bin/whisperless` or `~/.local/bin/whisperless` with `/usr/bin/whisperless`. For the CLI-only package use `/usr/bin/whisperless-cli`.

**Releasing the key or pressing the toggle again starts processing.** If the stop signal never arrives, these shortcuts automatically process the recording after eight minutes. When in doubt, press F11 immediately or run `spokello cancel` and check `whisperless status`.

### Lua configuration

If [`~/.config/hypr/hyprland.lua`](https://github.com/omacom/omarchy/blob/v4.6.1/config/hypr/hyprland.lua#L19-L22) loads your personal bindings, back up `~/.config/hypr/bindings.lua` and append this block once. To pin a microphone, append ` --input NODE` to the `options` string with your verified node name. Preserve the leading space. [`release = true`](https://wiki.hypr.land/configuring/core/binds/flags/) ends a hold when you release the key.

```lua
-- Spokello
do
    local app = '"$HOME/.local/bin/whisperless" '
    local options = " --copy"
    local function hold(key, mode)
        hl.bind(key, hl.dsp.exec_cmd(app .. "press " .. mode .. options))
        hl.bind(key, hl.dsp.exec_cmd(app .. "release " .. mode), { release = true })
    end
    hold("F7", "standard")
    hold("F8", "raw")
    hold("F10", "prompt")
    hl.bind("F9", hl.dsp.exec_cmd(app .. "toggle standard" .. options))
    hl.bind("F11", hl.dsp.exec_cmd(app .. "cancel"))
end
-- End Spokello
```

<details>
<summary>Older bindings.conf configuration</summary>

Use this [Hyprlang block](https://wiki.hypr.land/0.54.0/configuring/binds/) only if [your configuration](https://github.com/omacom/omarchy/blob/v3.5.0/config/hypr/hyprland.conf#L13-L17) loads `~/.config/hypr/bindings.conf`. Back up the file first. If you change a hold key, update both lines for that key. To pin your microphone, append `--input NODE` to every line containing `--copy`.

```ini
# Spokello
bind  = , F7,  exec, ~/.local/bin/whisperless press standard --copy
bindr = , F7,  exec, ~/.local/bin/whisperless release standard
bind  = , F8,  exec, ~/.local/bin/whisperless press raw --copy
bindr = , F8,  exec, ~/.local/bin/whisperless release raw
bind  = , F9,  exec, ~/.local/bin/whisperless toggle standard --copy
bind  = , F10, exec, ~/.local/bin/whisperless press prompt --copy
bindr = , F10, exec, ~/.local/bin/whisperless release prompt
bind  = , F11, exec, ~/.local/bin/whisperless cancel
# End Spokello
```

</details>

### Check and remove bindings

1. Save the file. If needed, run [`hyprctl reload`](https://wiki.hypr.land/configuring/core/advanced-configuration/using-hyprctl/). Review `hyprctl configerrors` and `hyprctl binds`. Keep keys and private text out of your configuration.
2. Check cancellation first. Press F9, wait for **Aufnahme läuft.** and press F11. Confirm with `whisperless status` that dictation has stopped. An unconfirmed cancellation can block new starts for two seconds.
3. Hold F8 and speak a harmless sentence after the notification. Release the key and look for the copy confirmation. Try F7, F10 and then two presses of F9. If you get no feedback, cancel from a terminal.
4. To remove the shortcuts, stop any recording and delete only the section you added between the `Spokello` and `End Spokello` comments. Reload and check the bindings again.

## Manage local data and remove an archive installation

The CLI counts words and dictations by default. `--private` skips counting for one dictation. The CLI keeps no automatic text history or audio files. `--note` stores a persistent note in `library.sqlite3` under `$XDG_DATA_HOME/whisperless/` or `~/.local/share/whisperless/`. File permissions protect the database. It has no additional encryption. Clipboard managers may retain copied text.

Keep a separate Linux library. GTK and the CLI share it. The desktop app can retain history and audio according to your preferences. If the settings are incompatible or history already exists, the CLI refuses library access and preserves the settings. See [Local data and privacy](ARCH-LINUX.md#local-data-and-privacy).

For an **archive installation only**, stop any dictation before updating. Run `./scripts/install.sh --prebuilt --update` from the new trusted archive. If the local digest differs, the installer leaves the existing copy in place.

To remove the saved OpenAI key, run `spokello key remove`. For other providers, supply a model ID, for example `spokello key remove --model deepgram/nova-3`. This removes the shared local entry for all of the provider's models. Revoke the key separately with the provider if necessary. Back up any notes you need, remove your own shortcuts and remove only your `whisperless` and `.whisperless.sha256` files from `~/.local/bin/`. The data directory remains in place.
