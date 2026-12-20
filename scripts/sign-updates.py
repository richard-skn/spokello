#!/usr/bin/python3 -I
"""Sign a reviewed macOS, desktop or six-platform release. Never upload a release."""
import argparse
import base64
import hashlib
import io
import json
import os
from pathlib import Path
import plistlib
import re
import runpy
import stat
import subprocess
import tarfile
import tempfile
import time
import zipfile

ROOT = Path(__file__).resolve().parent.parent
PUBLIC = ROOT / "updates/publisher.b64"
MANIFEST = "Spokello-Update-v1.json"
SIGNATURE = "Spokello-Update-v1.sig"
MAX_AGE = 90 * 86400


def release():
    metadata = plistlib.loads((ROOT / "macOS/Resources/Info.plist").read_bytes())
    build = int(metadata["CFBundleVersion"])
    versions = set()
    for folder in ("crates/core", "crates/arch-cli", "linux"):
        manifest = (ROOT / folder / "Cargo.toml").read_text(encoding="utf-8")
        versions.add(re.search(r'^version = "([0-9a-z.-]+)"$', manifest, re.M)[1])
    if len(versions) != 1 or not 1 <= build <= 2147483647:
        raise ValueError("Paketversionen oder Buildnummer prüfen.")
    version = versions.pop()
    num = r"(?:0|[1-9][0-9]{0,7})"
    if not re.fullmatch(rf"{num}\.{num}\.{num}(?:-(?:alpha|beta|rc)\.{num})?", version):
        raise ValueError("Ungültige Paketversion.")
    return version, build


def names(version):
    return {
        "macos-arm64": f"Spokello-{version}-macos-arm64.zip",
        "arch-x86_64": f"spokello-{version.replace('-', '')}-1-x86_64.pkg.tar.zst",
        "debian-x86_64": f"spokello_{version}-1_amd64.deb",
        "fedora-x86_64": f"spokello-{version}-1.x86_64.rpm",
        "windows-x86_64": f"Spokello-{version}-windows-x86_64.exe",
        "android": f"Spokello-{version}.apk",
    }


def package(path, version, build):
    limit = (32 if path.suffix == ".apk" else 512) * 1024 * 1024
    signatures = {".apk": b"PK\x03\x04", ".zip": b"PK\x03\x04", ".zst": b"\x28\xb5\x2f\xfd",
                  ".exe": b"MZ", ".deb": b"!<arch>\n", ".rpm": b"\xed\xab\xee\xdb"}
    with open(path, "rb", opener=lambda p, f: os.open(p, f | os.O_NOFOLLOW | os.O_NONBLOCK)) as file:
        info = os.fstat(file.fileno())
        magic = signatures[path.suffix]
        if (not stat.S_ISREG(info.st_mode) or info.st_nlink != 1 or not 0 < info.st_size <= limit
                or file.read(len(magic)) != magic):
            raise ValueError(f"Kein gültiges Auslieferungspaket: {path.name}")
        if path.suffix in (".apk", ".zip"):
            with zipfile.ZipFile(file) as archive:
                files = set(archive.namelist())
                if (len(files) != len(archive.infolist()) or any(
                        "\\" in f or ".." in Path(f).parts or Path(f).is_absolute()
                        or stat.S_ISLNK(archive.getinfo(f).external_attr >> 16) for f in files)):
                    raise ValueError("Unzulässiger Archiveintrag.")
                if path.suffix == ".apk":
                    if not {"AndroidManifest.xml", "classes.dex"} <= files:
                        raise ValueError("Android-Paket unvollständig.")
                else:
                    main = "Spokello.app/Contents/"
                    if (not all(f.startswith("Spokello.app/") for f in files)
                            or main + "MacOS/Spokello" not in files
                            or archive.getinfo(main + "Info.plist").file_size > 65536):
                        raise ValueError("Mac-Paket darf nur die App enthalten.")
                    meta = plistlib.loads(archive.read(main + "Info.plist"))
                    if (meta["WhisperlessVersion"] != version or int(meta["CFBundleVersion"]) != build
                            or meta["CFBundleIdentifier"] != "app.whisperless.macos"
                            or meta.get("CFBundleExecutable") != "Spokello"
                            or meta.get("CFBundleDisplayName") != "Spokello"):
                        raise ValueError("Mac-Build unterscheidet sich vom Quellstand.")
        file.seek(0)
        sha = hashlib.sha256()
        for block in iter(lambda: file.read(1024 * 1024), b""):
            sha.update(block)
        if file.tell() != info.st_size or os.fstat(file.fileno()).st_mtime_ns != info.st_mtime_ns:
            raise ValueError("Während der Prüfung verändertes Paket.")
    return {"name": path.name, "size": info.st_size, "sha256": sha.hexdigest()}


