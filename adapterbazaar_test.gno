package adapterbazaar

import (
	"strings"
	"testing"

	"chain"
	"chain/banker"
)

const (
	hashA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
	hashB = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
	hashC = "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"
)

var (
	creatorAddr = address("g1wdjkuer9wgc47h6lta047h6lta047h6l56jtjc")
	buyerAddr   = address("g1wfjkx6tsd9jkuap3ta047h6lta047h6lkk20gv")
	ownerAddr   = address("g1wdjkuer9wge97h6lta047h6lta047h6ltfacad")
	stranger    = address("g1wfjkx6tsd9jkuapjta047h6lta047h6lducc3v")
)

func reset() {
	owner = ownerAddr
	adapters = []Adapter{}
	purchases = make(map[string]int)
	ratings = make(map[string]int)
	versions = make(map[string]string)
	testing.SetOriginSend(nil)
}

// NOTE: testing.SetRealm must be called in the test frame itself;
// a helper frame patch does not reach cross(cur) in the test.
func balance(who address) int64 {
	return banker.NewReadonlyBanker().GetCoin(who, denom)
}

func mustAbort(t *testing.T, what string, f func()) {
	if revive(f) == nil {
		t.Fatalf("expected abort: %s", what)
	}
}

func TestPublishBuyRateFlow(cur realm, t *testing.T) {
	reset()
	testing.SetRealm(testing.NewUserRealm(creatorAddr))
	id := PublishAdapter(cross(cur), "Cyber Costume Pack", "SDXL", hashA, hashB, "10 cyber outfits", 25000000)
	if id != 1 || Count() != 1 {
		t.Fatalf("expected id 1, got %d", id)
	}
	if GetVersionHash(1, 1) != hashA {
		t.Fatalf("version hash not recorded")
	}

	// Buyer pays exactly 25 GNOT; the envelope lands at the realm.
	pkgAddr := chain.PackageAddress("gno.land/r/dev/adapterbazaar")
	testing.IssueCoins(pkgAddr, chain.NewCoins(chain.NewCoin(denom, 25000000)))
	creatorBefore, ownerBefore := balance(creatorAddr), balance(ownerAddr)
	testing.SetRealm(testing.NewUserRealm(buyerAddr))
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin(denom, 25000000)))
	BuyAdapter(cross(cur), id)
	testing.SetOriginSend(nil)

	if !HasAccess(id, buyerAddr) || PurchasedVersion(id, buyerAddr) != 1 {
		t.Fatalf("licence not recorded")
	}
	if got := balance(creatorAddr) - creatorBefore; got != 22500000 {
		t.Fatalf("creator share: want 22500000, got %d", got)
	}
	if got := balance(ownerAddr) - ownerBefore; got != 2500000 {
		t.Fatalf("owner fee: want 2500000, got %d", got)
	}
	if GetAdapter(id).Sales != 1 {
		t.Fatalf("sales not counted")
	}

	// Rating: one per buyer, changeable, never stacked.
	RateAdapter(cross(cur), id, 5)
	RateAdapter(cross(cur), id, 3)
	a := GetAdapter(id)
	if a.RatingCount != 1 || a.RatingSum != 3 || RatingOf(id, buyerAddr) != 3 {
		t.Fatalf("rating stacked or wrong: count=%d sum=%d", a.RatingCount, a.RatingSum)
	}

	// New version: buyer keeps access, old hash stays verifiable.
	testing.SetRealm(testing.NewUserRealm(creatorAddr))
	PublishVersion(cross(cur), id, hashC, -1)
	if !HasAccess(id, buyerAddr) {
		t.Fatalf("buyer lost access after new version")
	}
	if GetVersionHash(id, 1) != hashA || GetVersionHash(id, 2) != hashC {
		t.Fatalf("version history broken")
	}
	if !strings.Contains(Render(""), "Cyber Costume Pack") {
		t.Fatalf("render missing listing")
	}
	if !strings.Contains(Render("adapter/1"), "25 GNOT") {
		t.Fatalf("detail render missing price")
	}
}

