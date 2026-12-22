# Download Spokello from GitHub

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Spokello](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../GITHUB-INSTALLATION.md)

[Spokello 0.1.2](https://github.com/richard-skn/spokello/releases/tag/v0.1.2) · [Checksums](https://github.com/richard-skn/spokello/releases/download/v0.1.2/SHA256SUMS) · [Installation guide](INSTALLATION.md) · [Updates](UPDATES.md)

**Download directly in your browser without signing in.** Expand **Assets** on the release page to see the installers. The **Source code** archives are for building from source.

**Upgrading from Whisperless** · Back up important notes and quit your previous copy. Install [Spokello 0.1.2](https://github.com/richard-skn/spokello/releases/tag/v0.1.2) once by hand. The Alpha updater expects the old package names. Use the installer in the Mac disk image and confirm the replacement, run the Windows installer, upgrade the existing Linux package or install the [signed Android 0.1.2 APK](ANDROID.md) in place. Keep your existing data folders.

**Linux 0.1.1 or earlier** · Install the [renamed desktop package](LINUX.md#package-names-in-012) once through your package manager. Keep the old package installed until the replacement is confirmed.

## Browser downloads

| System | Download and install |
| --- | --- |
| [macOS](INSTALLATION.md#macos) 14 or later, Apple Silicon | Open the [DMG](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2.dmg) and launch **Install Spokello**. |
| [Windows](INSTALLATION.md#windows) 10 or 11, x64 | Run the [setup wizard](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2-windows-x86_64.exe) as your regular user. |
| [Linux](INSTALLATION.md#linux) on Arch, Omarchy, Debian 13 or Fedora 44, x86_64 | Extract the complete [Linux ZIP](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2-Linux.zip) and run `bash install.sh` in the extracted directory. |
| [Android](ANDROID.md) 12 or later | Install the [0.1.2 APK](https://github.com/richard-skn/spokello/releases/download/v0.1.2/Spokello-0.1.2.apk). |

Check the digest against an independently trusted value before opening a file. The Mac app is locally signed and has not been notarized by Apple. The Windows installer has no Authenticode signature. The Linux packages have no distribution signatures. Keep your system's protections enabled.

## Arch Linux and Omarchy

Download the [x86_64 GTK package](https://github.com/richard-skn/spokello/releases/download/v0.1.2/spokello-desktop-0.1.2-1-x86_64.pkg.tar.zst). Open a terminal in the download directory. This command calls Pacman only if the SHA-256 digest matches. Review the transaction before confirming.

```sh
echo '92741ca2d7e7c5a6c65495afff4d73e75d947ec24a91acbe238594f7843c8165  spokello-desktop-0.1.2-1-x86_64.pkg.tar.zst' | sha256sum -c - &&
  sudo pacman -U ./spokello-desktop-0.1.2-1-x86_64.pkg.tar.zst
```

Open **Spokello** from the menu or run `/usr/bin/whisperless-gtk`. Set up your microphone, provider and shortcuts. **General → Run in the background** keeps the app available when the window closes. See [Hyprland and startup options](ARCH-PAKET.md#start-at-sign-in).

## Optional GitHub CLI installation

The following commands use [`gh release download`](https://cli.github.com/manual/gh_release_download) with an authenticated [GitHub CLI](https://cli.github.com/). If you prefer to skip authentication, use the browser downloads above. On Arch you can install the CLI with `sudo pacman -S --needed github-cli`. For [browser sign-in](https://cli.github.com/manual/gh_auth_login) and a list of releases, run the following.

```sh
gh auth login --hostname github.com --web
gh release list -R github.com/richard-skn/spokello
```

For a `404` response, check the tag `v0.1.2` and the exact asset name. Never share access tokens.

### Linux and macOS

Run this block in Bash or Zsh as your regular user. You need OpenSSL and `gh` on the system or Homebrew path. It downloads a temporary installer script and checks its SHA-256 digest before running it. The script downloads and checks the matching package. On a Mac, use this method for a **first installation**. For an existing copy use [the app or Finder](INSTALLATION.md#macos).

```sh
(
  f=$(mktemp) || exit 1
  trap 'rm -f "$f"' EXIT
  gh release download v0.1.2 -R github.com/richard-skn/spokello \
    -p install.sh -O - > "$f" &&
  test "$(openssl dgst -sha256 -r "$f" | cut -d' ' -f1)" = 866db402b7acef112e30ff69aa416b09f6831b1f6d582ccd75b9c44152d7d48a &&
  bash "$f" --github
)
```

### Windows x64

Run the entire block in PowerShell as your regular user. It downloads the installer, checks the digest, runs setup silently and waits for completion. Open **Spokello** from the Start menu.

```powershell
& {
    $ErrorActionPreference = 'Stop'
    $f = Join-Path ([IO.Path]::GetTempPath()) ("Spokello-" + [guid]::NewGuid() + ".exe")
    gh release download v0.1.2 -R github.com/richard-skn/spokello -p Spokello-0.1.2-windows-x86_64.exe -O $f
    if ($LASTEXITCODE -ne 0) { throw 'Download failed' }
    try {
        if ((Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash -ne '9c24b4cfa440ca0f30ed56bc9944054c24f3577821bde0f4d6fea9b22dbbc350') {
            throw 'SHA-256 mismatch'
        }
        if ((Start-Process -FilePath $f -ArgumentList '/S' -Wait -PassThru).ExitCode -ne 0) {
            throw 'Setup failed'
        }
    } finally {
        Remove-Item -LiteralPath $f
    }
}
```
