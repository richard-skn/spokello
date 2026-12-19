#!/usr/bin/python3 -I
"""Local Whisperless Git hooks. Never print contents, paths or scanner output."""
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
SCANNER = HERE / "gitleaks"
BINARY_SHA256 = "ba52fb1bfabbcde42f032afad3d6e0b19dff8ed105229a16e7caa338bbc0e84f"
LIMIT = 8 * 1024 * 1024
PRIVATE = re.compile(
    rb"(?i)(?<![\w-])(?:sk-(?:proj-|svcacct-|admin-)?|gsk_|sk_|sutkn_|xai-|github_pat_|gh[porsu]_|"
    rb"gl(?:pat|oas|dt|rt|rtr|cbt|jsrt|ptt|ft|imt|agent|wt|soat|ffct)-)[a-z0-9_-]{20,}"
    rb"|-glpat-[a-z0-9_-]{20,}"
    rb"|-----BEGIN (?:[A-Z0-9 ]+ )?PRIVATE KEY-----"
    rb"|/(?:Users|home)/[^/\s]+/"
    rb"|[\w.+-]+@(?!(?:[\w.-]+\.)?noreply\.github\.com\b|example\.(?:com|org|net)\b|[\w.-]+\.invalid\b)[\w.-]+\.[a-z]{2,}\b"
)
BLOCKED = re.compile(
    rb"(?i)(?:^|/)(?:\.env(?:\..*)?|\.envrc|\.netrc|\.npmrc|\.DS_Store|"
    rb"id_(?:ed25519|rsa|dsa|ecdsa)|(?:auth|credentials?|secrets?|tokens?)\.(?:json|plist|toml|ya?ml|ini))$"
    rb"|^(?:secrets|recordings|dictations|transcripts|notes|dictionaries|chats|exports|diagnostics|local-data)/"
    rb"|(?:^|/)(?:tests?|__tests__|fixtures)/|(?:^|/)(?:tests?\.(?:rs|py|sh)|[^/]+[_.]tests?\.[^/]+)$"
    rb"|^scripts/test[^/]*\.(?:py|sh)$|^docs/(?:ABNAHME|PREVIEW-CHECKS)\.md$"
    rb"|(?:^|/)(?:target|node_modules|\.build|DerivedData|xcuserdata|[^/]+\.(?:app|xcarchive|dSYM))/"
    rb"|(?:^|/)dist/|\.(?:apk|aab|jks|keystore|pass|p8|p12|pfx|pem|key|keychain(?:-db)?|provisionprofile|"
    rb"mobileprovision|sqlite[^/]*|db(?:-(?:shm|wal|journal))?|log|har|pcm|wav|aiff?|caf|"
    rb"flac|m4a|mp3|ogg|opus|webm|mp4|mov|dmg|pkg|xcuserstate|zip|tar|gz|7z|"
    rb"ndjson|jsonl|csv|tsv|srt|vtt|rtf)$"
    rb"|(?:^|/)(?!(?:LICENSE|NOTICE|COPYING)\.txt$)[^/]+\.txt$"
)


def stop(reason):
    sys.exit("Whisperless · Git gestoppt. " + reason)


def git(*args, data=None):
    return subprocess.check_output(
        ["git", "--no-replace-objects", *args], input=data, stderr=subprocess.DEVNULL
    )


def scan(data):
    if PRIVATE.search(data):
        stop("Möglicher Schlüssel, persönliche E-Mail oder lokaler Benutzerpfad.")
    result = subprocess.run(
        [SCANNER, "stdin", "--redact=100", "--exit-code=23", "--ignore-gitleaks-allow",
         "--no-banner", "--no-color"],
        cwd=HERE, env={"PATH": "/usr/bin:/bin"}, input=data,
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=60
    )
    if result.returncode == 23:
        stop("Gitleaks meldet mögliche Zugangsdaten. Inhalt lokal prüfen.")
    if result.returncode:
        stop("Der Schlüsselscan ist fehlgeschlagen.")


