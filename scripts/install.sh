#!/bin/bash
# Install the desktop by default. The earlier user-local CLI remains an explicit option.
set -euo pipefail
unset CDPATH
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
stop() { printf 'Spokello: %s\n' "$1" >&2; exit 1; }
usage() {
    printf '%s\n' 'Aufruf: ./scripts/install.sh [--update] [--system] [--from-dmg DATEI]' \
        'macOS: ~/Applications/Spokello.app, mit --system in /Applications.' \
        'Ohne --from-dmg wird das lokale Projekt gebaut. Ein Abbild benötigt DATEI.sha256.' \
        'Arch Linux x86_64: ./scripts/install.sh baut die GTK-App. Pacman fragt vor der Installation.' \
        'Nur die Kommandozeile unter ~/.local/bin/spokello: --cli oder --prebuilt [--update].' \
        'Das Skript als normaler Benutzer starten.'
}
bad_option() { usage >&2; exit 64; }

system=0
update=0
prebuilt=0
cli=0
image=''
while (( $# )); do
    case $1 in
        --help|-h) usage; exit 0 ;;
        --system) [[ $system == 0 ]] || bad_option; system=1 ;;
        --update) [[ $update == 0 ]] || bad_option; update=1 ;;
        --cli) [[ $cli == 0 && $prebuilt == 0 ]] || bad_option; cli=1 ;;
        --prebuilt) [[ $prebuilt == 0 && $cli == 0 ]] || bad_option; prebuilt=1 ;;
        --from-dmg)
            [[ $# -gt 1 && -z $image && -n $2 && $2 != -* ]] || bad_option
            image=$2
            [[ $image == /* ]] || image="$PWD/$image"
            shift ;;
        *) bad_option ;;
    esac
    shift
done
[[ $EUID != 0 && $HOME == /* && $HOME != / ]] || stop 'Bitte ohne sudo im eigenen Benutzerkonto ausführen.'
cd -P -- "$(dirname "$0")/.."

check_tree() {
    local invalid
    [[ ! -L $1 && -d $1 ]] && invalid=$(find "$1" ! -type f ! -type d -print -quit) && [[ -z $invalid ]] ||
        stop 'Ein App-Ordner fehlt oder enthält Links oder Sonderdateien.'
}
check_bundle() {
    local bundle=$1 plist="$1/Contents/Info.plist" build="$1/Contents/Resources/Build.txt"
    check_tree "$bundle"
    [[ -f $plist && -f $build && -f $bundle/Contents/MacOS/Spokello && -x $bundle/Contents/MacOS/Spokello &&
       $(plutil -extract CFBundleIdentifier raw "$plist") == app.whisperless.macos &&
       $(plutil -extract CFBundleExecutable raw "$plist") == Spokello &&
       $(head -1 "$build") == "Spokello $(plutil -extract WhisperlessVersion raw "$plist") (release)" ]] ||
        stop 'Unbekannte oder unvollständige Spokello-App. Die Installation wurde nicht ersetzt.'
    codesign --verify --deep --strict "$bundle" || stop 'Die App-Signatur ist ungültig.'
    [[ $(lipo -archs "$bundle/Contents/MacOS/Spokello") == arm64 ]] || stop 'Die App ist nicht für Apple Silicon gebaut.'
}
select_image_app() {
    local installer="$mountdir/Spokello installieren.app" plist
    local entries=("$mountdir"/*)
    if [[ ${#entries[@]} == 1 && ${entries[0]} == "$installer" ]]; then
        # Validate every parent of the nested app before reading from it.
        check_tree "$installer"
        plist="$installer/Contents/Info.plist"
        [[ -f $plist && -f $installer/Contents/MacOS/SpokelloInstaller && -x $installer/Contents/MacOS/SpokelloInstaller &&
           $(plutil -extract CFBundleIdentifier raw "$plist") == app.whisperless.installer &&
           $(plutil -extract CFBundleExecutable raw "$plist") == SpokelloInstaller &&
           $name == "Spokello-$(plutil -extract WhisperlessVersion raw "$plist").dmg" ]] ||
            stop 'Falscher oder unvollständiger Spokello-Installer.'
        codesign --verify --deep --strict "$installer" || stop 'Die Installer-Signatur ist ungültig.'
        source_app="$installer/Contents/Helpers/Spokello.app"
    elif [[ ${#entries[@]} == 2 && -L $mountdir/Applications &&
            $(readlink "$mountdir/Applications") == /Applications && -d $mountdir/Spokello.app ]]; then
        source_app="$mountdir/Spokello.app"
    else
        stop 'Unbekannter oder mehrdeutiger Aufbau des Installationsabbilds.'
    fi
}
os=$(uname -sm)
case $os in
    'Darwin arm64')
        [[ $prebuilt == 0 && $cli == 0 ]] || bad_option
        if [[ $system == 1 ]]; then
            dir=/Applications
            other="$HOME/Applications/Spokello.app"
        else
            dir="$HOME/Applications"
            other=/Applications/Spokello.app
        fi
        target="$dir/Spokello.app"
        if [[ -n $image ]]; then
            name=${image##*/}
            [[ -f $image && ! -L $image && $name =~ ^Spokello-[0-9A-Za-z.+-]+\.dmg$ ]] ||
                stop 'Die lokale Spokello-DMG-Datei fehlt oder ist ungültig.'
            [[ -s $image.sha256 && -f $image.sha256 && ! -L $image.sha256 ]] &&
                (cd "${image%/*}" && shasum -a 256 "$name" | cmp -s - "$image.sha256") ||
                stop 'Die SHA-256-Prüfsumme fehlt oder stimmt nicht überein.'
        fi ;;
    'Linux x86_64')
        [[ $system == 0 && -z $image ]] || bad_option
        [[ -f /etc/arch-release ]] || stop 'Für den Desktop mit Pacman wird Arch Linux benötigt.'
        if [[ $prebuilt == 0 && $cli == 0 ]]; then
            [[ -f scripts/package-desktop-arch.py && -f linux/Cargo.toml ]] ||
                stop 'Dieses Archiv enthält nur die CLI. Für die GTK-App bitte das Pacman-Paket verwenden.'
            [[ ! -L target ]] || stop 'Symbolischer Link im Buildziel.'
            [[ -x /usr/bin/pacman && -x /usr/bin/sudo ]] || stop 'Für die Installation werden Pacman und sudo benötigt.'
            tools=(rust gcc pkgconf binutils python zstd openssl gtk4 gtk4-layer-shell)
            # A provider like rustup can satisfy "rust" and conflict with that package.
            if missing=$(/usr/bin/pacman -T "${tools[@]}"); then
                [[ -z $missing ]] || stop 'Unerwartete Antwort von Pacman.'
            else
                [[ $? == 127 && -n $missing ]] || stop 'Pacman konnte die Abhängigkeiten nicht prüfen.'
                packages=()
                while IFS= read -r name; do
                    [[ $name =~ ^[a-z0-9-]+$ && " ${tools[*]} " == *" $name "* ]] ||
                        stop 'Unbekannte Abhängigkeit gemeldet.'
                    packages+=("$name")
                done <<< "$missing"
                /usr/bin/sudo /usr/bin/pacman -S --needed "${packages[@]}"
            fi
            if [[ -x /usr/bin/rustup ]]; then
                # Resolve rust-toolchain.toml as the current user before the locked build.
                RUSTUP_AUTO_INSTALL=1 /usr/bin/cargo --version >/dev/null ||
                    stop 'Rustup konnte die Rust-Version für Spokello nicht bereitstellen.'
            fi
            mkdir -p target
            desktop_work=$(mktemp -d "$PWD/target/.arch-install.XXXXXXXX")
            trap 'rm -rf -- "$desktop_work"' EXIT
            /usr/bin/python3 -I scripts/package-desktop-arch.py --out "$desktop_work"
            packages=("$desktop_work"/spokello-*-x86_64.pkg.tar.zst)
            [[ ${#packages[@]} == 1 && -f ${packages[0]} && ! -L ${packages[0]} ]] || stop 'Kein eindeutiges GTK-Paket.'
            /usr/bin/sudo /usr/bin/pacman -U "${packages[0]}"
            printf '%s\n' 'Installiert. Öffne Spokello im App-Menü.'
            exit 0
        fi
        [[ ! -L $HOME/.local ]] || stop '~/.local ist ein symbolischer Link.'
        if [[ $prebuilt == 1 ]]; then
            [[ ! -L bin && -f bin/whisperless && ! -L bin/whisperless &&
               -f bin/whisperless.sha256 && ! -L bin/whisperless.sha256 ]] ||
                stop 'Im Arch-Paket fehlen die Programmdatei oder ihre Prüfsumme.'
        else
            [[ ! -L target && ! -L target/release ]] || stop 'Symbolischer Link im Buildziel.'
        fi
        dir="$HOME/.local/bin"
        target="$dir/whisperless"
        stamp="$dir/.whisperless.sha256" ;;
    *) stop 'Unterstützt werden Apple Silicon ab macOS 14 und Arch Linux auf x86_64.' ;;
esac

check_arch_sum() {
    local actual expected
    # Only hash our known filename. Never follow a path supplied inside a checksum file.
    # sha256sum emits 64 digits, two spaces, "whisperless" and one newline.
    [[ -f $2 && ! -L $2 && $(wc -c < "$2") -eq 78 ]] || return 1
    actual=$(cd "$1" && sha256sum whisperless) || return 1
    IFS= read -r expected < "$2" || return 1
    [[ $actual == "$expected" && -n $actual ]]
}

check_target() {
    [[ ! -L $dir && ! -L $target ]] || stop 'Ein symbolischer Link am Installationsziel wird nicht ersetzt.'
    if [[ $os == 'Darwin arm64' ]]; then
        for legacy in /Applications/Whisperless.app "$HOME/Applications/Whisperless.app"; do
            [[ ! -e $legacy && ! -L $legacy ]] ||
                stop 'Ältere Version gefunden. Verwende für den Wechsel den grafischen Spokello-Installer.'
        done
        if [[ -e $target ]]; then
            [[ $update == 1 ]] || stop 'Die App existiert bereits. Für ein Update --update verwenden.'
            check_bundle "$target"
        elif [[ -e $other || -L $other ]]; then
            stop "Eine weitere Kopie liegt unter $other. Wähle deren Ziel mit --update, bei /Applications zusätzlich --system."
        fi
        if pgrep -x Spokello >/dev/null || pgrep -x Whisperless >/dev/null; then stop 'Bitte Spokello vor dem Installieren mit ⌘Q beenden.'; fi
    else
        [[ ! -L $stamp ]] || stop 'Die lokale Prüfsumme ist ein Link.'
        if [[ -e $target || -e $stamp ]]; then
            [[ $update == 1 ]] || stop 'Das Ziel existiert bereits. Für ein Update --update verwenden.'
            [[ -f $target && -O $target && -O $stamp ]] && check_arch_sum "$dir" "$stamp" ||
                stop 'Die Installation ist unbekannt oder verändert. Das Ziel bleibt erhalten.'
        fi
    fi
}

check_target
mkdir -p "$dir"
[[ -d $dir && ! -L $dir && -w $dir ]] || stop "Keine Schreibrechte für $dir."
work=$(mktemp -d "$dir/.spokello-install.XXXXXXXX")
mountdir="$work/image"
mounted=0
complete=0
cleanup() {
    if [[ $mounted == 1 ]]; then
        hdiutil detach -quiet "$mountdir" || return 1
    fi
    if [[ $complete == 0 ]]; then
        if [[ -e $work/previous ]]; then
            if [[ -e $target || -L $target ]]; then
                printf 'Die alte Installation wurde aufbewahrt: %s\n' "$work/previous" >&2
                return 1
            fi
            mv "$work/previous" "$target" || return 1
        fi
        if [[ -f $work/old-checksum ]]; then
            [[ ! -e $stamp && ! -L $stamp ]] || return 1
            mv "$work/old-checksum" "$stamp" || return 1
        fi
    fi
    [[ $work == "$dir"/.spokello-install.???????? && -d $work && ! -L $work ]] || return 1
    # Never descend into an image left mounted by an interrupted attach.
    [[ ! -d $mountdir ]] || rmdir "$mountdir" || return 1
    rm -rf -- "$work"
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

if [[ $os == 'Darwin arm64' ]]; then
    if [[ -z $image ]]; then
        ./scripts/build.sh release
        source_app="$PWD/dist/release/Spokello.app"
    else
        hdiutil verify -quiet "$image"
        mkdir "$mountdir"
        if diskutil image attach --help >/dev/null 2>&1; then
            diskutil image attach --readOnly --nobrowse --mountPoint "$mountdir" "$image" >/dev/null
        else
            hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$mountdir" "$image"
        fi
        mounted=1
        select_image_app
    fi
    check_bundle "$source_app"
    if [[ -n $image ]]; then
        [[ $name == "Spokello-$(plutil -extract WhisperlessVersion raw "$source_app/Contents/Info.plist").dmg" ]] ||
            stop 'Die App-Version passt nicht zum Abbild.'
    fi
    staged="$work/Spokello.app"
    ditto "$source_app" "$staged"
    check_bundle "$staged"
    diff -qr "$source_app/Contents" "$staged/Contents" >/dev/null || stop 'Die kopierte App weicht vom Original ab.'
    if [[ $mounted == 1 ]]; then
        hdiutil detach -quiet "$mountdir"
        mounted=0
    fi
else
    staged="$work/whisperless"
    if [[ $prebuilt == 1 ]]; then
        ./scripts/check-arch.sh --prebuilt
        install -m 700 bin/whisperless "$staged"
        check_arch_sum "$work" "$PWD/bin/whisperless.sha256" || stop 'Die SHA-256-Prüfsumme im Arch-Paket stimmt nicht.'
        # ELF64, little endian, PIE, x86-64. Do not execute a prebuilt file during installation.
        header=$(LC_ALL=C od -An -tx1 -N20 "$staged" | tr -d '[:space:]')
        [[ ${header:0:14} == 7f454c46020101 && ${header:32} == 03003e00 ]] ||
            stop 'Die Datei ist kein passendes x86_64-Linux-Programm.'
    else
        ./scripts/check-arch.sh --build
        /usr/bin/cargo build --release --locked --target-dir "$PWD/target" -p spokello-arch --bin spokello
        install -m 700 "$PWD/target/release/spokello" "$staged"
        "$staged" --version
    fi
    (cd "$work" && sha256sum whisperless) > "$work/checksum"
fi

# Re-check after the potentially lengthy build. Keep the old copy until the final move succeeds.
if [[ $os == 'Linux x86_64' ]]; then
    [[ -x $staged ]] && check_arch_sum "$work" "$work/checksum" || stop 'Unvollständiges Installationspaket.'
fi
check_target
if [[ $os == 'Darwin arm64' && -e $target ]]; then
    source scripts/mac-signing.sh
    mac_check_replacement "$target" "$staged"
fi
if [[ -e $target ]]; then mv "$target" "$work/previous"; fi
if [[ $os == 'Linux x86_64' ]]; then
    if [[ -e $stamp ]]; then mv "$stamp" "$work/old-checksum"; fi
fi
mv "$staged" "$target"
if [[ $os == 'Linux x86_64' ]] && ! mv "$work/checksum" "$stamp"; then
    mv "$target" "$staged"
    stop 'Die Installationsprüfung konnte nicht gespeichert werden.'
fi
complete=1
if [[ $os == 'Linux x86_64' ]]; then
    # Keep the verified file and its existing ownership receipt in place.
    # Never overwrite another program or follow a destination directory.
    if [[ -L $dir/spokello && $(readlink "$dir/spokello") == whisperless ]] ||
        ln -sT -- whisperless "$dir/spokello" 2>/dev/null; then
        printf 'Installiert · %s/spokello\n' "$dir"
        exit 0
    fi
    printf 'Spokello: Der Kurzname ist nicht verfügbar. Verwende den bisherigen Programmpfad.\n' >&2
fi
printf 'Installiert · %s\n' "$target"
