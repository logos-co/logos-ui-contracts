# provider-check.sh SRC: the `provider-accepts` check (DECISIONS G1171, G1172). With
# lcn-common on PATH, and SRC the repository's tree:
#   1. a provider whose `_implements` names the computed root of consent_prompt is accepted,
#      and its binding keeps the response's sensitivity mark (INTERFACE l.221-222);
#   2. the same provider is refused once the document changes and its root with it;
#   3. a provider whose own contract has a method named `prompt_secret` is refused
#      (INTERFACE l.319-322: bare method names are unique across what a module exposes).
set -eu
src=$1
doc="$src/contracts/consent_prompt.cddl"
root=$(cat "$src/contracts/generated/consent_prompt.root")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

provider() { # $1 = file, $2 = the provider's own method name
  cat >"$1" <<CDDL
; -- metadata --
_module = "prompt_provider_fixture"
_implements = [
  h'$root',
]

prompt_provider_fixture.$2_request = {}

prompt_provider_fixture.$2_response = {}
CDDL
}

provider "$work/good.cddl" ping
lcn-common describe --out:"$work/good" --interface:"$doc" "$work/good.cddl" >/dev/null
grep -q '^#define LOGOS_SENSITIVE_consent_prompt_INDEX0 "consent_prompt.prompt_secret_response"$' \
  "$work/good/prompt_provider_fixture_types.h"
echo "provider-check: accepted, sensitivity kept"

sed 's/message: tstr .size (1..512)/message: tstr .size (1..513)/' "$doc" >"$work/consent_prompt.cddl"
if cmp -s "$doc" "$work/consent_prompt.cddl"; then
  echo "provider-check: the change to the document did not apply" >&2
  exit 1
fi
if lcn-common describe --out:"$work/stale" --interface:"$work/consent_prompt.cddl" "$work/good.cddl" \
  >"$work/stale.log" 2>&1; then
  echo "provider-check: a root the changed document does not have was accepted" >&2
  exit 1
fi
echo "provider-check: a root the changed document does not have is refused: $(tail -n 1 "$work/stale.log")"

provider "$work/collide.cddl" prompt_secret
if lcn-common describe --out:"$work/collide" --interface:"$doc" "$work/collide.cddl" \
  >"$work/collide.log" 2>&1; then
  echo "provider-check: a provider reusing prompt_secret was accepted" >&2
  exit 1
fi
echo "provider-check: a reused bare method name is refused: $(tail -n 1 "$work/collide.log")"
