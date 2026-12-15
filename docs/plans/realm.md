# One Wrong Step on Gno.land: realm spec

_Written 2026-12-12 for the Gnome Tavern hackathon (closes 18 Dec 2026, 01:00 UTC)._

## Problem and goal
One Wrong Step is a 3D trap-bridge game. It already exists for Zama in `../zama`, where FHE hides the board.
Gno has no encryption and no secure onchain randomness, so we rebuild the game logic as a Gno realm. The
fairness layer is new and the rules stay the same.

**Deadline-driven scope (Option A):** ship a minimal working realm on the Onyx testnet and submit to DoraHacks
before **16 Dec 01:00 UTC**. Builds that pass screening by then get the free mainnet GNOT batch. Then polish the
build (frontend, mainnet) until 18 Dec.

## Rules (identical to the Zama build)
- The board has 9 rows × 5 tiles. Rows 1–4: each tile is a trap with p = 25 %. Rows 5–9: p = 50 %.
- A row never has five traps. If all five roll as traps, one tile, chosen uniformly, is cleared.
- Each safe row multiplies the score by 1.2933 on rows 1–4 and 1.94 on rows 5–9. Clearing all 9 rows gives 76.87×.
- The player can cash out after any safe row. One wrong step ends the run with 0.

## v1: free play with points
There are no stakes and no bankroll. A cashed-out run scores `multiplierBps / 100` points (1.29× = 129). The
realm keeps per-player stats and a leaderboard. Stakes in GNOT are a later decision (see TODO).

## Fairness: per-game hash-chain commit–reveal
1. **The house pre-commits decks.** For each deck it picks a random secret `s9` and computes
   `s(k) = sha256(s(k+1))` down to `s1`. It publishes only `C = sha256(s1)` via `AddDecks`.
2. **The player starts a game** with a client seed. The realm hands out the oldest unused deck (FIFO), so the
   house can't choose which deck a player gets, and can't grind seeds because the client seed comes later.
3. **Each step:** the player picks a column (`Step`). The resolver reveals `s(k)` for that row (`Reveal`, which
   anyone may send). The realm checks that `sha256(s(k))` equals `s(k-1)` (or `C` for row 1). Revealing `s(k)`
   says nothing about `s(k+1)`, because that would require inverting sha256.
4. **The row mask** is `h = sha256(s(k) ‖ clientSeed ‖ gameID ‖ k)`. Then `a = h[0]`; easy rows use `a & h[1]`;
   `mask &= 31`; if `mask == 31`, clear bit `h[2] % 5`. This is the same distribution as the Solidity version.
5. **Liveness:** if no reveal arrives within `TimeoutBlocks` of a step, the player can `ClaimTimeout`. The step
   counts as safe, and the run cashes out at the next multiplier, so stalling only hurts the house.
6. **Publishing the board:** after a game ends, anyone can publish a deeper seed (`PublishBoard`). The realm
   hashes it down to the last verified seed and fills in the full board for the game page.

**Known trust limit, stated in the README:** the house operator can see the board during a run. It can't change
the board or choose who gets which deck.

## Realm API (`gno.land/r/<addr>/onewrongstep`)
| Function | Who | |
|---|---|---|
| `Start(cur, clientSeed) int` | player | One active game per address. Takes the next deck. |
| `Step(cur, col)` | player | Columns 0–4. Sets a pending step. |
| `Reveal(cur, gameID, seedHex)` | anyone (the resolver) | Verifies the seed, then settles the step as safe, lost or won. |
| `CashOut(cur)` | player | Only after at least one safe row and with no pending step. |
| `ClaimTimeout(cur)` | player | Pending for more than `TimeoutBlocks` → cashes out at the next multiplier. |
| `Forfeit(cur)` | player | Abandons the active game, which counts as lost. |
| `PublishBoard(cur, gameID, seedHex)` | anyone | Ended games only. |
| `AddDecks(cur, csv)`, `SetHouse(cur, addr)`, `SetAdmin(cur, addr)` | house / admin | |
| Read-only: `GameJSON`, `ActiveGameOf`, `PendingJSON`, `DecksAvailable`, `MultiplierAfter`, `Render` | | |

Render paths: `""` (home: how to play, stats, leaderboard, recent runs), `game/<id>`, `player/<addr>`.

## Acceptance criteria
- `gno test` passes, covering the full happy path, a loss, cash-out, win at row 9, a bad seed being rejected,
  timeout, forfeit, board publishing, auth checks, the decks-exhausted error and the distribution sanity check.
- Deployed on Onyx (`onyx-1`). One real round played via `gnokey` against the resolver bot.
- The README states the rules, the fairness proof, the trust limits and how to play with `gnokey`.
