[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Spokello](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../UPDATES.md)

# Desktop updates from GitHub

**Upgrading from the alpha** · Back up important notes and quit your previous copy. Install [0.1.5 for macOS](https://github.com/richard-skn/spokello/releases/tag/v0.1.5) or [0.1.3 for Windows and Linux](https://github.com/richard-skn/spokello/releases/tag/v0.1.3) once by hand. The Alpha updater expects the old package names. Use the installer in the Mac disk image and confirm the replacement, run the Windows installer or upgrade the existing Linux package. Keep your existing data folders.

**First launch on Mac** · If Spokello shows “Missing API key”, check whether [macOS is asking for Keychain access](https://support.apple.com/guide/keychain-access/kyca1331/mac). Verify the app and the requested item before responding. An existing item may still use the old name. Open **Providers** to check its status.

If you use the dictionary with Codex or another MCP client, update the [path to the helper](WOERTERBUCH.md#connect-an-mcp-client) in your client configuration.

Spokello checks [published releases](https://github.com/richard-skn/spokello/releases) on startup and roughly every six hours when automatic updates are enabled. Stable installations skip drafts, releases marked as previews and version tags with an alpha, beta or release candidate suffix.

## Desktop updates from 0.1.2

- A verified download appears above the status at the bottom left. **Restart now** installs it on Mac and Windows and reopens Spokello. A regular quit leaves it closed. Finish recordings and save drafts first.
- On Linux, choose **Install** and approve the system prompt. **Restart now** appears after installation. Use the package manager once for the [switch from `whisperless` to `spokello`](LINUX.md#package-names-in-012). New Linux asset names start with `spokello-desktop`, so older clients skip incompatible packages.
- The first visible window of a newer build shows a dismissible summary on Overview. Reopen the notes under **General → What’s new in Spokello**. The notice uses the running build number. On the first upgrade from a version without a saved build, an already configured profile serves as the signal. New profiles skip the notice.

If you are on Mac version 0.1.0 or 0.1.1, fully quit the app after the verified automatic download and reopen it. The new button is available from 0.1.2.

## Update an installed copy

1. Back up important notes. Under **General** (`Allgemein`), leave private GitHub access off for this public repository. Public downloads work without a GitHub account or the GitHub CLI.
2. Choose **Check now** (`Jetzt prüfen` on Mac, `Prüfen` on Windows and Linux). You can check manually even when automatic checks are off.
3. Let the app verify the package. The final step depends on your system.

| System | What happens next |
| --- | --- |
| [macOS](BUILD.md) | Quit other copies first. Choose **Restart now** or, with automatic updates enabled, quit the app normally. The app must be in a supported, writable Applications folder. Use the disk image if the swap cannot proceed. |
| [Windows](WINDOWS.md) | Choose **Restart now** to install and reopen. With automatic updates enabled, quitting normally starts setup and leaves the app closed. |
| [Linux](LINUX.md) | On the packaged desktop app, select **Install** and approve the system prompt. Choose **Restart now** after installation. A graphical Polkit agent is required for this step. You can install the verified package with your distribution’s package manager instead. |

On Mac, closing the window can leave the app running. Choose **Spokello → Quit** or press <kbd>⌘</kbd> <kbd>Q</kbd>. Once the app reopens, check its version in **General**.

## What the app verifies

The [release reader](../../crates/core/src/update/github.rs) examines up to 20 entries from the [GitHub Releases API](https://docs.github.com/en/rest/releases/releases#list-releases). Drafts and releases without a package for the current desktop platform are skipped. The client reads [release assets](https://docs.github.com/en/rest/releases/assets#get-a-release-asset) by ID. A source archive, a README change or a new Git commit alone cannot trigger installation.

The [Rust updater](../../crates/core/src/update.rs) checks the original bytes of `Spokello-Update-v1.json` against the detached signature `Spokello-Update-v1.sig` and the publisher’s [public key](../../updates/publisher.b64). It matches the tag, version, build number, expiration time, platform, package name, byte count and SHA-256. The [cache](../../crates/core/src/update/cache.rs) protects partial downloads and checks the stored package again before installation.

[0.1.5, build 15](https://github.com/richard-skn/spokello/releases/tag/v0.1.5) has a Mac-only catalog. Windows and Linux skip it and use the matching packages from [0.1.3, build 13](https://github.com/richard-skn/spokello/releases/tag/v0.1.3). A manual Mac install uses the DMG. The updater uses the direct app ZIP.

| Target | Update file |
| --- | --- |
| Apple silicon | `Spokello-0.1.5-macos-arm64.zip` |
| Windows x64 | `Spokello-0.1.3-windows-x86_64.exe` |
| Arch and Omarchy | `spokello-desktop-0.1.3-1-x86_64.pkg.tar.zst` |
| Debian | `spokello-desktop_0.1.3-1_amd64.deb` |
| Fedora | `spokello-desktop-0.1.3-1.x86_64.rpm` |

The publisher signature covers the updater catalog. Apple notarization, Authenticode and distribution package signatures have separate requirements. The [installation guide](INSTALLATION.md) describes the current signing status.

The [Mac installer and in-app updater](../../scripts/installer-copy.swift) allow the first switch from ad hoc signing to [Developer ID](BUILD.md#developer-id-for-mac-releases). Subsequent updates must satisfy the installed app’s designated requirement. Switching back to ad hoc signing or changing Apple teams stops the update before replacement. In-app updates still require the signed catalog.

## When an update stops

- **No new version appears.** Check the installed version, platform, network connection and the published files.
- **Verification fails.** Check your system clock and free disk space. Retry with private GitHub access off. If the catalog has expired, wait for a renewed signed catalog or use the documented manual download. Keep system protections enabled.
- **The update downloads but does not install.** Quit extra copies and check installation permissions. On Linux, check for a Polkit agent. Your library and local models are separate from the installer cache.

## Verify a release as a maintainer

Use the source for the same version as the package set. For 0.1.5, keep the direct Mac ZIP, its `.sha256` file and the signed catalog pair together. From the repository root, with `RELEASE_DIR` set to that directory, run

```sh
python3 -I -B scripts/sign-updates.py --macos-only "$RELEASE_DIR" --verify
```

For the five desktop packages in 0.1.3, use `--desktop-only` from that version. Verification only needs the public key. See [versioning and publication](VERSIONIERUNG.md) for signing instructions.
