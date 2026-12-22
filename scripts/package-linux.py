#!/usr/bin/python3 -I
"""Build standalone CLI packages with verified local inputs, without executing an ELF."""
import argparse
import io
import json
import os
from pathlib import Path
import re
import runpy
import shlex
import subprocess
import tarfile
import tempfile

SCRIPTS = Path(__file__).resolve().parent
ROOT = SCRIPTS.parent
TARGET = ROOT / "target"
CARGO = Path.home() / ".cargo/bin/cargo"
ARCH = runpy.run_path(str(SCRIPTS / "package-arch.py"))
REPORT = runpy.run_path(str(SCRIPTS / "dependency-report.py"))
TOOLS = runpy.run_path(str(SCRIPTS / "linux-tools.py"))


def environment(zig, flavor, cpu, triple):
    env = ARCH["cargo_environment"]()
    key = triple.replace("-", "_")
    prefix = key.upper()
    system = zig.parent.parent / flavor / "usr"
    glibc = "2.39" if flavor == "arch" else "2.31"
    env.update(LINUX_ZIG=str(zig), LINUX_RUST_TARGET=triple, LINUX_ZIG_TARGET=f"{cpu}-linux-gnu.{glibc}",
               ZIG_GLOBAL_CACHE_DIR=str(TARGET / "arch-cross/zig-global-cache"),
               ZIG_LOCAL_CACHE_DIR=str(TARGET / "arch-cross/zig-local-cache"),
               CC_SHELL_ESCAPED_FLAGS="1")
    env[f"CC_{key}"] = str(SCRIPTS / "linux-cc.sh")
    env[f"AR_{key}"] = str(SCRIPTS / "linux-ar.sh")
    env[f"CARGO_TARGET_{prefix}_LINKER"] = env[f"CC_{key}"]
    env[f"{prefix}_OPENSSL_STATIC"] = "0"
    env[f"{prefix}_OPENSSL_INCLUDE_DIR"] = str(system / "include")
    libs = system / "lib"
    flags = [f"-ffile-prefix-map={Path.home()}=~", f"-ffile-prefix-map={ROOT}=.",
             "-fsanitize-undefined-strip-path-components=-1"]
    if flavor != "arch":
        libs /= f"{cpu}-linux-gnu"
        flags.append(f"-I{system}/include/{cpu}-linux-gnu")
        # Bookworm's own libssl needs glibc 2.34. Only link to its OpenSSL 3 ABI.
        # The target supplies both shared libraries. Check the ELF imports separately.
        env["CARGO_ENCODED_RUSTFLAGS"] += "\x1f-Clink-arg=-Wl,--allow-shlib-undefined"
    env[f"{prefix}_OPENSSL_LIB_DIR"] = str(libs)
    env[f"CFLAGS_{key}"] = shlex.join(flags)
    return env


def inspect_elf(path, cpu, arch):
    data = path.read_bytes()
    machine, loader = {
        "x86_64": (62, "/lib64/ld-linux-x86-64.so.2"),
        "aarch64": (183, "/lib/ld-linux-aarch64.so.1"),
    }[cpu]
    info = subprocess.check_output(["/usr/bin/objdump", "-p", path], text=True)
    needed = set(re.findall(r"^\s*NEEDED\s+(\S+)", info, re.M))
    soname = 4 if arch else 3
    required = {f"libssl.so.{soname}", f"libcrypto.so.{soname}", "libc.so.6"}
    allowed = required | {Path(loader).name, "libm.so.6", "libpthread.so.0", "libdl.so.2", "librt.so.1"}
    versions = [tuple(map(int, v.split("."))) for v in re.findall(r"\bGLIBC_([\d.]+)", info)]
    if (data[:7] != b"\x7fELF\x02\x01\x01" or data[16:20] != bytes([3, 0, machine, 0])
            or loader.encode() + b"\x00" not in data or not required <= needed <= allowed
            or any(s in info for s in ("RPATH", "RUNPATH", "GLIBC_PRIVATE"))
            or set(re.findall(r"\bOPENSSL_([\d.]+)", info)) != {f"{soname}.0.0"}
            or not versions or max(versions) > (2, 39 if arch else 31)):
        raise SystemExit(f"Unerwartete Architektur oder Bibliotheksanforderung für {path.name}.")
    print(cpu, "GLIBC_" + ".".join(map(str, max(versions))), ", ".join(sorted(needed)), flush=True)
    return data


