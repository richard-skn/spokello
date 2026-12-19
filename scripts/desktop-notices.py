#!/usr/bin/python3 -I
"""Combine verified Cargo attributions for the native desktop and the optional Arch CLI."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import runpy
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
REPORT = runpy.run_path(str(ROOT / "scripts/dependency-report.py"))
LINUX = "x86_64-unknown-linux-gnu"


def metadata(cargo, directory, target):
    data = subprocess.check_output(
        [cargo, "metadata", "--format-version", "1", "--offline", "--locked", "--filter-platform", target],
        cwd=directory, env=dict(os.environ, RUSTUP_AUTO_INSTALL="0"))
    graph = json.loads(data)
    for package in graph["packages"]:
        if package["source"] is None:
            manifest = Path(package["manifest_path"]).resolve()
            if not manifest.is_relative_to(ROOT) or not package["name"].startswith("whisperless-"):
                raise ValueError("Unbekannte lokale Abhängigkeit")
            if package["id"] not in graph["workspace_members"]:
                graph["workspace_members"].append(package["id"])
    # Cargo metadata may include inactive optional edges of registry packages.
    # Use the precise normal/build graph selected by Cargo for this target.
    selected = subprocess.check_output(
        [cargo, "tree", "--offline", "--locked", "--target", target, "--prefix", "none",
         "--format", "{p}", "--edges", "normal,build"], cwd=directory, text=True)
    built = {tuple(line.split()[:2]) for line in selected.splitlines()}
    return graph, built


def generate(cargo, target):
    jobs = [(ROOT / "linux", "whisperless-desktop")]
    if target == LINUX:
        jobs.append((ROOT, "whisperless-arch"))
    # Both crates omit the root LICENSE from their tarballs. The same file
    # was verified in pentamassiv/gtk4-layer-shell-gir at c9ff4ba89735 and d7171e604199.
    license_file = (ROOT / "linux/licenses/gtk4-layer-shell-gir.MIT").read_bytes()
    if hashlib.sha256(license_file).hexdigest() != "4cc6d27d63d65b3bfe5a10c81fa65d58d6a1f36f2523bdb1f11bc1b4fe6931cb":
        raise ValueError("GTK-Hinweis verändert")
    extra = {("gtk4-layer-shell", "0.9.0"): license_file, ("gtk4-layer-shell-sys", "0.7.0"): license_file}
    seen = set()
    text = bytearray()
    for path, package in jobs:
        graph, built = metadata(cargo, path, target)
        report = REPORT["inventory"](graph, package, target)
        rows = [r for r in report["dependencies"] if (r["name"], "v" + r["version"]) in built]
        report["dependencies"] = [row for row in rows if (row["name"], row["version"]) not in seen]
        if report["dependencies"]:
            body, _ = REPORT["notices"](report, graph, (path / "Cargo.lock").read_text(encoding="utf-8"), extra)
            text.extend(body)
        seen.update((row["name"], row["version"]) for row in rows)
    if not text or not seen:
        raise ValueError("Keine Abhängigkeiten ermittelt")
    return text, len(seen)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True, choices=(LINUX, "x86_64-pc-windows-gnu"))
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    cargo = shutil.which("cargo") or Path.home() / ".cargo/bin/cargo"
    body, count = generate(cargo, args.target)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    REPORT["write_report"](args.out, body)
    print(f"{count} Rust-Pakete · {args.out.name}")


if __name__ == "__main__":
    main()
