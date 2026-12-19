#!/usr/bin/python3 -I
"""Pass rustc's Cortex-A53 erratum fix to Zig's LLD, preserving Zig's glibc selection."""
import os
from pathlib import Path
import subprocess
import sys

zig = os.environ["LINUX_ZIG"]
args = sys.argv[1:]
output = args[args.index("-o") + 1]
# Zig 0.17.1's cc driver rejects --fix-cortex-a53-843419. Its own ld.lld
# supports it. Reuse the exact linker invocation, without executing a shell.
probe = subprocess.run([zig, "cc", "-target", os.environ["LINUX_ZIG_TARGET"], "-v", *args],
                       stderr=subprocess.PIPE, text=True)
if probe.returncode:
    sys.stderr.write(probe.stderr)
    sys.exit(probe.returncode)
commands = [line for line in probe.stderr.splitlines()
            if line.startswith("ld.lld ") and f" -o {output} " in line]
if len(commands) != 1 or " -m aarch64linux -pie " not in commands[0]:
    sys.exit("Unerwarteter ARM64-Linkeraufruf.")
command = commands[0]
# Zig prints paths literally, even when the checkout contains spaces.
for path in (str(Path(__file__).resolve().parents[1]), str(Path.home())):
    command = command.replace(path, path.replace(" ", "\x00"))
link = [arg.replace("\x00", " ") for arg in command.split()]
if link[link.index("-o") + 1] != output:
    sys.exit("Abweichender ARM64-Ausgabepfad.")
os.execv(zig, [zig, *link, "--fix-cortex-a53-843419"])