func TestBuyRejections(cur realm, t *testing.T) {
	reset()
	testing.SetRealm(testing.NewUserRealm(creatorAddr))
	id := PublishAdapter(cross(cur), "Pack", "SDXL", hashA, "", "desc", 1000000)

	// Creator cannot buy own adapter.
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin(denom, 1000000)))
	mustAbort(t, "creator self-buy", func() { BuyAdapter(cross(cur), id) })

	// Underpayment and overpayment both rejected (exact price only).
	testing.SetRealm(testing.NewUserRealm(buyerAddr))
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin(denom, 999999)))
	mustAbort(t, "underpay", func() { BuyAdapter(cross(cur), id) })
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin(denom, 1000001)))
	mustAbort(t, "overpay", func() { BuyAdapter(cross(cur), id) })
	testing.SetOriginSend(nil)
	if HasAccess(id, buyerAddr) {
		t.Fatalf("failed buys must not grant access")
	}

	// Non-buyer cannot rate.
	mustAbort(t, "rate without buying", func() { RateAdapter(cross(cur), id, 5) })

	// A real buy, then a second buy is rejected.
	pkgAddr := chain.PackageAddress("gno.land/r/dev/adapterbazaar")
	testing.IssueCoins(pkgAddr, chain.NewCoins(chain.NewCoin(denom, 1000000)))
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin(denom, 1000000)))
	BuyAdapter(cross(cur), id)
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin(denom, 1000000)))
	mustAbort(t, "double buy", func() { BuyAdapter(cross(cur), id) })
	testing.SetOriginSend(nil)
}

func TestFreeAdapterAndValidation(cur realm, t *testing.T) {
	reset()
	testing.SetRealm(testing.NewUserRealm(creatorAddr))
	mustAbort(t, "bad hash", func() {
		PublishAdapter(cross(cur), "X", "SDXL", "notahash", "", "d", 0)
	})
	mustAbort(t, "empty name", func() {
		PublishAdapter(cross(cur), "", "SDXL", hashA, "", "d", 0)
	})
	id := PublishAdapter(cross(cur), "Free Pack", "SDXL", hashA, "", "free", 0)
	testing.SetRealm(testing.NewUserRealm(buyerAddr))
	BuyAdapter(cross(cur), id) // no coins attached
	if !HasAccess(id, buyerAddr) {
		t.Fatalf("free licence not recorded")
	}
	// Attaching coins to a free adapter is rejected.
	testing.SetRealm(testing.NewUserRealm(stranger))
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin(denom, 1)))
	mustAbort(t, "paying for free adapter", func() { BuyAdapter(cross(cur), id) })
	testing.SetOriginSend(nil)
}

func TestDeactivateAndRenderEscapes(cur realm, t *testing.T) {
	reset()
	testing.SetRealm(testing.NewUserRealm(creatorAddr))
	id := PublishAdapter(cross(cur), "# Evil [link](x)", "SDXL", hashA, "", "desc", 1000000)
	if !strings.Contains(Render(""), "\\# Evil") || strings.Contains(Render(""), "[link](x)") {
		t.Fatalf("markdown injection not escaped")
	}
	testing.SetRealm(testing.NewUserRealm(stranger))
	mustAbort(t, "stranger deactivate", func() { Deactivate(cross(cur), id) })
	testing.SetRealm(testing.NewUserRealm(creatorAddr))
	Deactivate(cross(cur), id)
	testing.SetRealm(testing.NewUserRealm(buyerAddr))
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin(denom, 1000000)))
	mustAbort(t, "buy deactivated", func() { BuyAdapter(cross(cur), id) })
	testing.SetOriginSend(nil)
	testing.SetRealm(testing.NewUserRealm(ownerAddr))
	Reactivate(cross(cur), id)
	if !GetAdapter(id).Active {
		t.Fatalf("reactivate failed")
	}
}

func TestFormatGNOT(t *testing.T) {
	cases := map[int64]string{0: "0", 1: "0.000001", 1500000: "1.5", 25000000: "25"}
	for in, want := range cases {
		if got := formatGNOT(in); got != want {
			t.Fatalf("formatGNOT(%d) = %s, want %s", in, got, want)
		}
	}
}
