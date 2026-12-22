#!/usr/bin/python3 -I
"""Build a local Arch package from a checkout or two prepared Linux executables."""
import argparse
import gzip
import hashlib
import io
import os
from pathlib import Path
import platform
import re
import runpy
import shlex
import subprocess
import sys
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]
ARCH = runpy.run_path(str(ROOT / "scripts/package-arch.py"))
TRIPLE = ARCH["TRIPLE"]
PACKAGING = ROOT / "linux/packaging"
COMMON = PACKAGING / "common"
APP = "app.whisperless.Desktop"


def build(arch):
    if sys.platform != "linux" or platform.machine() != "x86_64" or (arch and not Path("/etc/arch-release").is_file()):
        raise SystemExit("Auf dem Linux-Zielsystem (x86_64) bauen oder --gtk und --cli angeben.")
    if os.geteuid() == 0:
        raise SystemExit("Bitte als normaler Benutzer bauen.")
    target = ROOT / ("target/arch-desktop-build" if arch else "target/linux-desktop-build")
    if any(p.is_symlink() for p in (target.parent, target, target / TRIPLE, target / TRIPLE / "release")):
        raise SystemExit("Verlinktes Buildverzeichnis.")
    env = ARCH["cargo_environment"]()
    env["CARGO_NET_OFFLINE"] = os.environ.get("CARGO_NET_OFFLINE", "false")
    env["CC_SHELL_ESCAPED_FLAGS"] = "1"
    env["CFLAGS"] = shlex.join([*shlex.split(env.get("CFLAGS", "")),
                                f"-ffile-prefix-map={Path.home()}=~", f"-ffile-prefix-map={ROOT}=."])
    for manifest, binary in (("linux/Cargo.toml", "whisperless-gtk"),
                             ("crates/arch-cli/Cargo.toml", "whisperless"),
                             ("crates/library/Cargo.toml", "whisperless-mcp")):
        subprocess.run(["/usr/bin/cargo" if arch else "cargo", "build", "--locked", "--release", "--target", TRIPLE,
                        "--target-dir", target, "--manifest-path", manifest, "--bin", binary],
                       cwd=ROOT, env=env, check=True)
    release = target / TRIPLE / "release"
    return release / "whisperless-gtk", release / "whisperless", release / "whisperless-mcp"


def read_input(path):
    if path.is_symlink() or not path.is_file() or not 0 < path.stat().st_size <= 256 * 1024 * 1024:
        raise SystemExit(f"Fehlende oder ungültige Paketdatei: {path.name}")
    data = path.read_bytes()
    if any(p in data for p in (os.fsencode(ROOT), os.fsencode(Path.home()), b"/Users/", b"/var/folders/")):
        raise SystemExit(f"Lokaler Pfad in {path.name}. Mit bereinigten Buildpfaden neu bauen.")
    return data


def local_whisper(folder):
    if folder.is_symlink():
        raise SystemExit("Verlinkter Whisper-Ordner.")
    files = {name: read_input(folder / name) for name in ("whisper-cli", "WhisperNotices.txt")}
    if read_input(folder / "SHA256SUMS") != b"".join(ARCH["checksum"](n, v) for n, v in files.items()):
        raise SystemExit("Abweichende Whisper-Prüfsummen.")
    cli = files["whisper-cli"]
    if (cli[:7] != b"\x7fELF\x02\x01\x01" or cli[16:20] != b"\x02\x00\x3e\x00"
            or b"whisper.cpp version: %s" not in cli or b"\x001.9.6\x00" not in cli):
        raise SystemExit("Falscher Whisper-Helfer für Linux.")
    info = subprocess.check_output(["/usr/bin/objdump", "-p", (folder / "whisper-cli").resolve()],
                                  text=True, env=dict(os.environ, LC_ALL="C"))
    if any(tag in info for tag in ("NEEDED", "INTERP", "RPATH", "RUNPATH")):
        raise SystemExit("Der Whisper-Helfer muss statisch gelinkt sein.")
    if not all(label in files["WhisperNotices.txt"] for label in (
            b"whisper.cpp 1.9.6", b"The ggml authors", b"OpenAI", b"David Reid", b"Sean Barrett",
            b"Zig contributors", b"Rich Felker", b"LLVM Exceptions")):
        raise SystemExit("Die Whisper-Lizenzhinweise sind unvollständig.")
    return {"usr/lib/whisperless/whisper-cli": cli,
            "usr/share/doc/whisperless/WhisperNotices.txt": files["WhisperNotices.txt"]}


