#!/usr/bin/env python3
"""Check SQLite structure in a trusted, separately extracted Luanti backup."""
import argparse
import sqlite3
from contextlib import closing
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("world", type=Path)
    args = parser.parse_args()
    world = args.world.resolve()
    names = ("auth.sqlite", "map.sqlite", "mod_storage.sqlite", "players.sqlite")
    if not (world / "world.mt").is_file():
        raise SystemExit("world.mt not found")
    failed = False
    for name in names:
        path = world / name
        if not path.is_file():
            print(f"{name}: MISSING")
            failed = True
            continue
        try:
            with closing(sqlite3.connect(path.as_uri() + "?mode=ro", uri=True)) as connection:
                result = connection.execute("PRAGMA integrity_check").fetchall()
            print(f"{name}: {result}")
            failed |= result != [("ok",)]
        except sqlite3.Error as exc:
            print(f"{name}: ERROR: {exc}")
            failed = True
    if failed:
        raise SystemExit(1)
    print("All database integrity checks passed.")


if __name__ == "__main__":
    main()
