#!/bin/bash
set -euo pipefail
umask 077
unset CDPATH

stop() { printf 'Spokello: %s\n' "$1" >&2; exit 1; }
verify() {
    local sum
    sum=$(/usr/bin/shasum -a 256 < "$1")
    [[ ${sum%% *} == "$2" ]] || stop "SHA-256 stimmt nicht für ${1##*/}."
}

cd -P -- "$(dirname "$0")/.."
[[ $(uname -sm) == 'Darwin arm64' ]] || stop 'Erfordert macOS auf Apple Silicon.'
[[ -d .git && ! -L .git && ! -L .git/config && ! -e .git/commondir && -z ${GIT_COMMON_DIR:-} &&
   -z ${GIT_CONFIG:-} && $(git rev-parse --absolute-git-dir) == "$PWD/.git" &&
   $(git rev-parse --show-toplevel) == "$PWD" ]] || stop 'Nur im Hauptverzeichnis eines regulären Klons installieren.'
[[ -f scripts/git_guard.py && ! -L scripts/git_guard.py ]] || stop 'scripts/git_guard.py fehlt oder ist verlinkt.'

dest="$PWD/.git/whisperless-checks"
hooks=(pre-commit pre-merge-commit commit-msg pre-push)
if configured=$(git config --get-all core.hooksPath); then
    [[ $configured == "$dest" && $(git config --local --get-all core.hooksPath) == "$dest" ]] ||
        stop 'Es ist bereits ein anderer Hook-Pfad konfiguriert.'
else
    [[ $? == 1 ]] || stop 'Git-Konfiguration nicht lesbar.'
fi
if git config --name-only --get-regexp '^hook\.' >/dev/null; then
    stop 'Es gibt bereits konfigurierte Git-Hooks.'
else
    [[ $? == 1 ]] || stop 'Git-Hooks nicht prüfbar.'
fi

shopt -s nullglob dotglob
[[ ! -L .git/hooks && ! -L $dest ]] || stop 'Verlinktes Hook-Verzeichnis nicht zulässig.'
for dir in .git/hooks "$dest"; do
    [[ ! -e $dir || ( -d $dir && -r $dir && -x $dir ) ]] || stop 'Hook-Verzeichnis nicht prüfbar.'
done
for file in .git/hooks/*; do
    [[ $file == *.sample ]] || stop 'Vorhandene Hooks in .git/hooks zuerst prüfen.'
done
links=0
for file in "$dest"/*; do
    case ${file##*/} in
        pre-commit|pre-merge-commit|commit-msg|pre-push)
            [[ -L $file && $(readlink "$file") == git_guard.py ]] || stop 'Fremder Hook im Zielverzeichnis.'
            links=$((links + 1)) ;;
        gitleaks|LICENSE|git_guard.py) [[ -f $file && ! -L $file ]] || stop 'Unerwartete Datei im Zielverzeichnis.' ;;
        setup.*) [[ -d $file && ! -L $file ]] || stop 'Unbekannter Setup-Eintrag.' ;;
        *) stop 'Unbekannter Eintrag im Zielverzeichnis.' ;;
    esac
done
if [[ -e $dest/git_guard.py ]] && ! cmp -s scripts/git_guard.py "$dest/git_guard.py"; then
    [[ $configured == "$dest" && $links == 4 ]] && grep -Eq '^"""Local (Whisperless|Spokello) Git hooks\.' "$dest/git_guard.py" ||
        stop 'Die bisherige Guard-Kopie ist nicht eindeutig zugeordnet.'
fi

[[ -d $dest ]] || mkdir -m 700 "$dest"
tmp=$(mktemp -d "$dest/setup.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
binary_sha=ba52fb1bfabbcde42f032afad3d6e0b19dff8ed105229a16e7caa338bbc0e84f
if [[ ! -e $dest/gitleaks && ! -e $dest/LICENSE ]]; then
    /usr/bin/curl -q --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
        --max-time 120 -o "$tmp/release.tar.gz" \
        https://github.com/gitleaks/gitleaks/releases/download/v8.30.1/gitleaks_8.30.1_darwin_arm64.tar.gz
    verify "$tmp/release.tar.gz" b40ab0ae55c505963e365f271a8d3846efbc170aa17f2607f13df610a9aeb6a5
    /usr/bin/tar -xzf "$tmp/release.tar.gz" -C "$tmp" gitleaks LICENSE
    verify "$tmp/gitleaks" "$binary_sha"
    install -m 700 "$tmp/gitleaks" "$dest/gitleaks"
    install -m 600 "$tmp/LICENSE" "$dest/LICENSE"
fi
[[ -x $dest/gitleaks && -s $dest/LICENSE ]] || stop 'Gitleaks oder dessen Lizenz fehlt.'
verify "$dest/gitleaks" "$binary_sha"

# Auch beim Aktualisieren bleibt die aktive Kopie bis zum erfolgreichen Audit erhalten.
install -m 700 scripts/git_guard.py "$tmp/git_guard.py"
cmp -s scripts/git_guard.py "$tmp/git_guard.py" || stop 'Kopie weicht vom Original ab.'
[[ -e $tmp/gitleaks ]] || ln "$dest/gitleaks" "$tmp/gitleaks"
/usr/bin/python3 -I "$tmp/git_guard.py" audit
mv "$tmp/git_guard.py" "$dest/git_guard.py"
for hook in "${hooks[@]}"; do
    [[ -L $dest/$hook ]] || ln -s git_guard.py "$dest/$hook"
done
[[ $configured == "$dest" ]] || git config --local core.hooksPath "$dest"
printf 'Spokello Git-Hooks lokal aktiviert.\n'