def executable(path, version, gtk, ssl=4):
    data = read_input(path)
    if (data[:7] != b"\x7fELF\x02\x01\x01" or data[16:20] != b"\x03\x00\x3e\x00"
            or b"/lib64/ld-linux-x86-64.so.2\x00" not in data or version.encode() not in data):
        raise SystemExit(f"Falsche Architektur, ELF-Datei oder Version: {path.name}")
    info = subprocess.check_output(["/usr/bin/objdump", "-p", path.resolve()], text=True,
                                   env=dict(os.environ, LC_ALL="C"))
    needed = set(re.findall(r"^\s*NEEDED\s+(\S+)", info, re.M))
    required = {"libc.so.6"}
    if ssl:
        required.update((f"libssl.so.{ssl}", f"libcrypto.so.{ssl}"))
    elif (b"spokello_dictionary_propose" not in data
          or b"spokello-mcp " + version.encode() + b"\n" not in data):
        raise SystemExit("Falscher MCP-Helfer.")
    if gtk:
        if not re.search(rb"Spokello/" + re.escape(version.encode()) + rb"(?![0-9.+-])", data):
            raise SystemExit("Falsche Spokello-Version.")
        required.update(("libgtk-4.so.1", "libgtk4-layer-shell.so.0"))
    versions = [tuple(map(int, v.split("."))) for v in re.findall(r"\bGLIBC_([0-9.]+)", info)]
    if (not versions or not required <= needed or ("libgtk-4.so.1" in needed) != gtk
            or set(re.findall(r"\bOPENSSL_([0-9.]+)", info)) != ({f"{ssl}.0.0"} if ssl else set())
            or any(tag in info for tag in ("RPATH", "RUNPATH", "GLIBC_PRIVATE"))):
        raise SystemExit(f"Unerwartete Bibliotheksanforderung: {path.name}")
    return data, max(versions)


def notices(path):
    with tempfile.TemporaryDirectory() as tmp:
        if not path:
            path = Path(tmp) / "ThirdPartyNotices.txt"
            subprocess.run([sys.executable, "-I", ROOT / "scripts/desktop-notices.py",
                            "--target", TRIPLE, "--out", path], cwd=ROOT, check=True)
        data = read_input(path)
    if b"gtk4 " not in data or b"gtk4-layer-shell " not in data or b"\0" in data:
        raise SystemExit("Die Lizenzhinweise für die GTK-Anwendung fehlen.")
    return data + b"\n\n" + read_input(ROOT / "macOS/Resources/Providers/LICENSE.txt")


def archive(files, epoch):
    # Explicit entries keep ownership, extended attributes and timestamps from the host out.
    entries = {str(p): None for name in files for p in Path(name).parents if p != Path(".")}
    entries.update(files)
    tree = ["#mtree", "/set uid=0 gid=0"]
    raw = io.BytesIO()
    with tarfile.open(fileobj=raw, mode="w", format=tarfile.USTAR_FORMAT) as tar:
        for name, data in sorted(entries.items()):
            item = tarfile.TarInfo(name)
            item.mtime = epoch
            item.mode = 0o755 if data is None or name.startswith("usr/bin/") or name == "usr/lib/whisperless/whisper-cli" else 0o644
            line = f"./{name} time={epoch}.0 mode={item.mode:o} "
            if data is None:
                item.type = tarfile.DIRTYPE
                tar.addfile(item)
                tree.append(line + "type=dir")
            else:
                item.size = len(data)
                tar.addfile(item, io.BytesIO(data))
                tree.append(line + f"type=file size={item.size} sha256digest={hashlib.sha256(data).hexdigest()}")
        mtree = gzip.compress(("\n".join(tree) + "\n").encode(), compresslevel=9, mtime=0)
        item = tarfile.TarInfo(".MTREE")
        item.mtime, item.size = epoch, len(mtree)
        tar.addfile(item, io.BytesIO(mtree))
    result = subprocess.check_output(["zstd", "--quiet", "--single-thread", "-12", "-c"], input=raw.getvalue())
    decoded = subprocess.check_output(["zstd", "-qdc"], input=result)
    with tarfile.open(fileobj=io.BytesIO(decoded)) as tar:
        if (set(tar.getnames()) != set(entries) | {".MTREE"}
                or any(tar.extractfile(name).read() != data for name, data in files.items())):
            raise SystemExit("Paketinhalt weicht vom geprüften Build ab.")
    return result


