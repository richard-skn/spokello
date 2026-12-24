[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Spokello](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../VERSIONIERUNG.md)

# Versioning and release practices

[Spokello 0.1.4](https://github.com/richard-skn/spokello/releases/tag/v0.1.4) for macOS uses build **14** and tag `v0.1.4`. [Windows and Linux](https://github.com/richard-skn/spokello/releases/tag/v0.1.3) stay on **0.1.3, build 13**. Source version fields stay in sync across platforms.

## Keep versions in sync

| Component | Source of truth |
| --- | --- |
| Rust workspace | [Core](../../crates/core/Cargo.toml), [library](../../crates/library/Cargo.toml), [speech](../../crates/speech/Cargo.toml), [CLI](../../crates/arch-cli/Cargo.toml) and [credentials](../../crates/credentials/Cargo.toml) manifests and the [workspace lockfile](../../Cargo.lock) |
| Mac | [Info.plist](../../macOS/Resources/Info.plist) supplies the numeric `CFBundleVersion`. The [build script](../../scripts/build.sh) writes the full version to `WhisperlessVersion` and the numeric release to `CFBundleShortVersionString`. |
| Windows and Linux | Match the [GTK manifest](../../linux/Cargo.toml), [desktop lockfile](../../linux/Cargo.lock), package names and platform metadata to the release. |
| Android | The [APK builder](../../android/build.py) reads the core version and the Mac build number. Android releases require their own signed APK. |
| GitHub | Use `v<version>` as the tag, for example `v0.1.3`. Keep the release files, signed catalog and installation links consistent. |

## Bullet points for every GitHub release

1. Collect changes under **Unreleased** in the [changelog](../../CHANGELOG.md). Before building, update the version, build and one to four short user-facing changes per shipping platform in [locales/release.json](../../locales/release.json). Share a bullet across platforms when appropriate. Desktop changes require all eight UI languages. Android-only changes require German and English.
2. Render the English and German release description. Copy the English bullets with their platform labels into the `## [Spokello <version> · …]` section of the changelog. Signing checks version, build, language coverage and changelog, then writes **RELEASE-NOTES.md** beside the catalog. Keep this file local. The app reads the copy compiled into its own build.
3. Use the generated description in the release draft, for example with `--notes-file "$RELEASE_DIR/RELEASE-NOTES.md"` in GitHub CLI. Add any installation details, limitations or platform exceptions outside the generated block. Compare the text saved on GitHub before and after publication. Correct any mismatch before publishing.

```sh
python3 -IB scripts/sign-updates.py --macos-only --notes
# Once an authorized draft exists
gh release view "$TAG" -R richard-skn/spokello --json body --jq .body > "$WORK_DIR/draft.md"
python3 -IB scripts/sign-updates.py --macos-only --check-notes "$WORK_DIR/draft.md"
```

Use `--macos-only` for 0.1.4 and `--desktop-only` for the five desktop packages in 0.1.3. For Linux 0.1.2, see the [one-time package rename](LINUX.md#package-names-in-012).

## Prepare a release

1. Review the exact source tree, dependency versions and [licenses](ABHAENGIGKEITEN.md). Use separate build directories for different releases. Keep recordings, local data, provider credentials and private signing material outside the checkout.
2. Build the [Mac](BUILD.md), [Windows](WINDOWS.md) and [Linux](LINUX.md) packages for the intended architectures. Confirm the version, platform, file names and checksums from the finished packages. Check the contents of each installer separately. Verify the internal Linux package name with `dpkg-deb -f FILE.deb Package Version`, `rpm -qp FILE.rpm` or `pacman -Qp FILE.pkg.tar.zst`. The desktop package must be called `spokello` after 0.1.1.
3. Stage the [direct update files](UPDATES.md#what-the-app-verifies) and their `.sha256` sidecars in an empty directory. Keep the private publisher key outside both the repository and that directory. The [public verification key](../../updates/publisher.b64) is part of the app. The Android signing certificate is separate.
4. Sign the intended package set and verify it before publishing. The signing tool reads the key from an owner-only file. Never put its contents in a command, a document or a Git object.

For the 0.1.3 desktop catalog, set `RELEASE_DIR` and `SIGNING_KEY_FILE` to absolute local paths. Use [the signing tool](../../scripts/sign-updates.py) from the matching source version.

```sh
python3 -I -B scripts/sign-updates.py --desktop-only "$RELEASE_DIR" --key "$SIGNING_KEY_FILE"
python3 -I -B scripts/sign-updates.py --desktop-only "$RELEASE_DIR" --verify
```

For a Mac-only release, [the staging script](../../scripts/prepare-macos-release.sh) packages the direct app ZIP, DMG, checksums and signed catalog. It creates no remote tag or release.

## Before publication

- Review all reachable commits, tags, source archives, media metadata and release notes. In a configured clone, the [Git hooks](../../scripts/git_guard.py) verify the destination and scan staged and outgoing objects for credentials, personal paths and local development files. They also flag common inline checks in Rust, Swift and Java. Ignore rules only affect untracked files.
- Keep the package set unchanged once published. Issue a new version for changed installers. The signing tool gives each catalog a **90-day lifetime**. Renew the catalog for unchanged packages before it expires, or ship a newer signed release.
- Verify anonymous downloads from GitHub and compare the downloaded files with the signed catalog. Confirm that an earlier supported app can discover the update and that the current app stays current.
- If a real credential was ever published, revoke or rotate it at its provider. Review [GitHub’s guidance on copies and cached references](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/removing-sensitive-data-from-a-repository) before relying on a repository cleanup.
