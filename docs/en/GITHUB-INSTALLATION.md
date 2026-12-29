# Download Spokello from GitHub

[Documentation](../README.md) · [Getting started](../GETTING-STARTED.md) · [Inside Spokello](../INSIDE.md) · [Project](../../README.md) · [Deutsch](../GITHUB-INSTALLATION.md)

[macOS 0.1.6](https://github.com/richard-skn/spokello/releases/tag/v0.1.6) · [DMG checksum](https://github.com/richard-skn/spokello/releases/download/v0.1.6/Spokello-0.1.6.dmg.sha256) · [Windows and Linux 0.1.3](https://github.com/richard-skn/spokello/releases/tag/v0.1.3) · [Windows and Linux checksums](https://github.com/richard-skn/spokello/releases/download/v0.1.3/SHA256SUMS) · [Installation guide](INSTALLATION.md) · [Updates](UPDATES.md)

**Download directly in your browser without signing in.** Expand **Assets** on the release page to see the installers. The **Source code** archives are for building from source.

**Upgrading from the alpha** · Back up important notes and quit your previous copy. Install [0.1.6 for macOS](https://github.com/richard-skn/spokello/releases/tag/v0.1.6) or [0.1.3 for Windows and Linux](https://github.com/richard-skn/spokello/releases/tag/v0.1.3) once by hand. The Alpha updater expects the old package names. Use the installer in the Mac disk image and confirm the replacement, run the Windows installer or upgrade the existing Linux package. Keep your existing data folders.

**Linux 0.1.1 or earlier** · Install the [renamed desktop package](LINUX.md#package-names-in-012) once through your package manager. Keep the old package installed until the replacement is confirmed.

## Browser downloads

| System | Download and install |
| --- | --- |
| [macOS](INSTALLATION.md#macos) 14 or later, Apple Silicon | Open the [DMG](https://github.com/richard-skn/spokello/releases/download/v0.1.6/Spokello-0.1.6.dmg) and launch **Install Spokello**. |
| [Windows](INSTALLATION.md#windows) 10 or 11, x64 | Run the [setup wizard](https://github.com/richard-skn/spokello/releases/download/v0.1.3/Spokello-0.1.3-windows-x86_64.exe) as your regular user. |
| [Linux](INSTALLATION.md#linux) on Arch, Omarchy, Debian 13 or Fedora 44, x86_64 | Extract the complete [Linux ZIP](https://github.com/richard-skn/spokello/releases/download/v0.1.3/Spokello-0.1.3-Linux.zip) and run `bash install.sh` in the extracted directory. |

Check the digest against an independently trusted value before opening a file. The Mac app is signed with a Developer ID and has not been notarized by Apple. The Windows installer has no Authenticode signature. The Linux packages have no distribution signatures. Keep your system's protections enabled.

## Arch Linux and Omarchy

Download the [x86_64 GTK package](https://github.com/richard-skn/spokello/releases/download/v0.1.3/spokello-desktop-0.1.3-1-x86_64.pkg.tar.zst). Open a terminal in the download directory. This command calls Pacman only if the SHA-256 digest matches. Review the transaction before confirming.

```sh
echo 'b4cf4d4fb4271ada4694f67b713b134177a86f639574737d2188292c8c8c322d  spokello-desktop-0.1.3-1-x86_64.pkg.tar.zst' | sha256sum -c - &&
  sudo pacman -U ./spokello-desktop-0.1.3-1-x86_64.pkg.tar.zst
```

Open **Spokello** from the menu or run `/usr/bin/spokello`. Set up your microphone, provider and shortcuts. **General → Run in the background** keeps the app available when the window closes. See [Hyprland and startup options](ARCH-PAKET.md#start-at-sign-in).

## Optional GitHub CLI installation

The following commands use [`gh release download`](https://cli.github.com/manual/gh_release_download) with an authenticated [GitHub CLI](https://cli.github.com/). If you prefer to skip authentication, use the browser downloads above. On Arch you can install the CLI with `sudo pacman -S --needed github-cli`. For [browser sign-in](https://cli.github.com/manual/gh_auth_login) and a list of releases, run the following.

```sh
gh auth login --hostname github.com --web
gh release list -R github.com/richard-skn/spokello
```

For a `404` response, check the tag for your system and the exact asset name. Never share access tokens.

### macOS

[Download and verify the disk image](INSTALLATION.md#macos) for 0.1.6.

### Linux

Run this block in Bash or Zsh as your regular user. You need OpenSSL and `gh` on the system or Homebrew path. It downloads a temporary installer script and checks its SHA-256 digest before running it. The script downloads and checks the matching package.

```sh
(
  f=$(mktemp) || exit 1
  trap 'rm -f "$f"' EXIT
  gh release download v0.1.3 -R github.com/richard-skn/spokello \
    -p install.sh -O - > "$f" &&
  test "$(openssl dgst -sha256 -r "$f" | cut -d' ' -f1)" = f853882a102e5c091b6087a8d5bbb7a501db4a05d94152defac70eb58c5a78dd &&
  bash "$f" --github
)
```

### Windows x64

Run the entire block in PowerShell as your regular user. It downloads the installer, checks the digest, runs setup silently and waits for completion. Open **Spokello** from the Start menu.

```powershell
& {
    $ErrorActionPreference = 'Stop'
    $f = Join-Path ([IO.Path]::GetTempPath()) ("Spokello-" + [guid]::NewGuid() + ".exe")
    gh release download v0.1.3 -R github.com/richard-skn/spokello -p Spokello-0.1.3-windows-x86_64.exe -O $f
    if ($LASTEXITCODE -ne 0) { throw 'Download failed' }
    try {
        if ((Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash -ne 'f77bd05dff05fbf8f93dee831e9b4869a142a626453ad23e92397f15f17a9867') {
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
