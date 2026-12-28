# Shared by the macOS build and packaging scripts. The private key stays in Keychain.
mac_identity=-

mac_signing_init() {
    local directory="$HOME/Library/Application Support/Spokello Build"
    local certificate="$directory/DeveloperID.cer"
    mac_identity=-
    [[ $1 != debug ]] || return 0
    [[ -e $directory || -L $directory ]] || return 0
    [[ -d $directory && -O $directory && ! -L $directory &&
       -s $certificate && -f $certificate && -O $certificate && ! -L $certificate ]] ||
        stop 'Die lokale Developer-ID-Konfiguration ist unvollständig. Bitte Spokello Build/DeveloperID.cer prüfen.'
    # codesign selects an exact Keychain identity by its DER certificate fingerprint.
    mac_identity=$(/usr/bin/shasum -a 1 < "$certificate" | /usr/bin/awk '{ print toupper($1) }')
    [[ $mac_identity =~ ^[0-9A-F]{40}$ ]] || stop 'Ungültiges Developer-ID-Zertifikat.'
    if [[ $1 == release ]]; then
        /usr/bin/security find-identity -v -p codesigning |
            /usr/bin/awk -v id="$mac_identity" '$2 == id && /"Developer ID Application: / { found=1 } END { exit !found }' ||
            stop 'Die konfigurierte Developer ID Application fehlt, ist abgelaufen oder hat keinen verfügbaren privaten Schlüssel.'
    fi
}

mac_sign() {
    local path=$1 identifier=$2
    if [[ $mac_identity == - ]]; then
        [[ $path == *.dmg ]] || /usr/bin/codesign --force --sign - --timestamp=none "$path"
        return
    fi
    local args=(--force --sign "$mac_identity" --timestamp)
    [[ $path == *.dmg ]] || args+=(--options runtime)
    [[ $path == *.app ]] || args+=(--identifier "$identifier")
    if [[ $identifier == app.whisperless.macos ]]; then
        args+=(--entitlements macOS/Resources/Spokello.entitlements)
    fi
    /usr/bin/codesign "${args[@]}" "$path" ||
        stop 'Signatur fehlgeschlagen. Bitte Schlüsselbund und Verbindung zum Apple-Zeitstempeldienst prüfen.'
}

mac_verify_signature() {
    local path=$1 identifier=$2 details requirement
    if [[ $mac_identity == - ]]; then
        [[ $path == *.dmg ]] || /usr/bin/codesign --verify --strict --deep "$path"
        return
    fi
    # Verify the selected leaf here only. The app keeps Apple's team-based update requirement.
    requirement="identifier \"$identifier\" and anchor apple generic and certificate leaf = H\"$mac_identity\""
    requirement+=" and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
    /usr/bin/codesign --verify --strict --deep -R="$requirement" "$path" ||
        stop "Developer-ID-Signatur oder Kennung stimmt nicht für $identifier."
    details=$(/usr/bin/codesign -dvv "$path" 2>&1)
    [[ $details == *'Timestamp='* && ( $path == *.dmg || $details == *'(runtime)'* ) ]] ||
        stop "Sicherer Zeitstempel oder Hardened Runtime fehlt für $identifier."
}

mac_verify_app() {
    local helper
    mac_verify_signature "$1" app.whisperless.macos
    if [[ $mac_identity != - ]]; then
        for helper in whisper-cli spokello-mcp; do
            mac_verify_signature "$1/Contents/Helpers/$helper" "app.whisperless.macos.$helper"
        done
    fi
}

# The first Developer ID build replaces an ad-hoc app. Later updates must keep
# the previous signing identity, even if the local build configuration was lost.
mac_check_replacement() {
    local old=$1 new=$2 metadata requirement
    metadata=$(/usr/bin/codesign -dvv -r- "$old" 2>&1) || stop 'Bisherige Signatur nicht lesbar.'
    [[ $metadata != *'Signature=adhoc'* ]] || return 0
    requirement=$(printf '%s\n' "$metadata" | /usr/bin/sed -n 's/^designated => //p')
    [[ -n $requirement ]] && /usr/bin/codesign --verify --strict -R="$requirement" "$new" ||
        stop 'Das Update hat eine andere Signieridentität. Die bisherige App bleibt erhalten.'
}
