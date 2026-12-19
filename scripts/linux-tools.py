"""Pinned inputs for cross-building the private Linux CLI on Apple Silicon."""
import hashlib
from pathlib import Path
import subprocess

TARGET = Path(__file__).resolve().parents[1] / "target"
TOOLS = TARGET / "linux-tools"
ARCH = TARGET / "arch-cross"
ZIG = "zig-aarch64-macos-0.17.1"
NFPM = "nfpm_2.48.0_Darwin_arm64.tar.gz"
# The Arch build already caches these two signed archives under arch-cross.
INPUTS = {
    ARCH / "zig.tar.xz": (
        f"https://ziglang.org/download/0.17.1/{ZIG}.tar.xz",
        "75f1bc7a1e9852f17ec9a0c1895f767c4ec56d46bc8a834920eece1d0359dd8d"),
    ARCH / "openssl.pkg.tar.zst": (
        "https://archive.archlinux.org/packages/o/openssl/openssl-4.1.1-1-x86_64.pkg.tar.zst",
        "bcacca8db9a301e33791efa8405daddec9de78c3b046b9633d5d1516b1aa0dd1"),
    TOOLS / NFPM: (
        f"https://github.com/goreleaser/nfpm/releases/download/v2.48.0/{NFPM}",
        "ae23377895437b18d4727b362e7ec4c2d38295eb9adf96008e0cbc813038df81"),
}
# Debian 12.15, bookworm/main. Digests from the signed Release -> Packages.xz.
for package, digest in {
    "libssl-dev_3.0.20-1~deb12u2_amd64.deb": "43ef5c109056b1507a0972631ee8292e727029aeda1516b4672cb041730ae3af",
    "libssl3_3.0.20-1~deb12u2_amd64.deb": "89be24b41bff568ee6e7caf5680a3d808e80315ed92e407056ce0fa7a5bda025",
    "libssl-dev_3.0.20-1~deb12u2_arm64.deb": "c6941a83bebd83d2a1cd2db56418062d8f48b3200786aacafa194b75a93a3702",
    "libssl3_3.0.20-1~deb12u2_arm64.deb": "a256e03cc3abd7243ac5c6ee91a9deb56478221ef0d3c2b0748551e13140c0bf",
}.items():
    INPUTS[TOOLS / package] = ("https://deb.debian.org/debian/pool/main/o/openssl/" + package, digest)


def prepare(folder, fetch):
    for path, (url, expected) in INPUTS.items():
        if path.is_symlink() or path.parent.is_symlink():
            raise SystemExit("Verlinkter Build-Eingang.")
        path.parent.mkdir(exist_ok=True)
        download = not path.exists()
        if download:
            if not fetch:
                raise SystemExit(f"{path.name} fehlt. Zum gezielten Laden --fetch ergänzen.")
            data = subprocess.check_output([
                "/usr/bin/curl", "-q", "--fail", "--silent", "--show-error", "--location",
                "--proto", "=https", "--proto-redir", "=https", "--max-filesize", "64000000", url])
        elif path.is_file() and path.stat().st_size <= 64000000:
            data = path.read_bytes()
        else:
            raise SystemExit(f"Unbekannter Eingang {path.name}.")
        if hashlib.sha256(data).hexdigest() != expected:
            raise SystemExit(f"Falsche Prüfsumme für {path.name}.")
        if download:
            with path.open("xb") as out:
                out.write(data)
        # Only unpack the bytes we just hashed. No system install or package hooks.
        dest, members = folder, []
        if path.name.endswith(".deb"):
            dest = folder / path.stem.split("_")[-1]
            data = subprocess.check_output(["/usr/bin/tar", "-xOf", "-", "data.tar.xz"], input=data)
        elif path.name == "openssl.pkg.tar.zst":
            dest = folder / "arch"
            members = ["usr/include", "usr/lib"]
        elif path.name == NFPM:
            members = ["nfpm"]
        dest.mkdir(exist_ok=True)
        subprocess.run(["/usr/bin/tar", "-xf", "-", "-C", dest, *members], input=data, check=True)
    return folder / ZIG / "zig"
