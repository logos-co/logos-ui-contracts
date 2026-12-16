"""schema_response_kat.py: the flake's `schema-response-known-answer` check (DECISIONS G1170).

    python3 -I schema_response_kat.py lcn_storage_fetch_root.nim MINE.cbor

Compares MINE.cbor, which tools/schema_response.py wrote for logos-sdk-common's
`lcn.storage_fetch` document, with `LcnStorageFetchSchema` in logos-sdk-common's generated
`lcn_storage_fetch_root.nim`: the bytes its own code computed for that document.
"""

import re
import sys


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: schema_response_kat.py ROOT.nim MINE.cbor", file=sys.stderr)
        return 2
    with open(sys.argv[1]) as f:
        src = f.read()
    m = re.search(r"LcnStorageFetchSchema\*: array\[(\d+), byte\] = \[(.*?)\]", src, re.S)
    if m is None:
        print("schema_response_kat: no LcnStorageFetchSchema in " + sys.argv[1], file=sys.stderr)
        return 1
    want = bytes(int(x, 16) for x in re.findall(r"0x([0-9A-Fa-f]{2})'u8", m.group(2)))
    if len(want) != int(m.group(1)):
        print("schema_response_kat: LcnStorageFetchSchema does not parse", file=sys.stderr)
        return 1
    with open(sys.argv[2], "rb") as f:
        got = f.read()
    if got != want:
        print("schema_response_kat: schema_response.py differs from logos-sdk-common", file=sys.stderr)
        return 1
    print(f"schema_response_kat: equal ({len(got)} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
