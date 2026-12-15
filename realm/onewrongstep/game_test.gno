package onewrongstep

import (
	"encoding/hex"
	"strconv"
	"strings"
	"testing"

	"gno.land/p/nt/avl/v0"
	"gno.land/p/nt/testutils/v0"
	"gno.land/p/nt/uassert/v0"
)

var (
	tAdmin = testutils.TestAddress("admin")
	tHouse = testutils.TestAddress("house")
	alice  = testutils.TestAddress("alice")
	bob    = testutils.TestAddress("bob")
)

// deck is one hash chain as the house bot builds it: seeds[0] = s1 ... seeds[8] = s9.
type deck struct {
	commit []byte
	seeds  [][]byte
}

func makeDeck(tag string) deck {
	seeds := make([][]byte, Rows)
	seeds[Rows-1] = sha256Sum([]byte("secret-" + tag))
	for k := Rows - 2; k >= 0; k-- {
		seeds[k] = sha256Sum(seeds[k+1])
	}
	return deck{commit: sha256Sum(seeds[0]), seeds: seeds}
}

func (d deck) hex(k int) string { return hex.EncodeToString(d.seeds[k]) }

func reset() {
	admin = tAdmin
	house = tHouse
	realmLink = "/r/ows/onewrongstep"
	games = avl.NewTree()
	gameCount = 0
	activeGames = avl.NewTree()
	unpublished = avl.NewTree()
	decks = avl.NewTree()
	deckHead = 0
	deckTail = 0
	commitments = avl.NewTree()
	players = avl.NewTree()
	totalPoints = 0
}

func addDecks(cur realm, ds ...deck) {
	testing.SetRealm(testing.NewUserRealm(tHouse))
	var hs []string
	for _, d := range ds {
		hs = append(hs, hex.EncodeToString(d.commit))
	}
	AddDecks(cross(cur), strings.Join(hs, ","))
}

// safeCol / trapCol return a column with the wanted outcome for that row, or -1.
func safeCol(d deck, seed string, id, row int) int {
	m := RowMask(d.seeds[row], seed, id, row)
	for c := 0; c < Cols; c++ {
		if !IsTrap(m, c) {
			return c
		}
	}
	return -1
}

func trapCol(d deck, seed string, id, row int) int {
	m := RowMask(d.seeds[row], seed, id, row)
	for c := 0; c < Cols; c++ {
		if IsTrap(m, c) {
			return c
		}
	}
	return -1
}

func TestMultiplier(t *testing.T) {
	uassert.Equal(t, int64(10_000), MultiplierAfter(0))
	uassert.Equal(t, int64(12_933), MultiplierAfter(1))
	m9 := MultiplierAfter(9)
	uassert.True(t, m9 > 760_000 && m9 < 775_000, "≈76.7x, got "+strconv.FormatInt(m9, 10))
	uassert.Equal(t, m9, MultiplierAfter(20), "capped at Rows")
	uassert.Equal(t, "1.29×", fmtMult(12_933))
	uassert.Equal(t, "1.00×", fmtMult(10_000))
	uassert.Equal(t, "76.87×", fmtMult(768_721))
}

func TestRowMaskDistribution(t *testing.T) {
	easyTraps, hardTraps, n := 0, 0, 400
	for i := 0; i < n; i++ {
		seed := sha256Sum([]byte("dist-" + strconv.Itoa(i)))
		e := RowMask(seed, "cs", i, 0)
		h := RowMask(seed, "cs", i, EasyRows)
		uassert.True(t, e != 31 && h != 31, "never five traps")
		uassert.True(t, e < 32 && h < 32, "five bits only")
		for c := 0; c < Cols; c++ {
			if IsTrap(e, c) {
				easyTraps++
			}
			if IsTrap(h, c) {
				hardTraps++
			}
		}
	}
	// 2000 tiles each: expect ≈ 500 (25%) and ≈ 1000 (50%, slightly less after the five-trap fix).
	uassert.True(t, easyTraps > 420 && easyTraps < 580, "easy rows ≈25%, got "+strconv.Itoa(easyTraps))
	uassert.True(t, hardTraps > 900 && hardTraps < 1080, "hard rows ≈50%, got "+strconv.Itoa(hardTraps))
}

