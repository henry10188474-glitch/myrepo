#!/usr/bin/env python3
"""Build a Luanti static media index from approved game assets, not world data."""
import argparse
import hashlib
from pathlib import Path

EXTENSIONS = {".png", ".jpg", ".jpeg", ".ogg", ".x", ".b3d", ".obj", ".gltf", ".glb"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("game", type=Path, help="path to the approved game directory (e.g. devtest)")
    parser.add_argument("output", type=Path, help="new output directory; refuses overwrite")
    args = parser.parse_args()
    game = args.game.resolve(strict=True)
    if not game.is_dir():
        raise SystemExit("Game directory not found")
    output = args.output.resolve()
    if output.is_relative_to(game):
        raise SystemExit("Output must be outside the source game directory")
    output.mkdir(exist_ok=False)
    hashes = set()
    count = 0
    for folder in (game / "mods", game / "textures"):
        if not folder.is_dir() or folder.is_symlink():
            continue
        for file in folder.rglob("*"):
            if not file.is_file() or file.is_symlink() or file.suffix.lower() not in EXTENSIONS:
                continue
            if not file.resolve().is_relative_to(folder.resolve()):
                continue
            data = file.read_bytes()
            digest = hashlib.sha1(data).digest()
            (output / digest.hex()).write_bytes(data)
            hashes.add(digest)
            count += 1
    if not hashes:
        raise SystemExit("No media files found")
    (output / "index.mth").write_bytes(b"MTHS\x00\x01" + b"".join(sorted(hashes)))
    print("Source files:", count)
    print("Unique media files:", len(hashes))
    print("Index created:", output / "index.mth")


if __name__ == "__main__":
    main()