def check_objects(revisions):
    # Read Git objects, not working files. A deleted intermediate version still counts.
    blobs = set()
    trees = set()
    pending = bytearray()
    for revision in revisions:
        if git("cat-file", "-t", revision).strip() == b"commit":
            pending.extend(git("cat-file", "commit", revision) + b"\n")
        tree = git("rev-parse", revision + "^{tree}").strip()
        if tree in trees:
            continue
        trees.add(tree)
        for entry in git("ls-tree", "-r", "-z", "-l", tree).split(b"\0"):
            if not entry:
                continue
            metadata, path = entry.split(b"\t", 1)
            mode, kind, oid, size = metadata.split()
            if BLOCKED.search(path) or any(c < 32 for c in path):
                stop("Geschützter oder mehrdeutiger Dateipfad im Git-Stand.")
            pending.extend(path + b"\n")
            if kind != b"blob" or mode not in (b"100644", b"100755") or int(size) > LIMIT:
                stop("Dateityp oder Größe erfordert eine gesonderte Prüfung.")
            if oid in blobs:
                continue
            blobs.add(oid)
            content = git("cat-file", "blob", oid)
            if b"\0" in content:
                stop("Binärdaten vor der Aufnahme ins Repository separat prüfen.")
            content.decode("utf-8")
            pending.extend(content + b"\n")
            if len(pending) >= LIMIT:
                scan(pending)
                pending.clear()
    if pending:
        scan(pending)


def private_origin():
    expected = git("config", "--local", "--default", "", "--get", "whisperless.privateOrigin").strip().decode()
    if not expected:
        stop("Für diesen Klon ist kein privates Push-Ziel festgelegt.")
    match = re.fullmatch(r"https://github\.com/([\w.-]+/[\w.-]+)\.git", expected)
    if not match or sys.argv[1:] != ["origin", expected]:
        stop("Das Push-Ziel entspricht nicht dem eingerichteten privaten Repository.")
    gh = shutil.which("gh", path="/opt/homebrew/bin:/usr/local/bin:/usr/bin")
    if not gh:
        stop("GitHub-CLI zur Sichtbarkeitsprüfung nicht gefunden.")
    state = subprocess.check_output(
        [gh, "api", "--hostname", "github.com", "repos/" + match[1],
         "--jq", '.full_name + " " + .visibility'],
        stderr=subprocess.DEVNULL, timeout=25
    ).decode().strip()
    if state != match[1] + " private":
        stop("Das Ziel konnte nicht als privat bestätigt werden.")


def outgoing():
    seen = set()
    for line in sys.stdin.buffer:
        local_ref, local, remote_ref, remote = line.split()
        if not local.strip(b"0"):  # Ref deletion carries no content.
            continue
        scan(local_ref + b"\n" + remote_ref)
        while git("cat-file", "-t", local).strip() == b"tag":
            tag = git("cat-file", "tag", local)
            scan(tag)
            local = tag.splitlines()[0].split()[1]
        if git("cat-file", "-t", local).strip() != b"commit":
            stop("Nur Commits und zugehörige Versionsmarken werden geprüft.")
        revisions = [local]
        if remote.strip(b"0"):
            revisions.append(b"^" + remote)
        for commit in git("rev-list", *revisions).splitlines():
            if commit not in seen:
                seen.add(commit)
                yield commit.decode()


def main():
    if hashlib.sha256(SCANNER.read_bytes()).hexdigest() != BINARY_SHA256:
        stop("Die Prüfsumme von Gitleaks stimmt nicht.")
    hook = Path(sys.argv[0]).name
    if hook in ("pre-commit", "pre-merge-commit"):
        scan(git("var", "GIT_AUTHOR_IDENT") + git("var", "GIT_COMMITTER_IDENT"))
        check_objects([git("write-tree").strip().decode()])
    elif hook == "commit-msg":
        scan(Path(sys.argv[1]).read_bytes())
    elif hook == "pre-push":
        check_objects(outgoing())
        private_origin()
    elif sys.argv[1:] == ["audit"]:
        check_objects(c.decode() for c in git("rev-list", "--all").splitlines())
    else:
        stop("Unbekannter Prüfmodus.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, IndexError, subprocess.SubprocessError):
        stop("Prüfung unvollständig. Git-Stand, GitHub-Zugriff und lokale Installation prüfen.")
