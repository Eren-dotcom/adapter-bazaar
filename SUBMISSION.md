# Adapter Bazaar — Gnome Tavern submission pack

Deadline: **Dec 18, 2026, 01:00 UTC = Dec 18, 06:30 IST.**
Mainnet deployment is required for judging (update of Dec 11).
The second/final free-GNOT batch only covers builds that passed screening
by Dec 16, 01:00 UTC (06:30 IST) — a fresh entry now must get its own
mainnet GNOT (estimated 2.5–4 GNOT for deploy at v2 size, ~$0.04/GNOT
on 2026-12-16; deploy needs -gas-wanted 60000000).

## Checklist

- [x] Public GitHub repo (this folder) with README + MIT licence
- [ ] Adena wallet created by user; public g1 address shared (never seed)
- [ ] Deploy to Onyx testnet (`onyx-1`), check GPAS, seed demo listings,
      buy + rate from a second account
- [ ] Deploy same package path to mainnet (`gnoland-1`), seed + buy + rate
- [ ] Demo video (script below), public link
- [ ] DoraHacks BUIDL with the two mainnet lines at the TOP of Details:
      `Mainnet deployment link: https://gno.land/r/<addr>/adapterbazaar`
      `Mainnet realm or package path: gno.land/r/<addr>/adapterbazaar`
- [ ] Testnet link, repo link, video link in the BUIDL

## DoraHacks copy (paste-ready)

**Name:** Adapter Bazaar

**Tagline:** Buy once. Plug in anywhere. A Gno.land marketplace for small
AI adapters, with on-chain hashes, licences, and a 90/10 payment split.

**Description:**

Mainnet deployment link: https://gno.land/r/<ADDR>/adapterbazaar
Mainnet realm or package path: gno.land/r/<ADDR>/adapterbazaar
Testnet deployment link: https://onyx.testnets.gno.land/r/<ADDR>/adapterbazaar

AI adapters (LoRA-style add-ons) give a base model a new style or costume
without retraining the big model — but buying one today means trusting a
random download link. Adapter Bazaar puts the trust on-chain and leaves
the file where creators already host it.

A creator publishes the SHA-256 hash of the adapter file, a preview hash,
download/preview URLs, and a price in GNOT. A buyer pays exactly the price; the realm splits it
90% to the creator and 10% bazaar fee in the same transaction, records a
lifetime licence (including later versions), and lets the buyer rate the
adapter. Every version's hash stays on-chain, so any download can be
verified against the listing, and any download gate can check a licence
with `HasAccess(id, address)`.

Safety details: exact-payment only (no stranded overpayments), prices
that would floor the 90/10 split are rejected so the split is exact,
double-buy and self-buy rejected, one changeable rating per buyer (no
rating stacking), Unicode-safe markdown-escaped listings with pagination,
two-step ownership transfer, a rescue sweep for coins sent to the realm
by plain transfer, and the payment entry point requires a direct user
call before reading the attached coins, so an intermediary realm cannot
fake payment. The realm is a single dependency-free file with 8 passing
`gno test` tests (see PROOF.md), and the full publish → set URL → buy →
rate flow was verified end to end on a local chain before deploying. It
was also audited by three independent AI reviewers; every verified
finding was fixed.

**Tech:** Gno realm (single file, no dependencies), gnoweb Render frontend,
gnokey for calls. Toolchain v1.8.0.

## Demo video script (~90 seconds)

1. (0:00) gnoweb page: "Adapter Bazaar — small AI adapters, bought once,
   plugged in anywhere. The file stays off-chain; the hash, licence, and
   payment live on Gno.land."
2. (0:15) Creator publishes Cyber Costume Pack: show `sha256sum` of the
   file, paste hash into PublishAdapter, set the download URL, listing
   appears on the page with hash + download link.
3. (0:40) Second account buys with exactly 2 GNOT attached. Show the
   transaction events: buyer → realm → creator. Sales: 1.
4. (1:00) Buyer rates 5 stars; page shows 5.0. Show `HasAccess` = true
   for the buyer, false for a stranger.
5. (1:15) Creator publishes v2 with a new hash. Buyer still has access —
   lifetime licence — and v1's hash is still verifiable.
6. (1:30) Close on the listing page + repo link.

Record the terminal + browser side by side; no voiceover needed if the
captions above are on screen, but a simple voiceover reads better.
