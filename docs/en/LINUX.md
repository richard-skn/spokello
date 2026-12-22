# Spokello for Linux

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Spokello](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../LINUX.md)

[Download the Linux desktop bundle for 0.1.2](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2-Linux.zip) directly from GitHub. No account is required.

Choose the 0.1.2 desktop package for dictation, notes, history, meetings and background shortcuts. It includes the `whisperless-cli` command. The standalone CLI package is for [terminal use only](#use-the-command-line). Package managers treat the two packages as alternatives.

For **Arch Linux or Omarchy**, use the [Pacman and Hyprland guide](ARCH-PAKET.md). Those packages use OpenSSL 4. The Debian and Fedora packages below use OpenSSL 3.

## Package names in 0.1.2

The package manager now lists **`spokello 0.1.2-1`** for the desktop app. The last `1` is the package revision. The 0.1.1 package was named `whisperless`. The standalone command-line package is called `spokello-cli`.

**One-time upgrade** · Save your work and quit Spokello. Verify the new desktop package and install it directly with `sudo apt install ./FILE.deb`, `sudo dnf install ./FILE.rpm` or `sudo pacman -U ./FILE.pkg.tar.zst`. Substitute the actual file starting with `spokello-desktop`. Check that only the previous package is being replaced. There is no need to uninstall it first. The old app accepts only the previous package name. In-app updates work again after this step.

Check the result with `dpkg-query -W spokello`, `rpm -q spokello` or `pacman -Q spokello`. The name `whisperless` may still appear in the replacement, conflict or provides fields [on Debian](https://www.debian.org/doc/debian-policy/ch-relationships.html#replacing-whole-packages-forcing-their-removal) and [on Arch](https://man.archlinux.org/man/PKGBUILD.5.en). Launch with `/usr/bin/spokello`. Existing commands, the service, data and credentials stay in place.

## Install on Debian or Fedora

0.1.2 targets **x86_64** with glibc 2.39 or later, GTK 4.12 or later and GTK4 Layer Shell 1.0 or later. The desktop packages rely on your distribution for these libraries. Check your system in a terminal.

```sh
grep -E '^(PRETTY_NAME|ID|VERSION_ID)=' /etc/os-release
uname -m
getconf GNU_LIBC_VERSION
```

| Distribution and direct download | Key system packages |
| --- | --- |
| [Debian 13 Trixie, amd64, DEB](https://github.com/richard-skn/spokello/releases/download/v0.1.2/spokello-desktop_0.1.2-1_amd64.deb) | [libgtk-4-1](https://packages.debian.org/trixie/libgtk-4-1), [libgtk4-layer-shell0](https://packages.debian.org/trixie/libgtk4-layer-shell0), [libssl3t64](https://packages.debian.org/trixie/libssl3t64), [pipewire-bin](https://packages.debian.org/trixie/amd64/pipewire-bin/filelist), [systemd](https://packages.debian.org/trixie/amd64/systemd/filelist) |
| [Fedora 44, x86_64, RPM](https://github.com/richard-skn/spokello/releases/download/v0.1.2/spokello-desktop-0.1.2-1.x86_64.rpm) | [gtk4](https://packages.fedoraproject.org/pkgs/gtk4/gtk4/fedora-44.html), [gtk4-layer-shell](https://packages.fedoraproject.org/pkgs/gtk4-layer-shell/gtk4-layer-shell/fedora-44.html), [openssl-libs](https://packages.fedoraproject.org/pkgs/openssl/openssl-libs/fedora-44.html), [pipewire-utils](https://packages.fedoraproject.org/pkgs/pipewire/pipewire-utils/fedora-44.html), [systemd](https://packages.fedoraproject.org/pkgs/systemd/systemd/fedora-44.html) |

**Before installing**, compare the SHA-256 digest of the download with a trusted value obtained independently. A checksum shipped alongside a file cannot establish its origin on its own. The DEB and RPM lack distribution signatures. Keep your system's signature policy in place.

### Use the Linux bundle

Extract the whole ZIP into a new directory. Open a terminal in the directory containing `install.sh` and all three packages. Run the following as your regular user.

```sh
bash install.sh
```

The installer selects one package for your system, checks it and calls the package manager through `sudo`. Review the proposed changes before confirming. The package manager may need internet access to install dependencies.

### Install a single package manually

If you downloaded just the DEB or RPM, work in the download directory. Run the first two commands for your distribution, check the digest and inspect the file list before running the last command. Look for both `/usr/bin/whisperless-gtk` and `/usr/lib/systemd/user/whisperless.service`. Some older terminal-only packages also used the name `whisperless`.

**Debian 13**

```sh
sha256sum 'spokello-desktop_0.1.2-1_amd64.deb'
dpkg-deb --contents 'spokello-desktop_0.1.2-1_amd64.deb'
sudo apt install './spokello-desktop_0.1.2-1_amd64.deb'
```

**Fedora 44**

The RPM has no OpenPGP package signature. A system that [requires RPM signatures](https://rpm.org/docs/6.0.x/man/rpm-config.5) may reject it. If that happens, wait for a signed package from a trusted source. On systems that accept digest verification, use the following commands.

```sh
sha256sum 'spokello-desktop-0.1.2-1.x86_64.rpm'
rpm -qpl 'spokello-desktop-0.1.2-1.x86_64.rpm'
sudo dnf install './spokello-desktop-0.1.2-1.x86_64.rpm'
```

## Set up the desktop app

1. Open **Spokello** from the application menu or run `/usr/bin/whisperless` as your regular user. If an old CLI starts, check `command -v whisperless` for a copy earlier on your path, then launch `/usr/bin/whisperless-gtk` directly.
2. Complete setup and check your microphone under **Audio & Language**. Recording requires an unlocked graphical session with a user D-Bus, logind, PipeWire and a running session manager. With WirePlumber, `wpctl status` lists inputs. Choose your microphone rather than a system audio monitor.
3. For [local recognition](LOKAL.md), open **Providers → Local & Open Source**, choose the task, download a model with **Download** and select **Use**. The desktop package already includes the CPU helper. Cloud providers need an accessible Secret Service keyring, receive your audio and may charge you.
4. Dictate a short sentence in the window. Configure a free shortcut under **Shortcuts** and try it in an empty text field. Review history and audio retention under **Privacy**. See [quick copy, live recovery and diagnostic previews](UEBERGABE.md).

On Hyprland, Spokello needs `hyprctl` and the current session identifier. Other desktops need a backend for the [GlobalShortcuts portal](https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.GlobalShortcuts.html). If the desktop does not grant a shortcut, use the window controls. The [Layer Shell library](https://github.com/wmww/gtk4-layer-shell) is required at startup. The floating recorder appears only where the compositor supports the Wayland protocol.

Direct insertion requires an editable text field that AT-SPI can identify unambiguously. Check the destination before dictating. You can also copy the result from **Overview**.

## Work in the background

Enable **General → Run in the background** to keep shortcuts available after closing the window. Finish or discard an active meeting first. Launching the menu entry or `whisperless-gtk` brings the same instance back. Use `whisperless-gtk --background` to start without a window. Starting in the background does not start a recording.

- Cancel a desktop recording with `whisperless-gtk --cancel`.
- Quit completely with **Quit Spokello**, Ctrl+Q or `whisperless-gtk --quit`.

Installation leaves automatic startup off. Choose **one** of these methods if you want Spokello to start with your graphical session.

**In the app**, turn on **General → Start at login**. On desktops supporting [XDG Autostart](https://specifications.freedesktop.org/autostart/latest/), this switch manages only `app.whisperless.Background.desktop` in your personal autostart directory.

**With systemd**, first run `systemctl --user is-active graphical-session.target`. Your session must activate this target and the user manager must know its display. Quit any manually started instance, then run the following without `sudo`.

```sh
systemctl --user daemon-reload
systemctl --user enable --now whisperless.service
systemctl --user is-active whisperless.service
```

For a single session, use `systemctl --user start whisperless.service` after reloading instead of enabling the unit. The service cannot take over an existing process, so an inactive unit can coexist with a running app. Inspect `systemctl --user status whisperless.service` if startup fails. Disable automatic startup using the same method you used to enable it. For systemd, run `systemctl --user disable --now whisperless.service`.

## Update or uninstall

In **General**, leave **Private GitHub access** off for public releases. With **Download updates automatically** enabled, the app checks GitHub at startup and roughly every six hours for a signed update matching the installed package format. Choose **Check** to check now. Save your work, choose **Install** and authorize the installation through your session's Polkit agent. After installation, choose **Restart now** at the bottom left. On 0.1.1 and earlier, quit and reopen Spokello. If the agent is unavailable, install the verified DEB or RPM through your package manager. See [Updates](UPDATES.md) for verification details and limitations.

To uninstall, disable automatic startup, quit Spokello and run `sudo apt remove spokello` on Debian or `sudo dnf remove spokello` on Fedora. For 0.1.1 and earlier, use the package name `whisperless` instead. Review the transaction before confirming. Personal data and credentials are stored separately.

## Use the command line

The desktop package includes `/usr/bin/whisperless-cli`. Separate CLI packages install the same command and documentation under `/usr/share/doc/spokello-cli/`. The CLI packager supports DEB and RPM on x86_64 and ARM64, and Pacman on x86_64. There is no separate in-app updater for the CLI.

If you have a standalone `Spokello-…-Linux-x86_64.tar.gz` or `…-Linux-aarch64.tar.gz` archive, verify its digest and extract it as a regular user. Substitute `./bin/whisperless` for `whisperless-cli` in the commands below.

Portable CLI builds require glibc 2.31 or later and OpenSSL 3. Distribution libraries can raise that minimum. For example, [Debian Bookworm's libssl3](https://packages.debian.org/bookworm/libssl3) requires glibc 2.34. The Arch archive uses glibc 2.39 or later and OpenSSL 4. There is no prebuilt client for musl distributions such as Alpine.

### Check your microphone and choose a destination

1. Use a terminal on your unlocked desktop. Recording requires an active logind session, `/usr/bin/loginctl`, a private `XDG_RUNTIME_DIR`, PipeWire with a session manager and `/usr/bin/pw-record`. Hyprland also requires `/usr/bin/hyprctl`.
2. Run `whisperless-cli --help` to see the available commands. Run `whisperless-cli mic test` and speak for five seconds. The level check stays local. Add `--input NODE` to select a source by PipeWire node name or serial number, both here and when dictating.
3. Choose exactly one destination per dictation. `--note` saves the text in your local library. `--copy` replaces your clipboard and requires Wayland plus `/usr/bin/wl-copy` with [`--sensitive` support](https://github.com/bugaevc/wl-clipboard/releases/tag/v2.3.0). Other apps can still keep copies.

Debian's [pipewire-bin](https://packages.debian.org/trixie/amd64/pipewire-bin/filelist) provides the recorder. Spokello checks the available options before starting. [Debian 13's wl-clipboard 2.2.1](https://packages.debian.org/trixie/wl-clipboard) lacks `--sensitive`, so the example saves a note. For desktop notifications you also need `/usr/bin/notify-send` and a running notification service.

### Dictate locally without an API key

The desktop package includes [whisper.cpp 1.9.6](https://github.com/ggml-org/whisper.cpp/releases/tag/v1.9.6). Spokello looks for `/usr/lib/whisperless/whisper-cli` first. For a custom or standalone build without this helper, install a trusted copy at `/usr/bin/whisper-cli` or `/usr/local/bin/whisper-cli`. The helper and its parent directories must be owned by root and protected against writes by group and others.

```sh
whisperless-cli models
whisperless-cli models download local/tiny
whisperless-cli dictate --model local/tiny --languages en --note
whisperless-cli notes
```

`models` reports helper and model availability. Tiny downloads about 32 MB from [Hugging Face](https://huggingface.co/ggerganov/whisper.cpp). Spokello checks the file size and SHA-256 digest. Ctrl+C cancels the download. Other choices are `local/base`, `local/small`, `local/medium` and `local/turbo`. Use `whisperless-cli models remove local/tiny` to remove just that file.

**Specify `--model local/tiny` or another local model on every invocation.** Omitting the model selects OpenAI. Once downloaded, a local model can work offline. Local recognition excludes `--live` and `--text-model` and never falls back to a cloud service on failure.

Wait for **Aufnahme läuft.**, speak, then press Enter on an empty line to process the recording. Ctrl+C cancels. Keep `dictate` in the foreground terminal and finish before locking the screen or closing the lid.

### Use a cloud provider

Cloud dictation sends audio to the selected provider and can incur charges. You need system CA certificates, an accessible Secret Service keyring and `/usr/bin/secret-tool` from [libsecret-tools on Debian](https://packages.debian.org/trixie/amd64/libsecret-tools/filelist) or `libsecret` on Arch. Enter your key only at the hidden prompt.

```sh
whisperless-cli key set deepgram/nova-3
whisperless-cli dictate --model deepgram/nova-3 --note
```

Run `whisperless-cli --help` for model IDs. All models from a provider share one key. For ElevenLabs, fetching the model list only confirms that the list is accessible. A billable dictation is needed to confirm Scribe access.

The default mode structures the text. With OpenAI, text editing is on by default. With other cloud providers, formatting stays local unless you explicitly add `--text-model` to send the transcript to OpenAI as well. Use `dictate raw` to keep the recognized wording. Review names, numbers and negatives before sharing.

### Manage CLI data and credentials

`--private` disables statistics for one dictation. An explicit `--note` still saves the text. The CLI keeps no automatic text history. The SQLite database for notes and statistics sits alongside the models in `$XDG_DATA_HOME/whisperless/` or `~/.local/share/whisperless/`. File permissions restrict access. The database has no additional encryption.

Cancel an active CLI dictation with `whisperless-cli cancel`. Remove unwanted models and saved keys before uninstalling. For example, `whisperless-cli key remove --model deepgram/nova-3` deletes the local entry for all models from that provider. Revoke the key with the provider separately if needed. Remove the standalone CLI package with its package manager, or remove only the extracted directory for a portable copy. Personal data stays in place.

## Build the desktop packages

Use a trusted checkout on x86_64 Linux with OpenSSL 3 and build as a regular user. Install Python 3.9 or later, [the project's Rust toolchain and Cargo](../../rust-toolchain.toml), a C compiler, pkg-config, binutils with `objdump`, [nFPM 2.49.2](https://github.com/goreleaser/nfpm/releases/tag/v2.49.2) and `bsdtar`. Make sure the tools are on your path.

- Debian 13 needs [libgtk-4-dev](https://packages.debian.org/trixie/libgtk-4-dev), [libgtk4-layer-shell-dev](https://packages.debian.org/trixie/libgtk4-layer-shell-dev), `libssl-dev` and [libarchive-tools](https://packages.debian.org/trixie/libarchive-tools).
- Fedora 44 needs [gtk4-devel](https://packages.fedoraproject.org/pkgs/gtk4/gtk4-devel/fedora-44.html), [gtk4-layer-shell-devel](https://packages.fedoraproject.org/pkgs/gtk4-layer-shell/gtk4-layer-shell-devel/fedora-44.html), [openssl-devel](https://packages.fedoraproject.org/pkgs/openssl/openssl-devel/fedora-44.html) and [bsdtar](https://packages.fedoraproject.org/pkgs/libarchive/bsdtar/fedora-44.html).

From the repository root, run the [desktop packager](../../scripts/package-desktop-linux.py).

```sh
./scripts/package-desktop-linux.py
```

The packager builds GTK and CLI binaries using the locked Cargo dependencies. Own desktop builds include `/usr/bin/spokello-mcp` for [dictionary sharing](WOERTERBUCH.md). If you supply prebuilt programs, provide `--gtk` and `--cli` together and optionally add `--mcp`. The helper starts only when a client or user runs it. Cargo can fetch missing archives on the first run. Use `CARGO_NET_OFFLINE=true` if the cache is complete. Alternatively, provide both prebuilt binaries with `--gtk PATH --cli PATH`. The script generates license notices for both binaries. Use `--notices FILE` only for reviewed notices from the same build.

To include the local CPU helper, prepare the verified whisper.cpp and CMake archives described in [Local recognition](LOKAL.md) and the [pinned Zig archive](../../scripts/linux-tools.py) on an Apple Silicon Mac. With a fresh output directory under `target/`, run the [cross-build script](../../scripts/build-local-whisper-desktop.sh).

```sh
./scripts/build-local-whisper-desktop.sh linux target/linux-whisper
```

Transfer that entire directory to the Linux build host. Pass `--local-whisper target/linux-whisper` to the DEB/RPM or Arch packager. It checks the helper, its digest and the license notice.

Both package formats and SHA-256 files go into `target/linux-desktop/`. For a fresh build, use `--out DIRECTORY` with an unused directory. `SOURCE_DATE_EPOCH` controls package timestamps. By default the script uses the most recent Git timestamp when available. It derives the minimum glibc version from imported symbols. Building on a newer system may raise the minimum library versions, so check the result on your target distribution. [package-linux.py](../../scripts/package-linux.py) builds the standalone CLI archives and packages separately.
