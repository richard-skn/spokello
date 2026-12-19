# Dependencies and third-party notices

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Whisperless](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../ABHAENGIGKEITEN.md)

Whisperless packages include Rust dependency notices, platform-specific components and separate notices for the local speech helper. Start with the [Whisperless license](../../LICENSE) for the project's own code. The libraries, models, icons and services have their own terms. Review these separately before distributing any build.

## Desktop Alpha 9 inventory

The inventory dated December 19, 2026 counts each third-party Rust package name and version once per target. It includes normal and build dependencies. A dependency used to compile the app may be absent from the finished binary.

| Target | Programs included | Rust package versions | License and notice documents |
| --- | --- | ---: | ---: |
| `aarch64-apple-darwin` | macOS core | 150 | 270 |
| `x86_64-unknown-linux-gnu` | GTK and CLI combined | 187 | 324 |
| `x86_64-pc-windows-gnu` | GTK | 192 | 336 |

Across the three targets there were 211 distinct Rust package versions. The release review compared them with 3,328 records in the December 18, 2026 [OSV crates.io snapshot](https://google.github.io/osv.dev/data/). No active advisory in that snapshot matched an inventoried exact version or [SemVer range](https://ossf.github.io/osv-schema/#evaluation). Both [workspace](../../Cargo.lock) and [GTK](../../linux/Cargo.lock) lockfiles pin `p256` 0.14.0 and `crypto-bigint` 0.7.12. The latter falls within the patched range for [RUSTSEC-2026-0387](https://rustsec.org/advisories/RUSTSEC-2026-0387.html).

This is a dated comparison of Rust packages. Check current advisories again for each release. Native libraries, system components and the security of a specific installation require separate review.

## Generate Rust notices

Use Python 3 and the [project Rust toolchain](../../rust-toolchain.toml) with the locked Cargo archives already cached. Run commands from the repository root. These tools work offline.

The [macOS release build](../../scripts/build.sh) runs [dependency-report.py](../../scripts/dependency-report.py) with `--notices` before signing and includes `ThirdPartyNotices.txt` in the app's resources. To inspect the macOS core or the standalone Arch CLI separately, use the following commands.

```sh
./scripts/dependency-report.py --notices
./scripts/dependency-report.py --arch --notices
```

Omit `--notices` for the JSON inventory alone. The default starts from `whisperless-core` for Apple Silicon. `--arch` starts from `whisperless-arch` for x86_64 Linux and uses the system Cargo on Arch. The standalone Arch report excludes GTK.

For the complete Linux desktop or Windows build, run [desktop-notices.py](../../scripts/desktop-notices.py). Give each target its own output file.

```sh
python3 scripts/desktop-notices.py \
  --target x86_64-unknown-linux-gnu --out target/linux-ThirdPartyNotices.txt
python3 scripts/desktop-notices.py \
  --target x86_64-pc-windows-gnu --out target/windows-ThirdPartyNotices.txt
```

The [Arch](../../scripts/package-desktop-arch.py), [DEB and RPM](../../scripts/package-desktop-linux.py) and [Windows](../../scripts/package-desktop-windows.py) packagers generate these notices or accept `--notices FILE` from the same build. They include `ThirdPartyNotices.txt` and add provider icon credits. The Windows packager also adds notices for the MSYS2 runtime. A standalone report in your build directory is not automatically part of a package.

### Read the inventory

The report uses `cargo metadata --format-version 1 --offline --locked --filter-platform` for the selected target. It follows normal and build edges from the starting package, excluding workspace members and development-only dependencies. The desktop tool also uses `cargo tree` to filter inactive optional registry dependencies and deduplicates the combined Linux trees.

- `source` identifies the exact crates.io release. Other sources are left blank to avoid exposing local paths or private repository URLs.
- `missing` identifies absent fields for a package. `incomplete` counts affected packages. Review any missing license expression even when a separate license file exists.
- Use only output from a successful run. An earlier report can remain after a failed attempt.

To inspect the selected dependencies directly, use the target and manifest corresponding to the program.

```sh
cargo tree --locked --offline --target aarch64-apple-darwin -p whisperless-core --edges normal,build
cargo tree --locked --offline --target x86_64-unknown-linux-gnu -p whisperless-arch --edges normal,build
cargo tree --locked --offline --manifest-path linux/Cargo.toml --target x86_64-unknown-linux-gnu --edges normal,build
cargo tree --locked --offline --manifest-path linux/Cargo.toml --target x86_64-pc-windows-gnu --edges normal,build
```

A dependency tree describes the selected build graph. Confirm the contents of the actual package separately.

### What the notice collector checks

The collector reads cached `.crate` archives. It checks each SHA-256 digest against the matching name, version and crates.io source in the relevant lockfile before reading the archive. It expects Cargo's lockfile format. It extracts no files to disk, runs no package scripts and transmits no data.

It collects regular UTF-8 files at the package root with names such as `LICENSE`, `LICENCE`, `COPYRIGHT`, `COPYING`, `UNLICENSE`, `NOTICE` and `THIRD_PARTY`, including variants such as `LICENSE-MIT.md`. It lists each package's name, version, public source and documents in filename order. The desktop tool provides a [verified supplemental MIT notice](../../linux/licenses/gtk4-layer-shell-gir.MIT) for the two GTK4 Layer Shell crates whose archives omit the root license.

Missing checksums, missing required documents, invalid documents and symbolic links in place of notices stop collection. Archives over 64 MiB and individual documents over 2 MiB need separate review. Examine unusual filenames, subdirectories, source comments, embedded code, compiler runtimes and SDKs manually. A successful collection does not resolve alternative licenses, exceptions or redistribution rights.

## Native components

### SQLite

The [library crate](../../crates/library/Cargo.toml) uses `rusqlite` 0.44.0 with the `bundled` feature. The `libsqlite3-sys` 0.41.0 archive contains [SQLite 3.55.0](https://sqlite.org/releaselog/3_55_0.html). Review the [SQLite security notices](https://sqlite.org/cves.html) against the features enabled in the shipped library.

### Local speech recognition

The [Mac build](../../scripts/build-local-whisper.sh) and [Linux and Windows helper build](../../scripts/build-local-whisper-desktop.sh) use [whisper.cpp 1.9.6](https://github.com/ggml-org/whisper.cpp/releases/tag/v1.9.6). Both pin the source archive to SHA-256 `7ab15dc88022d2425ad94dcffd8abbf1b6d7018089b4e48d6b40780738e0b445`. They compile the `whisper-cli` helper and disable the server with `WHISPER_BUILD_SERVER=OFF`.

[CVE-2026-150756](https://github.com/CVEProject/cvelistV5/blob/main/cves/2026/150xxx/CVE-2026-150756.json) names the `whisper-server` component. The [local adapter](../../crates/speech/src/local.rs) passes app-generated WAV audio to the command-line helper. Excluding the server alone does not establish the safety of shared C++ code. Review [upstream advisories](https://github.com/ggml-org/whisper.cpp/security/advisories) and the included versions of ggml, miniaudio and stb_vorbis.

Check `WhisperNotices.txt` alongside the actual helper and model licenses. On macOS it sits in `Contents/Resources/`, on Linux in `/usr/share/doc/whisperless/` and on Windows beside the GTK app. If a Linux build uses a separately installed helper, check the version and advisories for that system package.

### Platform runtimes and icons

- **macOS.** Inventory the Swift runtime, linked Apple frameworks and SDK components for the chosen distribution method. Review SF Symbols in the [app](../../macOS/UI/Account.swift), [menu bar](../../macOS/App/Main.swift), screenshots and installation artwork.
- **Linux.** The `openssl` Rust crate is a binding. Check the installed OpenSSL library, GTK, PipeWire, libsecret, systemd, wl-clipboard and libnotify independently. See [Linux](LINUX.md) and [Arch dependencies](ARCH-LINUX.md#check-prerequisites).
- **Windows.** Review the bundled DLLs, GTK data and MSYS2 licenses in the [installer](WINDOWS.md#build-the-installer). Include transitive native components such as LZO and JBIG-KIT when reviewing source distribution requirements.
- **Android.** The [Android builder](../../android/build.py) compiles Java with the JDK, Android SDK Platform 36 and Build Tools 36.0.0 without additional app libraries. The device supplies [on-device recognition](ANDROID.md). The desktop Rust inventory does not cover this app.
- **Provider icons.** The [bundled graphics](../../macOS/Resources/Providers) come from [Lobe Icons](https://github.com/lobehub/lobe-icons) and, for Deepgram, [Simple Icons](https://github.com/simple-icons/simple-icons). See [provider credits](../../macOS/Resources/Providers/LICENSE.txt) for attribution. The app loads the icons locally. The respective owners retain their trademarks.

## Before distributing a build

Regenerate notices for every target using the exact build inputs. Refresh advisory data and review native components separately. Resolve license alternatives, combinations and exceptions for both source and binary distribution. Confirm which notices and source materials must accompany each package, verify the packaged copies and document release approval.
