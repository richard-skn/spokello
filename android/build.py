#!/usr/bin/env python3
"""Offline Android build with only the JDK, Android SDK and Python standard library."""
import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import secrets
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "android"
TARGET = ROOT / "target/android"
PACKAGE = "app.whisperless.android"
JAVA = SRC / "src" / PACKAGE.replace(".", "/")
SDK = Path(os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT") or "")
TOOLS = SDK / "build-tools/36.0.0"
PLATFORM = SDK / "platforms/android-36/android.jar"


def run(*args):
    subprocess.run(args, check=True, cwd=ROOT)


def publisher_source(work, version, code):
    key = (ROOT / "updates/publisher.b64").read_text("ascii").strip()
    raw = base64.b64decode(key, validate=True)
    # SubjectPublicKeyInfo: id-ecPublicKey + prime256v1, uncompressed 65-byte EC point.
    if (len(raw) != 91 or not raw.startswith(bytes.fromhex("3059301306072a8648ce3d020106082a8648ce3d03010703420004"))
            or not re.fullmatch(r"[1-9][0-9]{0,9}", code)):
        raise SystemExit("Invalid update publisher or build code.")
    notes = json.loads((ROOT / "locales/release.json").read_text(encoding="utf-8"))
    if (notes["version"], notes["build"]) != (version, int(code)):
        raise SystemExit("Release notes do not match the Android build.")
    lines = ["• " + item["de"] for item in notes["changes"] if "android" in item["platforms"]]
    changes = json.dumps("\n".join(lines))
    java = work / "Publisher.java"
    java.write_text(f"""package {PACKAGE};
final class Publisher {{
    static final String PUBLIC_KEY = "{key}";
    static final String VERSION = "{version}";
    static final long BUILD = {code}L;
    static final String CHANGES = {changes};
}}
""", encoding="ascii")
    return java


def build(work, store, password):
    if not PLATFORM.is_file() or not TOOLS.is_dir():
        raise SystemExit("Set ANDROID_HOME to SDK 36 with Build Tools 36.0.0.")
    version = re.search(r'^version = "([0-9a-z.-]+)"$', (ROOT / "crates/core/Cargo.toml").read_text(),
                        re.MULTILINE).group(1)
    code = plistlib.loads((ROOT / "macOS/Resources/Info.plist").read_bytes())["CFBundleVersion"]
    suffix = ".apk" if store else "-debug.apk"
    name = f"Spokello-{version}{suffix}"
    dist = ROOT / "dist" if store else TARGET
    if not store:
        store = work / "temporary.p12"
        password = work / "temporary.pass"
        password.write_text(secrets.token_hex(32) + "\n")
        run("keytool", "-genkeypair", "-alias", "temporary", "-storetype", "PKCS12", "-keystore",
            store, "-storepass:file", password, "-keyalg", "RSA", "-keysize", "3072",
            "-validity", "90", "-dname", "CN=Spokello Temporary Debug", "-noprompt")

    resources = work / "resources.zip"
    base = work / "base.apk"
    generated = work / "generated"
    classes = work / "classes"
    classes.mkdir()
    manifest = "android/AndroidManifest.xml"
    link = [TOOLS / "aapt2", "link", "-I", PLATFORM, "-o", base, "--manifest", manifest,
            "--version-name", version, "--version-code", code]
    run(TOOLS / "aapt2", "compile", "--dir", "android/res", "-o", resources)
    link += ["--java", generated, resources]
    sources = sorted(JAVA.glob("*.java"))
    sources.append(publisher_source(work, version, code))
    run(*link)
    boot = os.pathsep.join((str(PLATFORM), str(TOOLS / "core-lambda-stubs.jar")))
    run("javac", "-g:none", "-encoding", "UTF-8", "-source", "8", "-target", "8",
        "-bootclasspath", boot, "-Xlint:all,-options", "-Werror", "-d", classes,
        *sorted(generated.rglob("*.java")), *sources)
    run(TOOLS / "d8", "--release", "--min-api", "31", "--lib", PLATFORM, "--output", work,
        *sorted(classes.rglob("*.class")))
    with zipfile.ZipFile(base, "a") as archive:
        archive.writestr(zipfile.ZipInfo("classes.dex"), (work / "classes.dex").read_bytes())
    aligned = work / "aligned.apk"
    signed = work / name
    run(TOOLS / "zipalign", "4", base, aligned)
    run(TOOLS / "apksigner", "sign", "--ks", store, "--ks-pass", "file:" + str(password),
        "--ks-type", "PKCS12", "--v1-signing-enabled", "false", "--v4-signing-enabled", "false", "--out", signed, aligned)
    run(TOOLS / "apksigner", "verify", "--verbose", "--print-certs", signed)
    run(TOOLS / "zipalign", "-c", "4", signed)
    info = subprocess.check_output([TOOLS / "aapt2", "dump", "badging", signed], text=True)
    permissions = set(re.findall("uses-permission: name='([^']*)'", info))
    expected = {
        "android.permission.RECORD_AUDIO", "android.permission.INTERNET",
        "android.permission.ACCESS_NETWORK_STATE", "android.permission.POST_NOTIFICATIONS",
        "android.permission.REQUEST_INSTALL_PACKAGES",
    }
    if (f"package: name='{PACKAGE}' versionCode='{code}' versionName='{version}'" not in info
            or f"launchable-activity: name='{PACKAGE}.MainActivity'" not in info
            or "minSdkVersion:'31'" not in info or "targetSdkVersion:'36'" not in info
            or "application-debuggable" in info
            or permissions != expected):
        raise SystemExit("Unexpected APK metadata.")
    with zipfile.ZipFile(signed) as archive:
        for entry in archive.namelist():
            if not (entry in ("AndroidManifest.xml", "classes.dex", "resources.arsc")
                    or entry.startswith("res/")):
                raise SystemExit("Unexpected APK entry. " + entry)
            data = archive.read(entry)
            for path in (str(ROOT), str(Path.home()), str(work), str(password), str(store)):
                if path.encode() in data or path.encode("utf-16le") in data:
                    raise SystemExit("Local path in APK.")
    digest = hashlib.sha256(signed.read_bytes()).hexdigest()
    checksum = work / (name + ".sha256")
    checksum.write_text(f"{digest}  {name}\n")
    dist.mkdir(exist_ok=True)
    signed.replace(dist / name)
    checksum.replace(dist / checksum.name)
    print(f"OK  {(dist / name).relative_to(ROOT)}  {digest}")


if __name__ == "__main__":
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--keystore", type=Path, help="external single-key PKCS#12 for dist/")
    parser.add_argument("--password-file", type=Path, help="external password file")
    args = parser.parse_args()
    if bool(args.keystore) != bool(args.password_file):
        parser.error("Specify both --keystore and --password-file.")
    if args.keystore:
        for path in (args.keystore, args.password_file):
            if not path.is_absolute() or ROOT in path.resolve().parents or not path.is_file():
                parser.error("Use absolute paths to files outside the repository.")
    TARGET.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=TARGET) as folder:
        build(Path(folder), args.keystore, args.password_file)
