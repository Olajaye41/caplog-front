# Marketplace Parity Checklist (Passenger App ↔ WhatsApp Bot)

Marketplace behaviour must stay in parity between the Passenger App and the WhatsApp Bot. When modifying features or schemas, update this checklist and both test suites (`apps/passenger_app/test/parity_payload_test.dart` and `whatsapp_bot/test/parity.test.js`).

| Capability | App Task | Bot Task | Verified On | Status |
|---|---|---|---|---|
| Stores list with open/closed status and store category | existing | 18 | 2026-09-17 | ✅ Verified |
| Menu grouped by category, with search | 22 | 18 | 2026-09-17 | ⚠️ Partial — App groups items by category; bot uses a flat numbered list with no grouping or search. Gap acknowledged. |
| Item details: photo, description, badges (Rx, prep, instant), required details, "from ₦X", "Only N left" | 13 | 19 | 2026-10-03 | ✅ Verified — "Only N left" now describes the selected combination only; items with variants no longer report an item-level count (`item_details_stock_and_price_test.dart`). |
| Required/optional groups, min/max, add-on prices | 13 | 19 | 2026-09-17 | ✅ Verified |
| Crossed-out sold-out options and combinations (shared rule) | 13 | 19 | 2026-10-03 | ✅ Verified — the public API hides raw stock, so a sold-out combination (stock 0 while the item tracks stock) arrives as `is_available: false`; both clients already cross out unavailable variants. |
| Line unit price: variant `price` (override, else base + axis deltas) plus non-axis add-ons; axis deltas count only before a variant resolves | 13 | 19 | 2026-10-03 | ✅ Fixed — matches `OrderLinePricer`. App: `item_details_stock_and_price_test.dart`; bot: `test/unit_price.test.js`. The quote stays the price authority at checkout. |
| Quantity 1–50 per line | 13 | 19 | 2026-09-17 | ✅ Verified |
| Per-line note | 13 | 19 | 2026-09-17 | ✅ Verified |
| Same item on several lines with different options | 14 | 20 | 2026-09-17 | ✅ Verified |
| Edit line (quantity, options, remove) | 14, 15 | 20 | 2026-09-17 | ✅ Verified |
| Multi-vendor cart with a section per store | 15 | 20 | 2026-09-17 | ✅ Verified |
| Cart kept for 24 h | 14 | 20 | 2026-09-17 | ✅ Verified |
| Prescription gate (a string "true" counts) | 15 | 20 | 2026-09-30 | ✅ Fixed — Bot checkout.js/browse.js now use loose coercion `[true,1,"1","true"].includes(...)` matching the passenger app. |
| Delivery address required before placing | 15 | existing + 20 | 2026-09-17 | ✅ Verified |
| Instant / Eco Shared choice with fees | 15 | 20 | 2026-09-17 | ✅ Verified |
| Order-level special instructions | existing | 20 | 2026-09-17 | ✅ Verified |
| Totals from `quote` only | 15 | 20 | 2026-09-17 | ✅ Verified |
| Idempotent place-order | 15 | 20 | 2026-09-17 | ✅ Verified |
| Paystack link and confirmation | existing | existing | 2026-09-17 | ✅ Verified |
| Friendly errors only | existing | 18 | 2026-09-17 | ✅ Verified |
| Order summary shows options and notes | 16 | 20 | 2026-09-17 | ✅ Verified |
