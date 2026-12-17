# One Wrong Step

A trap bridge on Gno.land. Cross 9 rows, one tile at a time, and every row hides traps. Cash out whenever you
like, or risk it for a bigger multiplier. One wrong step and the run is over.

Built for the **Gnome Tavern** hackathon. The whole game lives in a Gno realm. Play it in the 3D client
(`web/`, three.js + Adena wallet), or straight from the realm's page in gnoweb, where every action is a link.

- **Play:** https://one-wrong-step-gno.vercel.app (Gno.land mainnet, Adena wallet)
- **Realm (mainnet, gnoland-1):** [gno.land/r/g1n3q3…/onewrongstep](https://gno.land/r/g1n3q3etn2n6pnj0vwghpsdszxf8lsq9pc43ag4l/onewrongstep) · `gno.land/r/g1n3q3etn2n6pnj0vwghpsdszxf8lsq9pc43ag4l/onewrongstep`
- **Realm (Onyx testnet):** [onyx.testnets.gno.land/r/g1n3q3…/onewrongstep](https://onyx.testnets.gno.land/r/g1n3q3etn2n6pnj0vwghpsdszxf8lsq9pc43ag4l/onewrongstep) (same path)

## Rules
- The board is 9 rows × 5 tiles. On rows 1–4 each tile is a trap with p = 25 %; on rows 5–9, p = 50 %. A row
  never has five traps.
- Each safe row multiplies your run: ×1.2933 on rows 1–4, ×1.94 on rows 5–9. Clearing all 9 rows pays 76.87×.
- Cash out after any safe row to bank `multiplier × 100` points (1.29× = 129). Step on a trap and the run scores 0.
- The realm page shows a leaderboard, recent runs and a page per run that draws the bridge and your path.

## Why the board is fair
Gno is deterministic and fully public: there's no hidden state and no secure onchain randomness. So the board
comes from a **hash-chain commit–reveal** between the house and you:

1. **Before any run exists**, the house picks a secret `s9`, derives `s8 = sha256(s9)` … `s1 = sha256(s2)`, and
   commits only `C = sha256(s1)` (`AddDecks`).
2. **You start a run** with your own client seed. The realm gives you the oldest unused commitment, so the house
   can't pick who gets which deck, and it can't grind for bad boards because your seed comes after its commitment.
3. **On each step**, the house reveals the next link `s_k`. The realm checks that `sha256(s_k)` equals `s_(k-1)` (or `C`).
   Knowing `s_k` tells you nothing about `s_(k+1)`, because that would mean inverting sha256.
4. **The row's traps are**
   `h = sha256(s_k | clientSeed | runId | row)`, `mask = h[0]` (and `& h[1]` on rows 1–4), `mask &= 0b11111`.
   If all five are traps, bit `h[2] % 5` is cleared. `RowMask` in [`rules.gno`](realm/onewrongstep/rules.gno) is exported, so you can recompute any row.
5. **If the house stalls** for 100 blocks after a step, `ClaimTimeout` counts the step as safe and cashes you out
   at the next multiplier. Stalling can only cost the house.
6. **When a run ends**, the house publishes `s9` (`PublishBoard`). The realm hashes it down the chain and shows
   the whole board on the run's page.

**Trust limits, stated plainly:** the operator can see your board while you play. It can't change the board,
choose your deck, or hold up your run. v1 is free to play with points only; no tokens are at stake.

## Play
**In the 3D client:** serve `web/` (see *Develop*), click **Play onchain**, approve the connection in Adena, then
**Start run**. Each move is one Adena confirmation. After the run, **Verify** waits for the house to publish the
board, then re-derives every row in your browser: each seed must hash back to the commitment, and each row's
traps must follow from its seed and your client seed. It plays on mainnet by default; add `?net=onyx` or `?net=local` for the testnet or a local node.

**From gnoweb:** open the realm page and click **Start a run**, then the tile links, then **Cash out**. Each link
opens gnoweb's transaction helper for your wallet (Adena).

**From the CLI:**
```bash
REALM=gno.land/r/g1n3q3etn2n6pnj0vwghpsdszxf8lsq9pc43ag4l/onewrongstep
gnokey maketx call -pkgpath $REALM -func Start -args my-seed-123 -gas-fee 15000ugnot -gas-wanted 15000000 -max-deposit 1000000ugnot -chainid gnoland-1 -remote https://rpc.gno.land:443 mykey
gnokey maketx call -pkgpath $REALM -func Step -args 2 ...   # tile 3; wait for the reveal
gnokey maketx call -pkgpath $REALM -func CashOut ...
gnokey query vm/qeval -remote https://rpc.gno.land:443 -data "$REALM.GameJSON(1)"
```

Measured on a local node (storage costs 100 ugnot per byte on Onyx and mainnet alike):

| Call | Gas | Storage locked |
|---|---|---|
| `Start` | 7.9M | 3.8 KB first run, ~2.5 KB after (0.25–0.38 GNOT) |
| `Step` | 5.1M | 38 bytes (376 on a run's first step) |
| `CashOut` | 6.9M | 0.2 KB |

A full 9-row run locks about 0.4 GNOT. `Step` used to lock 1.6 KB: the realm no longer keeps a separate index of
waiting steps, and the resolver finds them through the active-runs tree instead. The fee is paid in full, so size
`-gas-fee` to `-gas-wanted` at the floor price of 1 ugnot per 1000 gas.

## Realm API
| Function | Who | |
|---|---|---|
| `Start(clientSeed) int` | player | One active run per address. |
| `Step(col)` | player | Columns 0–4. The result lands with the next `Reveal`. |
| `CashOut()` / `Forfeit()` / `ClaimTimeout()` | player | |
| `Reveal(gameID, seedHex)` | anyone | Only the right preimage passes, so anyone may relay it. |
| `PublishBoard(gameID, seedHex)` | anyone | For ended runs: makes the rest of the board public. |
| `AddDecks(csv)` | house | Up to 50 commitments per call. |
| `SetHouse(addr)` / `SetAdmin(addr)` | admin | |
| `GameJSON(id)`, `PendingJSON()`, `UnpublishedJSON()`, `StatsJSON(addr)`, `ActiveGameOf(addr)`, `DecksAvailable()`, `MultiplierAfter(rows)`, `RowMask(...)` | read-only | For the bot and the frontend (`vm/qeval`). |

## Repo layout
```
realm/onewrongstep/   the Gno realm: rules.gno (odds, RowMask), game.gno (state, actions), render.gno (page + JSON), tests
bot/resolver.mjs      the house: keeps decks queued, reveals steps, publishes boards (shells out to gnokey)
web/                  3D client (three.js, no bundler): chain.js talks to the realm (RPC reads + Adena writes)
scripts/              deploy.sh, run-bot.sh
docs/plans/realm.md   spec and design decisions
```

## Develop
```bash
cd realm/onewrongstep && gno test -v .
cd web && npm install && npm run dev        # http://localhost:5173
```

**Whole loop on one machine** (local chain + house + 3D client, no wallet extension needed):
```bash
cd realm/onewrongstep && gnodev local -no-watch -add-account <player-address>=100000000000ugnot .
OWS_REALM=gno.land/r/ows/onewrongstep GNOKEY_HOME=<keybase with gnodev's test1> OWS_KEY=test1 scripts/run-bot.sh local
DEV_KEY=<player key> DEV_HOME=<its keybase> DEV_PASSWORD=... node web/scripts/dev-wallet.mjs
# then open http://localhost:5173/?net=local&devwallet=1
```
`?devwallet=1` swaps Adena for a stand-in that signs with a local test key through gnokey. It only loads on
localhost with `net=local`.

## Run the house
`scripts/run-bot.sh onyx|mainnet|local` asks for the key's passphrase once and starts `bot/resolver.mjs`. The deck
secrets go to `bot/data/`, which is gitignored. Back that folder up: without it the house can't reveal steps of
decks it already committed, and those runs end by timeout (counted as safe for the player).

The deployer starts out as the house. For a long-running bot, give the house its own key so the admin key stays
off the server:
```bash
gnokey add owshouse -home ~/.ows-house                     # then fund it with a little GNOT
gnokey maketx call -pkgpath gno.land/r/<deployer>/onewrongstep -func SetHouse -args <owshouse address> \
  -gas-fee 12000ugnot -gas-wanted 12000000 -broadcast -chainid gnoland-1 -remote https://rpc.gno.land:443 owsdeployer
OWS_KEY=owshouse GNOKEY_HOME=~/.ows-house scripts/run-bot.sh mainnet
```
The script refuses to start if its key isn't the realm's current house. A separate keybase also avoids
gnokey's keybase lock clashing with your own CLI use.

## Deploy
```bash
scripts/deploy.sh mainnet   # asks you to confirm; the path is permanent. Also: onyx / local (gnodev)
```
The script deploys `gno.land/r/<your-g1-address>/onewrongstep` with the key `owsdeployer` (override it with
`OWS_KEY`). It uploads only the realm files, not the tests. The deployer becomes the admin and the house.

Onyx and mainnet run the **inert code-submission policy**: a deploy succeeds but the package is parked
(not callable, not visible on gnoweb) until the `gpao` approver oracle typechecks it and enables it. The
script tells you when that's the case; `gnokey query vm/qinertpaths -data ''` lists everything still parked.
While parked, a package locks no storage: the Onyx deploy cost only the 0.1 GNOT fee.

On a local node the deploy used 46.7M gas and locked 58.7 KB of storage deposit. Keep at least **6.5 GNOT** on
the deployer, plus about 0.35 GNOT for each deck the bot adds.

## Credits
The 3D game client (three.js) started as the Zama FHEVM version of One Wrong Step by the same author. The Gno
version replaces FHE with the hash-chain commit–reveal above.
