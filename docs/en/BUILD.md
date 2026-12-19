# Build Whisperless for macOS

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Whisperless](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../BUILD.md)

Whisperless Alpha 9 targets **Apple silicon running macOS 14 or later**. To install an existing package, follow the [installation guide](INSTALLATION.md). To build from source, run the commands below from the repository root.

## Build the app

Install Apple's Command Line Tools, including Swift, the macOS SDK and Python 3. Install Rust with `rustup` so Cargo is available in `$HOME/.cargo/bin`. The [toolchain file](../../rust-toolchain.toml) pins Rust 1.100.1. The Mac build uses Swift 6.4.2 in Swift 5 language mode. Keep [Cargo.lock](../../Cargo.lock) in place.

The first build downloads missing dependencies. Building requires neither an API key nor microphone access. Running the packaged app requires no developer tools.

| Command | Output |
| --- | --- |
| `./scripts/build.sh` or `./scripts/build.sh debug` | `dist/debug/Whisperless.app` |
| `./scripts/build.sh release` | `dist/release/Whisperless.app` |

The [build script](../../scripts/build.sh) runs `cargo build --locked` for the Rust core and links the resulting static library into Swift through [Bridge.h](../../macOS/Bridge.h). It generates the icon with `scripts/icon.swift`, signs the bundle locally and runs `codesign --verify --strict`. Only then can it replace a recognized build in the same output directory. Your installed copy stays in place.

### Speech recognition

Both builds include a locally signed `Contents/Helpers/whisper-cli`. The [helper build](../../scripts/build-local-whisper.sh) downloads pinned archives of whisper.cpp 1.9.6 and CMake 4.5.1, checks their SHA-256 digests before extraction and reuses verified archives from `target/local-whisper/`. CMake runs inside the build directory. The helper uses embedded Metal support and links only to system libraries. Its server and HTTP client are disabled. The app passes audio through standard input.

Model weights are a [separate download](LOKAL.md). The bundle includes licenses for whisper.cpp, ggml and Whisper in `Contents/Resources/WhisperNotices.txt`. A release also includes `ThirdPartyNotices.txt` in that directory. The [dependency inventory](ABHAENGIGKEITEN.md) needs Python 3 and the corresponding cached Cargo archives to generate it before signing. In the app, choose **Whisperless → Hinweise zu den Rust-Paketen …** to read the Rust package notices.

### Version, build identity and local paths

The full version in [crates/core/Cargo.toml](../../crates/core/Cargo.toml) becomes `WhisperlessVersion`. The three numeric components become `CFBundleShortVersionString`. [Info.plist](../../macOS/Resources/Info.plist) supplies the separate build number, `CFBundleVersion`.

[mac-build-id.py](../../scripts/mac-build-id.py) hashes the relative names and contents of selected build inputs before and after compilation. A change stops the build. The signed `Contents/Resources/Build.txt` records this fingerprint, the version and build profile, architecture, macOS and SDK versions, and compiler versions. The fingerprint describes the inputs. A package checksum describes the exact output file and can change with timestamps or disk image metadata.

Release builds remap project, home, Cargo and Rust toolchain paths with `--remap-path-prefix`. Swift receives relative source names and `-file-prefix-map` because `#filePath` can retain absolute arguments. The linker uses `-oso_prefix` for Rust object references. Before replacing the previous build, the script scans the signed bundle for clear-text local build, user and temporary paths. A match or read error stops the build. This scan cannot detect every encoded string or isolated name. Debug builds can retain local paths. Only distribute a verified release build.

## Package a release

Use a clean working tree for the regular package verification. Eject an older image of the same name first. To keep an older copy, move the DMG, its checksum and its build record together outside the output directory.

```sh
./scripts/package.sh release
./scripts/verify-package.sh
(cd dist && shasum -a 256 -c Whisperless-0.1.0-alpha.9.dmg.sha256)
```

Packaging rebuilds the release app. The normal outputs for Alpha 9 are relative to `dist/`.

| File | Purpose |
| --- | --- |
| `Whisperless-0.1.0-alpha.9.dmg` | Compressed image with **Whisperless installieren** |
| `Whisperless-0.1.0-alpha.9.dmg.sha256` | Checksum for that exact image |
| `Whisperless-0.1.0-alpha.9.dmg.build.txt` | Copy of the app's build record |
| `installer/Whisperless-0.1.0-alpha.9-Installer.zip` | The same animated installer as the DMG |
| `installer/Whisperless-0.1.0-alpha.9-macos-arm64.zip` | Direct package for the [updater](UPDATES.md), with only `Whisperless.app` at the root |