def check_linux(data, kind, version):
    # Read the verified bytes only. Do not extract paths or run any package script.
    args = ["-xOf", "-", "data.tar.gz"] if kind == "deb" else ["--format", "ustar", "-cf", "-", "@-"]
    payload = subprocess.check_output(["bsdtar", *args], input=data, stderr=subprocess.DEVNULL)
    common = ROOT / "linux/packaging/common"
    desktop = "app.whisperless.Desktop.desktop"
    expected = {
        "usr/share/whisperless/package-format": (kind + "\n").encode("ascii"),
        "usr/share/doc/whisperless/Build.txt": f"Spokello {version}\nGTK 4 + CLI\nx86_64-unknown-linux-gnu\n".encode(),
        "usr/bin/whisperless": (common / "whisperless").read_bytes(),
        f"usr/share/applications/{desktop}": (common / desktop).read_bytes(),
        "usr/lib/systemd/user/whisperless.service": (common / "whisperless.service").read_bytes(),
        "usr/bin/whisperless-gtk": None,
        "usr/bin/whisperless-cli": None,
        "usr/share/licenses/whisperless/LICENSE": (ROOT / "LICENSE").read_bytes(),
    }
    with tarfile.open(fileobj=io.BytesIO(payload)) as archive:
        for entry in archive:
            name = entry.name.removeprefix("./")
            if name not in expected:
                continue
            if not entry.isfile() or not 0 < entry.size <= 256 * 1024 * 1024:
                raise ValueError("Unzulässiger Paketinhalt.")
            content = archive.extractfile(entry).read()
            required = expected.pop(name)
            if required is not None:
                if content != required:
                    raise ValueError("Falscher Desktop-Build.")
            elif (not content.startswith(b"\x7fELF\x02\x01\x01") or version.encode() not in content
                  or content[16:20] != b"\x03\x00\x3e\x00"
                  or name.endswith("-gtk") and b"--install-verified-linux-update" not in content):
                raise ValueError("Ungeeignete Desktop-Programmdatei.")
    if expected:
        raise ValueError("Unvollständiges Desktop-Paket.")


def check_build(path, data, version, build):
    if path.suffix == ".exe":
        verify_pe = runpy.run_path(str(ROOT / "scripts/package-desktop-windows.py"))["verify_pe"]
        verify_pe(path, data)
        numeric = f"{version.split('-')[0]}.{build}"
        if b"NullsoftInst" not in data or any(
                (v + "\0").encode("utf-16le") not in data for v in ("Spokello", version, numeric)):
            raise ValueError("Falsches Windows-Setup.")
    elif path.suffix == ".apk":
        tools = Path(os.environ["ANDROID_HOME"]) / "build-tools/36.0.0"
        expected = (ROOT / "updates/android-cert.sha256").read_text(encoding="ascii").strip()
        with tempfile.TemporaryDirectory() as tmp:
            apk = Path(tmp) / path.name
            apk.write_bytes(data)
            cert = subprocess.check_output([tools / "apksigner", "verify", "--print-certs", apk],
                                           text=True, stderr=subprocess.DEVNULL)
            metadata = subprocess.check_output([tools / "aapt2", "dump", "badging", apk],
                                               text=True, stderr=subprocess.DEVNULL)
        if (not re.fullmatch(r"[0-9a-f]{64}", expected)
                or re.findall(r"^Signer #\d+ certificate SHA-256 digest: ([0-9a-f]+)$", cert, re.M) != [expected]
                or f"package: name='app.whisperless.android' versionCode='{build}' versionName='{version}'" not in metadata
                or "application-label:'Spokello'" not in metadata or "application-debuggable" in metadata):
            raise ValueError("Unerwartete Android-Signatur oder Paketdaten.")
    elif path.suffix in {".zst", ".deb", ".rpm"}:
        kind = {".zst": "arch", ".deb": "deb", ".rpm": "rpm"}[path.suffix]
        check_linux(data, kind, version)


def check_outputs(folder, raw):
    # An independently named checksum comes from each packaging/verification step.
    # Require it before signing to catch swaps after the payload checks.
    release_data = json.loads(raw)
    for asset in release_data["assets"].values():
        path = folder / asset["name"]
        checksum = folder / (path.name + ".sha256")
        expected = f"{asset['sha256']}  {path.name}\n".encode("ascii")
        if (checksum.is_symlink() or not checksum.is_file() or checksum.stat().st_size != len(expected)
                or checksum.read_bytes() != expected):
            raise ValueError("Prüfsumme des Paketierers fehlt oder passt nicht.")
        if path.suffix == ".zip":
            continue  # The Mac payload is checked as part of package().
        with open(path, "rb", opener=lambda p, f: os.open(p, f | os.O_NOFOLLOW | os.O_NONBLOCK)) as file:
            if not stat.S_ISREG(os.fstat(file.fileno()).st_mode):
                raise ValueError("Ungültiger Dateityp.")
            data = file.read(asset["size"] + 1)
        if hashlib.sha256(data).hexdigest() != asset["sha256"]:
            raise ValueError("Paket nach der Prüfung verändert.")
        check_build(path, data, release_data["version"], release_data["build"])


