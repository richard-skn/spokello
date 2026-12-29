# Build Spokello for macOS

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Spokello](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../BUILD.md)

Spokello 0.1.6 targets **Apple silicon running macOS 14 or later**. To install an existing package, follow the [installation guide](INSTALLATION.md). To build from source, run the commands below from the repository root.

## Build the app

Install Apple's Command Line Tools, including Swift, the macOS SDK and Python 3. Install Rust with `rustup` so Cargo is available in `$HOME/.cargo/bin`. The [toolchain file](../../rust-toolchain.toml) pins Rust 1.100.1. The Mac build uses Swift 6.4.2 in Swift 5 language mode. Keep [Cargo.lock](../../Cargo.lock) in place.

The first build downloads missing dependencies. Building requires neither an API key nor microphone access. Running the packaged app requires no developer tools.

| Command | Output |
| --- | --- |
| `./scripts/build.sh` or `./scripts/build.sh debug` | `dist/debug/Spokello.app` |
| `./scripts/build.sh release` | `dist/release/Spokello.app` |

The [build script](../../scripts/build.sh) runs `cargo build --locked` for the Rust core and links the resulting static library into Swift through [Bridge.h](../../macOS/Bridge.h). It generates the icon with `scripts/icon.swift`, signs the bundle locally and runs `codesign --verify --strict`. Only then can it replace a recognized build in the same output directory. Your installed copy stays in place.

`SPOKELLO_LOCAL_REVISION=2 ./scripts/build.sh release` appends `+local.2` to the local version label. Use an integer from 1 through 999 with no leading zeros. The published package version and `CFBundleVersion` stay unchanged. Omit the variable to build without this suffix.

### Developer ID for Mac releases

For direct distribution, install a [Developer ID Application](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/) identity with its private key in your Mac keychain. Place a copy of the public DER certificate at `~/Library/Application Support/Spokello Build/DeveloperID.cer`. Keep that directory private to your user account. Keep the private key in Keychain and out of the project.

`./scripts/build.sh release` and `./scripts/package.sh release` then use [that identity](../../scripts/mac-signing.sh) automatically. The helpers, app, installer and final DMG receive secure timestamps from Apple. All executables use the hardened runtime. Only the main app gets the [audio input entitlement](../../macOS/Resources/Spokello.entitlements). Users still grant microphone access. The developer name is visible in the signature.

With the directory present, a missing certificate, unavailable key or failed timestamp stops the build. When renewing, replace the public file with the new certificate for the same team. Rebuild with `./scripts/package.sh release`. Both repack commands preserve the existing app and require it to already carry the configured signature.

Macs without the directory can still build ad hoc. Debug and Spokello Dev always use ad hoc signing. An ad hoc build cannot replace an existing Developer ID build through the updated scripts.

macOS may request permissions again on the first transition from ad hoc signing. Keep the `app.whisperless.macos` identifier and the same Apple team across updates. [Notarization](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) and [signing the update catalog](UPDATES.md) remain separate steps.

### Speech recognition

Both variants also include a signed [MCP server](WOERTERBUCH.md) at `Contents/Helpers/spokello-mcp`. A client must start it explicitly.

Both builds include a signed `Contents/Helpers/whisper-cli`. The [helper build](../../scripts/build-local-whisper.sh) downloads pinned archives of whisper.cpp 1.9.6 and CMake 4.5.1, checks their SHA-256 digests before extraction and reuses verified archives from `target/local-whisper/`. CMake runs inside the build directory. The helper uses embedded Metal support and links only to system libraries. Its server and HTTP client are disabled. The app passes audio through standard input.

Model weights are a [separate download](LOKAL.md). The bundle includes licenses for whisper.cpp, ggml and Whisper in `Contents/Resources/WhisperNotices.txt`. A release also includes `ThirdPartyNotices.txt` in that directory. The [dependency inventory](ABHAENGIGKEITEN.md) needs Python 3 and the corresponding cached Cargo archives to generate it before signing. In the app, choose **Spokello → Rust package notices…** to read the Rust package notices.

### Version, build identity and local paths

