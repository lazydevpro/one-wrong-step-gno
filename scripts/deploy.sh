#!/usr/bin/env bash
# Deploy the One Wrong Step realm under the key's own namespace: gno.land/r/<g1addr>/onewrongstep
#
#   scripts/deploy.sh onyx              # Onyx testnet (onyx-1)
#   scripts/deploy.sh mainnet           # Gno.land mainnet (gnoland-1), asks for confirmation; the path is permanent
#   scripts/deploy.sh local             # a local gnodev node
#
# Env: OWS_KEY (default owsdeployer), GNOKEY_HOME (optional keybase dir),
#      OWS_PASSWORD_STDIN=1 to pipe the key password in (for scripted test runs).
# The deployer becomes the realm's admin and house. Test files are not uploaded (they only add storage deposit).
set -euo pipefail
export PATH="$HOME/go/bin:$PATH" # where `make install` puts gnokey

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

ADDR=$(gnokey list ${HOME_ARGS[@]+"${HOME_ARGS[@]}"} | awk -v k="$KEY" '$2 == k { for (i = 1; i <= NF; i++) if ($i == "addr:") print $(i + 1) }')
[[ -n "$ADDR" ]] || { echo "key '$KEY' not found in the keybase (gnokey list)" >&2; exit 1; }
PKG="gno.land/r/$ADDR/onewrongstep"

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BUILD=$(mktemp -d)
trap 'rm -rf "$BUILD"' EXIT
cp "$ROOT"/realm/onewrongstep/*.gno "$BUILD"/
rm -f "$BUILD"/*_test.gno "$BUILD"/*_filetest.gno
printf 'module = "%s"\ngno = "0.9"\n' "$PKG" > "$BUILD/gnomod.toml"

echo "network: $NET ($CHAIN)  key: $KEY  path: $PKG"
if [[ "$NET" == mainnet ]]; then
  read -r -p "Mainnet package paths are permanent. Type 'deploy' to continue: " ok
  [[ "$ok" == deploy ]] || { echo "aborted"; exit 1; }
fi

# Ask once, then retry: public RPCs drop requests. The passphrase stays in this shell only.
if [[ "${OWS_PASSWORD_STDIN:-}" == 1 ]]; then
  IFS= read -r PASS
else
  IFS= read -r -s -p "Passphrase for $KEY: " PASS
  echo
fi

deployed=""
for attempt in 1 2 3 4 5 6 7 8 9 10; do
  if out=$(printf '%s\n' "$PASS" | gnokey maketx addpkg ${HOME_ARGS[@]+"${HOME_ARGS[@]}"} \
    -pkgpath "$PKG" -pkgdir "$BUILD" \
    -gas-fee 100000ugnot -gas-wanted 100000000 -max-deposit 10000000ugnot \
    -broadcast -chainid "$CHAIN" -remote "$REMOTE" \
    -insecure-password-stdin "$KEY" 2>&1); then
    echo "$out" | grep -E "^(OK|GAS USED|STORAGE|TOTAL TX COST|TX HASH|PKGPATH)"
    deployed=1
    break
  fi
  if grep -qiE "already exists" <<<"$out"; then
    echo "The package is already on chain (an earlier attempt landed)."
    deployed=1
    break
  fi
  if grep -qiE "account password|invalid password|wrong pass" <<<"$out"; then
    echo "Wrong passphrase." >&2
    exit 1
  fi
  echo "attempt $attempt failed: $(grep -vE '^\s*$|Enter password' <<<"$out" | head -2 | tr '\n' ' ')"
  sleep 4
done
unset PASS
[[ -n "$deployed" ]] || { echo "Gave up after 10 attempts; the RPC may be down. Try again later." >&2; exit 1; }

echo
echo "Submitted $PKG"
# Onyx and mainnet run the "inert" code-submission policy: a new package is parked until the
# gpao approver oracle typechecks it and sends MsgEnablePackage. Until then it can't be queried or called.
if gnokey query vm/qinertpaths -data '' -remote "$REMOTE" 2>/dev/null | grep -qx "$PKG"; then
  echo "Parked: waiting for the gpao oracle to enable it. Check with:"
  echo "  gnokey query vm/qinertpaths -data '' -remote $REMOTE | grep onewrongstep   # gone = enabled"
  echo "Start the bot only once it is enabled."
fi
[[ "$NET" == mainnet ]] && echo "gnoweb: https://gno.land/r/$ADDR/onewrongstep"
echo "Next: start the resolver so runs can begin:"
echo "  OWS_KEY=$KEY OWS_REALM=$PKG OWS_CHAIN_ID=$CHAIN OWS_REMOTE=$REMOTE node bot/resolver.mjs"
