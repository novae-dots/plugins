#!/usr/bin/env python3
"""Copies a file from a mounted phone into the user's download folder, telling its progress.

    copy-download.py <file>

Prints DEST:<path> once it has a place to put it, PROG:<0..1> as it goes and DONE:<path> at the end.
A copy that fails, or is stopped, takes what it had written with it.
"""

import os
import signal
import subprocess
import sys
from pathlib import Path


def download_folder() -> Path:
    home = Path.home()
    if configured := os.environ.get("XDG_DOWNLOAD_DIR"):
        return Path(configured).expanduser()

    try:
        asked = subprocess.run(["xdg-user-dir", "DOWNLOAD"], capture_output=True, text=True, timeout=5).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        asked = ""
    # It answers with the home folder when it has nothing set
    if asked and Path(asked) != home:
        return Path(asked)
    return home / "Downloads"


def free_name(folder: Path, source: Path):
    """Opens the first of name, name (1), name (2)... that is not taken, without replacing anything."""
    number = 0
    while True:
        name = source.name if number == 0 else f"{source.stem} ({number}){source.suffix}"
        target = folder / name
        try:
            return target, open(target, "xb")
        except FileExistsError:
            number += 1


def main() -> int:
    source = Path(sys.argv[1])
    try:
        total = source.stat().st_size
        folder = download_folder()
        folder.mkdir(parents=True, exist_ok=True)
    except OSError as error:
        print(error, file=sys.stderr)
        return 1

    # Being stopped is a failure like any other, which has to clean up after itself
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))

    target, out = free_name(folder, source)
    print(f"DEST:{target}", flush=True)

    copied = 0
    try:
        with open(source, "rb") as reader, out:
            while chunk := reader.read(256 * 1024):
                out.write(chunk)
                copied += len(chunk)
                print(f"PROG:{copied / total if total > 0 else 1.0}", flush=True)
    except BaseException as error:
        target.unlink(missing_ok=True)
        if not isinstance(error, SystemExit):
            print(error, file=sys.stderr)
        return 1

    print(f"DONE:{target}", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
