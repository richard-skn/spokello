#!/usr/bin/python3 -I
"""Package the native x86_64 GTK application with its MSYS2 UCRT64 runtime."""
import argparse
import gettext
import io
import os
from pathlib import Path
import plistlib
import re
import runpy
import shutil
import struct
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
DESKTOP = runpy.run_path(str(ROOT / "scripts/package-desktop-arch.py"))
read_input = DESKTOP["read_input"]
ARCHIVE = DESKTOP["ARCH"]
TRIPLE = "x86_64-pc-windows-gnu"
EXE = "whisperless-gtk.exe"
MCP = "spokello-mcp.exe"
LEGACY_MCP = "whisperless-mcp.exe"
HELPER = "whisper-cli.exe"
PACKAGING = ROOT / "linux/packaging/windows"
# Only OS imports are exempt. Never take system DLLs from a build directory.
SYSTEM = set("""
advapi32.dll bcrypt.dll bcryptprimitives.dll cfgmgr32.dll combase.dll comctl32.dll comdlg32.dll
crypt32.dll d3d11.dll d3d12.dll dcomp.dll dnsapi.dll dwmapi.dll dwrite.dll dxgi.dll
gdi32.dll gdiplus.dll hid.dll imm32.dll iphlpapi.dll kernel32.dll msimg32.dll msvcrt.dll
ncrypt.dll ntdll.dll ole32.dll oleaut32.dll opengl32.dll propsys.dll rpcrt4.dll secur32.dll setupapi.dll
shcore.dll shell32.dll shlwapi.dll ucrtbase.dll user32.dll userenv.dll usp10.dll winhttp.dll
winmm.dll winspool.drv ws2_32.dll wtsapi32.dll
""".split())
HELPER_SYSTEM = {"kernel32.dll", "advapi32.dll"} | {
    f"api-ms-win-crt-{module}-l1-1-0.dll" for module in (
        "convert", "environment", "filesystem", "heap", "locale", "math", "multibyte",
        "private", "runtime", "stdio", "string", "time", "utility")
}


def verify_pe(path, data, *, console=False):
    if data[:2] != b"MZ" or len(data) < 64:
        raise SystemExit(f"Keine Windows-Datei: {path.name}")
    offset = struct.unpack_from("<I", data, 60)[0]
    if (len(data) < offset + 264 or data[offset:offset + 6] != b"PE\0\0\x64\x86"
            or data[offset + 24:offset + 26] != b"\x0b\x02"):
        raise SystemExit(f"Erwartet wird PE32+ für x86_64: {path.name}")
    flags = struct.unpack_from("<H", data, offset + 22)[0]
    dll = path.suffix.lower() == ".dll"
    subsystem = struct.unpack_from("<H", data, offset + 92)[0]
    if (not flags & 2 or bool(flags & 0x2000) != dll
            or (not dll and subsystem != (3 if console else 2))):
        raise SystemExit(f"Falscher Windows-Programmtyp: {path.name}")
    # A delay-import table needs a separate dependency check.
    if data[offset + 240:offset + 248] != bytes(8):
        raise SystemExit(f"Verzögert geladene DLLs gesondert prüfen: {path.name}")


def imports(path, data, *, console=False):
    verify_pe(path, data, console=console)
    dump = subprocess.check_output(["objdump", "-p", path.resolve()], env=dict(os.environ, LC_ALL="C"))
    names = {name.decode("ascii").lower() for name in re.findall(rb"DLL Name:\s+(\S+)", dump)}
    if not names or any(not re.fullmatch(r"[a-z0-9_+.-]+\.(dll|drv)", n) for n in names):
        raise SystemExit(f"Nicht prüfbare DLL-Verweise: {path.name}")
    if console:
        return names - HELPER_SYSTEM
    return {n for n in names - SYSTEM if not n.startswith("api-ms-win-")}