def desktop_inputs(parser, arch):
    parser.add_argument("--gtk", type=Path, help="Vorgebautes whisperless-gtk")
    parser.add_argument("--cli", type=Path, help="Vorgebautes whisperless aus crates/arch-cli")
    parser.add_argument("--mcp", type=Path, help="Vorgebautes whisperless-mcp für lokale Freigaben")
    parser.add_argument("--notices", type=Path, help="Geprüfte Rust-Hinweise für beide Programme")
    parser.add_argument("--local-whisper", type=Path, help="Geprüfter x86_64-Helfer für lokale Transkription")
    parser.add_argument("--out", type=Path, default=ROOT / ("target/arch-desktop" if arch else "target/linux-desktop"))
    args = parser.parse_args()
    if bool(args.gtk) != bool(args.cli) or (args.mcp and not args.gtk):
        parser.error("--gtk und --cli gemeinsam angeben, optional mit --mcp.")
    if args.out.is_symlink() or args.out.parent.is_symlink():
        parser.error("Verlinktes Ausgabeverzeichnis.")
    version = ARCH["version"]()
    if not re.search(rf'^version = "{re.escape(version)}"$', (ROOT / "linux/Cargo.toml").read_text(), re.M):
        parser.error("CLI und GTK haben unterschiedliche Versionen.")
    epoch = os.environ.get("SOURCE_DATE_EPOCH")
    if epoch is None and (ROOT / ".git").exists():
        epoch = subprocess.check_output(["git", "show", "-s", "--format=%ct", "HEAD"], cwd=ROOT, text=True).strip()
    if epoch is not None and (not re.fullmatch("[0-9]{1,10}", epoch) or int(epoch) >= 8**11):
        parser.error("SOURCE_DATE_EPOCH muss ein gültiger Unix-Zeitstempel für USTAR sein.")
    epoch = int(epoch or 0)
    gtk_path, cli_path, mcp_path = (args.gtk, args.cli, args.mcp) if args.gtk else build(arch)
    ssl = 4 if arch else 3
    gtk, gtk_libc = executable(gtk_path, version, True, ssl)
    cli, cli_libc = executable(cli_path, version, False, ssl)
    launcher = read_input(COMMON / "whisperless")
    files = {
        "usr/bin/spokello": launcher,
        "usr/bin/whisperless": launcher,
        "usr/bin/whisperless-gtk": gtk,
        "usr/bin/whisperless-cli": cli,
        "usr/lib/systemd/user/whisperless.service": read_input(COMMON / "whisperless.service"),
        f"usr/share/applications/{APP}.desktop": read_input(COMMON / f"{APP}.desktop"),
        f"usr/share/icons/hicolor/scalable/apps/{APP}.svg": read_input(ROOT / "linux/icons/whisperless.svg"),
        "usr/share/doc/whisperless/README.md": read_input(ROOT / ("docs/ARCH-PAKET.md" if arch else "docs/LINUX.md")),
        "usr/share/doc/whisperless/Build.txt": f"Spokello {version}\nGTK 4 + CLI\n{TRIPLE}\n".encode(),
        "usr/share/doc/whisperless/ThirdPartyNotices.txt": notices(args.notices),
        "usr/share/licenses/whisperless/LICENSE": read_input(ROOT / "LICENSE"),
    }
    mini = read_input(ROOT / "linux/icons/spokello-mini.svg")
    for size in (16, 24, 32):
        files[f"usr/share/icons/hicolor/{size}x{size}/apps/{APP}.svg"] = mini
    if args.local_whisper:
        files.update(local_whisper(args.local_whisper))
    versions = [gtk_libc, cli_libc]
    if mcp_path:
        mcp, mcp_libc = executable(mcp_path, version, False, ssl=None)
        files["usr/bin/whisperless-mcp"] = mcp
        files["usr/bin/spokello-mcp"] = b'#!/bin/sh\nexec /usr/bin/whisperless-mcp "$@"\n'
        versions.append(mcp_libc)
    glibc = ".".join(map(str, max(versions)))
    return args, version, epoch, files, glibc


def main():
    args, version, epoch, files, glibc = desktop_inputs(argparse.ArgumentParser(description=__doc__), arch=True)
    files["usr/share/whisperless/package-format"] = b"arch\n"
    pkgver = version.replace("-", "")
    metadata = (PACKAGING / "arch/PKGINFO.in").read_text(encoding="utf-8")
    files[".PKGINFO"] = metadata.format(version=pkgver, epoch=epoch, glibc=glibc,
                                       size=sum(map(len, files.values()))).encode()
    package = archive(files, epoch)
    name = f"spokello-desktop-{pkgver}-1-x86_64.pkg.tar.zst"
    digest = ARCH["checksum"](name, package)
    args.out.mkdir(parents=True, exist_ok=True)
    ARCH["write_once"](args.out / name, package)
    ARCH["write_once"](args.out / (name + ".sha256"), digest)
    print(digest.decode().strip())
    print(args.out / name)


if __name__ == "__main__":
    main()
