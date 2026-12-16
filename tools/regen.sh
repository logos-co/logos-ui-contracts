# regen.sh: writes contracts/generated/ from contracts/*.cddl with the flake's lcn-common
# (DECISIONS G1170). Run it at the repository's root as `nix run .#regen`; the
# `generated-current` check runs it too and compares. For each contract <stem>:
#   <stem>.lcnbd     the binding description (lcn-common describe)
#   <stem>_types.h   the C header, holding LOGOS_DOCUMENT_<ns>_ROOT_0..3
#   <stem>.root      the schema root as 64 lowercase hex digits, read from that header
#   <stem>.schema.cbor  the `logos.schema_response` a route to the contract needs
#                    (tools/schema_response.py), for a document that imports nothing
# No root is typed by hand: lcn-common computes it, and this script only copies it out.
set -eu

if [ ! -d contracts ]; then
  echo "regen: run at the repository's root (no contracts/ here)" >&2
  exit 1
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/out"

found=0
for doc in contracts/*.cddl; do
  [ -e "$doc" ] || continue
  found=1
  stem=$(basename "$doc" .cddl)
  lcn-common describe --out:"$tmp/$stem" "$doc" >/dev/null
  header="$tmp/$stem/${stem}_types.h"
  # The header's four 64-bit words, in order, are the root's 32 bytes, most significant first.
  root=$(sed -n 's/^#define LOGOS_DOCUMENT_[A-Za-z0-9_]*_ROOT_\([0-3]\) 0x\([0-9a-f]\{16\}\)ULL$/\1 \2/p' "$header" \
    | sort | sed 's/^[0-3] //' | tr -d '\n')
  if [ "${#root}" -ne 64 ]; then
    echo "regen: $doc: no complete root in ${stem}_types.h" >&2
    exit 1
  fi
  # The schema response below lists no interface or supporting documents, so the header must
  # define this document alone.
  documents=$(grep -c '^#define LOGOS_DOCUMENT_[A-Za-z0-9_]*_DEFINED 1$' "$header" || true)
  if [ "$documents" -ne 1 ]; then
    echo "regen: $doc: imports another document; schema_response.py does not cover that" >&2
    exit 1
  fi
  cp "$tmp/$stem/$stem.lcnbd" "$header" "$tmp/out/"
  printf '%s\n' "$root" >"$tmp/out/$stem.root"
  python3 -I tools/schema_response.py "$doc" "$tmp/out/$stem.schema.cbor"
done

if [ "$found" -eq 0 ]; then
  echo "regen: no contracts/*.cddl" >&2
  exit 1
fi

rm -rf contracts/generated
mkdir -p contracts/generated
cp "$tmp"/out/* contracts/generated/
ls contracts/generated