def local_whisper(folder):
    if folder.is_symlink():
        raise SystemExit("Verlinkter Whisper-Ordner.")
    files = {name: read_input(folder / name) for name in (HELPER, "WhisperNotices.txt")}
    checksums = b"".join(ARCHIVE["checksum"](name, data) for name, data in files.items())
    if read_input(folder / "SHA256SUMS") != checksums:
        raise SystemExit("Abweichende Whisper-Prüfsummen.")
    cli = files[HELPER]
    if (imports(folder / HELPER, cli, console=True)
            or b"whisper.cpp version: %s" not in cli or b"\x001.9.6\x00" not in cli):
        raise SystemExit("Falscher Whisper-Helfer oder zusätzliche DLLs.")
    if not all(label in files["WhisperNotices.txt"] for label in (
            b"whisper.cpp 1.9.6", b"The ggml authors", b"OpenAI", b"David Reid", b"Sean Barrett",
            b"Zig contributors", b"mingw-w64 project", b"LLVM Exceptions")):
        raise SystemExit("Die Whisper-Lizenzhinweise sind unvollständig.")
    return files


def binaries(exe, runtime, version, mcp=None):
    files = {EXE: read_input(exe)}
    needed = imports(exe, files[EXE])
    expected = rb"Spokello/" + re.escape(version.encode()) + rb"(?![0-9.+-])"
    if "libgtk-4-1.dll" not in needed or not re.search(expected, files[EXE]):
        raise SystemExit("Falsche Programmversion oder GTK fehlt.")
    if mcp:
        files[MCP] = read_input(mcp)
        extra = imports(mcp, files[MCP], console=True) - SYSTEM
        if (b"spokello-mcp " + version.encode() + b"\n" not in files[MCP]
                or b"spokello_dictionary_propose" not in files[MCP]):
            raise SystemExit("Falscher MCP-Helfer oder andere Version.")
        files[LEGACY_MCP] = files[MCP]  # Existing local client configurations.
        needed.update(n for n in extra if not n.startswith("api-ms-win-"))
    installed = {p.name.lower(): p for p in (runtime / "bin").glob("*.dll")}
    while needed:
        name = needed.pop()
        if name in files:
            continue
        if name not in installed:
            raise SystemExit(f"Unaufgelöste DLL: {name}")
        files[name] = read_input(installed[name])
        needed.update(imports(installed[name], files[name]))
    return files


def product_details(data, version, build):
    # Reject a cross-build that skipped windres. String values follow each
    # UTF-16 key at the next DWORD boundary in the VERSIONINFO resource.
    for key, text in (("ProductName", "Spokello"), ("FileDescription", "Spokello"),
                      ("FileVersion", f"{version.split('-')[0]}.{build}"), ("ProductVersion", version)):
        label = (key + "\0").encode("utf-16le")
        value = (text + "\0").encode("utf-16le")
        if not any(label + pad + value in data for pad in (b"", b"\0\0")):
            raise SystemExit(f"Fehlende oder falsche Windows-Dateieigenschaft {key}. WINDRES prüfen.")


def notices(path, runtime, tmp):
    if not path:
        path = tmp / "rust.txt"
        subprocess.run([sys.executable, "-I", ROOT / "scripts/desktop-notices.py",
                        "--target", TRIPLE, "--out", path], cwd=ROOT, check=True)
    data = read_input(path)
    if TRIPLE.encode() not in data or b"gtk4 " not in data or b"gtk4-layer-shell " in data:
        raise SystemExit("Ungültiger Lizenzbericht für Windows.")
    body = bytearray(data)
    body.extend(b"\n\n" + read_input(ROOT / "macOS/Resources/Providers/LICENSE.txt"))
    body.extend(b"\n\nGTK for Windows - MSYS2 UCRT64\nhttps://packages.msys2.org/\n"
                b"Toolkit translations: GTK, GLib and GdkPixbuf (see gtk4, glib2 and gdk-pixbuf2 below)\n"
                b"Adwaita icons: GNOME Project https://www.gnome.org/\n"
                b"GStreamer, gst-plugins-base, gst-plugins-bad-libs: LGPL-2.1-or-later\n"
                b"https://gstreamer.freedesktop.org/ (see glib2/COPYING for LGPL 2.1)\n")
    licenses = runtime / "share/licenses"
    for package in """
        adwaita-icon-theme brotli bzip2 cairo expat fontconfig freetype fribidi gdk-pixbuf2
        gettext-runtime glib2 graphene graphite2 gtk4 harfbuzz hicolor-icon-theme jbigkit lerc
        libdatrie libdeflate libepoxy libffi libgcc libiconv libjpeg-turbo libpng libstdc++
        libthai libtiff libwebp libwinpthread lzo2 nsis orc pango pcre2 pixman vulkan-loader xz zlib zstd
    """.split():
        sources = sorted(p for p in (licenses / package).rglob("*") if p.is_file())
        if not sources:
            raise SystemExit(f"Fehlender Lizenzhinweis: {package}")
        for source in sources:
            text = read_input(source)
            try:
                text.decode("utf-8")
            except UnicodeDecodeError:
                text = text.decode("latin-1").encode()
            body.extend(f"\n\n--- {source.relative_to(licenses).as_posix()} ---\n".encode() + text)
    return bytes(body)


