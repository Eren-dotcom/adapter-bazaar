# Proof log

What was actually run, where, and what came out. Testnet/mainnet links
replace the local-chain section once deployed.

## Unit tests (Gno v1.8.0)

`gno lint .` clean. `gno test -v .` — 8/8 pass:

- `TestPublishBuyRateFlow` — publish, exact 25 GNOT buy, 22.5/2.5 split
  to creator/owner verified by balance, one changeable rating, new
  version keeps buyer access and old hash.
- `TestBuyRejections` — self-buy, underpay, overpay, rate-without-buying,
  double-buy all abort; failed buys grant no access.
- `TestFreeAdapterAndValidation` — bad hash / empty name abort; free
  licence works; attaching coins to a free adapter aborts.
- `TestDeactivateAndRenderEscapes` — markdown injection escaped,
  stranger cannot deactivate, deactivated cannot be bought.
- `TestFormatGNOT` — ugnot rendering.
- `TestURLsAndDiscovery` — https-only download/preview URLs, creator-only
  setters, `LicensesOf` / `ListByCreator` / `VersionCount` / `Stats`.
- `TestOwnershipTwoStepAndSweep` — pending owner must accept, fee follows
  the new owner, `SweepStuckCoins` rescues a plain-transfer mistake,
  non-owner sweep aborts.
- `TestPriceAndRenderEdges` — prices that would floor the 90/10 split
  abort; 10 ugnot splits exactly 9/1; wrong-denom and multi-denom
  envelopes abort; owner-as-creator keeps full price; Hindi/emoji names
  render intact; newline/heading/image injection neutralised; invalid
  Render paths return not-found; deactivated detail warns; 25 listings
  paginate 20 + 5.

An independent Arena agent-mode audit (2026-12-16) also cloned this repo,
installed Gno v1.8.0, and ran the suite: all tests passed, lint and fmt
clean. Two further static audits (Qwen, DeepSeek) reviewed the same
commit; their verified findings are fixed in v2 (download/preview URLs,
Unicode-safe escaping, pagination, exact-split pricing, two-step
ownership, stuck-coin sweep, events, stats).

## Local chain (gnodev, Gno v1.8.0, 2026-12-16)

Throwaway local keys, premine 100 GNOT each. Deployer also published the
demo listing, so the 10% fee folded back to the creator in this run; the
separate-owner split is proven by `TestPublishBuyRateFlow` balances.

- deploy `gno.land/r/dev/adapterbazaar` — OK (needs
  `-gas-wanted 60000000`; simulation used ~33.8M gas at v2 size)
- `PublishAdapter("Cyber Costume Pack", SDXL, 388387089f00…, 2000000)` — OK
- `SetDownloadURL(1, https://raw.githubusercontent.com/Eren-dotcom/adapter-bazaar/main/demo/cyber-costume-pack.json)` — OK
- `BuyAdapter(1)` with `-send 2000000ugnot` from a second account — OK
- `RateAdapter(1, 5)` — OK
- `HasAccess(1, buyer)` → `(true bool)`
- `Stats()` → 1 listing, 1 sale, 2 GNOT volume
- `Render("")` shows the listing with Sales: 1, Rating: 5.0, the SHA-256
  hash and the download URL.

The demo file at that URL hashes to the on-chain value:
`sha256sum demo/cyber-costume-pack.json` =
`388387089f00df6dd87c4d47af359b4f6b1add44e2517ddbc6300c53458e071f`.
It is a demo config, labelled as such, standing in for a real
`.safetensors` LoRA file.

## Deployment

- Testnet (Onyx): **live, improved UI** — https://onyx.testnets.gno.land/r/g1f76sgl70g4fv9c6ut6nsup6h6z9g8ylyjw96l7/adapterbazaar/v2
  (v2 deploy tx `kcvOJ+h5bhDAu9RfOTCu6vQ1r0y8E97cZ3r6Piutt2o=`; same seed/buy/rate
  flow re-run: 2 listings, 1 sale, 5-star rating. First deployment remains at
  https://onyx.testnets.gno.land/r/g1f76sgl70g4fv9c6ut6nsup6h6z9g8ylyjw96l7/adapterbazaar)
  (path `gno.land/r/g1f76sgl70g4fv9c6ut6nsup6h6z9g8ylyjw96l7/adapterbazaar`,
  deploy tx `Op7GXNZSbDnmXJ5C/YPxaTYbF4TNVDy5P4nJK/TwjwY=`, GPAS-enabled).
  Seeded: Cyber Costume Pack (2 GNOT) + Watercolor Storybook (1 GNOT),
  both with download URLs; second account bought #1 for exactly 2 GNOT
  (tx `55iv4WjyE3SjOzbktGLUcxWHddjQwVbF/ZT30QXSkxk=`) and rated 5 stars.
  `HasAccess(1, buyer)` = true, `Stats()` = 2 listings / 1 sale / 2 GNOT.
  Note: storage deposit needed `-max-deposit 6000000ugnot` (chain required
  4,056,400 ugnot for 40,564 bytes; a 4,000,000 cap was refused by GPAS).
- Mainnet: not deployed — no mainnet GNOT before the deadline (missed the
  screening batches). Same package deploys unchanged once funded.
