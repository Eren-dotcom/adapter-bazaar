# Adapter Bazaar

Buy once. Plug in anywhere.

Adapter Bazaar is a marketplace realm on Gno.land for small AI adapters —
LoRA-style add-ons that give a base model a new style or costume without
retraining the big model.

The adapter file itself stays off-chain, where creators already host files.
What lives on-chain is the part that needs trust:

- the **SHA-256 hash** of the adapter file and every published version,
- the **price** and an atomic payment split — **90% creator / 10% bazaar fee**,
- **who holds a licence** (`HasAccess(id, address)`), queryable by any
  download gate,
- **buyer ratings** — one per buyer, changeable, never stackable.

A purchase is a **lifetime licence**, including later versions. A buyer
downloads the file from wherever the creator hosts it and verifies it
against the hash recorded on-chain, so a swapped or corrupted file is
detectable. `GetVersionHash(id, version)` keeps every version verifiable,
not just the latest.

Built for the Gnome Tavern Hackathon (Gno.land, DoraHacks). Not an official
Gno.land product.

## How it works

1. **Creator** hashes the adapter file (`sha256sum file.safetensors`) and
   calls `PublishAdapter(name, baseModel, adapterHash, previewHash,
   description, price)`. Price is in ugnot (1,000,000 ugnot = 1 GNOT);
   `0` lists it free.
2. **Buyer** calls `BuyAdapter(id)` with exactly the price attached
   (`-send <price>ugnot`). Exact payment only: overpayment, underpayment,
   wrong denom, double-buying, and buying your own adapter are all
   rejected, so no coins can be stranded in the realm.
3. The realm splits the payment in the same transaction and records the
   licence and the version bought.
4. **Buyer** rates with `RateAdapter(id, stars)` (1–5, buyers only).
5. **Creator** ships updates with `PublishVersion(id, newHash, newPrice)`;
   existing buyers keep access. `Deactivate` / `Reactivate` control sales
   without touching existing licences.

The gnoweb page (`Render`) lists everything for sale with price, sales,
rating, creator, and file hash. User text is markdown-escaped before it
reaches the page.

## Security notes

- Payment entry point requires a direct user call
  (`cur.Previous().IsUserCall()`) before reading `unsafe.OriginSend()` —
  the pair, never one alone — so an intermediary realm cannot fake the
  payment envelope and drain realm balance.
- Effects (licence, sales) are recorded before coins move.
- Non-payable calls reject attached coins.
- Hashes must be 64 hex chars; name/model/description lengths and price
  are capped; split math cannot overflow at the price cap.
- Caller identity always comes from `cur.Previous()`, never a parameter.
- No external package dependencies: the realm deploys as one file.

Honest limit: the realm records licences and hashes; it cannot force a
creator to hand over the file. Delivery is gated off-chain by checking
`HasAccess`, and the hash proves the delivered file is the listed one.

## Run it locally

Requires the Gno toolchain v1.8.0: https://docs.gno.land/builders/install/

```sh
export GNOROOT="$HOME/.gno/src"   # if your install needs it
gno fmt -w .
gno lint .
gno test -v .                     # 5 tests: publish/buy/rate, rejections,
                                  # free adapters, deactivate, formatting
gnodev local .                    # local chain + gnoweb at localhost:8888
```

## Deploy

The package path must be your own address namespace:
`gno.land/r/<your-g1-address>/adapterbazaar`. Set it in `gnomod.toml`
first (the repo ships `gno.land/r/dev/adapterbazaar` for local dev).
Deploy only `adapterbazaar.gno` + `gnomod.toml` from a staging folder —
every uploaded byte locks a storage deposit (~100 ugnot/byte), so keep
tests and docs in the repo, not on-chain.

Testnet (Onyx, free tokens from https://faucet.gno.land):

```sh
gnokey maketx addpkg \
  -pkgpath "gno.land/r/<your-g1-address>/adapterbazaar" \
  -pkgdir ./deploy \
  -gas-fee 20000ugnot -gas-wanted 20000000 \
  -max-deposit 3000000ugnot \
  -chainid onyx-1 -remote https://rpc.onyx.testnets.gno.land:443 \
  <your-key>
```

Mainnet is the same command with `-chainid gnoland-1` and
`-remote https://rpc.gno.land:443`. Mainnet paths are permanent — check
the path before you deploy. Estimated mainnet cost for this realm:
roughly 1.5–3 GNOT (storage deposit for ~14 KB of source, plus gas).

After deploying, seed the demo listings (hashes of `demo/*.json` in this
repo) and buy one from a second account so the page shows a real sale
and rating:

```sh
# creator account
gnokey maketx call -pkgpath "gno.land/r/<addr>/adapterbazaar" \
  -func PublishAdapter \
  -args "Cyber Costume Pack" -args SDXL \
  -args 388387089f00df6dd87c4d47af359b4f6b1add44e2517ddbc6300c53458e071f \
  -args "" -args "10 cyber outfits for SDXL characters" -args 2000000 \
  -gas-fee 20000ugnot -gas-wanted 20000000 \
  -chainid <chainid> -remote <rpc> <creator-key>

# buyer account (different key): pay exactly 2 GNOT, then rate
gnokey maketx call -pkgpath "gno.land/r/<addr>/adapterbazaar" \
  -func BuyAdapter -args 1 -send 2000000ugnot \
  -gas-fee 20000ugnot -gas-wanted 20000000 \
  -chainid <chainid> -remote <rpc> <buyer-key>
gnokey maketx call -pkgpath "gno.land/r/<addr>/adapterbazaar" \
  -func RateAdapter -args 1 -args 5 \
  -gas-fee 20000ugnot -gas-wanted 20000000 \
  -chainid <chainid> -remote <rpc> <buyer-key>
```

## API

| Function | Who | What |
| --- | --- | --- |
| `PublishAdapter(cur, name, baseModel, adapterHash, previewHash, description, price) int` | anyone | list an adapter |
| `PublishVersion(cur, id, newHash, newPrice)` | creator | ship a new version |
| `BuyAdapter(cur, id)` | buyer, exact price attached | lifetime licence, 90/10 split |
| `RateAdapter(cur, id, stars)` | buyers | one changeable rating |
| `Deactivate` / `Reactivate(cur, id)` | creator or owner | pause / resume sales |
| `TransferOwnership(cur, newOwner)` | owner | hand over the bazaar fee |
| `HasAccess(id, buyer) bool` | read | licence check for download gates |
| `PurchasedVersion(id, buyer) int` | read | version bought (0 = none) |
| `GetAdapter(id)`, `ListAdapters()`, `Count()`, `Owner()` | read | catalogue |
| `GetVersionHash(id, version) string` | read | verify any version's file |
| `Render(path)` | gnoweb | `""` lists all, `adapter/<id>` shows one |

## Licence

MIT.
