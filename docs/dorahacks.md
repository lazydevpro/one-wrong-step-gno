# DoraHacks build text (draft)

Paste into the BUILD form.

---

**Name:** One Wrong Step

**One-liner:** A provably fair 3D trap-bridge game on Gno.land: cross 9 rows, cash out any time, and verify the whole board after you play.

**Links**
- Realm (mainnet, gnoland-1): https://gno.land/r/g1n3q3etn2n6pnj0vwghpsdszxf8lsq9pc43ag4l/onewrongstep (path `gno.land/r/g1n3q3etn2n6pnj0vwghpsdszxf8lsq9pc43ag4l/onewrongstep`, deploy tx `119d8cd663555aa44aa7de357539354e76abdc322d437609ab954aad31bb147e`, enabled 17 Dec; house bot live)
- Realm (Onyx testnet): https://onyx.testnets.gno.land/r/g1n3q3etn2n6pnj0vwghpsdszxf8lsq9pc43ag4l/onewrongstep (path `gno.land/r/g1n3q3etn2n6pnj0vwghpsdszxf8lsq9pc43ag4l/onewrongstep`, deploy tx `6cece23b466533bec8da4b2429ba4172c765d1fa9b150d03e20c02a69595099d`, block 1,802,793)
- Code: https://github.com/lazydevpro/one-wrong-step-gno
- Play: https://one-wrong-step-gno.vercel.app (Gno.land mainnet, Adena wallet; add ?net=onyx for the testnet)
- Demo video: https://youtu.be/6elZ4n0DT3g (unlisted)

---

## What it is

One Wrong Step is a push-your-luck game. A bridge of 9 rows × 5 tiles hides traps: about 1 in 4 tiles on rows 1–4, 1 in 2 on rows 5–9. Every safe tile multiplies your run (×1.29, then ×1.94). Cash out after any row, or cross all nine for 76.87×. Step on a trap and the run scores nothing. Points go to a public, onchain leaderboard.

You can play it two ways:
- **3D client** (three.js) with the **Adena** wallet: hop across the bridge, watch the traps fire, share a result card.
- **Straight from gnoweb:** the realm's `Render` page is a playable UI. Every action is a `txlink`, and each run gets a page that draws the bridge, your path and the verification seeds.

## The problem: fair games on a chain with no secrets

Gno is deterministic and fully public. It has no hidden state and no secure randomness, so a naive onchain game either leaks the board or lets someone grind it. One Wrong Step solves this with a **hash-chain commit–reveal**:

1. **Before any run exists**, the house picks a secret `s9`, derives `s8 = sha256(s9)` … `s1`, and commits only `C = sha256(s1)`. Decks are queued FIFO, so the house can't choose who gets which deck.
2. **The player adds a random client seed** when starting a run. It is mixed into every row, so the house can't pre-grind a bad board for you.
3. **Each step**, the house reveals the next link. The realm checks it hashes to the previous one, then computes the row's traps: `sha256(seed | clientSeed | runId | row)`.
4. **If the house stalls** for 100 blocks, the player claims the step as safe and cashes out. Stalling can only cost the house.
5. **After the run**, the house publishes the remaining seeds. The 3D client re-derives every row **in the browser** and checks it against the commitment fixed before your first step.

The trust limits are stated plainly in the README: the operator can see your board while you play, but it can't change it, pick your deck, or hold your run hostage.

## How it's built

- **Realm** (`realm/onewrongstep`, Gno 0.9, crossing functions): game state in AVL trees, exported `RowMask` / `MultiplierAfter` so anyone can recompute a board, JSON views for clients, and a `Render` page with `txlink` actions. 12 tests cover odds, mask distribution, cash-out, loss, a full clear, bad seeds, timeouts, turn rules, roles and publishing. They pass on master, on v1.9.0 (mainnet) and on v1.8.1-rc.1 (Onyx).
- **Storage-conscious:** on mainnet storage costs 100 ugnot per byte. A step locks **38 bytes** (it was 1.6 KB before we dropped a redundant index), so a full run locks about 0.4 GNOT.
- **Resolver bot** (`bot/resolver.mjs`): keeps decks queued, reveals steps within seconds, publishes finished boards. Deck secrets are written to disk atomically *before* their commitments go onchain.
- **3D client** (`web/`, no bundler): reads go straight to the RPC (`vm/qeval`); writes go through Adena's `DoContract`. Includes a dev-only wallet stand-in for testing the whole loop on `gnodev`.

## What's next

- Session keys (Gno's `MsgCreateSession`): one Adena approval per run instead of one per move.
- Extract the commit–reveal into a reusable `p/` package for other games of chance.
- Optional GNOT stakes with a house bankroll (v1 is points only, on purpose).
