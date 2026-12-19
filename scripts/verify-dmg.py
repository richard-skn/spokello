#!/usr/bin/python3 -I
"""Verify the Finder metadata of a read-only Whisperless disk image."""
import argparse
import plistlib
import stat
import struct
import subprocess
from pathlib import Path


def require(valid, field):
    if not valid:
        raise SystemExit("Whisperless · Ungültiges Installationsabbild: " + field)


def verify(volume, classic):
    info = plistlib.loads(subprocess.check_output(["/usr/sbin/diskutil", "info", "-plist", volume]))
    require(info.get("VolumeName") == "Whisperless Setup" and info.get("WritableVolume") is False, "Volume")
    background = volume / ".background.tiff"
    store = volume / ".DS_Store"
    require(stat.S_ISREG(background.lstat().st_mode) and stat.S_ISREG(store.lstat().st_mode), "Dateityp")
    dimensions = subprocess.check_output(
        ["/usr/bin/sips", "-g", "pixelWidth", "-g", "pixelHeight", background], text=True
    ).splitlines()
    require([row.strip() for row in dimensions[-2:]] == ["pixelWidth: 1280", "pixelHeight: 988"], "Hintergrund")

    # The writer in dmg-art.swift uses one directory block and one leaf.
    positions = {"Applications": 474, "Whisperless.app": 151} if classic else {"Whisperless installieren.app": 320}
    count = len(positions) + 4
    require(store.stat().st_size == 16388, "Dateigröße")
    data = store.read_bytes()
    require(struct.unpack_from(">5I", data) == (1, 0x42756431, 2048, 2048, 2048), "Bud1")
    require(struct.unpack_from(">5I", data, 36) == (2, 0, count, 1, 4096), "Verzeichnis")
    require(struct.unpack_from(">5I", data, 2052) == (3, 0, 2059, 37, 8205), "Blocktabelle")
    require(struct.unpack_from(">IB4sI", data, 3084) == (1, 4, b"DSDB", 1), "DSDB")
    require(struct.unpack_from(">II", data, 8196) == (0, count), "Einträge")
    offset = 8204

    def record(key, name="."):
        nonlocal offset
        prefix = struct.pack(">I", len(name)) + name.encode("utf-16-be") + key.encode("ascii")
        require(data.startswith(prefix, offset), key)
        offset += len(prefix)
        length = 4
        if key.endswith("blob"):
            length = struct.unpack_from(">I", data, offset)[0]
            offset += 4
        require(offset + length <= 8196 + 4096, key)
        offset += length
        return data[offset - length:offset]

    window = plistlib.loads(record("bwspblob"))
    require(window.get("WindowBounds") == "{{240, 155}, {640, 494}}", "Fenster")
    require(record("icvltype") == b"icnv", "Ansicht")
    view = plistlib.loads(record("icvpblob"))
    require(view.get("arrangeBy") == "none" and view.get("iconSize") == 112, "Symbolgröße")
    alias = view.get("backgroundImageAlias")
    require(view.get("backgroundType") == 2 and isinstance(alias, bytes) and len(alias) > 150, "Alias")
    require(int.from_bytes(alias[4:6], "big") == len(alias) and alias.endswith(b"\xff\xff\0\0"), "Aliaslänge")
    require(alias[42:46] == b"H+\0\0" and int.from_bytes(alias[114:118], "big") == background.stat().st_ino,
            "HFS+-Dateinummer")
    for index, name in ((10, info["VolumeName"]), (50, background.name)):
        require(alias[index] == len(name) and alias.startswith(name.encode(), index + 1), "Aliasziel")
    require(record("vSrnlong") == struct.pack(">I", 1), "Ansichtsversion")
    for name, x in positions.items():
        require(record("Ilocblob", name) == struct.pack(">4I", x, 218, 0xffffffff, 0xffff0000), "Symbolposition")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("volume", type=Path)
    parser.add_argument("--classic", action="store_true")
    args = parser.parse_args()
    try:
        verify(args.volume, args.classic)
    except (OSError, ValueError, AttributeError, subprocess.CalledProcessError, plistlib.InvalidFileException):
        raise SystemExit("Whisperless · Die Finder-Metadaten sind nicht lesbar.") from None
