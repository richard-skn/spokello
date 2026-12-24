#!/bin/bash
# Self-contained installer for the prebuilt binaries, independent of the source build.
set -euo pipefail
unset CDPATH
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin
stop() { printf 'Spokello: %s\n' "$1" >&2; exit 1; }

[[ $# == 0 || ( $# == 1 && $1 == --github ) ]] || stop 'Aufruf: bash install.sh [--github]'
[[ $EUID != 0 && $HOME == /* && $HOME != / ]] || stop 'Bitte ohne sudo im eigenen Benutzerkonto ausführen.'
version=0.1.3
system=$(uname -sm)
case "$system" in
    'Linux x86_64')
        [[ -r /etc/os-release ]] || stop 'Linux-Distribution unbekannt.'
        # Read only these fields. Never evaluate the file as a shell script.
        id=$(sed -n 's/^ID=//p' /etc/os-release | tr -d "\"'")
        release=$(sed -n 's/^VERSION_ID=//p' /etc/os-release | tr -d "\"'")
        prefix=spokello-desktop
        case "$id:$release" in
            arch:*|omarchy:*)
                file="$prefix-${version/-/}-1-x86_64.pkg.tar.zst"
                sha=b4cf4d4fb4271ada4694f67b713b134177a86f639574737d2188292c8c8c322d
                manager=(pacman -U --needed) ;;
            debian:13)
                file="${prefix}_${version}-1_amd64.deb"
                sha=a75ab1ab2b1812bdd915b54149e3e647c6a89670d07b9cf184f4c134f3ad40e1
                manager=(apt install) ;;
            fedora:44)
                file="$prefix-$version-1.x86_64.rpm"
                sha=eedd8baf1cd117ab110146d0680f1d3112680d6c6cd4e0c99efc3b689de4e586
                manager=(dnf install) ;;
            *) stop 'Unterstützt werden Arch/Omarchy, Debian 13 und Fedora 44 auf x86_64.' ;;
        esac
        command -v sudo >/dev/null && command -v "${manager[0]}" >/dev/null ||
            stop "sudo oder ${manager[0]} fehlt."
        hash=(sha256sum)
        base=/tmp ;;
    'Darwin arm64')
        [[ $(sw_vers -productVersion | cut -d. -f1) -ge 14 ]] || stop 'macOS 14 oder neuer erforderlich.'
        file="Spokello-$version-macos-arm64.zip"
        sha=7fbc0b727e4e4ec72b94ab3a9bbf414020a7098fd0de72cfe98dade2bd206720
        hash=(shasum -a 256)
        base="$HOME/Applications"
        [[ ! -L $base ]] || stop 'Der persönliche Programme-Ordner ist ein Link.'
        check_target() {
            for target in /Applications/Spokello.app "$base/Spokello.app" /Applications/Whisperless.app "$base/Whisperless.app"; do
                [[ ! -e $target && ! -L $target ]] ||
                    stop "Vorhandene App bleibt erhalten: $target. Für ein Update den DMG-Installer verwenden."
            done
        }
        check_target
        mkdir -p "$base" ;;
    *) stop 'Für Linux wird x86_64 benötigt, für macOS Apple Silicon.' ;;
esac

cd -P -- "$(dirname "$0")"
work=$(mktemp -d "$base/.spokello.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
trap 'exit 130' HUP INT TERM
if [[ ${1-} == --github ]]; then
    command -v gh >/dev/null || stop 'GitHub CLI (gh) fehlt. Alternativ das vollständige ZIP verwenden.'
    gh release download "v$version" -R github.com/richard-skn/spokello -p "$file" -O "$work/$file" ||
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
    printf '%s\n' 'Start über das App-Menü oder /usr/bin/spokello.'
else
    ditto -x -k "$file" .
    codesign --verify --deep --strict Spokello.app
    check_target
    mv -n Spokello.app "$base/"
    [[ ! -e Spokello.app ]] || stop 'Ziel ist belegt.'
    printf 'Installiert · %s/Spokello.app\n' "$base"
fi