The full version in [crates/core/Cargo.toml](../../crates/core/Cargo.toml) becomes `WhisperlessVersion`. The three numeric components become `CFBundleShortVersionString`. [Info.plist](../../macOS/Resources/Info.plist) supplies the separate build number, `CFBundleVersion`.

[mac-build-id.py](../../scripts/mac-build-id.py) hashes the relative names and contents of selected build inputs before and after compilation. A change stops the build. The signed `Contents/Resources/Build.txt` records this fingerprint, the version and build profile, architecture, macOS and SDK versions, and compiler versions. The fingerprint describes the inputs. A package checksum describes the exact output file and can change with timestamps or disk image metadata.

Release builds remap project, home, Cargo and Rust toolchain paths with `--remap-path-prefix`. Swift receives relative source names and `-file-prefix-map` because `#filePath` can retain absolute arguments. The linker uses `-oso_prefix` for Rust object references. Before replacing the previous build, the script scans the signed bundle for clear-text local build, user and temporary paths. A match or read error stops the build. This scan cannot detect every encoded string or isolated name. Debug builds can retain local paths. Only distribute a verified release build.

## Spokello Dev

Run `./scripts/spokello-dev.sh` to build, sign, verify and open `~/Applications/Spokello Dev.app` with a violet icon. The [developer build](../../scripts/spokello-dev.sh) shares the Rust core and SwiftUI screens, with a separate [entry point](../../macOS/Developer/DevApp.swift). Keep the regular app running. Quit only Spokello Dev before rebuilding. The script refuses to replace an unknown target or a running copy. To remove it, quit and move only the Dev app to the Trash in Finder.