def icons(tmp):
    # ICO supports PNG frames. Reuse the same mark as the desktop, including its alpha channel.
    sizes = (16, 24, 32, 48, 64, 128, 256)
    files = {}
    index = bytearray(struct.pack("<HHH", 0, 1, len(sizes)))
    images = bytearray()
    for size in sizes:
        svg = ROOT / "linux/icons" / ("spokello-mini.svg" if size <= 32 else "spokello.svg")
        png = tmp / f"{size}.png"
        if sys.platform == "darwin":
            command = ["sips", "-s", "format", "png", svg, "-Z", str(size), "--out", png]
        else:
            command = ["rsvg-convert", "-w", str(size), "-h", str(size), "-o", png, svg]
        subprocess.run(command, check=True, stdout=subprocess.DEVNULL)
        data = read_input(png)
        if data[:8] != b"\x89PNG\r\n\x1a\n" or struct.unpack_from(">II", data, 16) != (size, size):
            raise SystemExit("Ungültiger Symbolexport.")
        index.extend(struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32, len(data),
                                 6 + 16 * len(sizes) + len(images)))
        images.extend(data)
        if size <= 32 or size == 256:
            files[f"share/icons/hicolor/{size}x{size}/apps/app.whisperless.Desktop.png"] = data
    files["Spokello.ico"] = bytes(index + images)
    files["Whisperless.ico"] = files["Spokello.ico"]  # Previously pinned shortcuts.
    return files


def read_toolkit_catalog(path):
    # Some upstream GTK translations include the editor's local working directory.
    # Only replace a unique gettext header, keeping every MO offset intact.
    if path.is_symlink() or not path.is_file() or not 0 < path.stat().st_size <= 4 * 1024 * 1024:
        raise SystemExit(f"Fehlender oder ungültiger Sprachkatalog: {path.name}")
    data = path.read_bytes()
    if b"X-Poedit-Basepath: /Users/" not in data:
        return read_input(path)
    try:
        catalog = gettext.GNUTranslations(io.BytesIO(data))
    except (OSError, ValueError, LookupError, struct.error):
        raise SystemExit(f"Ungültiger Sprachkatalog: {path.name}") from None
    base = catalog.info().get("x-poedit-basepath", "")
    line = b"X-Poedit-Basepath: " + base.encode()
    if (not base.startswith("/Users/") or line not in catalog.gettext("").encode().splitlines()
            or data.count(line) != 1):
        raise SystemExit(f"Unerwarteter lokaler Pfad in {path.name}.")
    with tempfile.TemporaryDirectory() as directory:
        copy = Path(directory) / path.name
        copy.write_bytes(data.replace(line, b"X-Poedit-Basepath: .".ljust(len(line))))
        return read_input(copy)


def toolkit_catalogs(runtime):
    # The application catalogs are compiled into the EXE. GTK's standard text
    # menus use the system locale and fall back to their built-in English.
    files = {}
    for locale in ("de", "es", "fr", "it", "pt", "pt_BR", "zh_CN", "zh_SG", "ja"):
        for catalog in ("gtk40", "glib20", "gdk-pixbuf"):
            name = f"share/locale/{locale}/LC_MESSAGES/{catalog}.mo"
            path = runtime / name
            # Retain the required Alpha 9 payload. Additional catalogs vary by MSYS2 build.
            if locale == "de" or path.exists():
                files[name] = read_toolkit_catalog(path)
    return files