def catalog(folder, expires, macos_only=False, desktop_only=False):
    version, build = release()
    packages = names(version)
    if desktop_only:
        del packages["android"]
    if macos_only:
        packages = {"macos-arm64": packages["macos-arm64"]}
    assets = {key: package(folder / name, version, build) for key, name in packages.items()}
    return json.dumps(dict(schema=1, version=version, build=build, expires=expires, assets=assets),
                      sort_keys=True, separators=(",", ":")).encode("utf-8") + b"\n"


def openssl(*args, data=b""):
    return subprocess.run(["openssl", *args], input=data, check=True,
                          stdout=subprocess.PIPE, stderr=subprocess.DEVNULL).stdout


def verify(raw, signature, public):
    with tempfile.TemporaryDirectory() as tmp:
        key = Path(tmp) / "public"
        sig = Path(tmp) / "signature"
        key.write_bytes(openssl("pkey", "-pubin", "-inform", "DER", "-pubout", data=public))
        sig.write_bytes(signature)
        openssl("dgst", "-sha256", "-verify", key, "-signature", sig, data=raw)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    scope = parser.add_mutually_exclusive_group()
    scope.add_argument("--desktop-only", action="store_true", help="Alle fünf Desktop-Pakete ohne Android")
    scope.add_argument("--macos-only", action="store_true", help="Nur das direkte App-ZIP für Apple Silicon")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--verify", action="store_true")
    mode.add_argument("--key", type=Path, help="Privater P-256-Schlüssel außerhalb des Checkouts")
    args = parser.parse_args()
    directory = args.folder
    if directory.is_symlink() or not directory.is_dir():
        parser.error("Ein eigener lokaler Paketordner ist erforderlich.")
    manifest = directory / MANIFEST
    sig = directory / SIGNATURE
    public = base64.b64decode(PUBLIC.read_bytes().strip(), validate=True)
    now = int(time.time())
    if args.verify:
        for asset, limit in [(manifest, 65536), (sig, 72)]:
            if asset.is_symlink() or not asset.is_file() or not 0 < asset.stat().st_size <= limit:
                parser.error("Manifest oder Signatur fehlt oder ist ungültig.")
        raw = manifest.read_bytes()
        verify(raw, sig.read_bytes(), public)
        expires = json.loads(raw)["expires"]
        if not isinstance(expires, int) or expires <= now or raw != catalog(directory, expires, args.macos_only, args.desktop_only):
            parser.error("Abgelaufen oder abweichende Pakete.")
    else:
        key = args.key
        meta = key.lstat()
        parents = key.resolve().parents
        if (not key.is_absolute() or ROOT in parents or directory.resolve() in parents or not stat.S_ISREG(meta.st_mode)
                or meta.st_uid != os.getuid() or meta.st_mode & 0o077 or meta.st_nlink != 1):
            parser.error("Ein privater, nur dem Besitzer zugänglicher externer Schlüssel ist erforderlich.")
        if openssl("pkey", "-in", key, "-pubout", "-outform", "DER") != public:
            parser.error("Der Signaturschlüssel passt nicht zum eingebauten Herausgeberschlüssel.")
        if any(p.exists() or p.is_symlink() for p in (manifest, sig)):
            parser.error("Vorhandene Veröffentlichungsdaten bleiben erhalten. Verwende einen neuen Ausgabeordner.")
        raw = catalog(directory, now + MAX_AGE, args.macos_only, args.desktop_only)
        check_outputs(directory, raw)
        signature = openssl("dgst", "-sha256", "-sign", key, data=raw)
        verify(raw, signature, public)
        with manifest.open("xb") as f:
            f.write(raw)
        with sig.open("xb") as f:
            f.write(signature)
    print(f"Signatur geprüft · Build {json.loads(raw)['build']} · {len(json.loads(raw)['assets'])} Pakete")


if __name__ == "__main__":
    try:
        main()
    except (OSError, KeyError, ValueError, subprocess.CalledProcessError, tarfile.TarError, zipfile.BadZipFile) as error:
        raise SystemExit(f"Update-Katalog abgelehnt ({type(error).__name__}).") from None
