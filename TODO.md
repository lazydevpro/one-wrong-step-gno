# TODO: One Wrong Step on Gno.land (Gnome Tavern)

Deadlines (UTC): **16 Dec 01:00**: pass screening for the free mainnet GNOT batch · **18 Dec 01:00**: submissions close.
Zama deadline for the original build is 14 Dec 23:59 AoE (`../zama`).

## Now
- [x] Spec: `docs/plans/realm.md` #docs
- [x] Realm `realm/onewrongstep`: rules, hash-chain commit–reveal, points, leaderboard, Render + txlink actions, JSON views #realm
- [x] Tests: 12/12 pass (`gno test -v .`), `gno lint` clean #realm
- [x] Resolver bot `bot/resolver.mjs`: decks, reveals, board publishing; verified end to end on local gnodev (start → 2 safe steps → cash out 1.67× → board published) #bot
- [x] Install gno toolchain (gno, gnokey, gnodev in ~/go/bin, built from gnolang/gno master a9d308e) #setup
- [x] Onyx RPC: official rpc.onyx.testnets.gno.land drops ~2/3 of requests; scripts + bot now default to https://onyx.rpc.onbloc.xyz:443 (Adena's), 5/5 OK #infra
- [x] Deployer key `owsdeployer` = g1n3q3etn2n6pnj0vwghpsdszxf8lsq9pc43ag4l (same key for mainnet) #setup
- [x] `scripts/deploy.sh onyx|mainnet|local`, tested on local gnodev (46.7M gas, 58.7 KB deposit ≈ 5.9 GNOT) #deploy
- [x] Fund the deployer (100 GNOT from the faucet, 12 Dec) #setup
- [x] Submit to Onyx: tx 6cece23b… at height 1802793, 38.5M gas, fee 0.1 GNOT, deposit 0 (12 Dec 09:12 UTC) #deploy
- [x] gpao enabled the realm on Onyx (confirmed 15 Dec: not in qinertpaths, House() = deployer). Was: wait for gpao (inert policy). gpao silent since 05:10 UTC 12 Dec; still stalled at 19:17 UTC with 339 parked; none of the 6 other pkg_approvers has enabled anything since 24 Nov → ask in Gno Discord/Telegram #deploy
- [x] Realm passes `gno test` + `gno lint` on v1.8.1-rc.1 (Onyx's running release), so gpao should approve #deploy
- [x] House bot running on Onyx (`scripts/run-bot.sh onyx`, decks topped up) #deploy
- [x] README updated (3D client, storage table, house key, local loop) · DoraHacks text drafted in `docs/dorahacks.md` #submission
- [x] GitHub repo: github.com/lazydevpro/one-wrong-step-gno (public) #submission
- [x] Hosted at one-wrong-step-gno.vercel.app, `SITE_URL` set #frontend
- [x] DoraHacks build submitted 15 Dec, under review: dorahacks.io/build/54638 (logo, video, organizer answers) #submission

## Next
- [x] 3D frontend ported to `web/`: Adena `DoContract` for writes, plain RPC `vm/qeval` for reads (no SDK), in-browser board verification. Verified on gnodev via a dev wallet stand-in: start, safe/trap steps, full clear (7,687 pts), cash out, resume after reload, Verify #frontend
- [x] Drop FHE copy (menu, help, share text + card ribbon), drop Scout peek #frontend
- [x] Gnome theme: pointy floppy hats (hero red, friends blue/green), spotted toadstools + grass on the islands, mushroom-cottage island, gnome copy in tagline/menu/help. Checked desktop + mobile #frontend
- [ ] Play one real round with Adena on mainnet (you): Start → steps → cash out → Verify #frontend
- [ ] Watch the house balance on mainnet (15.67 GNOT on 17 Dec, ~0.35 GNOT per deck); bot does not survive a VPS reboot (tmux, no systemd) #bot
- [ ] Session keys (`runtime.GetSessionInfo`) so a run needs one wallet approval #frontend
- [x] Demo video: youtu.be/6elZ4n0DT3g (unlisted). Gno UI re-recorded with the Zama voiceover + new intro; sources in `video/` (gitignored) #submission
- [x] Mainnet deploy: tx 119d8cd6… (16 Dec 20:35 UTC, 39.0M gas), enabled by gpao 17 Dec. House handed to `owshouse` g1w0sx…6uth (20 GNOT + SetHouse); bot runs on the techtorm VPS in tmux `ows-mainnet`, 10 decks. Site defaults to mainnet (`?net=onyx` for testnet); README + build Details point at mainnet #deploy

## Later
- [x] Cut Step storage 1,594 → 38 bytes by dropping the `pending` tree (resolver finds waiting steps via activeGames). Tests pass on master + v1.8.1-rc.1. Mainnet will get this version; the parked Onyx package is the older one (same API) #realm #cost
- [ ] Maybe later: Start still locks ~2.5 KB (3.8 KB first run), decks ~3.4 KB each #realm #cost
- [x] run-bot.sh: realm path comes from the deployer key, refuses to start unless its key is the realm's house; README documents a dedicated `owshouse` key + SetHouse #bot
- [x] Before mainnet: create `owshouse` in ~/.ows-house (on the VPS), fund it, SetHouse #bot
- [ ] Extract commit–reveal into a reusable `p/` package. Deferred: on inert-policy chains the realm can't be enabled until the p/ is, which doubles exposure to gpao stalls #realm
- [ ] Decide: optional GNOT stakes with a house bankroll (gambling/legal + bankroll risk) vs points only #decision
- [ ] SVG board on the game page #realm
