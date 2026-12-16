// Package adapterbazaar is Adapter Bazaar: a marketplace realm for small
// AI adapters (LoRA-style add-ons that give a base model a new style or
// costume without retraining the big model).
//
// The adapter file itself stays off-chain. What lives on-chain is the
// part that needs trust: the SHA-256 hash of the file, its version
// history, the price, the payment split (90% creator / 10% bazaar fee),
// who bought a licence, and buyer ratings. A buyer downloads the file
// from wherever the creator hosts it and checks it against the hash
// recorded here, so a swapped or corrupted file is detectable.
//
// Buy once: a purchase is a lifetime licence for that adapter,
// including later versions. The version bought is recorded for
// provenance. Each buyer holds exactly one rating, which they may
// change; ratings cannot be stacked by rating repeatedly.
//
// Payments are exact: BuyAdapter requires precisely Price ugnot
// attached to a direct user call, so no overpayment can be stranded in
// the realm and no other denom can be trapped here.
package adapterbazaar

import (
	"strconv"

	"chain"
	"chain/banker"
	"chain/runtime/unsafe"
)

// Adapter is one AI adapter listed in the Bazaar.
// AdapterHash is the SHA-256 of the adapter file (64 hex chars).
// PreviewHash is the SHA-256 of the preview image or video, or empty.
type Adapter struct {
	ID          int
	Creator     address
	Name        string
	BaseModel   string
	AdapterHash string
	PreviewHash string
	Description string
	Price       int64 // in ugnot, 1 GNOT = 1000000 ugnot
	Version     int
	Sales       int
	RatingSum   int
	RatingCount int
	Active      bool
}

const (
	denom       = "ugnot"
	maxPrice    = 1000000000000 // 1,000,000 GNOT; keeps split math far from overflow
	maxNameLen  = 80
	maxModelLen = 64
	maxDescLen  = 500
	feePercent  = 10
	hashHexLen  = 64
)

var (
	owner    address
	adapters []Adapter
	// purchases key is "adapterID:buyer" -> version bought (0 = none)
	purchases map[string]int
	// ratings key is "adapterID:buyer" -> stars given (0 = none)
	ratings map[string]int
	// versions key is "adapterID:version" -> adapter file hash
	versions map[string]string
)

func init(cur realm) {
	// The deployer becomes the bazaar owner (fee recipient). This is
	// the only moment cur.Previous() is the deployer. Under `gno test`
	// there is no deployer and owner stays empty; BuyAdapter then pays
	// the fee share to the creator instead of sending to an empty
	// address.
	owner = cur.Previous().Address()
	adapters = []Adapter{}
	purchases = make(map[string]int)
	ratings = make(map[string]int)
	versions = make(map[string]string)
}

// Owner returns the bazaar owner (the deployer), who receives the fee.
func Owner() address { return owner }

// Count returns how many adapters have ever been published.
func Count() int { return len(adapters) }

func purchaseKey(id int, buyer address) string {
	return strconv.Itoa(id) + ":" + string(buyer)
}

func versionKey(id int, version int) string {
	return strconv.Itoa(id) + ":" + strconv.Itoa(version)
}

func isHash(s string) bool {
	if len(s) != hashHexLen {
		return false
	}
	for i := 0; i < len(s); i++ {
		c := s[i]
		if !(c >= '0' && c <= '9' || c >= 'a' && c <= 'f' || c >= 'A' && c <= 'F') {
			return false
		}
	}
	return true
}

func checkListing(name, baseModel, adapterHash, previewHash, description string, price int64) {
	if name == "" || len(name) > maxNameLen {
		panic("name required, max 80 chars")
	}
	if len(baseModel) > maxModelLen {
		panic("baseModel max 64 chars")
	}
	if !isHash(adapterHash) {
		panic("adapterHash must be SHA-256 of the file, 64 hex chars")
	}
	if previewHash != "" && !isHash(previewHash) {
		panic("previewHash must be empty or SHA-256, 64 hex chars")
	}
	if len(description) > maxDescLen {
		panic("description max 500 chars")
	}
	if price < 0 || price > maxPrice {
		panic("price out of range")
	}
}

