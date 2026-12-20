#!/usr/bin/python3 -I
"""Build a standalone Arch package from a clean checkout, without executing the ELF."""
import gzip
import hashlib
import io
import os
from pathlib import Path
import re
import subprocess
import sys
import tarfile

ROOT = Path(__file__).resolve().parents[1]
TRIPLE = "x86_64-unknown-linux-gnu"


def revision():
    def git(*args):
        return subprocess.check_output(["git", "--no-optional-locks", *args], cwd=ROOT).decode().strip()

    if git("rev-parse", "--show-toplevel") != str(ROOT) or git("status", "--porcelain"):
        raise SystemExit("Für ein zuordenbares Paket einen sauberen Git-Stand verwenden.")
    return git("rev-parse", "--verify", "HEAD")


def cargo_environment():
    env = dict(os.environ, CARGO_NET_OFFLINE="true", RUSTUP_AUTO_INSTALL="0")
    # Match the Mac release policy, including checkout paths containing spaces.
    maps = [(Path.home(), "~"), (env.get("CARGO_HOME", Path.home() / ".cargo"), "cargo"),
            (env.get("RUSTUP_HOME", Path.home() / ".rustup"), "rustup"), (ROOT, ".")]
    flags = [f"--remap-path-prefix={source}={alias}" for source, alias in maps]
    env["CARGO_ENCODED_RUSTFLAGS"] = "\x1f".join(flags)
    return env


def build():
    cargo = Path("/usr/bin/cargo") if Path("/etc/arch-release").is_file() else Path.home() / ".cargo/bin/cargo"
    env = cargo_environment()
    subprocess.run([cargo, "build", "--locked", "--offline", "--release", "--target", TRIPLE,
                    "--target-dir", "target", "-p", "whisperless-arch", "--bin", "whisperless"],
                   cwd=ROOT, env=env, check=True)
    subprocess.run(["./scripts/dependency-report.py", "--arch", "--notices"], cwd=ROOT, env=env, check=True)
    binary = (ROOT / "target" / TRIPLE / "release/whisperless").read_bytes()
    if (binary[:7] != b"\x7fELF\x02\x01\x01" or binary[16:20] != b"\x03\0\x3e\0"
            or b"libssl.so.4\0" not in binary or b"libcrypto.so.4\0" not in binary):
        raise SystemExit("Unerwarteter Programmtyp oder abweichende OpenSSL-Version.")
    return binary


def checksum(name, data):
    return f"{hashlib.sha256(data).hexdigest()}  {name}\n".encode()


def pack(folder, files):
    # No filesystem ownership, extended attributes, untracked files or wall clock in the kit.
    out = io.BytesIO()
    with gzip.GzipFile(fileobj=out, mode="wb", mtime=0) as zipped:
        with tarfile.open(fileobj=zipped, mode="w", format=tarfile.USTAR_FORMAT) as tar:
            for name, data in sorted(files.items()):
                if not data or any(path in data for path in
                                   (os.fsencode(ROOT), os.fsencode(Path.home()), b"/Users/", b"/var/folders/")):
                    raise SystemExit("Leere Datei oder lokaler Pfad im Paket.")
                meta = tarfile.TarInfo(folder + "/" + name)
                meta.mode = 0o755 if name.endswith(".sh") or name in ("bin/whisperless", "bin/spokello") else 0o644
                meta.size = len(data)
                tar.addfile(meta, io.BytesIO(data))
    return out.getvalue()


def write_once(path, data):
    if path.is_symlink() or path.exists():
        if not path.is_symlink() and path.is_file() and path.read_bytes() == data:
            return
        raise SystemExit(f"{path.name} ist bereits belegt. Bitte das bisherige Paket sichern.")
    with path.open("xb") as file:
        file.write(data)


def version():
    manifest = (ROOT / "crates/arch-cli/Cargo.toml").read_text(encoding="utf-8")
    return re.search(r'^version = "([0-9A-Za-z.+-]+)"$', manifest, re.M)[1]


def kit(binary, notices, build_info, arch=True):
    files = {
        "bin/spokello": b'#!/bin/sh\nexec "$(dirname -- "$0")/whisperless" "$@"\n',
        "bin/whisperless": binary,
        "bin/whisperless.sha256": checksum("whisperless", binary),
        "README.md": (ROOT / "docs" / ("ARCH-PAKET.md" if arch else "LINUX.md")).read_bytes(),
        "Build.txt": build_info,
        "ThirdPartyNotices.txt": notices,
    }
    if arch:
        for script in ("scripts/check-arch.sh", "scripts/install.sh"):
            files[script] = (ROOT / script).read_bytes()
    return files


def main():
    if len(sys.argv) != 1:
        raise SystemExit("Aufruf: ./scripts/package-arch.py")
    rev = revision()
    dist = ROOT / "dist"
    if any(p.is_symlink() for p in [dist, ROOT / "target", ROOT / "target" / TRIPLE,
                                    ROOT / "target" / TRIPLE / "release"]):
        raise SystemExit("Ein Ausgabeverzeichnis ist ein symbolischer Link.")
    number = version()
    folder = f"Spokello-{number}-Arch-x86_64"
    binary = build()
    files = kit(binary, (ROOT / "target/dependency-notices-arch.txt").read_bytes(),
                f"Spokello {number}\nCommit {rev}\n{TRIPLE}\n".encode())
    bundle = pack(folder, files)
    if revision() != rev:
        raise SystemExit("Git-Stand während des Builds verändert.")
    dist.mkdir(exist_ok=True)
    name = folder + ".tar.gz"
    digest = checksum(name, bundle)
    write_once(dist / name, bundle)
    write_once(dist / (name + ".sha256"), digest)
    print(digest.decode().strip())


if __name__ == "__main__":
    main()