func TestRowMaskDependsOnEveryInput(t *testing.T) {
	// Not a proof, just a guard against an input being dropped from the hash.
	s := sha256Sum([]byte("x"))
	diff := func(f func(i int) uint8) bool {
		first := f(0)
		for i := 1; i < 40; i++ {
			if f(i) != first {
				return true
			}
		}
		return false
	}
	uassert.True(t, diff(func(i int) uint8 { return RowMask(sha256Sum([]byte(strconv.Itoa(i))), "cs", 1, 5) }), "seed")
	uassert.True(t, diff(func(i int) uint8 { return RowMask(s, "cs"+strconv.Itoa(i), 1, 5) }), "client seed")
	uassert.True(t, diff(func(i int) uint8 { return RowMask(s, "cs", i, 5) }), "game id")
}

func TestCashOutRun(cur realm, t *testing.T) {
	reset()
	d := makeDeck("cashout")
	addDecks(cur, d)
	uassert.Equal(t, 1, DecksAvailable())

	testing.SetRealm(testing.NewUserRealm(alice))
	id := Start(cross(cur), "alice-seed")
	uassert.Equal(t, 1, id)
	uassert.Equal(t, 1, ActiveGameOf(alice.String()))
	uassert.Equal(t, 0, DecksAvailable())

	col := safeCol(d, "alice-seed", id, 0)
	Step(cross(cur), col)
	uassert.Equal(t, 1, PendingCount())
	uassert.True(t, strings.Contains(PendingJSON(), `"id":1`))

	testing.SetRealm(testing.NewUserRealm(bob)) // anyone can relay a reveal
	Reveal(cross(cur), id, d.hex(0))
	g := mustGame(id)
	uassert.Equal(t, 1, g.Row)
	uassert.Equal(t, int64(12_933), g.MultiplierBps)
	uassert.Equal(t, 0, PendingCount())

	testing.SetRealm(testing.NewUserRealm(alice))
	CashOut(cross(cur))
	uassert.Equal(t, StatusCashedOut.String(), g.Status.String())
	uassert.Equal(t, int64(129), g.Points)
	uassert.Equal(t, 0, ActiveGameOf(alice.String()))
	uassert.Equal(t, 1, UnpublishedCount())

	st := statsOf(alice)
	uassert.Equal(t, 1, st.Runs)
	uassert.Equal(t, 1, st.Cashouts)
	uassert.Equal(t, int64(129), st.Points)

	// The house publishes s9; the realm fills rows 2-9.
	testing.SetRealm(testing.NewUserRealm(tHouse))
	PublishBoard(cross(cur), id, d.hex(8))
	uassert.Equal(t, Rows, len(g.Seeds))
	uassert.Equal(t, Rows, len(g.Masks))
	for r := 0; r < Rows; r++ {
		uassert.Equal(t, int(RowMask(d.seeds[r], "alice-seed", id, r)), int(g.Masks[r]))
	}
	uassert.Equal(t, 0, UnpublishedCount())

	page := Render("game/1")
	uassert.True(t, strings.Contains(page, "# Run #1"))
	uassert.True(t, strings.Contains(page, "cashed out at 1.29×"))
	home := Render("")
	uassert.True(t, strings.Contains(home, "Leaderboard"))
	uassert.True(t, strings.Contains(home, "| 129 |"))
}

func TestLoss(cur realm, t *testing.T) {
	reset()
	// Find a deck whose first row has a trap for this seed (most do: P(no trap) ≈ 24%).
	var d deck
	for i := 0; ; i++ {
		d = makeDeck("loss-" + strconv.Itoa(i))
		if trapCol(d, "s", 1, 0) >= 0 {
			break
		}
	}
	addDecks(cur, d)
	testing.SetRealm(testing.NewUserRealm(alice))
	id := Start(cross(cur), "s")
	Step(cross(cur), trapCol(d, "s", id, 0))
	Reveal(cross(cur), id, d.hex(0))

	g := mustGame(id)
	uassert.Equal(t, StatusLost.String(), g.Status.String())
	uassert.Equal(t, int64(0), g.Points)
	uassert.Equal(t, 0, ActiveGameOf(alice.String()))
	uassert.Equal(t, 1, statsOf(alice).Losses)
	uassert.True(t, strings.Contains(Render("game/1"), "one wrong step on row 1"))
	uassert.True(t, strings.Contains(Render("game/1"), "💥"))
}

func TestCrossTheBridge(cur realm, t *testing.T) {
	reset()
	d := makeDeck("win")
	addDecks(cur, d)
	testing.SetRealm(testing.NewUserRealm(alice))
	id := Start(cross(cur), "win")
	for r := 0; r < Rows; r++ {
		Step(cross(cur), safeCol(d, "win", id, r))
		Reveal(cross(cur), id, d.hex(r))
	}
	g := mustGame(id)
	uassert.Equal(t, StatusWon.String(), g.Status.String())
	uassert.Equal(t, Rows, g.Row)
	uassert.Equal(t, MultiplierAfter(Rows), g.MultiplierBps)
	uassert.Equal(t, 0, UnpublishedCount(), "a cleared board is already fully public")
	uassert.Equal(t, 1, statsOf(alice).Wins)
	uassert.True(t, strings.Contains(GameJSON(id), `"status":"won"`))
}

