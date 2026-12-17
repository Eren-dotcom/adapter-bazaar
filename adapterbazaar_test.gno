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
	pendingOwner = address("")
	adapters = []Adapter{}
	purchases = make(map[string]int)
	ratings = make(map[string]int)
	versions = make(map[string]string)
	totalSales = 0
	totalVolumeUgnot = 0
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

func TestURLsAndDiscovery(cur realm, t *testing.T) {
	reset()
	testing.SetRealm(testing.NewUserRealm(creatorAddr))
	id := PublishAdapter(cross(cur), "Pack", "SDXL", hashA, hashB, "desc", 1000000)
	SetDownloadURL(cross(cur), id, "https://example.com/pack.safetensors")
	SetPreviewURL(cross(cur), id, "https://example.com/preview.png")
	if GetAdapter(id).DownloadURL != "https://example.com/pack.safetensors" {
		t.Fatalf("download URL not stored")
	}
	if !strings.Contains(Render("adapter/1"), "example.com/pack.safetensors") {
		t.Fatalf("render missing download URL")
	}
	mustAbort(t, "http URL", func() { SetDownloadURL(cross(cur), id, "http://example.com/x") })
	mustAbort(t, "javascript URL", func() { SetDownloadURL(cross(cur), id, "javascript:alert(1)") })
	mustAbort(t, "URL with quote", func() { SetDownloadURL(cross(cur), id, "https://e.com/\"x") })
	testing.SetRealm(testing.NewUserRealm(stranger))
	mustAbort(t, "stranger sets URL", func() { SetDownloadURL(cross(cur), id, "https://e.com/x") })

	// Discovery queries.
	if len(ListByCreator(creatorAddr)) != 1 || len(ListByCreator(stranger)) != 0 {
		t.Fatalf("ListByCreator wrong")
	}
	if VersionCount(id) != 1 {
		t.Fatalf("VersionCount wrong")
	}
	pkgAddr := chain.PackageAddress("gno.land/r/dev/adapterbazaar")
	testing.IssueCoins(pkgAddr, chain.NewCoins(chain.NewCoin(denom, 1000000)))
	testing.SetRealm(testing.NewUserRealm(buyerAddr))
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin(denom, 1000000)))
	BuyAdapter(cross(cur), id)
	testing.SetOriginSend(nil)
	lics := LicensesOf(buyerAddr)
	if len(lics) != 1 || lics[0] != id {
		t.Fatalf("LicensesOf wrong: %v", lics)
	}
	listings, sales, volume := Stats()
	if listings != 1 || sales != 1 || volume != 1000000 {
		t.Fatalf("Stats wrong: %d %d %d", listings, sales, volume)
	}
}

func TestOwnershipTwoStepAndSweep(cur realm, t *testing.T) {
	reset()
	testing.SetRealm(testing.NewUserRealm(creatorAddr))
	id := PublishAdapter(cross(cur), "Pack", "SDXL", hashA, "", "desc", 1000000)

	// Two-step transfer: pending owner must accept.
	testing.SetRealm(testing.NewUserRealm(stranger))
	mustAbort(t, "stranger starts transfer", func() { TransferOwnership(cross(cur), stranger) })
	testing.SetRealm(testing.NewUserRealm(ownerAddr))
	TransferOwnership(cross(cur), stranger)
	if Owner() != ownerAddr || PendingOwner() != stranger {
		t.Fatalf("transfer should be pending, not done")
	}
	testing.SetRealm(testing.NewUserRealm(buyerAddr))
	mustAbort(t, "wrong address accepts", func() { AcceptOwnership(cross(cur)) })
	testing.SetRealm(testing.NewUserRealm(stranger))
	AcceptOwnership(cross(cur))
	if Owner() != stranger || PendingOwner() != address("") {
		t.Fatalf("ownership not transferred")
	}
	// Fee now goes to the new owner.
	pkgAddr := chain.PackageAddress("gno.land/r/dev/adapterbazaar")
	testing.IssueCoins(pkgAddr, chain.NewCoins(chain.NewCoin(denom, 1000000)))
	before := balance(stranger)
	testing.SetRealm(testing.NewUserRealm(buyerAddr))
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin(denom, 1000000)))
	BuyAdapter(cross(cur), id)
	testing.SetOriginSend(nil)
	if got := balance(stranger) - before; got != 100000 {
		t.Fatalf("new owner fee: want 100000, got %d", got)
	}

	// Sweep rescues coins sent to the realm by plain transfer.
	testing.IssueCoins(pkgAddr, chain.NewCoins(chain.NewCoin(denom, 5000)))
	testing.SetRealm(testing.NewUserRealm(buyerAddr))
	mustAbort(t, "non-owner sweep", func() { SweepStuckCoins(cross(cur)) })
	before = balance(stranger)
	testing.SetRealm(testing.NewUserRealm(stranger)) // current owner
	SweepStuckCoins(cross(cur))
	if got := balance(stranger) - before; got != 5000 {
		t.Fatalf("sweep: want 5000, got %d", got)
	}
	mustAbort(t, "sweep empty", func() { SweepStuckCoins(cross(cur)) })
}