// mustNoCoins rejects coins attached to a non-payable call, so nothing
// can be stranded in the realm by mistake.
func mustNoCoins() {
	if len(unsafe.OriginSend()) != 0 {
		panic("do not attach coins to this call")
	}
}

// PublishAdapter creates a new listing and returns its ID (from 1).
// Price is in ugnot: 25000000 = 25 GNOT. Price 0 lists it free.
func PublishAdapter(cur realm, name, baseModel, adapterHash, previewHash, description string, price int64) int {
	mustNoCoins()
	checkListing(name, baseModel, adapterHash, previewHash, description, price)
	id := len(adapters) + 1
	adapters = append(adapters, Adapter{
		ID: id, Creator: cur.Previous().Address(), Name: name,
		BaseModel: baseModel, AdapterHash: adapterHash,
		PreviewHash: previewHash, Description: description,
		Price: price, Version: 1, Active: true,
	})
	versions[versionKey(id, 1)] = adapterHash
	return id
}

// PublishVersion adds a new version of an adapter. Only its creator.
// newPrice < 0 keeps the current price. Existing buyers keep access:
// a purchase is a lifetime licence, including later versions.
func PublishVersion(cur realm, id int, newHash string, newPrice int64) {
	mustNoCoins()
	a := getAdapterOrPanic(id)
	if cur.Previous().Address() != a.Creator {
		panic("only creator can publish new version")
	}
	if !isHash(newHash) {
		panic("newHash must be SHA-256 of the file, 64 hex chars")
	}
	if newPrice > maxPrice {
		panic("price out of range")
	}
	a.Version++
	a.AdapterHash = newHash
	if newPrice >= 0 {
		a.Price = newPrice
	}
	adapters[id-1] = a
	versions[versionKey(id, a.Version)] = newHash
}

// BuyAdapter buys a lifetime licence for an adapter. Attach exactly
// Price ugnot to the call (-send <price>ugnot). The realm splits it
// 90% to the creator and 10% to the bazaar owner in the same
// transaction. Buying twice is rejected; creators cannot buy their own.
func BuyAdapter(cur realm, id int) {
	// Payment safety: OriginSend reports the coins attached to the
	// original transaction. Only a direct user call guarantees that
	// envelope actually landed at this realm, so check that first,
	// before reading the amount.
	if !cur.Previous().IsUserCall() {
		panic("BuyAdapter must be called directly by a user")
	}
	caller := cur.Previous().Address()
	a := getAdapterOrPanic(id)
	if !a.Active {
		panic("adapter not active")
	}
	if caller == a.Creator {
		panic("creator cannot buy own adapter")
	}
	if purchases[purchaseKey(id, caller)] != 0 {
		panic("already purchased: licence is lifetime, including new versions")
	}
	sent := unsafe.OriginSend()
	if a.Price == 0 {
		if len(sent) != 0 {
			panic("this adapter is free: attach no coins")
		}
	} else if len(sent) != 1 || sent[0].Denom != denom || sent[0].Amount != a.Price {
		panic("attach exactly the price in ugnot: " + strconv.FormatInt(a.Price, 10) + "ugnot")
	}

	// Effects before payment.
	purchases[purchaseKey(id, caller)] = a.Version
	a.Sales++
	adapters[id-1] = a

	if a.Price == 0 {
		return
	}
	fee := a.Price * feePercent / 100
	creatorShare := a.Price - fee
	feeTo := owner
	if feeTo == address("") || feeTo == a.Creator {
		creatorShare = a.Price
		fee = 0
	}
	bk := banker.NewBanker(banker.BankerTypeRealmSend, cur)
	if creatorShare > 0 {
		bk.SendCoins(cur.Address(), a.Creator, chain.NewCoins(chain.NewCoin(denom, creatorShare)))
	}
	if fee > 0 {
		bk.SendCoins(cur.Address(), feeTo, chain.NewCoins(chain.NewCoin(denom, fee)))
	}
}