def resources(runtime, tmp):
    files = icons(tmp)
    schemas = tmp / "schemas"
    schemas.mkdir()
    for path in (runtime / "share/glib-2.0/schemas").glob("org.gtk.gtk4.*.gschema.xml"):
        (schemas / path.name).write_bytes(read_input(path))
    subprocess.run(["glib-compile-schemas", "--strict", schemas], check=True)
    compiled = read_input(schemas / "gschemas.compiled")
    if b"org.gtk.gtk4.Settings.FileChooser" not in compiled:
        raise SystemExit("GTK-Schema für die Dateiauswahl fehlt.")
    files["share/glib-2.0/schemas/gschemas.compiled"] = compiled
    for name in ("share/icons/Adwaita/index.theme", "share/icons/hicolor/index.theme",
                 "share/libthai/thbrk.tri", "etc/fonts/fonts.conf"):
        files[name] = read_input(runtime / name)
    files.update(toolkit_catalogs(runtime))
    for path in (runtime / "etc/fonts/conf.d").glob("[0-9][0-9]-*.conf"):
        files[path.relative_to(runtime).as_posix()] = read_input(path)
    names = {i for p in (ROOT / "linux/src").rglob("*.rs")
             for i in re.findall(r'"([a-z0-9-]+-symbolic)"', p.read_text(encoding="utf-8"))}
    # Keep Alpha 8's four remaining stock icons in the known payload. The updater
    # can then clean the old installation without recursively deleting user files.
    names.update({"network-server-symbolic", "preferences-system-notifications-symbolic",
                  "security-high-symbolic", "system-search-symbolic"})
    for path in (runtime / "share/icons/Adwaita/symbolic").glob("*/*.svg"):
        if path.stem in names:
            files[path.relative_to(runtime).as_posix()] = read_input(path)
            names.remove(path.stem)
    if names:
        raise SystemExit(f"Fehlende GTK-Symbole: {sorted(names)}")
    return files


def payload(tmp, files):
    # Generate uninstall instructions at build time. Never interpret an installed path list.
    # Alpha shipped only the German toolkit catalogs, the 256px app icon
    # and neither MCP name. New paths in its backup can belong to the user.
    added = {MCP, LEGACY_MCP, "Spokello.ico"} | {
        f"share/icons/hicolor/{size}x{size}/apps/app.whisperless.Desktop.png" for size in (16, 24, 32)
    }
    new_icons = {"accessories-dictionary-symbolic.svg", "edit-find-symbolic.svg",
                 "go-next-symbolic.svg", "view-more-symbolic.svg", "web-browser-symbolic.svg"}
    added.update(name for name in files
                 if (name.startswith("share/locale/") and not name.startswith("share/locale/de/"))
                 or (name.startswith("share/icons/Adwaita/symbolic/")
                     and Path(name).name in new_icons))
    # Only clean a path in a backup if that build already shipped it.
    first_build = {name: 10 for name in added}
    first_build["share/icons/Adwaita/symbolic/ui/window-close-symbolic.svg"] = 12
    first_build["share/icons/Adwaita/symbolic/status/dialog-information-symbolic.svg"] = 13
    folders = {"": 0}
    for name, data in files.items():
        if not re.fullmatch(r"[A-Za-z0-9_+.-]+(?:/[A-Za-z0-9_+.-]+)*", name) or ".." in name:
            raise SystemExit("Ungültiger Paketpfad.")
        path = tmp / "payload" / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        since = first_build.get(name, 0)
        for parent in Path(name).parents:
            if parent != Path("."):
                folder = str(parent).replace("/", "\\")
                folders[folder] = min(since, folders.get(folder, since))
    lines = ["!macro CheckFolders ROOT ERROR"]
    for folder in sorted(folders):
        suffix = "\\" + folder if folder else ""
        lines.append('  !insertmacro CheckFolder "${ROOT}' + suffix + '" ${ERROR}')
    lines.extend(["!macroend", "!macro RemoveFiles ROOT"])
    for since in sorted({0, *first_build.values()}, reverse=True):
        if since:
            lines.extend(['  ${If} "${ROOT}" != "$Backup"', f'  ${{OrIf}} $OldBuild >= {since}'])
        for name in sorted(files):
            if first_build.get(name, 0) == since:
                lines.append('    Delete "${ROOT}\\' + name.replace("/", "\\") + '"')
        for folder in sorted(folders, reverse=True):
            if folder and folders[folder] == since:
                lines.append('    RMDir "${ROOT}\\' + folder + '"')
        if since:
            lines.append("  ${EndIf}")
    lines.append("!macroend")
    (tmp / "payload.nsh").write_text("\n".join(lines) + "\n", encoding="utf-8")