func TestBadSeeds(cur realm, t *testing.T) {
	reset()
	d := makeDeck("bad")
	addDecks(cur, d)
	testing.SetRealm(testing.NewUserRealm(alice))
	id := Start(cross(cur), "s")

	uassert.AbortsContains(t, cur, "no pending step", func() { Reveal(cross(cur), id, d.hex(0)) })
	Step(cross(cur), 0)
	uassert.AbortsContains(t, cur, "does not match", func() { Reveal(cross(cur), id, d.hex(1)) })                 // skips a link
	uassert.AbortsContains(t, cur, "does not match", func() { Reveal(cross(cur), id, makeDeck("other").hex(0)) }) // another chain
	uassert.AbortsContains(t, cur, "64 hex", func() { Reveal(cross(cur), id, "abcd") })
	uassert.AbortsContains(t, cur, "not valid hex", func() { Reveal(cross(cur), id, strings.Repeat("zz", 32)) })
	uassert.AbortsContains(t, cur, "not found", func() { Reveal(cross(cur), 99, d.hex(0)) })
	Reveal(cross(cur), id, d.hex(0)) // the right one still works
}

func TestTimeout(cur realm, t *testing.T) {
	reset()
	addDecks(cur, makeDeck("timeout"))
	testing.SetRealm(testing.NewUserRealm(alice))
	id := Start(cross(cur), "s")
	Step(cross(cur), 2)
	uassert.AbortsContains(t, cur, "still has time", func() { ClaimTimeout(cross(cur)) })
	testing.SkipHeights(TimeoutBlocks + 1)
	ClaimTimeout(cross(cur))

	g := mustGame(id)
	uassert.Equal(t, StatusTimedOut.String(), g.Status.String())
	uassert.Equal(t, 1, g.Row)
	uassert.Equal(t, int64(12_933), g.MultiplierBps)
	uassert.Equal(t, 0, PendingCount())
	uassert.Equal(t, 1, statsOf(alice).Cashouts)
	uassert.True(t, strings.Contains(Render("game/1"), "🟨"))
	// A late reveal can no longer change the result.
	uassert.AbortsContains(t, cur, "no pending step", func() { Reveal(cross(cur), id, makeDeck("timeout").hex(0)) })
}

func TestTurnRules(cur realm, t *testing.T) {
	reset()
	d := makeDeck("rules")
	addDecks(cur, d, makeDeck("rules-2"))
	testing.SetRealm(testing.NewUserRealm(alice))
	uassert.AbortsContains(t, cur, "no active game", func() { Step(cross(cur), 0) })
	uassert.AbortsContains(t, cur, "client seed", func() { Start(cross(cur), "") })
	uassert.AbortsContains(t, cur, "client seed", func() { Start(cross(cur), "has space") })
	uassert.AbortsContains(t, cur, "client seed", func() { Start(cross(cur), strings.Repeat("a", 65)) })

	id := Start(cross(cur), "s")
	uassert.AbortsContains(t, cur, "still active", func() { Start(cross(cur), "s") })
	uassert.AbortsContains(t, cur, "at least one row", func() { CashOut(cross(cur)) })
	uassert.AbortsContains(t, cur, "column must be", func() { Step(cross(cur), 5) })
	uassert.AbortsContains(t, cur, "column must be", func() { Step(cross(cur), -1) })
	Step(cross(cur), 1)
	uassert.AbortsContains(t, cur, "already waiting", func() { Step(cross(cur), 2) })
	uassert.AbortsContains(t, cur, "waiting for its reveal", func() { CashOut(cross(cur)) })
	uassert.AbortsContains(t, cur, "still active", func() { PublishBoard(cross(cur), id, d.hex(8)) })

	// Forfeit while pending, then a new run takes the next deck.
	Forfeit(cross(cur))
	uassert.Equal(t, StatusForfeited.String(), mustGame(id).Status.String())
	uassert.Equal(t, 0, PendingCount())
	id2 := Start(cross(cur), "s")
	uassert.Equal(t, 2, id2)
	uassert.True(t, bytesEqual(makeDeck("rules-2").commit, mustGame(id2).Commitment), "FIFO decks")

	// Out of decks.
	testing.SetRealm(testing.NewUserRealm(bob))
	uassert.AbortsContains(t, cur, "no decks", func() { Start(cross(cur), "s") })
}

