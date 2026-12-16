"""schema_response.py: writes the `logos.schema_response` value a route to a contract needs
(INTERFACE l.3203-3215, l.3902-3904), for a contract document that imports nothing.

    python3 -I schema_response.py DOCUMENT.cddl OUT.cbor

The value is `{schema: <the document's text>, interface_schemas: [], supporting_schemas: []}` in
Logos deterministic CBOR (DECISIONS G1170). A consumer passes these bytes, with the root, when it
establishes and materializes a route to the contract, so that no SDK user builds them by hand.
The flake's `schema-response-known-answer` check runs this script on logos-sdk-common's
`lcn.storage_fetch` document and compares with the bytes logos-sdk-common's own code computed.
`regen.sh` refuses a document that imports another, for which the two lists would not be empty.
"""

import sys


def text(s: str) -> bytes:
    """A CBOR text string with its shortest head (RFC 8949 §4.2.1)."""
    data = s.encode("utf-8")
    n = len(data)
    if n < 24:
        head = bytes([0x60 + n])
    elif n < 0x100:
        head = bytes([0x78, n])
    elif n < 0x10000:
        head = bytes([0x79]) + n.to_bytes(2, "big")
    elif n < 0x100000000:
        head = bytes([0x7A]) + n.to_bytes(4, "big")
    else:
        raise ValueError("text too long")
    return head + data


def schema_response(document: str) -> bytes:
    # A map of three entries, keys in deterministic order: the encoded keys "schema" (0x66 ...),
    # "interface_schemas" (0x71 ...) and "supporting_schemas" (0x72 ...) sort the same way
    # bytewise and length first.
    return (
        b"\xa3"
        + text("schema")
        + text(document)
        + text("interface_schemas")
        + b"\x80"
        + text("supporting_schemas")
        + b"\x80"
    )


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: schema_response.py DOCUMENT.cddl OUT.cbor", file=sys.stderr)
        return 2
    with open(sys.argv[1], "rb") as f:
        document = f.read().decode("utf-8")
    if not 1 <= len(document.encode("utf-8")) <= 1048576:
        print(f"schema_response: {sys.argv[1]}: outside 1..1048576 bytes", file=sys.stderr)
        return 1
    with open(sys.argv[2], "wb") as f:
        f.write(schema_response(document))
    return 0


if __name__ == "__main__":
    sys.exit(main())