// RateAdapter rates an adapter 1 to 5 stars. Only buyers can rate, and
// each buyer holds one rating: rating again changes it, it does not
// add another.
func RateAdapter(cur realm, id int, stars int) {
	mustNoCoins()
	caller := cur.Previous().Address()
	a := getAdapterOrPanic(id)
	if stars < 1 || stars > 5 {
		panic("stars must be 1 to 5")
	}
	key := purchaseKey(id, caller)
	if purchases[key] == 0 {
		panic("only buyers can rate")
	}
	if prev := ratings[key]; prev != 0 {
		a.RatingSum += stars - prev
	} else {
		a.RatingSum += stars
		a.RatingCount++
	}
	ratings[key] = stars
	adapters[id-1] = a
}

// HasAccess reports whether buyer holds a licence for the adapter.
// Off-chain download gates can query this for any address.
func HasAccess(id int, buyer address) bool {
	return purchases[purchaseKey(id, buyer)] != 0
}

// PurchasedVersion returns the version buyer purchased, or 0 if none.
func PurchasedVersion(id int, buyer address) int {
	return purchases[purchaseKey(id, buyer)]
}

// RatingOf returns the stars buyer gave the adapter, or 0 if none.
func RatingOf(id int, buyer address) int {
	return ratings[purchaseKey(id, buyer)]
}

// GetAdapter returns one adapter by ID.
func GetAdapter(id int) Adapter { return getAdapterOrPanic(id) }

// ListAdapters returns every adapter, including deactivated ones.
func ListAdapters() []Adapter { return adapters }

// GetVersionHash returns the file hash recorded for a version, so a
// buyer can verify a download of any version, not just the latest.
func GetVersionHash(id int, version int) string {
	h := versions[versionKey(id, version)]
	if h == "" {
		panic("version not found")
	}
	return h
}

// Deactivate hides an adapter from sale. Only creator or owner.
// Existing licences and ratings are untouched.
func Deactivate(cur realm, id int) {
	mustNoCoins()
	a := getAdapterOrPanic(id)
	caller := cur.Previous().Address()
	if caller != a.Creator && caller != owner {
		panic("only creator or owner")
	}
	a.Active = false
	adapters[id-1] = a
}

// Reactivate puts a deactivated adapter back on sale.
func Reactivate(cur realm, id int) {
	mustNoCoins()
	a := getAdapterOrPanic(id)
	caller := cur.Previous().Address()
	if caller != a.Creator && caller != owner {
		panic("only creator or owner")
	}
	a.Active = true
	adapters[id-1] = a
}

// TransferOwnership hands the bazaar (and its fee) to a new owner.
func TransferOwnership(cur realm, newOwner address) {
	mustNoCoins()
	if owner == address("") || cur.Previous().Address() != owner {
		panic("only owner")
	}
	if !newOwner.IsValid() {
		panic("invalid address")
	}
	owner = newOwner
}

func getAdapterOrPanic(id int) Adapter {
	if id < 1 || id > len(adapters) {
		panic("adapter not found")
	}
	return adapters[id-1]
}

// avgRatingX10 returns the average rating times 10, so 45 means 4.5.
func avgRatingX10(a Adapter) int {
	if a.RatingCount == 0 {
		return 0
	}
	return a.RatingSum * 10 / a.RatingCount
}

// formatGNOT renders ugnot as a GNOT decimal, e.g. 25000000 -> "25",
// 1500000 -> "1.5".
func formatGNOT(ugnot int64) string {
	whole := ugnot / 1000000
	frac := ugnot % 1000000
	if frac == 0 {
		return strconv.FormatInt(whole, 10)
	}
	fs := strconv.FormatInt(frac+1000000, 10)[1:] // zero-pad to 6
	for len(fs) > 0 && fs[len(fs)-1] == '0' {
		fs = fs[:len(fs)-1]
	}
	return strconv.FormatInt(whole, 10) + "." + fs
}

