#!/usr/bin/python3 -I
"""Write a local inventory without Cargo's absolute package IDs or manifest paths."""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]
REGISTRY = "registry+https://github.com/rust-lang/crates.io-index"
NOTICE = re.compile(r"(?:LICEN[CS]E|COPYRIGHT|NOTICE|COPYING|UNLICENSE|THIRD[-_]PARTY)"
                    r"(?:[-_.][a-z0-9_.+-]+)?", re.IGNORECASE | re.ASCII)


def inventory(metadata, package, target):
    packages = {p["id"]: p for p in metadata["packages"]}
    workspace = set(metadata["workspace_members"])
    deps = {node["id"]: node["deps"] for node in metadata["resolve"]["nodes"]}
    (root,) = (pid for pid in workspace if packages[pid]["name"] == package)
    todo, seen = [root], set()
    while todo:
        pid = todo.pop()
        if pid in seen:
            continue
        seen.add(pid)
        for dep in deps[pid]:
            if any(edge["kind"] in (None, "build") for edge in dep["dep_kinds"]):
                todo.append(dep["pkg"])

    rows = []
    for pid in sorted(seen - workspace):
        p = packages[pid]
        name, version = p["name"], p["version"]
        # Never copy arbitrary repository URLs, local paths or license file names.
        source = f"https://crates.io/crates/{name}/{version}" if p["source"] == REGISTRY else None
        row = dict(name=name, version=version, license=p["license"], source=source)
        row["missing"] = [key for key, value in row.items() if not value]
        rows.append(row)
    rows.sort(key=lambda row: (row["name"], row["version"]))
    return dict(package=package, target=target, total=len(rows),
                incomplete=sum(bool(row["missing"]) for row in rows), dependencies=rows)


def crate_notices(manifest, name, version, lock, supplement=None):
    stem = f"{name}-{version}"
    base = Path(manifest).parent
    if (not re.fullmatch(r"[a-zA-Z0-9_.+-]+", stem) or base.name != stem
            or base.parent.parent.name != "src" or base.parent.parent.parent.name != "registry"):
        raise ValueError
    path = base.parents[2] / "cache" / base.parent.name / (stem + ".crate")
    with open(path, "rb", opener=lambda p, f: os.open(p, f | os.O_NOFOLLOW | os.O_NONBLOCK)) as file:
        info = os.fstat(file.fileno())
        if not stat.S_ISREG(info.st_mode) or not 0 < info.st_size <= 64 * 1024 * 1024:
            raise ValueError
        blob = file.read(info.st_size + 1)
    # The macOS system Python has no tomllib. Match a complete Cargo-generated
    # package header, including this archive's digest, before parsing the tar.
    digest = hashlib.sha256(blob).hexdigest()
    header = (f'[[package]]\nname = "{name}"\nversion = "{version}"\n'
              f'source = "{REGISTRY}"\nchecksum = "{digest}"\n')
    if len(blob) != info.st_size or lock.count(header) != 1:
        raise ValueError
    files = {}
    with tarfile.open(fileobj=io.BytesIO(blob), mode="r:gz") as archive:
        for member in archive:
            root, _, filename = member.name.partition("/")
            if root != stem or not NOTICE.fullmatch(filename):
                continue
            if (member.type not in (tarfile.REGTYPE, tarfile.AREGTYPE) or member.sparse is not None
                    or not 0 < member.size <= 2 * 1024 * 1024 or filename in files):
                raise ValueError
            content = archive.extractfile(member).read()
            if not content.decode("utf-8").strip() or re.search(rb"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]", content):
                raise ValueError
            files[filename] = content
    if not files and supplement:
        files["LICENSE"] = supplement
    if not files:
        raise ValueError
    return files


def notices(report, metadata, lock, supplements=None):
    manifests = {(p["name"], p["version"]): p["manifest_path"]
                 for p in metadata["packages"] if p["source"] == REGISTRY}
    output = bytearray(f"Whisperless · {report['target']}\nLizenzen und Hinweise der Rust-Pakete\n".encode())
    count = 0
    for row in report["dependencies"]:
        if row["missing"]:
            raise ValueError
        name, version = row["name"], row["version"]
        files = crate_notices(manifests[name, version], name, version, lock, (supplements or {}).get((name, version)))
        output.extend(f"\n{'=' * 72}\n{name} {version}\n{row['source']}\n".encode())
        for filename, content in sorted(files.items()):
            output.extend(f"\n--- {filename} ---\n\n".encode())
            output.extend(content)
            if not content.endswith(b"\n"):
                output.extend(b"\n")
            count += 1
    return output, count


def write_report(path, content):
    temp = tempfile.NamedTemporaryFile(dir=path.parent, delete=False)
    try:
        with temp:
            temp.write(content)
        os.replace(temp.name, path)
    finally:
        Path(temp.name).unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--arch", action="store_true", help="Die Arch-CLI für x86_64 auswerten")
    parser.add_argument("--notices", action="store_true", help="Lokale Lizenztexte aus geprüften Cargo-Archiven sammeln")
    options = parser.parse_args()
    arch = options.arch
    package = "whisperless-arch" if arch else "whisperless-core"
    target = "x86_64-unknown-linux-gnu" if arch else "aarch64-apple-darwin"
    filename = "dependency-report-arch.json" if arch else "dependency-report.json"
    cargo = Path.home() / ".cargo/bin/cargo"
    if arch and Path("/etc/arch-release").is_file():
        cargo = Path("/usr/bin/cargo")
    metadata = subprocess.check_output(
        [cargo, "metadata", "--format-version", "1", "--offline", "--locked", "--filter-platform", target],
        cwd=ROOT, env=dict(os.environ, RUSTUP_AUTO_INSTALL="0"), stderr=subprocess.DEVNULL)
    metadata = json.loads(metadata)
    report = inventory(metadata, package, target)
    directory = ROOT / "target"
    if directory.is_symlink():
        raise SystemExit("Das Zielverzeichnis ist ein symbolischer Link.")
    directory.mkdir(exist_ok=True)
    if options.notices:
        body, count = notices(report, metadata, (ROOT / "Cargo.lock").read_text(encoding="utf-8"))
        name = "dependency-notices-arch.txt" if arch else "dependency-notices.txt"
        write_report(directory / name, body)
        print(f"target/{name} · {count} Dateien · SHA-256 {hashlib.sha256(body).hexdigest()}")
    write_report(directory / filename, (json.dumps(report, indent=2) + "\n").encode())
    print(f"target/{filename} · {report['total']} Pakete · {report['incomplete']} unvollständig")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, EOFError, tarfile.TarError, subprocess.CalledProcessError):
        raise SystemExit("Bericht fehlgeschlagen. Lokale Toolchain, Cargo-Cache, Lockdatei und Ziel prüfen.")
