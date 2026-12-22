#!/usr/bin/env python3
"""Fails unless a signed app bundle has exactly the files of the unsigned one, plus one signature.

Usage: same_bundle.py <unsigned.aab> <signed.aab>
"""
import re
import sys
import zipfile

MANIFEST = "META-INF/MANIFEST.MF"
SIGNATURE = re.compile(r"META-INF/[^/]+\.(SF|RSA)")


def files(path):
    with zipfile.ZipFile(path) as bundle:
        names = bundle.namelist()
        if len(names) != len(set(names)):
            sys.exit(f"{path} has two files with the same name")
        return {name: bundle.read(name) for name in names}


def main(unsigned, signed):
    before, after = files(unsigned), files(signed)
    # jarsigner writes the digests of every file into the manifest, so that one changes.
    added = sorted(after.keys() - before.keys() - {MANIFEST})
    changed = sorted(n for n in before.keys() - {MANIFEST} if before[n] != after.get(n))
    if changed:
        sys.exit(f"changed or missing after signing: {changed}")
    if [SIGNATURE.fullmatch(n) is not None for n in added] != [True, True]:
        sys.exit(f"expected one signature (.SF and .RSA), found {added}")
    print(f"Same {len(before.keys() - {MANIFEST})} files, plus {', '.join(added)}.")


if __name__ == "__main__":
    main(*sys.argv[1:])
