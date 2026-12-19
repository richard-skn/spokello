[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Whisperless](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../UPDATES.md)

# Desktop updates from GitHub

Whisperless checks [published releases](https://github.com/richard-skn/whisperless/releases), including pre-releases, on startup and about every six hours when automatic updates are enabled. Desktop Alpha 8 and later support this path. Older builds need a [manual installation](INSTALLATION.md).

## Update an installed copy

1. Back up important notes. Under **General** (`Allgemein`), leave private GitHub access off for this public repository. Public downloads work without a GitHub account or the GitHub CLI.
2. Choose **Check now** (`Jetzt prüfen` on Mac, `Prüfen` on Windows and Linux). You can check manually even when automatic checks are off.
3. Let the app verify the package. The final step depends on your system.

| System | What happens next |
| --- | --- |
| [macOS](BUILD.md) | With automatic updates enabled, fully quit the app to replace it. Quit other copies first. The app must be in a supported, writable Applications folder. Use the disk image if the swap cannot proceed. |
| [Windows](WINDOWS.md) | The per-user installer starts when you quit with automatic updates enabled. Complete setup and reopen the application. |
| [Linux](LINUX.md) | On the packaged desktop app, select **Install** and approve the system prompt. A graphical Polkit agent is required for this step. You can install the verified package with your distribution’s package manager instead. |

On Mac, closing the window can leave the app running. Choose **Whisperless → Quit** or press <kbd>⌘</kbd> <kbd>Q</kbd>. Once the app reopens, check its version in **General**.

[Android](ANDROID.md) uses a separate installer. The current desktop release has no APK. The [Alpha 8 APK](https://github.com/richard-skn/whisperless/releases/tag/v0.1.0-alpha.8) remains available.

## What the app verifies

The [release reader](../../crates/core/src/update/github.rs) examines up to 20 entries from the [GitHub Releases API](https://docs.github.com/en/rest/releases/releases#list-releases). Drafts and releases without a package for the current desktop platform are skipped. The client reads [release assets](https://docs.github.com/en/rest/releases/assets#get-a-release-asset) by ID. A source archive, a README change or a new Git commit alone cannot trigger installation.

The [Rust updater](../../crates/core/src/update.rs) checks the original bytes of `Whisperless-Update-v1.json` against the detached signature `Whisperless-Update-v1.sig` and the publisher’s [public key](../../updates/publisher.b64). It matches the tag, version, build number, expiration time, platform, package name, byte count and SHA-256. The [cache](../../crates/core/src/update/cache.rs) protects partial downloads and checks the stored package again before installation.

The signed catalog describes the following files for [desktop Alpha 9](https://github.com/richard-skn/whisperless/releases/tag/v0.1.0-alpha.9). A manual Mac install uses the DMG. The updater uses the direct app ZIP.

| Target | Update file |
| --- | --- |
| Apple silicon | `Whisperless-0.1.0-alpha.9-macos-arm64.zip` |
| Windows x64 | `Whisperless-0.1.0-alpha.9-windows-x86_64.exe` |
| Arch and Omarchy | `whisperless-0.1.0alpha.9-1-x86_64.pkg.tar.zst` |
| Debian | `whisperless_0.1.0-alpha.9-1_amd64.deb` |
| Fedora | `whisperless-0.1.0-alpha.9-1.x86_64.rpm` |

The publisher signature covers the updater catalog. Apple notarization, Authenticode and distribution package signatures have separate requirements. The [installation guide](INSTALLATION.md) describes the current signing status.

## When an update stops

- **No new version appears.** Check the installed version, platform, network connection and the published files. A desktop build cannot update an Android installation.
- **Verification fails.** Check your system clock and free disk space. Retry with private GitHub access off. If the catalog has expired, wait for a renewed signed catalog or use the documented manual download. Keep system protections enabled.
- **The update downloads but does not install.** Quit extra copies and check installation permissions. On Linux, check for a Polkit agent. Your library and local models are separate from the installer cache.

## Verify a release as a maintainer

Use the source for the same version as the package set. Keep the five update files, their `.sha256` files and the signed catalog pair together. From the repository root, with `RELEASE_DIR` set to that directory, run

```sh
python3 -I -B scripts/sign-updates.py "$RELEASE_DIR" --desktop-only --verify
```

Use `--macos-only` for a Mac-only catalog. A complete desktop and Android catalog uses neither scope flag. Verification uses only the public key. See [versioning and publication](VERSIONIERUNG.md) for the separate signing process.
