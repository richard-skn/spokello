#!/bin/bash
# Self-contained installer for the prebuilt binaries, independent of the source build.
set -euo pipefail
unset CDPATH
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin
stop() { printf 'Whisperless: %s\n' "$1" >&2; exit 1; }

[[ $# == 0 || ( $# == 1 && $1 == --github ) ]] || stop 'Aufruf: bash install.sh [--github]'
[[ $EUID != 0 && $HOME == /* && $HOME != / ]] || stop 'Bitte ohne sudo im eigenen Benutzerkonto ausführen.'
version=0.1.0-alpha.9
system=$(uname -sm)
case "$system" in
    'Linux x86_64')
        [[ -r /etc/os-release ]] || stop 'Linux-Distribution unbekannt.'
        # Read only these fields. Never evaluate the file as a shell script.
        id=$(sed -n 's/^ID=//p' /etc/os-release | tr -d "\"'")
        release=$(sed -n 's/^VERSION_ID=//p' /etc/os-release | tr -d "\"'")
        case "$id:$release" in
            arch:*|omarchy:*)
                file="whisperless-${version/-/}-1-x86_64.pkg.tar.zst"
                sha=03a0bef02da623ebdd5ffc254973b35937b69ba0512c60a3b794300043cb4028
                manager=(pacman -U --needed) ;;
            debian:13)
                file="whisperless_${version}-1_amd64.deb"
                sha=d833cfb87748007550498efe8fa1e835a3b8408deec7c841e9431f50da962350
                manager=(apt install) ;;
            fedora:44)
                file="whisperless-$version-1.x86_64.rpm"
                sha=6c6a51eb828c1ad0314d1b6b0b03c383464402d57e0fc1934ac12487fca8f286
                manager=(dnf install) ;;
            *) stop 'Unterstützt werden Arch/Omarchy, Debian 13 und Fedora 44 auf x86_64.' ;;
        esac
        command -v sudo >/dev/null && command -v "${manager[0]}" >/dev/null ||
            stop "sudo oder ${manager[0]} fehlt."
        hash=(sha256sum)
        base=/tmp ;;
    'Darwin arm64')
        [[ $(sw_vers -productVersion | cut -d. -f1) -ge 14 ]] || stop 'macOS 14 oder neuer erforderlich.'
        file="Whisperless-$version-macos-arm64.zip"
        sha=ee820ac5be722beb57b6f73d2ea1d176bbbeda23c3198825e1e5a1e0e0129acf
        hash=(shasum -a 256)
        base="$HOME/Applications"
        [[ ! -L $base ]] || stop 'Der persönliche Programme-Ordner ist ein Link.'
        check_target() {
            for target in /Applications/Whisperless.app "$base/Whisperless.app"; do
                [[ ! -e $target && ! -L $target ]] ||
                    stop "Vorhandene App bleibt erhalten: $target. Für ein Update den DMG-Installer verwenden."
            done
        }
        check_target
        mkdir -p "$base" ;;
    *) stop 'Für Linux wird x86_64 benötigt, für macOS Apple Silicon.' ;;
esac

cd -P -- "$(dirname "$0")"
work=$(mktemp -d "$base/.whisperless.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
trap 'exit 130' HUP INT TERM
if [[ ${1-} == --github ]]; then
    command -v gh >/dev/null || stop 'GitHub CLI (gh) fehlt. Alternativ das vollständige ZIP verwenden.'
    gh release download "v$version" -R github.com/richard-skn/whisperless -p "$file" -O "$work/$file" ||
        stop "Download fehlgeschlagen. Freigabe v$version, Internet und GitHub-Zugriff prüfen."
else
    [[ -f $file && ! -L $file ]] || stop "Datei neben install.sh fehlt oder ist verlinkt: $file"
    cp "$file" "$work/$file"
fi
cd "$work"
[[ $("${hash[@]}" "$file") == "$sha  $file" ]] || stop 'SHA-256 stimmt nicht. Installation abgebrochen.'
printf 'Geprüft · %s\n' "$file"
if [[ $system == 'Linux x86_64' ]]; then
    sudo "${manager[@]}" "$work/$file"
    printf '%s\n' 'Start über das App-Menü oder /usr/bin/whisperless-gtk.'
else
    ditto -x -k "$file" .
    codesign --verify --deep --strict Whisperless.app
    check_target
    mv -n Whisperless.app "$base/"
    [[ ! -e Whisperless.app ]] || stop 'Ziel ist belegt.'
    printf 'Installiert · %s/Whisperless.app\n' "$base"
fi
