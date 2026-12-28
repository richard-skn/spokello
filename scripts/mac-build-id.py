#!/usr/bin/python3 -I
"""Identify the Mac build inputs without shipping a private commit, author or path."""
from hashlib import sha256
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
INPUTS = (
    "Cargo.toml", "Cargo.lock", "rust-toolchain.toml", ".cargo/config.toml", "LICENSE",
    "crates/*/Cargo.toml", "crates/*/src/**/*.rs", "crates/*/build.rs", "crates/*/src/**/*.sql",
    "updates/publisher.b64", "macOS/Bridge.h", "macOS/*/*.swift", "macOS/Resources/Info.plist",
    "macOS/Resources/Providers/*.svg", "macOS/Resources/Providers/LICENSE.txt",
    "macOS/Resources/Localization/*.json", "macOS/Resources/*.lproj/InfoPlist.strings", "locales/errors/*.json",
    "locales/release.json",
    "scripts/build.sh", "scripts/mac-build-id.py", "scripts/build-local-whisper.sh",
    "scripts/mac-signing.sh", "macOS/Resources/Spokello.entitlements",
    "scripts/icon.swift", "scripts/installer-copy.swift", "scripts/dependency-report.py",
)

digest = sha256()
for path in sorted({item for pattern in INPUTS for item in ROOT.glob(pattern)}):
    if path.is_symlink() or not path.is_file():
        raise SystemExit("Ungültige Build-Eingabe.")
    digest.update(path.relative_to(ROOT).as_posix().encode("utf-8") + b"\0")
    digest.update(sha256(path.read_bytes()).digest())
print("Quellstand SHA-256 " + digest.hexdigest())