Each ZIP also has a matching `.sha256` file. The [packaging script](../../scripts/package-installer.sh) embeds the app at `Contents/Helpers/Whisperless.app` inside the installer. The installer has its own identifier, requests no recording access and does not start the app. [dmg-art.swift](../../scripts/dmg-art.swift) draws the artwork in AppKit and writes the Finder layout while the working image is mounted without a Finder window. Finder versions and view preferences can affect the presentation.

### Reuse an existing release bundle

Choose one pair of commands. Both leave `dist/release/Whisperless.app` intact.

| Use case | Package and verify | Output directory |
| --- | --- | --- |
| Rebuild the installer against the matching local version tag on a clean checkout | `./scripts/package.sh --repack` then `./scripts/verify-package.sh --repack` | `dist/installer/` |
| Repackage locally when the app matches the current project version and build fingerprint | `./scripts/package.sh --local-repack` then `./scripts/verify-package.sh --local-repack` | `dist/installer/local/` |

The local option preserves the regular images and archives. For a normal package built with unpublished local edits, `./scripts/verify-package.sh --local` checks the current version, fingerprint and package files without establishing a clean source tree.

### Understand the integrity checks

Packaging stops if an existing image is still mounted, its state is uncertain, its companion files are missing or its checksum no longer matches. Keep any unexpected file for inspection before trying again.

[Package verification](../../scripts/verify-package.sh) checks the build record and checksums, mounts the DMG read-only, compares the embedded app with the release bundle and ejects the image. It verifies identifiers, signatures, architecture, dependency notices and Finder metadata, including window dimensions, artwork and icon placement. It also unpacks both ZIPs, checks their structure and signatures, and compares their apps with the local release. It neither installs nor launches the app. Publishing an update also requires a [signed update catalog](UPDATES.md).

To verify an existing Alpha 9 update catalog, place the five original desktop update packages, `Whisperless-Update-v1.json` and `Whisperless-Update-v1.sig` in one directory. From the corresponding source tree, run `python3 scripts/sign-updates.py --verify --desktop-only "$PACKAGE_DIR"` with `PACKAGE_DIR` set to that directory. This checks the publisher signature, expiry and exact package inventory. Use `--macos-only` only for a catalog originally signed for the Mac ZIP alone. A locally rebuilt archive may differ from the published one.

A checksum beside a download detects damaged bytes. Someone who can replace both files can also supply a new checksum. Compare against a trusted, independently obtained value before distributing a package. The scripts sign locally and never upload files or grant permissions. Alpha 9 has an ad hoc signature and no Apple notarization. Developer ID signing and notarization are separate distribution steps. A rebuild may prompt macOS to request permissions again.

## Install your build

**In Finder**, open the DMG and double-click **Whisperless installieren**. In the installer window, drag the app along the wave to **Programme** (Applications). Close the installer, eject the image and open Whisperless from Applications.

The graphical installer uses `/Applications` for the first installation. For an update, back up the previous app if you need it, quit Whisperless with **⌘Q**, then confirm the replacement. The installer can update one recognized copy in either Applications folder. It refuses an unknown target, two installations, a running app or a build number equal to or newer than the incoming build.

The installer checks the signature, build and directory identity again before swapping the bundles on the destination volume with `RENAME_SWAP`. If the final check fails, it attempts to roll back. If another file prevents a safe rollback, it preserves the previous copy for recovery. It never requests elevated privileges.

**In Terminal**, run `./scripts/install.sh` from a trusted checkout to build and install under `~/Applications/Whisperless.app`. Add `--system` for a writable `/Applications`. If a copy already exists in the other location, select that location explicitly. To update the system-wide copy from your own DMG after quitting the app, run

```sh
./scripts/install.sh --system --update --from-dmg dist/Whisperless-0.1.0-alpha.9.dmg
```

For a local repack, use the image in `dist/installer/local/`. Keep the matching checksum alongside it. The script accepts the current installer image and the older two-icon layout. Only `--update` authorizes replacement. The script verifies identity, version, signature, architecture and staged contents on the destination volume. If the final move fails, it attempts to restore the previous app. It leaves personal data, login items and permissions alone and does not launch the app.

The same script has a separate [Arch Linux installation path](ARCH-LINUX.md).