func TestHouseAndAdmin(cur realm, t *testing.T) {
	reset()
	d := makeDeck("auth")
	testing.SetRealm(testing.NewUserRealm(alice))
	uassert.AbortsContains(t, cur, "only the house", func() { AddDecks(cross(cur), hex.EncodeToString(d.commit)) })
	uassert.AbortsContains(t, cur, "admin only", func() { SetHouse(cross(cur), alice) })
	uassert.AbortsContains(t, cur, "admin only", func() { SetAdmin(cross(cur), alice) })

	addDecks(cur, d)
	testing.SetRealm(testing.NewUserRealm(tHouse))
	uassert.AbortsContains(t, cur, "already used", func() { AddDecks(cross(cur), hex.EncodeToString(d.commit)) })
	uassert.AbortsContains(t, cur, "64 hex", func() { AddDecks(cross(cur), "abc") })
	many := make([]string, MaxDecksPerCall+1)
	for i := range many {
		many[i] = hex.EncodeToString(makeDeck("many-" + strconv.Itoa(i)).commit)
	}
	uassert.AbortsContains(t, cur, "per call", func() { AddDecks(cross(cur), strings.Join(many, ",")) })

	testing.SetRealm(testing.NewUserRealm(tAdmin))
	SetHouse(cross(cur), bob)
	uassert.Equal(t, bob.String(), House())
	testing.SetRealm(testing.NewUserRealm(bob))
	AddDecks(cross(cur), " "+strings.ToUpper(hex.EncodeToString(makeDeck("bob").commit))+" ") // trims, any case
	uassert.Equal(t, 2, DecksAvailable())
}

func TestPublishInSteps(cur realm, t *testing.T) {
	reset()
	var d deck
	for i := 0; ; i++ {
		d = makeDeck("pub-" + strconv.Itoa(i))
		if trapCol(d, "s", 1, 0) >= 0 {
			break
		}
	}
	addDecks(cur, d)
	testing.SetRealm(testing.NewUserRealm(alice))
	id := Start(cross(cur), "s")
	Step(cross(cur), trapCol(d, "s", id, 0))
	Reveal(cross(cur), id, d.hex(0))
	g := mustGame(id)
	uassert.Equal(t, 1, len(g.Seeds))

	testing.SetRealm(testing.NewUserRealm(bob))
	uassert.AbortsContains(t, cur, "not a deeper link", func() { PublishBoard(cross(cur), id, makeDeck("nope").hex(8)) })
	uassert.AbortsContains(t, cur, "not a deeper link", func() { PublishBoard(cross(cur), id, d.hex(0)) }) // already known
	PublishBoard(cross(cur), id, d.hex(4))                                                                 // s5: rows 2-5
	uassert.Equal(t, 5, len(g.Seeds))
	uassert.Equal(t, 1, UnpublishedCount())
	PublishBoard(cross(cur), id, d.hex(8)) // s9: rows 6-9
	uassert.Equal(t, Rows, len(g.Seeds))
	uassert.Equal(t, 0, UnpublishedCount())
	uassert.AbortsContains(t, cur, "already public", func() { PublishBoard(cross(cur), id, d.hex(8)) })
	for r := 0; r < Rows; r++ {
		uassert.True(t, bytesEqual(d.seeds[r], g.Seeds[r]))
	}
}

func TestRenderEmptyAndPlayer(cur realm, t *testing.T) {
	reset()
	home := Render("")
	uassert.True(t, strings.Contains(home, "# One Wrong Step"))
	uassert.True(t, strings.Contains(home, "No runs yet"))
	uassert.True(t, strings.Contains(home, "func=Start"), "txlink to Start")
	uassert.True(t, strings.Contains(Render("game/7"), "No game 7"))
	uassert.True(t, strings.Contains(Render("game/x"), "Bad game id"))
	uassert.True(t, strings.Contains(Render("player/g1nobody"), "No runs"))
	uassert.True(t, strings.Contains(Render("player/[x](evil)"), "No runs for `xevil`"), "sanitized")
	uassert.Equal(t, "null", GameJSON(1))
	uassert.Equal(t, "[]", PendingJSON())
	uassert.Equal(t, "null", StatsJSON(alice.String()))

	addDecks(cur, makeDeck("p"))
	testing.SetRealm(testing.NewUserRealm(alice))
	Start(cross(cur), "s")
	uassert.True(t, strings.Contains(Render("player/"+alice.String()), "runs 1"))
	uassert.True(t, strings.Contains(StatsJSON(alice.String()), `"runs":1`))
	uassert.True(t, strings.Contains(Render("game/1"), "Your move"))
}
