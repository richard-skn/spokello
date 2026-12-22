#!/usr/bin/python3 -I
"""Build local x86_64 GTK packages for Debian and Fedora with OpenSSL 3."""
import argparse
from pathlib import Path
import runpy
import shutil
import tempfile

SCRIPTS = Path(__file__).resolve().parent
DESKTOP = runpy.run_path(str(SCRIPTS / "package-desktop-arch.py"))
LINUX = runpy.run_path(str(SCRIPTS / "package-linux.py"))
ARCH = DESKTOP["ARCH"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    args, version, epoch, files, glibc = DESKTOP["desktop_inputs"](parser, arch=False)
    nfpm = shutil.which("nfpm")
    if not nfpm or not shutil.which("bsdtar"):
        parser.error("Für DEB und RPM werden nFPM und bsdtar im PATH benötigt.")
    common = dict(name="spokello", arch="amd64", platform="linux", version_schema="none",
                  version=version.replace("-", "~"), release="1", maintainer="Spokello", license="LicenseRef-Spokello-Private-1.0",
                  homepage="https://github.com/richard-skn/spokello",
                  section="sound", conflicts=["whisperless-cli", "spokello-cli"],
                  description="Spokello – Diktat, Notizen und Meetings mit GTK 4, Hintergrunddienst und CLI")
    deb = dict(common, provides=["whisperless"], replaces=["whisperless (<= 0.1.1-1)"], depends=[
        f"libc6 (>= {glibc})", "libgcc-s1", "libssl3t64", "ca-certificates", "libcairo2",
        "libglib2.0-0t64", "libgtk-4-1 (>= 4.12)", "libgtk4-layer-shell0 (>= 1.0)",
        "adwaita-icon-theme", "pipewire-bin", "systemd", "dbus-user-session", "at-spi2-core", "libsecret-tools", "libnotify-bin",
    ], recommends=["xdg-desktop-portal", "librsvg2-common"], suggests=["wl-clipboard (>= 2.3)"])
    deb["conflicts"] = [*common["conflicts"], "whisperless"]
    rpm = dict(common, provides=["whisperless"], replaces=["whisperless <= 0.1.1-1"], depends=[
        f"glibc >= {glibc}", "libgcc", "libssl.so.3()(64bit)", "libcrypto.so.3()(64bit)",
        "ca-certificates", "cairo", "glib2", "gtk4 >= 4.12", "gtk4-layer-shell >= 1.0",
        "adwaita-icon-theme", "librsvg2", "pipewire-utils", "systemd", "dbus", "at-spi2-core", "libsecret", "libnotify",
    ], recommends=["xdg-desktop-portal"], suggests=["wl-clipboard >= 2.3"])
    with tempfile.TemporaryDirectory() as tmp:
        for kind, name, config in [
            ("deb", f"spokello-desktop_{version}-1_amd64.deb", deb),
            ("rpm", f"spokello-desktop-{version}-1.x86_64.rpm", rpm),
        ]:
            files["usr/share/whisperless/package-format"] = (kind + "\n").encode("ascii")
            package = LINUX["pack_nfpm"](Path(tmp), Path(nfpm).resolve(), kind, name, config, files, epoch)
            digest = ARCH["checksum"](name, package)
            args.out.mkdir(parents=True, exist_ok=True)
            ARCH["write_once"](args.out / name, package)
            ARCH["write_once"](args.out / (name + ".sha256"), digest)
            print(digest.decode().strip())
            print(args.out / name)


if __name__ == "__main__":
    main()