Under **Entwicklung**, use ⇧⌘1 for the [guided setup](DESIGN.md#mac-setup), ⇧⌘2 for the original setup or ⇧⌘0 for the overview. **Direkt zum Beispieldiktat** supplies the simulated requirements for practice. Click the onscreen keys or press Space while they have focus. The same menu can grant or reset simulated access and switch the app between system, light and dark appearance.

Swipe horizontally on the trackpad or drag an empty area of the setup page with the mouse. Move left to advance, right to go back. A short drag returns to the current page. Return invokes the primary action and ⌘[ goes back. Swiping never grants access, downloads a model or connects a provider.

The database lives in `~/Library/Application Support/Spokello Dev/`. On normal quit the app saves preferences, setup position and simulated permissions in its own `app.whisperless.macos.dev` defaults domain. This data survives a rebuild. Use sample data only. Setup disables or simulates recording, global shortcuts, pasting into other apps, provider credentials, model downloads, login and updates. Regular builds exclude `macOS/Developer` and the additional preview translations.

Under **Providers → Local & Open Source**, **Download** simulates transfer, verification and completion. **Cancel** stops it without a success message. The Hugging Face preview searches the local catalog only. During setup, simulated models are available immediately.

Run `./scripts/spokello-dev.sh --check` on macOS 14.4 or later for [flow checks and PNGs](../../macOS/Developer/DevCheck.swift) under `target/spokello-design/<ID>/`. This uses a temporary database and a separate identifier without installing the app. The check uses the [shipping window frame](../../macOS/UI/Shell.swift) and verifies the minimum size and window button spacing. With the display awake it captures only its own test window through `SCShareableContent.currentProcess`. If the session is locked or the display is asleep, it renders its own views with opaque navigation. Files prefixed `deckend-` do not demonstrate glass.

## Package a release

Use a clean working tree for the regular package verification. Eject an older image of the same name first. To keep an older copy, move the DMG, its checksum and its build record together outside the output directory.

```sh
./scripts/package.sh release
./scripts/verify-package.sh
(cd dist && shasum -a 256 -c Spokello-0.1.6.dmg.sha256)
```

Packaging rebuilds the release app. The normal outputs for 0.1.6 are relative to `dist/`.

| File | Purpose |
| --- | --- |
| `Spokello-0.1.6.dmg` | Compressed image with **Install Spokello** |
| `Spokello-0.1.6.dmg.sha256` | Checksum for that exact image |
| `Spokello-0.1.6.dmg.build.txt` | Copy of the app's build record |
| `installer/Spokello-0.1.6-Installer.zip` | The same animated installer as the DMG |
| `installer/Spokello-0.1.6-macos-arm64.zip` | Direct package for the [updater](UPDATES.md), with only `Spokello.app` at the root |

Each ZIP also has a matching `.sha256` file. The [packaging script](../../scripts/package-installer.sh) embeds the app at `Contents/Helpers/Spokello.app` inside the installer. The installer has its own identifier, requests no recording access and does not start the app. [dmg-art.swift](../../scripts/dmg-art.swift) draws the artwork in AppKit and writes the Finder layout while the working image is mounted without a Finder window. Finder versions and view preferences can affect the presentation.

### Reuse an existing release bundle

Choose one pair of commands. Both leave `dist/release/Spokello.app` intact.

| Use case | Package and verify | Output directory |
| --- | --- | --- |
| Rebuild the installer against the matching local version tag on a clean checkout | `./scripts/package.sh --repack` then `./scripts/verify-package.sh --repack` | `dist/installer/` |
| Repackage locally when the app matches the current project version and build fingerprint | `./scripts/package.sh --local-repack` then `./scripts/verify-package.sh --local-repack` | `dist/installer/local/` |

The local option preserves the regular images and archives. For a normal package built with unpublished local edits, `./scripts/verify-package.sh --local` checks the current version, fingerprint and package files without establishing a clean source tree.

### Understand the integrity checks

Packaging stops if an existing image is still mounted, its state is uncertain, its companion files are missing or its checksum no longer matches. Keep any unexpected file for inspection before trying again.

For use in the shared Applications folder, the installer ZIP and direct update ZIP store directories and programs with mode `0755` and resources with mode `0644`.

[Package verification](../../scripts/verify-package.sh) checks the build record and checksums, mounts the DMG read-only, compares the embedded app with the release bundle and ejects the image. It verifies identifiers, signatures, architecture, dependency notices and Finder metadata, including window dimensions, artwork and icon placement. It also unpacks both ZIPs, checks their structure and signatures, and compares their apps with the local release. It neither installs nor launches the app. Publishing an update also requires a [signed update catalog](UPDATES.md).

To verify the signed 0.1.6 [catalog](UPDATES.md), provide the direct Mac ZIP, its checksum file and both catalog files. Run `python3 -IB scripts/sign-updates.py "$PACKAGE_DIR" --macos-only --verify`.

A checksum beside a download detects damaged bytes. Someone who can replace both files can also supply a new checksum. Compare against a trusted, independently obtained value before distributing a package. The scripts sign locally and never upload packages or grant permissions. The published 0.1.6 app is signed with a Developer ID and has not been notarized by Apple.

## Install your build

**In Finder**, open the DMG and double-click **Install Spokello**. In the installer window, drag the app along the wave to **Applications**. Close the installer, eject the image and open Spokello from Applications.

The graphical installer uses `/Applications` for the first installation. For an update, back up the previous app if you need it, quit Spokello with **⌘Q**, then confirm the replacement. The installer can update one recognized copy in either Applications folder. It refuses an unknown target, two installations, a running app or a build number equal to or newer than the incoming build.

The installer checks the signature, build and directory identity again before swapping the bundles on the destination volume with `RENAME_SWAP`. If the final check fails, it attempts to roll back. If another file prevents a safe rollback, it preserves the previous copy for recovery. It never requests elevated privileges.

**In Terminal**, run `./scripts/install.sh` from a trusted checkout to build and install under `~/Applications/Spokello.app`. Add `--system` for a writable `/Applications`. If a copy already exists in the other location, select that location explicitly. To update the system-wide copy from your own DMG after quitting the app, run

```sh
./scripts/install.sh --system --update --from-dmg dist/Spokello-0.1.6.dmg
```

For a local repack, use the image in `dist/installer/local/`. Keep the matching checksum alongside it. The script accepts the current installer image and the older two-icon layout. Only `--update` authorizes replacement. The script verifies identity, version, signature, architecture and staged contents on the destination volume. If the final move fails, it attempts to restore the previous app. It leaves personal data, login items and permissions alone and does not launch the app.

The same script has a separate [Arch Linux installation path](ARCH-LINUX.md).
