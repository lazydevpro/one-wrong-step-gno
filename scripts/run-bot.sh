#!/usr/bin/env bash
# Run the resolver ("the house") against a deployed realm. Asks for the key passphrase once, without echo,
# so it never lands in your shell history.
#
#   scripts/run-bot.sh onyx        # or: mainnet / local
#
# Env: OWS_KEY        bot key (default owsdeployer; better: a dedicated house key, see README "Run the house")
#      GNOKEY_HOME    keybase dir of the bot key (optional; a separate one avoids keybase lock clashes)
#      OWS_REALM      realm path (default gno.land/r/<owsdeployer address>/onewrongstep, read from the
#                     default keybase), plus any OWS_* option of bot/resolver.mjs.
set -euo pipefail
export PATH="$HOME/go/bin:$PATH"

NET=${1:-onyx}
KEY=${OWS_KEY:-owsdeployer}
HOME_ARGS=()
[[ -n "${GNOKEY_HOME:-}" ]] && HOME_ARGS=(-home "$GNOKEY_HOME")

case "$NET" in
  onyx)    CHAIN=onyx-1;    REMOTE=${OWS_REMOTE:-https://onyx.rpc.onbloc.xyz:443} ;; # Adena's RPC; the official rpc.onyx.testnets.gno.land drops most requests
  mainnet) CHAIN=gnoland-1; REMOTE=https://rpc.gno.land:443 ;;
  local)   CHAIN=dev;       REMOTE=127.0.0.1:26657 ;;
  *) echo "usage: $0 onyx|mainnet|local" >&2; exit 1 ;;
esac

addr_of() { gnokey list "${@:2}" | awk -v k="$1" '$2 == k { for (i = 1; i <= NF; i++) if ($i == "addr:") print $(i + 1) }'; }
ADDR=$(addr_of "$KEY" ${HOME_ARGS[@]+"${HOME_ARGS[@]}"})
[[ -n "$ADDR" ]] || { echo "key '$KEY' not found in the keybase (gnokey list)" >&2; exit 1; }

if [[ -z "${OWS_REALM:-}" ]]; then
  DEPLOYER=$(addr_of owsdeployer)
  [[ -n "$DEPLOYER" ]] || { echo "set OWS_REALM (no 'owsdeployer' key in the default keybase to derive it from)" >&2; exit 1; }
  OWS_REALM="gno.land/r/$DEPLOYER/onewrongstep"
fi

# The realm only accepts decks from its house: refuse to start with the wrong key.
HOUSE=$(gnokey query vm/qeval -data "$OWS_REALM.House()" -remote "$REMOTE" 2>&1 | sed -n 's/^data: ("\(g1[a-z0-9]*\)" string)$/\1/p' || true)
if [[ -z "$HOUSE" ]]; then
  echo "Can't read $OWS_REALM.House() on $NET: is the realm deployed and enabled? (see README: inert packages)" >&2; exit 1
fi
if [[ "$HOUSE" != "$ADDR" ]]; then
  echo "Key '$KEY' ($ADDR) is not the realm's house ($HOUSE)." >&2
  echo "Use that key, or have the admin call SetHouse(\"$ADDR\") first." >&2
  exit 1
fi

if [[ -z "${OWS_PASSWORD:-}" ]]; then
  IFS= read -r -s -p "Passphrase for $KEY: " OWS_PASSWORD
  echo
fi

ROOT=$(cd "$(dirname "$0")/.." && pwd)
export OWS_KEY="$KEY" OWS_PASSWORD OWS_CHAIN_ID="$CHAIN" OWS_REMOTE="$REMOTE"
export OWS_REALM
export OWS_STORE="${OWS_STORE:-$ROOT/bot/data/decks-$NET.json}"
[[ -n "${GNOKEY_HOME:-}" ]] && export OWS_GNOKEY_HOME="$GNOKEY_HOME"
exec node "$ROOT/bot/resolver.mjs"
