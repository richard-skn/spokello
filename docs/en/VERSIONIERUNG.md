[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Spokello](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../VERSIONIERUNG.md)

# Versioning and release practices

[Spokello 0.1.1](GITHUB-INSTALLATION.md) is the desktop release for macOS, Windows and Linux. It uses build **11** and the tag **v0.1.1**. [Android](ANDROID.md) remains on **0.1.0**, build **10**. The app keeps its existing package identifiers for [in-place upgrades](UPDATES.md).

## Keep versions in sync

| Component | Source of truth |
| --- | --- |
| Rust workspace | [Core](../../crates/core/Cargo.toml), [library](../../crates/library/Cargo.toml), [speech](../../crates/speech/Cargo.toml), [CLI](../../crates/arch-cli/Cargo.toml) and [credentials](../../crates/credentials/Cargo.toml) manifests and the [workspace lockfile](../../Cargo.lock) |
| Mac | [Info.plist](../../macOS/Resources/Info.plist) supplies the numeric `CFBundleVersion`. The [build script](../../scripts/build.sh) writes the full version to `WhisperlessVersion` and the numeric release to `CFBundleShortVersionString`. |
| Windows and Linux | Match the [GTK manifest](../../linux/Cargo.toml), [desktop lockfile](../../linux/Cargo.lock), package names and platform metadata to the release. |
| Android | The [APK builder](../../android/build.py) reads the core version and the Mac build number. Android releases require their own signed APK. |
| GitHub | Use `v<version>` as the tag, for example `v0.1.1`. Keep the release files, signed catalog and installation links consistent. |

## Prepare a release

1. Review the exact source tree, dependency versions and [licenses](ABHAENGIGKEITEN.md). Use separate build directories for different releases. Keep recordings, local data, provider credentials and private signing material outside the checkout.
2. Build the [Mac](BUILD.md), [Windows](WINDOWS.md) and [Linux](LINUX.md) packages for the intended architectures. Confirm the version, platform, file names and checksums from the finished packages. Check the contents of each installer separately.
3. Stage the [direct update files](UPDATES.md#what-the-app-verifies) and their `.sha256` sidecars in an empty directory. Keep the private publisher key outside both the repository and that directory. The [public verification key](../../updates/publisher.b64) is part of the app. The Android signing certificate is separate.
4. Sign the intended package set and verify it before publishing. The signing tool reads the key from an owner-only file. Never put its contents in a command, a document or a Git object.

For a five-platform desktop catalog, set `RELEASE_DIR` and `SIGNING_KEY_FILE` to absolute local paths. Use [the signing tool](../../scripts/sign-updates.py) from the matching source version.

```sh
python3 -I -B scripts/sign-updates.py "$RELEASE_DIR" --desktop-only --key "$SIGNING_KEY_FILE"
python3 -I -B scripts/sign-updates.py "$RELEASE_DIR" --desktop-only --verify
```

For a Mac-only release, [the staging script](../../scripts/prepare-macos-release.sh) packages the direct app ZIP, DMG, checksums and signed catalog. It creates no remote tag or release.

## Before publication

- Review all reachable commits, tags, source archives, media metadata and release notes. In a configured clone, the [Git hooks](../../scripts/git_guard.py) verify the destination and scan staged and outgoing objects for credentials, personal paths and local development files. They also flag common inline checks in Rust, Swift and Java. Ignore rules only affect untracked files.
- Keep the package set unchanged once published. Issue a new version for changed installers. The signing tool gives each catalog a **90-day lifetime**. Renew the catalog for unchanged packages before it expires, or ship a newer signed release.
- Verify anonymous downloads from GitHub and compare the downloaded files with the signed catalog. Confirm that an earlier supported app can discover the update and that the current app stays current.
- If a real credential was ever published, revoke or rotate it at its provider. Review [GitHub’s guidance on copies and cached references](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/removing-sensitive-data-from-a-repository) before relying on a repository cleanup.
