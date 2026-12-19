# Build and run Whisperless on Arch Linux

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Whisperless](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../ARCH-LINUX.md)

[Get Alpha 9 for Arch x86_64 and Omarchy](GITHUB-INSTALLATION.md#arch-linux-and-omarchy) · [Install, configure shortcuts and start at sign-in](ARCH-PAKET.md)

The [GTK desktop app](../../linux/src/main.rs) and the command line share a Rust core. If you just want to run the app, [verify the desktop package](ARCH-PAKET.md#install-the-desktop-package) and install it from your download directory.

```sh
sudo pacman -U ./whisperless-0.1.0alpha.9-1-x86_64.pkg.tar.zst
```

Open **Whisperless** from the application menu. Installation leaves the app and its user service stopped until you start them.

From a trusted source checkout, `./scripts/install.sh` offers a second route. Run it as your regular user at the repository root. It asks Pacman for missing build tools, builds the GTK package under your account and lets you confirm the system-wide installation. Use `--cli` only for the standalone command line.

## Build the desktop package

Use a current x86_64 Arch system with [Rust and Cargo](https://archlinux.org/packages/extra/x86_64/rust/), GCC, `pkgconf`, `binutils`, Python 3.9 or later, `zstd`, OpenSSL 4, [GTK 4.12 or later](https://archlinux.org/packages/extra/x86_64/gtk4/) and [gtk4-layer-shell](https://archlinux.org/packages/extra/x86_64/gtk4-layer-shell/). Cargo can download missing sources on the first build. Set `CARGO_NET_OFFLINE=true` if your cache is complete.

```sh
python3 scripts/package-desktop-arch.py
sudo pacman -U ./target/arch-desktop/whisperless-0.1.0alpha.9-1-x86_64.pkg.tar.zst
```

The [packager](../../scripts/package-desktop-arch.py) builds both programs in release mode for `x86_64-unknown-linux-gnu` with `--locked`. GTK uses [linux/Cargo.lock](../../linux/Cargo.lock) and the CLI uses the [workspace lockfile](../../Cargo.lock). [desktop-notices.py](../../scripts/desktop-notices.py) collects notices for both dependency trees from the local Cargo cache. Review [dependencies and licenses](ABHAENGIGKEITEN.md) separately.

For local speech recognition, add `--local-whisper target/linux-whisper` with a [prepared CPU helper](LINUX.md#build-the-desktop-packages), or install a trusted system copy of `whisper-cli`. The published Alpha 9 desktop package includes the helper.

### Package prebuilt binaries in CI

On a Mac or Arch build host, the packaging step needs Python 3.9 or later, `/usr/bin/objdump` and `zstd`. Put the two verified Arch binaries in a dedicated directory such as `target/arch-input/`. Generate notices on the machine with both builds' Cargo archives, then transfer them with the binaries if necessary.

```sh
python3 scripts/desktop-notices.py \
    --target x86_64-unknown-linux-gnu \
    --out target/arch-input/ThirdPartyNotices.txt
python3 scripts/package-desktop-arch.py \
    --gtk target/arch-input/whisperless-gtk \
    --cli target/arch-input/whisperless \
    --notices target/arch-input/ThirdPartyNotices.txt \
    --out target/arch-desktop
```

Keep the resulting `whisperless-0.1.0alpha.9-1-x86_64.pkg.tar.zst` and its `.sha256` file together. The packager inspects the ELF files without executing them. It checks architecture, version, dynamic loader, OpenSSL and GTK imports. The highest glibc symbol version imported by either binary sets the minimum glibc requirement. [PKGINFO.in](../../linux/packaging/arch/PKGINFO.in) lists the other dependencies.

For repeatable builds use identical inputs and tool versions. `SOURCE_DATE_EPOCH` sets timestamps. The fallback is the current Git revision's timestamp, or Unix time zero without Git. The script writes [`.PKGINFO`](https://alpm.archlinux.page/specifications/PKGINFO.5.html) and `.MTREE` with SHA-256 digests, then checks the compressed package contents. It preserves existing files that differ. Choose a fresh `--out` directory for changed inputs. Packaging neither signs nor publishes the result.

### Installed files and service

| Path | Purpose |
| --- | --- |
| `/usr/bin/whisperless` | Opens GTK without arguments. Forwards desktop options such as `--background` to GTK and CLI commands including `--help` and `--version` to the CLI. |
| `/usr/bin/whisperless-gtk` and `/usr/bin/whisperless-cli` | Run either program directly. |
| `/usr/share/applications/app.whisperless.Desktop.desktop` | Application menu entry with actions for notes and meetings. |
| `/usr/share/icons/hicolor/scalable/apps/app.whisperless.Desktop.svg` | Icon for the menu entry and GTK application ID. |
| `/usr/lib/systemd/user/whisperless.service` | Optional background startup in the graphical user session. |
| `/usr/share/doc/whisperless/` | Quick guide, build information and dependency notices. |
| `/usr/share/licenses/whisperless/LICENSE` | Whisperless license. |

The [user service](../../linux/packaging/common/whisperless.service) runs `whisperless-gtk --background`. With [`Type=dbus`](https://man.archlinux.org/man/systemd.service.5.en), service state follows the bus name `app.whisperless.Desktop`. The [graphical session target](https://man.archlinux.org/man/systemd.special.7.en) controls ordering and shutdown. Manually launched instances stay independent. Before sending `--quit`, the unit confirms that the main process still owns the bus name. There is no D-Bus activation file or system-wide autostart entry. An inactive unit can coexist with a running app.

For recording, the desktop needs [`pw-dump` from PipeWire](https://archlinux.org/packages/extra/x86_64/pipewire/files/) and [`pw-record` from pipewire-audio](https://archlinux.org/packages/extra/x86_64/pipewire-audio/files/). For insertion, the [desktop adapter](../../linux/src/desktop/editable.rs) checks the editable field through [AT-SPI](https://archlinux.org/packages/extra/x86_64/at-spi2-core/). If focus or identity is unclear, review the destination and copy manually. [Public updates](UPDATES.md) need no GitHub sign-in. Installing them from the app requires [Polkit](https://archlinux.org/packages/extra/x86_64/polkit/files/) and an authentication agent.

## Build the standalone CLI

The following installation paths are for terminal use. If you already installed the desktop package, skip to [CLI setup](#set-up-the-cli) and use `whisperless-cli` for an explicit CLI invocation. The standalone Pacman package `whisperless-cli` conflicts with the desktop package `whisperless`.

### Check prerequisites

```sh
./scripts/check-arch.sh --build
```

[check-arch.sh](../../scripts/check-arch.sh) checks the system, architecture and required files. Omit `--build` to skip build tools. Exit codes are `0` for files present, `1` for missing files, `2` for an unsupported platform and `64` for incorrect usage. It installs nothing and does not inspect devices, windows, credentials or session services. Check library versions and running services separately.

The following package versions describe the Alpha 9 environment. Except where a minimum is stated, they are reference versions. An [Arch base installation](https://archlinux.org/packages/core/any/base/) already includes glibc and [the GCC runtime](https://archlinux.org/packages/core/x86_64/gcc-libs/). Add only what is missing.

| Task | Packages and session requirements |
| --- | --- |
| Record audio | [pipewire-audio 1:1.6.12-1](https://archlinux.org/packages/extra/x86_64/pipewire-audio/files/) supplies `/usr/bin/pw-record` and depends on PipeWire and libpipewire. Use a working [session manager](https://wiki.archlinux.org/title/PipeWire#Session_manager) such as [WirePlumber 0.5.21-1](https://archlinux.org/packages/extra/x86_64/wireplumber/). |
| Check session state | [systemd](https://archlinux.org/packages/core/x86_64/systemd/files/) supplies `/usr/bin/loginctl`. logind must report an active, unlocked session with an ID. [Hyprland](https://archlinux.org/packages/extra/x86_64/hyprland/files/) also requires `/usr/bin/hyprctl`. |
| Recognize speech locally | [whisper-cpp](https://archlinux.org/packages/extra/x86_64/whisper-cpp/files/) supplies `/usr/bin/whisper-cli`. Download a model separately. |
| Store cloud credentials | [libsecret 0.21.8.2-1](https://archlinux.org/packages/core/x86_64/libsecret/files/) supplies `/usr/bin/secret-tool`. The session bus needs one service implementing `org.freedesktop.secrets`, such as GNOME Keyring or a configured KeePassXC. |
| Reach providers | [openssl 4.1.1-1](https://archlinux.org/packages/core/x86_64/openssl/files/) supplies libssl and libcrypto. [ca-certificates](https://archlinux.org/packages/core/any/ca-certificates/) pulls in [Mozilla roots](https://archlinux.org/packages/core/x86_64/ca-certificates-mozilla/) and [certificate tools](https://archlinux.org/packages/core/any/ca-certificates-utils/files/) for `/etc/ssl/cert.pem`. |
| Copy on Wayland | `--copy` needs a working Wayland session and [wl-clipboard 1:2.3.0-1](https://archlinux.org/packages/extra/x86_64/wl-clipboard/files/) or later. `/usr/bin/wl-copy` must support [`--sensitive`](https://github.com/bugaevc/wl-clipboard/releases/tag/v2.3.0). |
| Show shortcut feedback | [libnotify 0.8.9-1](https://archlinux.org/packages/extra/x86_64/libnotify/files/) supplies `/usr/bin/notify-send`. Verify that a [notification service](https://specifications.freedesktop.org/notification/latest/basic-design.html) is running and messages are visible. |

[Omarchy 4.6.1's base packages](https://github.com/omacom/omarchy/blob/v4.6.1/install/omarchy-base.packages) include Hyprland, WirePlumber, GNOME Keyring, libsecret and wl-clipboard. Check your installed versions and keyring state locally. WirePlumber is optional in the file check because another session manager can take its place.

### Install from source

- The [project toolchain](../../rust-toolchain.toml) specifies Rust 1.100.1. The [Arch Rust package](https://archlinux.org/packages/extra/x86_64/rust/) supplies [Cargo and rustc](https://archlinux.org/packages/extra/x86_64/rust/files/) and pulls in GCC, OpenSSL and SQLite. The [installer](../../scripts/install.sh) uses the system path and `/usr/bin/cargo`. A Rustup installation only under `~/.cargo/bin` is insufficient.
- [pkgconf](https://archlinux.org/packages/core/x86_64/pkgconf/files/) supplies `pkg-config` for the [Rust OpenSSL bindings](https://docs.rs/openssl/0.10.82/openssl/). OpenSSL 4 support starts with [version 0.10.78](https://github.com/sfackler/rust-openssl/blob/master/openssl/CHANGELOG.md). Build against the versions in [Cargo.lock](../../Cargo.lock).
- The C compiler builds [SQLite bundled with rusqlite](../../crates/library/Cargo.toml). The CLI itself requires no SQLite command, extra SQLite runtime, PulseAudio compatibility layer, GTK or AT-SPI.

Run the installer as your regular user. No API key is needed. Cargo can fetch missing packages during the first build.

```sh
./scripts/install.sh --cli
"$HOME/.local/bin/whisperless" --version
"$HOME/.local/bin/whisperless" --help
```

The last two commands access neither the microphone nor stored keys. Use this full path throughout if `~/.local/bin` is outside your search path.

### Update or remove a user installation

End any active dictation and run the following from the desired source tree.

```sh
./scripts/install.sh --cli --update
```

Before building and again before replacing the executable, the script checks ownership of the installed file and `~/.local/bin/.whisperless.sha256` and compares their digests. Missing or mismatched metadata leaves the old installation in place. Establish the files' origin before continuing. The local digest guards against accidental replacement. It cannot authenticate a download.

To uninstall, stop recording, [remove your own shortcuts](ARCH-PAKET.md#check-and-remove-bindings) and [remove local provider keys](#manage-provider-keys) if desired. Remove only your executable and `.whisperless.sha256` from `~/.local/bin`. [Notes and statistics](#local-data-and-privacy) remain separate.

For clipboard failures, check [`pacman -Q wl-clipboard`](https://man.archlinux.org/man/pacman.8.en). Use the [Omarchy updater](https://github.com/omacom/omarchy/blob/v4.6.1/bin/omarchy-update) or a [complete Arch upgrade](https://wiki.archlinux.org/title/System_maintenance#Partial_upgrades_are_unsupported). Recheck the dependencies and rebuild if system libraries changed. Avoid partial downgrades and never substitute a symlink for another OpenSSL version.

### Cross-build Linux CLI packages on a Mac

[package-linux.py](../../scripts/package-linux.py) builds eight CLI artifacts on Apple Silicon. It creates three archives, DEB and RPM packages for x86_64 and ARM64, and one x86_64 Pacman package. Prepare the `x86_64-unknown-linux-gnu` and `aarch64-unknown-linux-gnu` Rust targets, cached Cargo archives matching `Cargo.lock`, Apple Command Line Tools and Python 3.9 or later.

```sh
./scripts/package-linux.py --preview
```

This runs offline. If the seven tool archives are missing, add `--fetch` to retrieve only the pinned HTTPS inputs in [linux-tools.py](../../scripts/linux-tools.py) under `target/arch-cross` and `target/linux-tools`. The script checks every SHA-256 digest before extraction. Inputs include [Zig 0.17.1](https://ziglang.org/download/), [nFPM 2.48.0](https://github.com/goreleaser/nfpm/releases/tag/v2.48.0), Arch OpenSSL 4.1.1 and [Debian OpenSSL 3](https://packages.debian.org/bookworm/libssl3) for both architectures. The Debian digests come from Bookworm package lists verified with the [Debian 12 signing key](https://ftp-master.debian.org/keys.html). If a mirror drops a package, reuse the unchanged verified archive. The script installs nothing system-wide.

Portable builds target glibc 2.31. Debian libraries provide the OpenSSL 3 link interface. The target's OpenSSL package may require a newer glibc. On ARM64 the [linker wrapper](../../scripts/linux-aarch64-link.py) forwards Rust's Cortex-A53 fix to Zig's LLD. Packaging checks the ELF format, loader, direct library imports, symbol versions, embedded local paths and binary identity across packages. Rust notices are collected per architecture from verified Cargo archives.

`--preview` writes a labeled build in a new subdirectory of `target/linux-preview/`. For a clean, unchanged Git tree, `./scripts/package-linux.py --release` writes the archives, packages and individual checksums to `dist/`. Existing files with different contents are preserved. The script does not sign or publish anything. Check the binaries on the target system before distribution.

### Build just the Arch CLI archive

Run [package-arch.py](../../scripts/package-arch.py) from a clean checkout with Python 3, the locked Cargo archives cached and a configured Linux toolchain.

```sh
./scripts/package-arch.py
```

This builds offline for `x86_64-unknown-linux-gnu`. On a different host OS, supply a cross-linker, the Rust target libraries and OpenSSL 4 headers and libraries. The script does not set up the toolchain.

The result is `dist/Whisperless-0.1.0-alpha.9-Arch-x86_64.tar.gz` and a checksum. The archive contains the program, its digest, build information, the [quick guide](ARCH-PAKET.md), two installation scripts and [license notices](ABHAENGIGKEITEN.md). Preserve any different archive with the same name before rebuilding.

Verify the complete archive independently before running anything inside. In the extracted directory, `./scripts/check-arch.sh --prebuilt` checks the Linux loader and OpenSSL 4 files. `./scripts/install.sh --prebuilt` checks the copied binary's SHA-256 and ELF header without executing it.

## Set up the CLI

**Use a separate Linux library.** Read [Local data and privacy](#local-data-and-privacy) before your first dictation or your first `models`, `stats` or `notes` command. Never point the Linux app at an existing Mac database.

### Check an audio source

Use a [foreground terminal](../../crates/arch-cli/src/terminal.rs) without redirection and speak at your normal volume.

```sh
whisperless mic test
```

The default is your session's input source. For another microphone, use [`wpctl status --name`](https://man.archlinux.org/man/extra/wireplumber/wpctl.1.en) and look under **Audio → Sources**. Avoid desktop monitors. Pass the leading ID to `wpctl inspect ID`, then use `node.name` or `object.serial` in `whisperless mic test --input NODE`.

The [input parser](../../crates/arch-cli/src/main.rs) accepts up to 255 ASCII letters, digits, periods, underscores, colons and hyphens. It rejects a leading hyphen and the value `0`. Repeat `--input NODE` on every `dictate`, `press` and `toggle` invocation.

With a pinned device, Whisperless asks [PipeWire](https://man.archlinux.org/man/extra/pipewire-audio/pw-cat.1.en) for that source and sets `node.dont-fallback`, `node.dont-reconnect` and `node.dont-move` to `true` and `node.follow-default-target` to `false`. A session manager's [linking policy](https://pipewire.pages.freedesktop.org/wireplumber/policies/linking.html) determines whether it honors these requests. Try a deliberately nonexistent source with the local level meter first. It should show no signal.

The [level meter](../../crates/arch-cli/src/record.rs) requires PipeWire and a private `XDG_RUNTIME_DIR`. It uses no keyring, cloud, library or clipboard. `pw-record` supplies 24 kHz, 16-bit mono samples. The CLI detects supported options. [Older versions](https://github.com/PipeWire/pipewire/blob/0.3.65/src/tools/pw-cat.c#L1792-L1794) return raw data for `-`. On [newer versions](https://github.com/PipeWire/pipewire/blob/1.6.12/src/tools/pw-cat.c#L2432-L2435) it requests `--raw` explicitly.

Measurement ends after five seconds or 120,000 samples, whichever comes first. Cancel with Ctrl+C or `whisperless cancel` in a second terminal. **Mikrofontest abgebrochen.** confirms cancellation, even before the first reading. Each bar covers 100 ms. **Spitze** is the highest peak so far as a percentage. Very low or clipped input produces a warning. Digital silence, under 100 ms of usable data or an interrupted stream produces an error and exit status `1`. A moving bar can also reflect background noise.

### Use a local model

[Local recognition](LOKAL.md) needs `whisper-cli` in `/usr/lib/whisperless/`, `/usr/bin/` or `/usr/local/bin/`. Both this helper and `secret-tool` are optional in the standalone file check because they serve different modes. Local dictation needs no Secret Service.

```sh
whisperless models
whisperless models download local/tiny
whisperless dictate --copy --model local/tiny --languages en
```

The first command lists the helper and all five models. Tiny downloads about 32 MB from Hugging Face. Whisperless checks the size and SHA-256 digest. After download the model works offline. **Specify the local model for every dictation and every shortcut that starts one.** It is incompatible with `--live` and `--text-model`. Errors never trigger cloud fallback. Remove just Tiny with `whisperless models remove local/tiny`.

### Manage provider keys

The [provider guide](ANBIETER.md) covers OpenAI, Groq, Mistral, Deepgram, ElevenLabs and xAI. All models from one provider share one key. `key` and `status` default to OpenAI. For a different provider use a complete model ID from `whisperless --help`.

```sh
whisperless key set deepgram/nova-3
whisperless status --model deepgram/nova-3
whisperless key test deepgram/nova-3
```

Enter the key only at the [hidden prompt](../../crates/arch-cli/src/terminal.rs). Press Enter to confirm or Esc to cancel. After a successful read request, Whisperless [saves or replaces](../../crates/core/src/vault.rs) that provider's entry. A rejected request preserves the existing key. `status` checks local availability. `key test` repeats the read request without sending audio or dictated text. Model selection applies to one command.

ElevenLabs can return the model list even with an invalid key. Only a billable dictation confirms Scribe access. Deepgram and xAI expose key status. For OpenAI, Groq and Mistral the app checks whether it can access the chosen model.

`whisperless key remove` deletes the local OpenAI entry. For another provider, use a command such as `whisperless key remove --model deepgram/nova-3`. This affects all its models. Revoke the key with the provider separately if needed. Key commands bypass the dictation database, need a private `XDG_RUNTIME_DIR` and run one at a time outside active recording or output.

## Dictate and control recording

Cloud dictation sends audio to the selected provider and may cost money. The defaults are OpenAI and `standard` mode. After configuring the OpenAI key with `whisperless key set`, run the following.

```sh
whisperless dictate --copy
```

For Deepgram use `whisperless dictate --copy --model deepgram/nova-3`. Add `--input NODE` to pin the microphone. Wait for **Aufnahme läuft.**, speak and press Enter on an empty line to process the audio. Ctrl+C cancels.

`standard` structures the dictation and keeps the original with possible local formatting if editing is rejected. `raw` preserves the recognized wording. `corrected` requests corrections and `prompt` turns the dictation into an instruction. The latter two modes return the raw text on a warning. The CLI does not detect a destination app.

`dictate` requires normal terminal line editing and signal handling with no redirected streams. Early Enter during setup, a nonempty line, end of input, loss of the foreground process group or eight minutes without confirmation cancels the dictation. Switching windows often leaves the process group unchanged.

**Shortcut commands behave differently at the eight-minute limit.** `press` and `toggle` stay in the foreground until a matching second command or the limit. At the limit they process the recording automatically. From a second terminal, use `release` with the same mode, repeat the `toggle` command or cancel explicitly.

| Command | Result |
| --- | --- |
| `whisperless status` | Show activity and local OpenAI key availability. Add `--model MODEL` for another provider. Secret Service may prompt to unlock. |
| `whisperless press raw --copy` and `whisperless release raw` | Start and finish a hold, copying the recognized wording. |
| `whisperless toggle --copy` | Start with one invocation and finish with the next. |
| `whisperless press prompt --note` and `whisperless release prompt` | Turn the dictation into an instruction and save it as a note. |
| `whisperless cancel` | Cancel a dictation or microphone check. Data already transmitted cannot be recalled. |
| `whisperless stats` | Show local counters and estimated time saved. |
| `whisperless notes` | Confirm with `j` to show up to five notes on `/dev/tty`. Each new page requires confirmation. Consider who can see the terminal and its scrollback. |

Choose exactly one destination. `--note` saves a persistent note. For `--copy`, the [CLI](../../crates/arch-cli/src/system.rs) checks the Wayland socket and [`--sensitive` support](https://github.com/bugaevc/wl-clipboard/blob/v2.3.0/src/wl-copy.c#L104-L123) before recording. A relative `WAYLAND_DISPLAY` resolves under `XDG_RUNTIME_DIR`. The fallback is `wayland-0`. Copying can still fail later. There is no automatic CLI text history for recovery.

### Languages, models and private mode

The [CLI](../../crates/arch-cli/src/main.rs) reads options at the start of `dictate`, `press` or `toggle` and keeps them until the end. `whisperless --help` lists the supported models and 21 language codes. Unknown models, duplicate options and empty language selections are rejected before opening the microphone.

- `--private` disables statistics for this dictation without changing saved settings. Cloud processing remains active if selected, and `--note` still saves a note.
- `--languages de,en` is the default. Use lowercase codes once each without spaces. `--languages auto` omits the provider's language hint.
- `--model` selects a [file model](ANBIETER.md) for processing after recording. The default is `gpt-transcribe`. `--live` excludes `--model` and streams audio to OpenAI's `gpt-live-transcribe`.
- `--text-model` applies to `standard`, `corrected` and `prompt`. OpenAI defaults to `gpt-6-luna`. Alternatives are `gpt-6.2-sol` and `gpt-6.3-astra`. `raw` excludes this option.

With other cloud providers, formatting stays local unless you explicitly add a text model. For example, `whisperless dictate --copy --model deepgram/nova-3 --text-model gpt-6-luna` also sends the transcript to OpenAI and requires a separate OpenAI key. [Recording](../../crates/arch-cli/src/record.rs) starts only if all necessary keys are available. Read [Speech processing](SPRACHE.md) and [OpenAI's data controls](https://developers.openai.com/api/docs/guides/your-data/) before choosing. The CLI reads no chat and never triggers Paste or Send.

## Shortcuts on Omarchy and Hyprland

The [package guide](ARCH-PAKET.md#set-up-cli-shortcuts-on-omarchy-and-hyprland) includes complete bindings, notification checks and removal steps. The installer leaves your shortcuts unchanged.

- [Omarchy 4.6.1](https://github.com/omacom/omarchy/blob/v4.6.1/config/hypr/hyprland.lua#L19-L22) loads `~/.config/hypr/bindings.lua`. The example's `hold` function pairs each press with its [release](https://wiki.hypr.land/configuring/core/binds/flags/).
- [Omarchy 3.5.0](https://github.com/omacom/omarchy/blob/v3.5.0/config/hypr/hyprland.conf#L13-L17) loads `~/.config/hypr/bindings.conf`. Pair [`bind` and `bindr`](https://wiki.hypr.land/0.54.0/configuring/binds/) and update both lines when reassigning a hold key.

The example maps F7 to standard hold, F8 to raw hold, F9 to standard toggle, F10 to prompt hold and F11 to cancel. Check [`hyprctl binds`](https://wiki.hypr.land/configuring/core/advanced-configuration/using-hyprctl/) and application shortcuts first. F11 can override full screen. [Omarchy dictation](https://github.com/omacom/omarchy/blob/v4.6.1/default/hypr/bindings/dictation.lua) can occupy Alt+Space and Right Alt.

Leave key repeat and execution while locked disabled. Use one hold key per mode. The [control socket](../../crates/arch-cli/src/control.rs) distinguishes modes and trigger types but cannot tell two keys with identical actions apart. Use fixed control arguments only. Keep keys and private text out of shortcuts and process arguments.

Add `--input NODE` and your chosen model to every `press` and `toggle`. Omit recording options from `release` and `cancel`. Try `toggle` first on other desktops because holding requires reliable delivery of both events. Without Wayland, the only destination is an explicitly saved `--note`.

### When release or cancellation arrives first

The desktop can launch `release` before `press`. The control channel waits about 250 ms for a receiver. If no dictation is active and the channel is free, `release` reports an error and leaves a temporary marker for that mode. The next matching `press` within two seconds consumes the marker without starting. Other modes and `toggle` are unaffected. A matching release during a key check stops preparation before recording.

`cancel` also waits for a receiver. If the channel is free and no acknowledgment arrives, it blocks all new dictations, including toggles, for two seconds. The level meter starts independently. A busy channel may mean output is already underway. If stopping fails, check the terminal or notification and run `whisperless status`.

### Screen locks and cancellation

Before dictation or a microphone check, Whisperless queries [`loginctl show-session auto`](https://man.archlinux.org/man/core/systemd/loginctl.1.en). This checks the caller's session or, for a user service, the graphical session when appropriate. [`LockedHint`](https://www.freedesktop.org/software/systemd/man/latest/org.freedesktop.login1.html) depends on the desktop reporting locks to logind.

When `HYPRLAND_INSTANCE_SIGNATURE` is set or `XDG_CURRENT_DESKTOP` or `XDG_SESSION_DESKTOP` identifies Hyprland, the CLI also requires a current instance identifier and `false` from [`hyprctl locked`](https://wiki.hypr.land/configuring/core/advanced-configuration/using-hyprctl/). Run the first command on your unlocked desktop and the second only on Hyprland.

```sh
loginctl show-session auto -p Id -p Active -p LockedHint --no-pager
hyprctl locked
```

The CLI requires a session ID, `Active=yes` and `LockedHint=no`. A missing tool or instance, an unusable response, a lock or a combined timeout of 300 ms prevents recording. It checks again roughly every two seconds and before final processing and output. A lock, inactive or changed session or failed query cancels the operation.

**Cancel and confirm inactivity before locking or suspending.** A missed release, stale lock hint or suspend can impair detection. Once the channel closes for output, cancellation can no longer be acknowledged. Data already sent or output already underway cannot be recalled.

## Local data and privacy

- **Keys.** The [Linux vault](../../crates/core/src/vault_linux.rs) passes secrets through a pipe to `secret-tool`. [Lookup attributes](https://specifications.freedesktop.org/secret-service/latest/lookup-attributes.html) can be stored unencrypted and contain only fixed service and account identifiers. Your keyring controls access, unlocking and synchronization. [`secret-tool clear`](https://man.archlinux.org/man/core/libsecret/secret-tool.1.en) removes matching unlocked entries. Canceling an unlock provides no assurance of deletion.
- **Library.** With an absolute [`XDG_DATA_HOME`](https://specifications.freedesktop.org/basedir-spec/latest/), the [SQLite database](DATEN.md) is `$XDG_DATA_HOME/whisperless/library.sqlite3`. Otherwise it is `~/.local/share/whisperless/library.sqlite3`. It has no extra encryption. The `whisperless` directory must belong to the current user with mode `0700`.
- **First access.** `models`, `stats`, `notes` or a dictation creates the database and [`.arch-library`](../../crates/arch-cli/src/storage.rs) containing its inode number. An existing database without a matching marker is rejected before opening. Orphaned markers or leftover SQLite journal files prevent automatic creation. Preserve those files. To start with an empty library use a separate absolute `XDG_DATA_HOME`. Never fabricate the marker.
- **Retention.** A fresh library starts with `historyDays=0`, `audioMode=off`, `learning=false` and `stats=true`. The CLI requires those settings and an empty history. The desktop can change them and stores desktop preferences in `desktop.json`. The CLI refuses incompatible settings without resetting them. [Saved retention limits](DATEN.md) apply when a recognized database opens. Daily totals and dictation IDs for duplicate prevention remain. `--copy` creates no text history. `--note` saves a separate note.
- **Control.** The local socket `$XDG_RUNTIME_DIR/whisperless/control.sock` has mode `0600`. Both its directory and the runtime directory must belong to the signed-in user with mode `0700`. Only control messages pass through this socket. Early stops may leave `.release-standard`, `.release-raw`, `.release-corrected`, `.release-prompt` or `.release-cancel` until a matching action. These contain no dictated text. The CLI needs no background service.
- **Clipboard.** `--copy` replaces clipboard contents and pipes the text to `wl-copy` through standard input. Other apps and clipboard managers can read it. [`--sensitive`](https://man.archlinux.org/man/extra/wl-clipboard/wl-copy.1.en) is a hint and cannot guarantee deletion of every copy. [Notifications](https://man.archlinux.org/man/extra/libnotify/notify-send.1.en) contain only fixed status messages.
