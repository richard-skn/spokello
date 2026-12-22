#!/usr/bin/python3 -I
"""Bundle the reviewed desktop binaries with their local one-command installers."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys
from zipfile import ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]


def digest(data):
    return hashlib.sha256(data).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("packages", type=Path)
    parser.add_argument("output", type=Path, help="Neuer Ausgabeordner")
    parser.add_argument("--desktop-only", action="store_true", help="Den fünfteiligen Desktop-Katalog prüfen")
    args = parser.parse_args()
    scope = ["--desktop-only"] if args.desktop_only else []
    subprocess.run([sys.executable, "-I", "-B", ROOT / "scripts/sign-updates.py",
                    args.packages, "--verify", *scope], check=True)
    catalog = json.loads((args.packages / "Spokello-Update-v1.json").read_bytes())
    version = catalog["version"]
    guide = (ROOT / "docs/INSTALLATION.md").read_bytes()
    terms = (ROOT / "LICENSE").read_bytes()
    github = (ROOT / "docs/GITHUB-INSTALLATION.md").read_bytes()
    # When rechecking a published release, bundle its original pinned installer.
    # New staging folders use the source script. Both must pass the same checks.
    script = args.packages / "install.sh"
    if not script.exists():
        script = ROOT / "scripts/desktop/install.sh"
    if script.is_symlink() or not script.is_file() or script.stat().st_size > 65536:
        parser.error("Ungültiges Installationsskript.")
    shell = script.read_bytes()
    cmd = (ROOT / "scripts/desktop/install.cmd").read_text(encoding="ascii").replace("\n", "\r\n").encode()
    if f"version={version}\n".encode() not in shell or version.encode() not in guide:
        parser.error("Version der Anleitung oder des Installers prüfen.")
    if digest(shell).encode() not in github or catalog["assets"]["windows-x86_64"]["sha256"].encode() not in github:
        parser.error("Prüfsummen der GitHub-Befehle aktualisieren.")
    if catalog["assets"]["arch-x86_64"]["name"].startswith("spokello-desktop-") and b"spokello-desktop" not in shell:
        parser.error("Linux-Dateinamen im Installer prüfen.")

    bundles = {
        "Linux": (["arch-x86_64", "debian-x86_64", "fedora-x86_64"], "install.sh", shell),
        "Windows": (["windows-x86_64"], "install.cmd", cmd),
        "macOS": (["macos-arm64"], "install.sh", shell),
    }
    args.output.mkdir()
    sums = []
    for system, (keys, script, installer) in bundles.items():
        files = {script: installer, "INSTALLATION.md": guide, "LICENSE.txt": terms}
        for key in keys:
            asset = catalog["assets"][key]
            name = asset["name"]
            data = (args.packages / name).read_bytes()
            if (digest(data) != asset["sha256"] or digest(data).encode() not in installer
                    or (system == "Windows" and name.encode() not in cmd)):
                parser.error(f"Prüfsumme oder Installer passt nicht zu {name}.")
            files[name] = data
        if system == "macOS":
            # Manual installers are outside the signed update catalog.
            for suffix in (".dmg", "-Installer.zip"):
                name = f"Spokello-{version}{suffix}"
                data = (args.packages / name).read_bytes()
                if (args.packages / (name + ".sha256")).read_text() != f"{digest(data)}  {name}\n":
                    parser.error(f"Falsche Prüfsumme für {name}.")
                files[name] = data
        files["SHA256SUMS"] = "".join(f"{digest(data)}  {name}\n" for name, data in files.items()).encode()
        folder = f"Spokello-{version}-{system}"
        target = args.output / (folder + ".zip")
        with ZipFile(target, "x") as archive:
            for name, data in files.items():
                entry = ZipInfo(f"{folder}/{name}")
                entry.external_attr = 0o100644 << 16
                archive.writestr(entry, data)
        with ZipFile(target) as archive:
            if archive.testzip() or len(archive.namelist()) != len(files):
                parser.error(f"Fehler im Archiv {target.name}.")
        sums.append(f"{digest(target.read_bytes())}  {target.name}\n")
    for name, data in (("INSTALLATION.md", guide), ("GITHUB-INSTALLATION.md", github)):
        (args.output / name).write_bytes(data)
        sums.append(f"{digest(data)}  {name}\n")
    (args.output / "SHA256SUMS-Desktop").write_text("".join(sums), encoding="ascii")
    print("".join(sums), end="")


if __name__ == "__main__":
    main()