func TestPriceAndRenderEdges(cur realm, t *testing.T) {
	reset()
	testing.SetRealm(testing.NewUserRealm(creatorAddr))
	// Price must make the 90/10 split exact.
	mustAbort(t, "price 15 ugnot", func() {
		PublishAdapter(cross(cur), "X", "SDXL", hashA, "", "d", 15)
	})
	mustAbort(t, "price 1 ugnot", func() {
		PublishAdapter(cross(cur), "X", "SDXL", hashA, "", "d", 1)
	})
	// Smallest paid price: 10 ugnot splits exactly 9/1.
	id := PublishAdapter(cross(cur), "Tiny", "SDXL", hashA, "", "d", 10)
	pkgAddr := chain.PackageAddress("gno.land/r/dev/adapterbazaar")
	testing.IssueCoins(pkgAddr, chain.NewCoins(chain.NewCoin(denom, 10)))
	creatorBefore, ownerBefore := balance(creatorAddr), balance(ownerAddr)
	testing.SetRealm(testing.NewUserRealm(buyerAddr))
	// Wrong denom and multi-denom envelopes are rejected.
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin("uatom", 10)))
	mustAbort(t, "wrong denom", func() { BuyAdapter(cross(cur), id) })
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin(denom, 10), chain.NewCoin("uatom", 1)))
	mustAbort(t, "multi denom", func() { BuyAdapter(cross(cur), id) })
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin(denom, 10)))
	BuyAdapter(cross(cur), id)
	testing.SetOriginSend(nil)
	if balance(creatorAddr)-creatorBefore != 9 || balance(ownerAddr)-ownerBefore != 1 {
		t.Fatalf("tiny split not exact 9/1")
	}

	// Owner selling own adapter keeps the full price (no self-fee).
	reset()
	owner = creatorAddr
	testing.SetRealm(testing.NewUserRealm(creatorAddr))
	id = PublishAdapter(cross(cur), "Mine", "SDXL", hashA, "", "d", 1000000)
	testing.IssueCoins(pkgAddr, chain.NewCoins(chain.NewCoin(denom, 1000000)))
	creatorBefore = balance(creatorAddr)
	testing.SetRealm(testing.NewUserRealm(buyerAddr))
	testing.SetOriginSend(chain.NewCoins(chain.NewCoin(denom, 1000000)))
	BuyAdapter(cross(cur), id)
	testing.SetOriginSend(nil)
	if got := balance(creatorAddr) - creatorBefore; got != 1000000 {
		t.Fatalf("owner-creator should keep full price, got %d", got)
	}

	// Unicode survives escaping; layout injection does not.
	reset()
	testing.SetRealm(testing.NewUserRealm(creatorAddr))
	PublishAdapter(cross(cur), "हिंदी पैक 🎨", "SDXL", hashA, "", "line one\n# heading\n- list ![x](y)", 0)
	page := Render("")
	if !strings.Contains(page, "हिंदी पैक 🎨") {
		t.Fatalf("unicode name corrupted in render")
	}
	if strings.Contains(page, "\n# heading") || strings.Contains(page, "![x](y)") {
		t.Fatalf("markdown layout injection not neutralised")
	}
	// Invalid paths get a clean not-found, never the catalogue.
	for _, p := range []string{"adapter/", "adapter/abc", "adapter/99", "garbage", "page/0", "page/99"} {
		if !strings.Contains(Render(p), "not found") {
			t.Fatalf("Render(%q) should be not found", p)
		}
	}
	// Deactivated detail carries the warning; empty catalogue wording.
	Deactivate(cross(cur), 1)
	if !strings.Contains(Render("adapter/1"), "Not currently for sale") {
		t.Fatalf("deactivated detail missing warning")
	}
	if !strings.Contains(Render(""), "No adapters currently for sale") {
		t.Fatalf("all-inactive catalogue wording wrong")
	}

	// Pagination: 25 listings -> page 1 has 20, page 2 the rest.
	reset()
	testing.SetRealm(testing.NewUserRealm(creatorAddr))
	for i := 0; i < 25; i++ {
		PublishAdapter(cross(cur), "Pack", "SDXL", hashA, "", "d", 0)
	}
	if !strings.Contains(Render(""), "page 1 of 2") || !strings.Contains(Render("page/2"), "25. Pack") {
		t.Fatalf("pagination broken")
	}
	if strings.Contains(Render(""), "25. Pack") {
		t.Fatalf("page 1 should be bounded at 20 listings")
	}
	if len(ListAdaptersPage(20, 50)) != 5 || len(ListAdaptersPage(0, 1000)) != 25 {
		t.Fatalf("ListAdaptersPage bounds wrong")
	}
}