def package(tmp, files, version, build):
    payload(tmp, files)
    (tmp / "setup.nsi").write_bytes(read_input(PACKAGING / "setup.nsi"))
    (tmp / "languages.nsh").write_bytes(read_input(PACKAGING / "languages.nsh"))
    option = "/" if os.name == "nt" else "-"
    subprocess.run(["makensis", option + "NOCONFIG", option + "WX", option + "V2",
                    option + f"DVERSION={version}", option + f"DBUILD={build}",
                    option + f"DNUMERIC={version.split('-')[0]}.{build}", "setup.nsi"],
                   cwd=tmp, check=True)
    setup = read_input(tmp / "Spokello.exe")
    verify_pe(tmp / "Spokello.exe", setup)
    if b"NullsoftInst" not in setup:
        raise SystemExit("Kein NSIS-Setup.")
    check = tmp / "check"
    tool = shutil.which("7zz") or shutil.which("7z") or "7zz"
    subprocess.run([tool, "x", "-y", "-o" + str(check), "Spokello.exe"], cwd=tmp,
                   check=True, stdout=subprocess.DEVNULL)
    # 7-Zip names the folder after NSIS's variable slot, e.g. $_40_ for $Stage.
    folders = [p.parent for p in check.rglob(EXE)]
    if len(folders) != 1:
        raise SystemExit("Die Programmdateien im NSIS-Paket sind nicht eindeutig.")
    directory = folders[0]
    uninstaller = directory / "Uninstall.exe"
    verify_pe(uninstaller, read_input(uninstaller))
    extracted = {p.relative_to(directory).as_posix(): p for p in directory.rglob("*") if p.is_file()}
    for name, data in files.items():
        if name not in extracted or extracted[name].read_bytes() != data:
            raise SystemExit(f"Abweichende Paketdatei: {name}")
    extra = set(extracted) - set(files) - {"Uninstall.exe"}
    if extra:
        raise SystemExit(f"Unerwartete Dateien im Setup: {extra}")
    return setup


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--gtk", required=True, type=Path, help="Vorgebautes spokello-gtk.exe")
    parser.add_argument("--mcp", type=Path, help="Vorgebautes spokello-mcp.exe für lokale Freigaben")
    parser.add_argument("--runtime", type=Path, required=True, help="MSYS2 UCRT64 mit GTK 4")
    parser.add_argument("--notices", type=Path, help="Geprüfte Rust-Hinweise für Windows")
    parser.add_argument("--local-whisper", type=Path, help="Ausgabe von build-local-whisper-windows.sh")
    parser.add_argument("--out", type=Path, default=ROOT / "target/windows-desktop")
    args = parser.parse_args()
    if args.out.is_symlink() or args.out.parent.is_symlink() or args.runtime.is_symlink():
        parser.error("Verlinktes Paketverzeichnis.")
    version = ARCHIVE["version"]()
    info = plistlib.loads((ROOT / "macOS/Resources/Info.plist").read_bytes())
    build = int(info["CFBundleVersion"])
    if (not 0 < build <= 65535 or version.split("-")[0] != info["CFBundleShortVersionString"]
            or f'version = "{version}"' not in (ROOT / "linux/Cargo.toml").read_text()
            or not re.search(rf"const BUILD:\s*u32\s*=\s*{build};", (ROOT / "linux/src/main.rs").read_text())):
        parser.error("Desktop- und Update-Versionen stimmen nicht überein.")
    with tempfile.TemporaryDirectory() as directory:
        tmp = Path(directory)
        files = binaries(args.gtk, args.runtime, version, args.mcp)
        product_details(files[EXE], version, build)
        if args.local_whisper:
            files.update(local_whisper(args.local_whisper))
        files.update(resources(args.runtime, tmp))
        files["ThirdPartyNotices.txt"] = notices(args.notices, args.runtime, tmp)
        files["LICENSE.txt"] = read_input(ROOT / "LICENSE")
        files["Whisperless.version"] = version.encode("ascii")
        setup = package(tmp, files, version, build)
    name = f"Spokello-{version}-windows-x86_64.exe"
    digest = ARCHIVE["checksum"](name, setup)
    args.out.mkdir(parents=True, exist_ok=True)
    ARCHIVE["write_once"](args.out / name, setup)
    ARCHIVE["write_once"](args.out / (name + ".sha256"), digest)
    print(f"{len(files)} geprüfte Dateien, davon {sum(n.endswith('.dll') for n in files)} DLLs")
    print(digest.decode().strip())
    print(args.out / name)


if __name__ == "__main__":
    main()