// escapeMD neutralises markdown in user-supplied text so a listing
// cannot inject headings, links or images into the gnoweb page.
func escapeMD(s string) string {
	out := ""
	for i := 0; i < len(s); i++ {
		switch s[i] {
		case '\\', '`', '*', '_', '[', ']', '(', ')', '#', '<', '>', '|', '\n', '\r':
			out += "\\"
		}
		out += string(s[i])
	}
	return out
}

func renderAdapter(a Adapter) string {
	avg := avgRatingX10(a)
	out := "### " + strconv.Itoa(a.ID) + ". " + escapeMD(a.Name) + "\n\n"
	out += "- Base model: " + escapeMD(a.BaseModel) + "\n"
	if a.Price == 0 {
		out += "- Price: free\n"
	} else {
		out += "- Price: " + formatGNOT(a.Price) + " GNOT (" + strconv.FormatInt(a.Price, 10) + " ugnot)\n"
	}
	out += "- Version: v" + strconv.Itoa(a.Version) + " | Sales: " + strconv.Itoa(a.Sales) + "\n"
	out += "- Rating: " + strconv.Itoa(avg/10) + "." + strconv.Itoa(avg%10) +
		" (" + strconv.Itoa(a.RatingCount) + " ratings)\n"
	out += "- Creator: " + string(a.Creator) + "\n"
	out += "- Adapter SHA-256: `" + a.AdapterHash + "`\n"
	if a.PreviewHash != "" {
		out += "- Preview SHA-256: `" + a.PreviewHash + "`\n"
	}
	out += "- Description: " + escapeMD(a.Description) + "\n\n"
	return out
}

// Render is the gnoweb frontend. "" lists every adapter for sale;
// "adapter/<id>" shows one adapter.
func Render(path string) string {
	if len(path) > 8 && path[:8] == "adapter/" {
		id, err := strconv.Atoi(path[8:])
		if err != nil || id < 1 || id > len(adapters) {
			return "# Adapter Bazaar\n\nAdapter not found.\n"
		}
		return "# Adapter Bazaar\n\n" + renderAdapter(adapters[id-1])
	}
	out := "# Adapter Bazaar\n\n"
	out += "Buy once. Plug in anywhere. Small AI adapters for new styles and costumes, without retraining the big model.\n\n"
	out += "How it works: a creator publishes the SHA-256 hash and price of an adapter file. " +
		"A buyer pays GNOT and the realm splits it 90% to the creator, 10% bazaar fee, in the same transaction. " +
		"The purchase is a lifetime licence, including later versions, and the buyer can rate the adapter. " +
		"The file stays off-chain; verify your download against the hash recorded here.\n\n"
	out += "## Adapters for sale\n\n"
	shown := 0
	for _, a := range adapters {
		if !a.Active {
			continue
		}
		out += renderAdapter(a)
		shown++
	}
	if shown == 0 {
		out += "No adapters yet. Be the first to publish.\n\n"
	}
	out += "## For buyers\n\n"
	out += "Call `BuyAdapter(ID)` with exactly the price attached in ugnot. " +
		"Then `HasAccess(ID, yourAddress)` confirms your licence, and `RateAdapter(ID, stars)` rates it 1 to 5.\n\n"
	out += "## For creators\n\n"
	out += "Call `PublishAdapter(name, baseModel, adapterHash, previewHash, description, price)`. " +
		"Hashes are SHA-256 of your files, 64 hex chars. Price is in ugnot (1000000 ugnot = 1 GNOT); 0 lists it free. " +
		"Ship updates with `PublishVersion(ID, newHash, newPrice)`; existing buyers keep access.\n"
	return out
}
