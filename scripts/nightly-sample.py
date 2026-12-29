#!/usr/bin/env python3
"""Validate the fixed JIT-off workload selection and emit one ID per line."""
import csv
import hashlib
import io
from pathlib import Path
import sys

from gate import gate

MANIFEST = Path(__file__).resolve().parents[1] / "bench/vm/nightly-48.tsv"
DIGEST = "077ad8a74d9ce0a5af10ead815e5d454932fd79724161ecc4a128468dbc87c8e"


def main():
    if gate():
        sys.exit("Nightly measurements require the default interpreter.")
    raw = MANIFEST.read_bytes()
    if hashlib.sha256(raw).hexdigest() != DIGEST:
        sys.exit("Nightly sample changed. Review the selection against the full table.")
    rows = list(csv.DictReader(io.StringIO(raw.decode("ascii")), delimiter="\t"))
    ids = [row["id"] for row in rows]
    counts = [sum(int(row["likely_" + s]) for row in rows) for s in ("1", "4")]
    if len(rows) != 48 or len(set(ids)) != 48 or counts != [18, 19]:
        sys.exit("Invalid nightly case count or baseline coverage.")
    print(*ids, sep="\n")


if __name__ == "__main__":
    main()
