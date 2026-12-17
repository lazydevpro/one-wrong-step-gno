#!/usr/bin/env bash
# Hand the house role to a dedicated key: fund it from the deployer, then call SetHouse as admin.
#
#   scripts/handover-house.sh <onyx|mainnet> <house g1 address> <GNOT to send>
#
# Asks for the deployer passphrase once (no echo) and shows what it will do before sending anything.
# Env: OWS_KEY (admin key, default owsdeployer), GNOKEY_HOME (optional keybase dir).
set -euo pipefail
export PATH="$HOME/go/bin:$PATH"

NET=${1:?usage: $0 onyx|mainnet <house addr> <GNOT>}
HOUSE=${2:?house address}
GNOT=${3:?amount in GNOT}
KEY=${OWS_KEY:-owsdeployer}
HOME_ARGS=()
[[ -n "${GNOKEY_HOME:-}" ]] && HOME_ARGS=(-home "$GNOKEY_HOME")

case "$NET" in
  onyx)    CHAIN=onyx-1;    REMOTE=${OWS_REMOTE:-https://onyx.rpc.onbloc.xyz:443} ;;
  mainnet) CHAIN=gnoland-1; REMOTE=https://rpc.gno.land:443 ;;
  *) echo "usage: $0 onyx|mainnet <house addr> <GNOT>" >&2; exit 1 ;;
esac
[[ "$HOUSE" =~ ^g1[a-z0-9]{38}$ ]] || { echo "not a g1 address: $HOUSE" >&2; exit 1; }
[[ "$GNOT" =~ ^[0-9]+$ ]] || { echo "amount must be a whole number of GNOT" >&2; exit 1; }
UGNOT=$((GNOT * 1000000))

ADMIN=$(gnokey list ${HOME_ARGS[@]+"${HOME_ARGS[@]}"} | awk -v k="$KEY" '$2 == k { for (i = 1; i <= NF; i++) if ($i == "addr:") print $(i + 1) }')
[[ -n "$ADMIN" ]] || { echo "key '$KEY' not found" >&2; exit 1; }
PKG="gno.land/r/$ADMIN/onewrongstep"
CUR=$(gnokey query vm/qeval -data "$PKG.House()" -remote "$REMOTE" | sed -n 's/^data: ("\(g1[a-z0-9]*\)" string)$/\1/p')

echo "network:  $NET ($CHAIN)"
echo "realm:    $PKG"
echo "house:    $CUR  ->  $HOUSE"
echo "send:     $GNOT GNOT from $KEY ($ADMIN) to $HOUSE  (+ ~0.2 GNOT in fees)"
read -r -p "Type 'yes' to send and hand over the house: " ok
[[ "$ok" == yes ]] || { echo "aborted"; exit 1; }
IFS= read -r -s -p "Passphrase for $KEY: " PASS; echo

tx() { # retries: public RPCs drop requests
  local out
  for attempt in 1 2 3 4 5 6; do
    if out=$(printf '%s\n' "$PASS" | gnokey maketx "$@" -broadcast -chainid "$CHAIN" -remote "$REMOTE" \
      -insecure-password-stdin ${HOME_ARGS[@]+"${HOME_ARGS[@]}"} "$KEY" 2>&1); then
      echo "$out" | grep -E "^(OK|GAS USED|TX HASH)"; return 0
    fi
    grep -qiE "invalid password|wrong pass|account password" <<<"$out" && { echo "Wrong passphrase." >&2; exit 1; }
    echo "attempt $attempt failed: $(grep -vE '^\s*$|Enter password' <<<"$out" | head -2 | tr '\n' ' ')"; sleep 4
  done
  return 1
}

if [[ "$GNOT" -gt 0 ]]; then
  echo "-- sending $GNOT GNOT"
  tx send -to "$HOUSE" -send "${UGNOT}ugnot" -gas-fee 100000ugnot -gas-wanted 2000000 || { echo "send failed" >&2; exit 1; }
fi
if [[ "$CUR" != "$HOUSE" ]]; then
  echo "-- SetHouse"
  tx call -pkgpath "$PKG" -func SetHouse -args "$HOUSE" -gas-fee 100000ugnot -gas-wanted 20000000 || { echo "SetHouse failed" >&2; exit 1; }
fi
unset PASS
echo "-- now: house = $(gnokey query vm/qeval -data "$PKG.House()" -remote "$REMOTE" | sed -n 's/^data: ("\(g1[a-z0-9]*\)" string)$/\1/p')"
echo "   balance $HOUSE: $(gnokey query bank/balances/$HOUSE -remote "$REMOTE" | sed -n 's/^data: //p')"