def build(zig, flavor, cpu, version, provenance):
    triple = f"{cpu}-unknown-linux-gnu"
    arch = flavor == "arch"
    output = TARGET / ("linux-arch" if arch else "linux-gnu")
    env = environment(zig, flavor, cpu, triple)
    if any(p.is_symlink() for p in [output, output / triple, output / triple / "release"]):
        raise SystemExit("Verlinktes Buildverzeichnis.")
    subprocess.run([CARGO, "build", "--locked", "--offline", "--release", "--target", triple,
                    "--target-dir", output, "-p", "whisperless-arch", "--bin", "whisperless"],
                   cwd=ROOT, env=env, check=True)
    binary = inspect_elf(output / triple / "release/whisperless", cpu, arch)
    metadata = json.loads(subprocess.check_output(
        [CARGO, "metadata", "--format-version", "1", "--offline", "--locked", "--filter-platform", triple],
        cwd=ROOT, env=env))
    report = REPORT["inventory"](metadata, "whisperless-arch", triple)
    notices, count = REPORT["notices"](report, metadata, (ROOT / "Cargo.lock").read_text())
    print(f"{report['total']} Rust-Pakete, {count} Hinweisdateien", flush=True)
    info = f"Spokello {version}\n{provenance}\n{triple}\n".encode()
    return ARCH["kit"](binary, notices, info, arch)


def pack_nfpm(folder, nfpm, kind, filename, config, contents, epoch):
    config["contents"] = []
    for index, (name, data) in enumerate(contents.items()):
        src = folder / f"file-{index}"
        src.write_bytes(data)
        mode = 0o755 if name.startswith("usr/bin/") or name == "usr/lib/whisperless/whisper-cli" else 0o644
        config["contents"].append(dict(src=str(src), dst="/" + name, file_info={"mode": mode}))
    manifest = folder / "nfpm.json"
    manifest.write_text(json.dumps(config))
    result = folder / filename
    subprocess.run([nfpm, "pkg", "--config", manifest, "--packager", kind, "--target", result],
                   cwd=folder, env={"SOURCE_DATE_EPOCH": str(epoch)}, check=True, stdout=subprocess.DEVNULL)
    data = result.read_bytes()
    # Convert RPM's cpio and Arch's zstd payload without unpacking paths onto the host.
    if kind == "deb":
        payload = subprocess.check_output(["bsdtar", "-xOf", "-", "data.tar.gz"], input=data)
    else:
        payload = subprocess.check_output(["bsdtar", "--format", "ustar", "-cf", "-", "@-"], input=data)
    pending = contents.copy()
    with tarfile.open(fileobj=io.BytesIO(payload)) as archive:
        for item in archive:
            name = item.name.removeprefix("./")
            if item.isdir() or (kind == "archlinux" and name in {".MTREE", ".PKGINFO"}):
                continue
            mode = 0o755 if name.startswith("usr/bin/") or name == "usr/lib/whisperless/whisper-cli" else 0o644
            if (not item.isfile() or item.uid or item.gid or item.mode != mode
                    or pending.pop(name, None) != archive.extractfile(item).read()):
                raise SystemExit(f"Abweichender Paketinhalt: {name}")
    if pending:
        raise SystemExit(f"Fehlender Paketinhalt: {', '.join(pending)}")
    return data


