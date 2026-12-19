# Download Whisperless from GitHub

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Whisperless](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../GITHUB-INSTALLATION.md)

[Desktop Alpha 9](https://github.com/richard-skn/whisperless/releases/tag/v0.1.0-alpha.9) · [Desktop checksums](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.9/SHA256SUMS) · [Installation guide](INSTALLATION.md) · [Updates](UPDATES.md)

**Download directly in your browser without signing in.** Expand **Assets** on the release page to see the installers. The **Source code** archives are for building from source.

Back up important notes before upgrading. From desktop Alpha 8 onward, turn off private GitHub access in **Allgemein** and check for updates in the app. From Alpha 6 or 7, quit fully and upgrade manually once.

## Browser downloads

| System | Download and install |
| --- | --- |
| [macOS](INSTALLATION.md#macos) 14 or later, Apple Silicon | Open the [DMG](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.9/Whisperless-0.1.0-alpha.9.dmg) and launch **Whisperless installieren**. |
| [Windows](INSTALLATION.md#windows) 10 or 11, x64 | Run the [setup wizard](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.9/Whisperless-0.1.0-alpha.9-windows-x86_64.exe) as your regular user. |
| [Linux](INSTALLATION.md#linux) on Arch, Omarchy, Debian 13 or Fedora 44, x86_64 | Extract the complete [Linux ZIP](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.9/Whisperless-0.1.0-alpha.9-Linux.zip) and run `bash install.sh` in the extracted directory. |
| [Android](ANDROID.md) 12 or later | Install the [Alpha 8 APK](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.8/Whisperless-0.1.0-alpha.8.apk). Alpha 9 is desktop only. |

Check the digest against an independently trusted value before opening a file. The Mac app is locally signed and has not been notarized by Apple. The Windows installer has no Authenticode signature. The Linux packages have no distribution signatures. Keep your system's protections enabled.

## Arch Linux and Omarchy

Download the [x86_64 GTK package](https://github.com/richard-skn/whisperless/releases/download/v0.1.0-alpha.9/whisperless-0.1.0alpha.9-1-x86_64.pkg.tar.zst). Open a terminal in the download directory. This command calls Pacman only if the SHA-256 digest matches. Review the transaction before confirming.

```sh
echo '03a0bef02da623ebdd5ffc254973b35937b69ba0512c60a3b794300043cb4028  whisperless-0.1.0alpha.9-1-x86_64.pkg.tar.zst' | sha256sum -c - &&
  sudo pacman -U ./whisperless-0.1.0alpha.9-1-x86_64.pkg.tar.zst
```

Open **Whisperless** from the menu or run `/usr/bin/whisperless-gtk`. Set up your microphone, provider and shortcuts. **Allgemein → Im Hintergrund aktiv** keeps the app available when the window closes. See [Hyprland and startup options](ARCH-PAKET.md#start-at-sign-in).

## Optional GitHub CLI installation

The following commands use [`gh release download`](https://cli.github.com/manual/gh_release_download) with an authenticated [GitHub CLI](https://cli.github.com/). If you prefer to skip authentication, use the browser downloads above. On Arch you can install the CLI with `sudo pacman -S --needed github-cli`. For [browser sign-in](https://cli.github.com/manual/gh_auth_login) and a list of releases, run the following.

```sh
gh auth login --hostname github.com --web
gh release list -R github.com/richard-skn/whisperless
```

For a `404` response, check the tag `v0.1.0-alpha.9` and the exact asset name. Never share access tokens.

### Linux and macOS

Run this block in Bash or Zsh as your regular user. You need OpenSSL and `gh` on the system or Homebrew path. It downloads a temporary installer script and checks its SHA-256 digest before running it. The script downloads and checks the matching package. On a Mac, use this method for a **first installation**. For an existing copy use [the app or Finder](INSTALLATION.md#macos).

```sh
(
  f=$(mktemp) || exit 1
  trap 'rm -f "$f"' EXIT
  gh release download v0.1.0-alpha.9 -R github.com/richard-skn/whisperless \
    -p install.sh -O - > "$f" &&
  test "$(openssl dgst -sha256 -r "$f" | cut -d' ' -f1)" = 3725cb0985c041c51e74a3cd705589f173a9ce5c285e79518970e9a78c223ab5 &&
  bash "$f" --github
)
```

### Windows x64

Run the entire block in PowerShell as your regular user. It downloads the installer, checks the digest, runs setup silently and waits for completion. Open **Whisperless** from the Start menu.

```powershell
& {
    $ErrorActionPreference = 'Stop'
    $f = Join-Path ([IO.Path]::GetTempPath()) ("Whisperless-" + [guid]::NewGuid() + ".exe")
    gh release download v0.1.0-alpha.9 -R github.com/richard-skn/whisperless -p Whisperless-0.1.0-alpha.9-windows-x86_64.exe -O $f
    if ($LASTEXITCODE -ne 0) { throw 'Download failed' }
    try {
        if ((Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash -ne 'e49fbde1efbf91303597969b4490a32192a18aaf3afe79cd757efcfaad7c44c5') {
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
