"""Emit a Blood fixture on stdout from the very same BEAM as the Erlang probe."""
import sys
from pathlib import Path

data = Path(sys.argv[1]).read_bytes()
print("namespace vm\n\npriv fn reload_bytes() -> Vec<u8> {\n    let data = std.bytes.Bytes.new()")
for start in range(0, len(data), 32):
    print("    data.push_bytes(" + str(list(data[start:start + 32])) + ")")
print("    std.bytes.Bytes.into_vec(move data)\n}")