def package(folder, flavor, cpu, kind, files, version, epoch):
    name = "spokello-cli"
    config = dict(name=name, arch="amd64" if cpu == "x86_64" else "arm64", platform="linux",
                  version_schema="none", version=version.replace("-", "~"), release="1",
                  maintainer="Spokello", license="LicenseRef-Spokello-Private-1.0", section="sound",
                  homepage="https://github.com/richard-skn/spokello",
                  description="Spokello – Kommandozeile für Linux", provides=["whisperless-cli"],
                  conflicts=["whisperless", "spokello"])
    if kind == "archlinux":
        config["conflicts"].append("whisperless-cli")
        config.update(replaces=["whisperless-cli<=0.1.1-1"], version=version.replace("-", ""), archlinux={"packager": "Spokello"},
                      depends=["glibc>=2.39", "openssl>=4", "pipewire-audio", "systemd", "ca-certificates"],
                      recommends=["whisper-cpp", "libsecret", "wl-clipboard>=2.3", "libnotify"])
        filename = f"spokello-cli-{config['version']}-1-{cpu}.pkg.tar.zst"
    elif kind == "deb":
        config["conflicts"].append("whisperless-cli")
        config.update(replaces=["whisperless-cli (<= 0.1.1-1)"], depends=["libc6 (>= 2.31)", "libssl3 | libssl3t64", "pipewire-bin",
                               "systemd", "ca-certificates"],
                      suggests=["libsecret-tools", "wl-clipboard (>= 2.3)", "libnotify-bin"])
        filename = f"spokello-cli_{config['version']}-1_{flavor}.deb"
    else:
        config.update(replaces=["whisperless-cli <= 0.1.1-1"], depends=["glibc >= 2.31", "libssl.so.3()(64bit)", "libcrypto.so.3()(64bit)",
                               "/usr/bin/pw-record", "/usr/bin/loginctl", "ca-certificates"])
        filename = f"spokello-cli-{config['version']}-1.{cpu}.rpm"
    contents = {"usr/bin/whisperless-cli": files["bin/whisperless"],
                "usr/bin/spokello": b'#!/bin/sh\nexec /usr/bin/whisperless-cli "$@"\n'}
    for doc in ("README.md", "Build.txt", "ThirdPartyNotices.txt"):
        contents[f"usr/share/doc/{name}/{doc}"] = files[doc]
    return filename, pack_nfpm(folder, folder / "nfpm", kind, filename, config, contents, epoch)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--preview", action="store_true", help="Arbeitsstand nur unter target/linux-preview prüfen")
    mode.add_argument("--release", action="store_true", help="Nur aus einem sauberen Git-Stand nach dist schreiben")
    parser.add_argument("--fetch", action="store_true", help="Fehlende, festgelegte Werkzeugarchive laden")
    args = parser.parse_args()
    dist = TARGET / "linux-preview" if args.preview else ROOT / "dist"
    if TARGET.is_symlink() or dist.is_symlink():
        raise SystemExit("Verlinktes Zielverzeichnis.")
    rev = None if args.preview else ARCH["revision"]()
    provenance = f"Commit {rev}" if rev else "Unveröffentlichter Arbeitsstand · kein Release"
    version = ARCH["version"]() + ("-preview" if args.preview else "")
    epoch = subprocess.check_output(["git", "show", "-s", "--format=%ct", "HEAD"], cwd=ROOT, text=True).strip()
    TARGET.mkdir(exist_ok=True)
    results = {}
    with tempfile.TemporaryDirectory(prefix="linux-stage-", dir=TARGET) as work:
        folder = Path(work)
        zig = TOOLS["prepare"](folder, args.fetch)
        for flavor, cpu in [("amd64", "x86_64"), ("arm64", "aarch64"), ("arch", "x86_64")]:
            files = build(zig, flavor, cpu, version, provenance)
            platform = "Arch" if flavor == "arch" else "Linux"
            base = f"Spokello-{version}-{platform}-{cpu}"
            results[base + ".tar.gz"] = ARCH["pack"](base, files)
            for kind in (["archlinux"] if flavor == "arch" else ["deb", "rpm"]):
                name, body = package(folder, flavor, cpu, kind, files, version, epoch)
                results[name] = body
    if rev and ARCH["revision"]() != rev:
        raise SystemExit("Git-Stand während des Builds verändert.")
    dist.mkdir(exist_ok=True)
    if args.preview:
        dist = Path(tempfile.mkdtemp(prefix="check-", dir=dist))
    for name, data in results.items():
        digest = ARCH["checksum"](name, data)
        ARCH["write_once"](dist / name, data)
        ARCH["write_once"](dist / (name + ".sha256"), digest)
        print(digest.decode().strip())
    print(dist.relative_to(ROOT))


if __name__ == "__main__":
    main()
