#!/bin/bash
# Self-contained installer for the prebuilt binaries, independent of the source build.
set -euo pipefail
unset CDPATH
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin
stop() { printf 'Spokello: %s\n' "$1" >&2; exit 1; }

[[ $# == 0 || ( $# == 1 && $1 == --github ) ]] || stop 'Aufruf: bash install.sh [--github]'
[[ $EUID != 0 && $HOME == /* && $HOME != / ]] || stop 'Bitte ohne sudo im eigenen Benutzerkonto ausführen.'
version=0.1.1
system=$(uname -sm)
case "$system" in
    'Linux x86_64')
        [[ -r /etc/os-release ]] || stop 'Linux-Distribution unbekannt.'
        # Read only these fields. Never evaluate the file as a shell script.
        id=$(sed -n 's/^ID=//p' /etc/os-release | tr -d "\"'")
        release=$(sed -n 's/^VERSION_ID=//p' /etc/os-release | tr -d "\"'")
        case "$id:$release" in
            arch:*|omarchy:*)
                file="spokello-${version/-/}-1-x86_64.pkg.tar.zst"
                sha=5e31a363272f6e41cb180bba0c61823a9d7c836cbda23f8f23e4ac0df1fdbf6a
                manager=(pacman -U --needed) ;;
            debian:13)
                file="spokello_${version}-1_amd64.deb"
                sha=0c7638a98600a70fe1dad598a0e7deb904c71cc07363988abba888bd8f7e3cf2
                manager=(apt install) ;;
            fedora:44)
                file="spokello-$version-1.x86_64.rpm"
                sha=1ccd88ca607251c0182659c963cd7b0600ee0de68b86174aa5dc1f2dc96b4763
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
        sha=f0a431243ed4e60097215c1404b7119d80299c9ef5f49b4637585b73a705f8df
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
work=$(mktemp -d "$base/.whisperless.XXXXXXXX")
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
    printf '%s\n' 'Start über das App-Menü oder /usr/bin/whisperless-gtk.'
else
    ditto -x -k "$file" .
    codesign --verify --deep --strict Spokello.app
    check_target
    mv -n Spokello.app "$base/"
    [[ ! -e Spokello.app ]] || stop 'Ziel ist belegt.'
    printf 'Installiert · %s/Spokello.app\n' "$base"
fi
