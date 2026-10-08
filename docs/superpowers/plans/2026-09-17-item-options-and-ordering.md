# Item Options, Stock After Payment, Category Rules and WhatsApp Parity Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:**
- Let customers choose item options (size, colour, protein, pack size, extras) for every store category, with stock counted per combination (for example Navy / M).
- Let admins decide per category which options, stock rules and item details are required.
- Let merchants manage all of this in the merchant app.
- Make the WhatsApp bot a smaller version of the passenger app that follows the same rules, prices and flow.
- Fix the defects found in the 2026-09-17 review of the passenger app, merchant app, WhatsApp bot, admin website and `/var/www/backend_copy`, and the issues found in the follow-up review of the first version of this plan.

**Architecture:**
- **One generic model for all categories.**
  - An item has *option groups*, and a group has *options*.
  - Single-choice required groups (Size, Colour) can be marked as *stock axes*. Each combination of axis options is a *variant* with its own stock count, optional price and optional SKU.
  - Other groups (Extras, Spice level) are add-ons that only change the price.
- **Categories carry an `item_schema`**, edited by an admin on the admin website. It holds option templates, which groups are required, whether stock per combination is required, and required item details such as brand or NAFDAC number.
- **The server is the only price and stock authority.** A shared `OrderLinePricer` validates selections, and `POST /merchant-orders/quote` returns exact line prices, delivery fees and totals. The passenger app and the WhatsApp bot both call it, so neither calculates prices itself. This is how the bot stays consistent with the app.
- **Stock moves only after payment (D8).** Placing an order changes no stock. Stock is decremented when a payment is confirmed, and returned when a paid order is cancelled, declined, expired or refunded. Every change is written to a `stock_movements` ledger. This keeps order placement exactly as atomic as it is today, and it avoids holding stock for abandoned checkouts, which are the large majority of orders on this system.
- **Where work happens.** Backend and admin changes are made in a staging copy of `/var/www/backend_copy`, test-first against the in-memory SQLite suite, then deployed to `/var/www/backend_copy` with code, database and bot backups. Flutter changes are made in this worktree, which holds user-owned uncommitted changes that must be preserved. The bot lives at `/var/www/whatsapp_bot` and runs under pm2 as `whatsapp-bot`.

**Tech Stack:** Laravel 12 / PHP 8.2+ / MariaDB 10.11 / Blade + Bootstrap admin / Redis cache / Paystack / FCM; Flutter / Dart / `provider` / `shared_preferences` / `image_picker` / `intl`; Node (CommonJS) / Express / axios / ioredis / WhatsApp Cloud API.

## Which server tree is which

Read this before touching the server. Verified on 2026-09-17.

| Tree | Serves | Database | Status |
|---|---|---|---|
| `/var/www/backend_copy` | `apii.caplogdeliveries.com` (the API all three apps use) and **`test.caplogdeliveries.com`** (the admin website in use) | `caplog_production` — 5 merchants, 7 items, 107 orders | **This is the tree this plan changes.** |
| `/var/www/backend` | `api.caplogdeliveries.com` and `admin.caplogdeliveries.com` | `caplog` — empty: 0 categories, 0 merchants, 0 orders | **Live production. Do not touch until specifically instructed.** |

Consequences for this plan:
- Every "stage" and "deploy" instruction means `/var/www/backend_copy` only.
- The admin category editor (Task 3) is verified at **`https://test.caplogdeliveries.com`**. Anyone who opens `admin.caplogdeliveries.com` is looking at the other tree and its empty database, and will see none of this work. Do not "fix" that by deploying to `/var/www/backend`.
- Both trees run their own `schedule:run` cron every minute against their own database, so the older code in `/var/www/backend` cannot interfere with stock in `caplog_production`.

## Review findings this plan fixes

Verified against the live code and data on 2026-09-17.

### Backend (`/var/www/backend_copy`)

| # | Severity | Finding |
|---|---|---|
| B1 | **Critical, confirmed** | The merchant app's single-item form can never save. `menu_item_form_screen.dart:114` sends `metadata` as a JSON **string** in a multipart request, and `MerchantPortalController::addMenuItem` / `updateMenuItem` validate it as `nullable\|array`. The server's own `Validator` returns "The metadata field must be an array." The nginx logs contain no `PUT /api/merchant/menu/{id}` requests at all. |
| B2 | High, confirmed | The fee estimate uses straight-line distance (`haversineKm`), while `placeOrder` charges using Google road distance (`getRouteDistanceKm`). The quoted fee can differ from the charged fee. |
| B3 | High | `merchant_order_items.menu_item_id` is `cascadeOnDelete`, so deleting a menu item deletes its order history. Merchants have no delete or archive endpoint. |
| B4 | High | `POST /merchant-orders` has no idempotency key. A retry after a timeout creates a duplicate order group. |
| B5 | Medium | Item images are capped at 2 MB, and the merchant app uploads full-size photos. |
| B6 | Medium | `GET /merchant/menu` orders only by `sort_order`, which is 0 for every row. |
| B7 | Low | `MenuItem::requiresPrescription()` treats the string `"false"` as true. |
| B8 | Low | `special_instructions` has no maximum length. A multipart prescription photo skips the re-encoding the base64 path gets. The prescription file is written before the transaction, so a failed order leaves an orphaned file. |
| B9 | Medium | `ExpireUnconfirmedMerchantOrdersCommand` cancels unpaid orders after 60 minutes, and nothing handles a Paystack payment that arrives after that cancellation (D8). |
| B10 | High | `Admin\AdminDeliveryController::store` creates merchant orders from the admin website with its own price arithmetic, its own `calculateFare` from a typed-in `distance_km`, no options and no stock. Once stock exists, admin-created orders would oversell (Task 11). |

**Already correct:** the server recalculates prices and fees, enforces prescriptions, rejects closed or unapproved stores, accepts `items.*.notes`, and returns `success: true` from `confirm-payment` only when the order is paid. Editing an item does not re-enable it. `merchant-orders:expire-unconfirmed` really is scheduled every minute.

### Admin website

| # | Finding |
|---|---|
| A1 | `AdminMerchantController` can only create a category (name, sort order) and delete it. There is no edit page, icon, active flag or item rules. |
| A2 | Category names are free text with no slug, so any logic keyed on the display name is fragile. |
| A3 | There is no way to express category requirements, such as "clothing needs a size and a photo" or "pharmacy items need a NAFDAC number". |
| A4 | The admin website staff use is served by `backend_copy` at `test.caplogdeliveries.com`, not at `admin.caplogdeliveries.com`, which belongs to the untouchable live tree and shows an empty database. Nothing in the product says so. |

### WhatsApp bot (`/var/www/whatsapp_bot`)

| # | Finding |
|---|---|
| W1 | `sendList` never limits rows. The WhatsApp Cloud API accepts at most **10 rows per list**, so a store list or menu longer than that is rejected and only logged. Today's data has 7 items, so it hasn't happened yet. |
| W2 | Each item tap adds exactly 1. There is no quantity, no way to reduce or remove one line, no per-line note, no order instructions and no Instant / Eco choice. The app has all of these. |
| W3 | Items are one flat list with no categories and no search. |
| W4 | The cart key is `id + merchantId`, so the same item with different options would merge, and the cart lives in the 30-minute session while the app keeps its cart for 24 hours. |
| W5 | The bot sends `price`, `delivery_fee` and `total_amount`, which the server ignores, computes a fallback fee locally, and shows its own subtotal instead of the server's. |
| W6 | User-facing messages include raw `err.message` text. |
| W7 | No idempotency key, so a duplicate webhook delivery or a double tap can place two orders. |
| W8 | The prescription check uses `=== true`, so `"1"` or `"true"` slips past on the bot side. The server still enforces it. |

### Passenger app

| # | Finding |
|---|---|
| P1 | `checkout_screen.dart:47-49`: with no saved address and no location permission, the delivery point stays at hard-coded Lagos coordinates labelled "Current Location". |
| P2 | `cart_notifier.dart:28-40`: the saved cart drops `requires_prescription`, so after a restart the server rejects the order with a 422. |
| P3 | `checkout_screen.dart:1370-1373`: "+" in checkout relabels other vendors' items with the viewed store's name, and lines are grouped by name rather than merchant ID. |
| P4 | `merchant_profile_screen.dart:199`: the closed-store check uses the viewed store, not the stores in the cart, and items can be added from a closed store. |
| P5 | Overlapping fee requests can finish out of order, so a stale fee can overwrite a newer one. |
| P6 | Route arguments as a map without `id` leave a spinner on screen forever. |
| P7 | The item sheet doesn't scroll, quantity controls are about 30×22 px, prices lack thousands separators, and there is an unused `TabController` and a dead `CartConflictDialog`. |
| P8 | `store_screen.dart` and `merchant_list_screen.dart` are not referenced anywhere. |

### Merchant app

| # | Finding |
|---|---|
| M1 | Category is free text, so duplicates appear. |
| M2 | Photos: gallery only, no compression, no crop. |
| M3 | No delete or archive, no empty state, no search. The availability switch has no in-flight state, and every refresh replaces the list with a full-screen shimmer. |
| M4 | Pharmacies cannot mark an item as prescription-only. |
| M5 | Bulk paste mis-reads `2,500`, the blank starter rows block submission, and leaving mid-upload calls `setState` after dispose. |
| M6 | The order detail screen does not show line notes, and will need to show options. |

### Data drift noticed on 2026-09-17

The live categories are already **Food & drinks, Pharmacy, Grocery Store, Fashion & Clothing** (4 rows). The "pharmarcy" typo has already been corrected and Fashion & Clothing already exists, so the migration in Task 2 must be written to be a no-op for rows that are already correct, and must not create a duplicate Fashion category.

## Best practice: category rules on the admin website

This follows the pattern used by large marketplaces such as Amazon, Jumia and Shopify: the marketplace owns the category taxonomy and its rules, merchants fill in items within those rules, and customers only see the result.

1. **Categories are admin-owned data, not code.** Rules live in `merchant_categories.item_schema` (JSON with a `version` field) and are edited on the admin website. Logic keys on a stable `slug`, never the display name.
2. **Templates, not hard-coded groups.** Each template has:
   - `requirement`: `required` means every item in the category must have this group, even with a single value such as "One size"; `suggested` means pre-filled but removable;
   - `locked`: the merchant cannot rename or delete the group;
   - `allow_custom_values`: the merchant may add values, such as "UK 9";
   - `is_stock_axis`: stock is counted per combination of this group's values.
3. **Stock per combination is a category policy** (`variant_stock`: `required`, `optional` or `off`): `required` for fashion and electronics, `optional` for grocery and pharmacy, `off` for cooked food.
4. **Required item details** are typed fields (`text`, `number`, `select`, `date`), each with a required flag. The merchant app renders them from the schema and the server validates them.
5. **Limits prevent unusable menus:** at most 3 stock axes and 100 combinations per item, 10 groups per item, 30 values per group.
6. **Rule changes are not retroactive blockers.** Tightening a schema never hides live items; non-compliant items are flagged **Needs attention** and the rules apply on the next create or edit. The admin sees how many items are affected before saving (D12).
7. **Deactivate instead of delete.** `is_active=false` hides a category from onboarding while existing merchants keep working.
8. **Access and audit.** Only `super-admin` and `ops-manager` may edit categories, each save records `updated_by`, and a `category_schema_changes` row keeps the before and after.
9. **Preview.** The edit page shows how a sample item will look to customers, including the order in which options are asked.

**Default schemas** seeded by the migration, editable afterwards:

| Category (slug) | Option templates | Stock per combination | Required details | Other rules |
|---|---|---|---|---|
| `fashion` — Fashion & Clothing | Size (required, locked, axis, custom values allowed), Colour (required, axis, swatch) | required | Brand (optional), Material (optional) | Item image required |
| `food-drinks` — Food & drinks | Protein (suggested), Extras (suggested, 0–5, add-on), Spice level (suggested) | off | — | Prep time required |
| `pharmacy` — Pharmacy | Pack size (suggested, axis) | optional | NAFDAC reg. no. (required), Dosage (optional) | Prescription flag shown |
| `grocery` — Grocery Store | Size / weight (suggested, axis) | optional | Brand (optional) | — |

## Confirmed Decisions

Approved by the user. Treat them as settled; reopen only if a task proves one impossible.

| # | Decision | Confirmed choice |
|---|---|---|
| D1 | How options are stored | Relational tables: groups, options, variants and stock movements. |
| D2 | Stock per combination | In scope, controlled per category through `variant_stock`. |
| D3 | Can an option lower the price? | Add-on deltas must be ≥ 0. A combination's `price_override` may be any positive amount, so a cheaper XS is allowed. Menus show "from ₦X". |
| D4 | Older passenger app builds | The server rejects items with required groups when no options are sent. Raise `min_required_build` when the new app ships. |
| D5 | Deleting an item | Archive with a soft delete. Order history is kept. |
| D6 | Category rules | Admin-edited `item_schema` with the seeded defaults above, applied idempotently over the current data. |
| D7 | Maximum quantity per line | 50. |
| D8 | **When stock moves** | **Only after payment.** Placing an order changes no stock, so order placement keeps today's all-or-nothing behaviour and abandoned checkouts never hold stock. Stock is decremented when payment is confirmed (`confirmPayment` and the Paystack webhook), and returned when a paid order is cancelled, declined, expired or refunded. A payment that arrives for an already-cancelled order is refunded to the Caplog wallet and moves no stock. |
| D9 | Stock shown to customers | Never exact counts, except "Only N left" when `stock ≤ low_stock_threshold` (default 3). |
| D10 | Bot cart lifetime | 24 hours, matching the app, in its own Redis key rather than the 30-minute session. `REDIS_URL` is set on the bot, so this is reliable. |
| D11 | WhatsApp Flows for option picking | Not scheduled. Task 25 stays optional future work. |
| D12 | Items that no longer comply after a schema change | They stay on sale, flagged **Needs attention** for the merchant. |
| D13 | **Paid, but no longer in stock** | Because stock moves only at payment, an item can sell out between placing and paying. The payment is still accepted (the money has already moved), the order is flagged `stock_shortfall` with the affected lines, both the merchant and the customer are notified, and the merchant's existing decline action refunds it to the wallet. Stock is never allowed to go below zero. |
| D14 | Which admin website | `test.caplogdeliveries.com` (served by `backend_copy`). `/var/www/backend` and `admin.caplogdeliveries.com` are not touched. |
| D15 | Reordering a past order from the bot | Accepted difference for now: reorder stays app-only and is listed as such in the parity checklist. |

## Out of Scope

- The accepted design decisions in memory: public tracking, no radius cap in rider matching, and the visible delivery code.
- Promo codes at checkout, and address details (apartment, landmark, recipient phone).
- Driver app changes.
- The bot's ride-booking and tracking flows, except shared helpers changed in Task 19.
- `/var/www/backend` and everything it serves.

## Global Constraints

- **Never touch `/var/www/backend`.** No file edits, no migrations, no deploys. It is live production and is off-limits until the user says otherwise.
- Back up `backend_copy` code, the `caplog_production` database and the bot before any remote change (Task 0).
- Never edit `/var/www/backend_copy` or `/var/www/whatsapp_bot` in place during development. Work in the staging copies and deploy in Task 26.
- Do not copy `.env` between directories.
- Write a failing test before each behaviour change. Backend: `php artisan test --no-ansi`. Bot: `npm test` plus the new `node --test` suites. Flutter: `flutter test`.
- Never make a Paystack network call while holding a database row lock. Lock stock rows in ascending ID order to avoid deadlocks.
- Stock may never go below zero, and every change to it writes a `stock_movements` row.
- User-facing text, including WhatsApp messages, must never contain raw exceptions or server responses.
- Keep existing `AppTheme` tokens and the `ui_primitives.dart` / `marketplace_widgets.dart` components, and add no new colours. The only exception is swatch colours, which come from merchant data.
- Admin pages extend `admin.layouts.app`. Check which JavaScript that layout already loads and use only that; add no front-end build step.
- Neither client may calculate a price or fee it presents as final. Both display server `quote` results.
- For local Flutter commands, use `DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer'`.
- Do not commit. At the end, report the local diff and the deployed remote files.

## API Contract (target)

Shared by the backend, both apps and the bot. Change it only by editing this section first.

### Menu item (`GET /merchants/{id}/menu`, `GET /merchant/menu`)

```json
{
  "id": 12, "merchant_id": 4, "name": "Classic Tee", "price": 8000.0,
  "category": "Tops", "is_available": true, "sellable": true, "image_url": "...",
  "metadata": {"attributes": {"brand": "Kora", "material": "Cotton"}},
  "has_options": true, "has_required_options": true,
  "from_price": 7500.0, "track_stock": true, "low_stock": false, "stock_left": null,
  "needs_attention": false,
  "option_groups": [
    {"id": 3, "template_key": "size", "name": "Size", "display_type": "chips",
     "min_select": 1, "max_select": 1, "is_stock_axis": true, "sort_order": 0,
     "options": [
       {"id": 21, "name": "S", "price_delta": 0.0, "is_available": true, "is_default": false, "swatch_hex": null, "image_url": null},
       {"id": 22, "name": "M", "price_delta": 0.0, "is_available": true}
     ]},
    {"id": 4, "template_key": "colour", "name": "Colour", "display_type": "swatch",
     "min_select": 1, "max_select": 1, "is_stock_axis": true,
     "options": [{"id": 30, "name": "Navy", "price_delta": 0.0, "swatch_hex": "#1F2A44", "image_url": "https://.../navy.jpg", "is_available": true}]},
    {"id": 5, "template_key": null, "name": "Extras", "display_type": "list",
     "min_select": 0, "max_select": 2, "is_stock_axis": false,
     "options": [{"id": 40, "name": "Gift wrap", "price_delta": 500.0, "is_available": true}]}
  ],
  "variants": [
    {"id": 7, "option_ids": [21, 30], "price": 7500.0, "is_available": true, "low_stock": true, "stock_left": 2},
    {"id": 8, "option_ids": [22, 30], "price": 8000.0, "is_available": false, "low_stock": false, "stock_left": null}
  ]
}
```

- `is_available` is the merchant's own switch and is never overwritten by stock. `sellable` is the derived value: available, and either untracked or with stock left.
- `variants` appears only when the item has axis groups. `price` is the resolved axis price: the override, or base plus axis deltas.
- `stock_left` appears only at or below the threshold (D9). The merchant menu also returns the exact `stock_quantity` per variant.
- Unavailable options and combinations are returned so clients can cross them out. Unsellable *items* stay out of the public menu.

**Option availability rule** — both clients implement this identically and test it against the shared fixture:
- A value `v` in axis group `G` is selectable when some variant with `is_available: true` and stock remaining contains `v` plus every other axis value already chosen.
- A value with no such combination is shown crossed out (app) or listed as sold out in the message body (bot, which cannot strike text through).
- Values in non-axis groups depend only on their own `is_available`.

### Order line (`POST /merchant-orders`, `POST /merchant-orders/quote`)

```json
{"menu_item_id": 12, "quantity": 2, "options": [21, 30, 40], "notes": "Gift wrap please"}
```

Top-level fields: `items`, `delivery_address`, `delivery_lat`, `delivery_lng`, `delivery_type`, `special_instructions`, `idempotency_key` (or the `Idempotency-Key` header), plus today's prescription fields. `quote` takes the same body without prescription or payment fields, and the address is optional.

### Quote response

```json
{
  "lines": [
    {"index": 0, "menu_item_id": 12, "merchant_id": 4, "name": "Classic Tee", "quantity": 2,
     "unit_price": 8000.0, "line_total": 16000.0, "variant_id": 7,
     "selected_options": [{"group_id": 3, "group_name": "Size", "option_id": 21, "option_name": "S", "price_delta": 0.0}],
     "errors": [], "warnings": ["Only 2 left"]}
  ],
  "vendors": [{"merchant_id": 4, "name": "Kora Styles", "is_open": true, "subtotal": 16000.0}],
  "delivery": {"available": true, "instant_fee": 1900.0, "shared_fee": 1200.0, "selected_type": "instant", "delivery_fee": 1900.0},
  "subtotal": 16000.0, "total": 17900.0,
  "requires_prescription": false, "can_place_order": true
}
```

- Line problems go in `lines[].errors` ("Choose a Colour", "Navy / S is sold out", "Only 1 left"); store problems go on `vendors[]`.
- `can_place_order` is false if anything blocks the order.
- `quote` never returns 422 for line problems, so a client can show them all at once.
- `delivery` is `{"available": false}` when no address is given.

### Stored order line (`merchant_order_items`)

`price` is the unit price including everything. New fields: `base_price`, `options_total`, `variant_id`, `selected_options` (snapshot) and `notes`.

### Merchant endpoints

| Method and path | Purpose |
|---|---|
| `GET /merchant/item-schema` | The merchant category's `item_schema`, with `slug` |
| `PUT /merchant/menu/{id}/option-groups` | Replace all groups and options; IDs are kept when given |
| `POST /merchant/menu/options/{optionId}/image` | Upload or replace one option's photo (multipart `image`) |
| `POST /merchant/menu/options/{optionId}/toggle` | Switch one option on or off |
| `PUT /merchant/menu/{id}/variants` | `{"track_stock": true, "variants": [{"option_ids": [..], "sku": "..", "price_override": null, "stock_quantity": 5, "is_available": true}]}` |
| `POST /merchant/menu/{id}/stock` | `{"variant_id": 7 or null, "type": "restock"\|"adjust", "quantity": 10, "reason": "..."}`; `variant_id: null` targets an item with no axes |
| `DELETE /merchant/menu/{id}` | Archive the item |
| `POST /merchant/menu/{id}/restore` | Restore an archived item |
| `GET /merchant/menu?filter=needs_attention\|low_stock\|archived` | Filtered menu |

## Parity checklist (passenger app ↔ WhatsApp bot)

Both columns must pass before Task 26. Task 24 turns this into automated checks.

| Capability | App task | Bot task |
|---|---|---|
| Stores list with open/closed status and category | existing | 19 |
| Menu grouped by category, with search | 23 | 19 |
| Item details: photo, description, badges, required details, "from ₦X", "Only N left" | 14 | 20 |
| Required and optional groups, min/max, add-on prices | 14 | 20 |
| Sold-out options and combinations (shared rule; crossed out in the app, named in the body in the bot) | 14 | 20 |
| Quantity 1–50 per line | 14 | 20 |
| Per-line note | 14 | 20 |
| Same item on several lines with different options | 15 | 21 |
| Edit a line (quantity, options, remove) | 15, 16 | 21 |
| Multi-vendor cart with a section per store | 16 | 21 |
| Cart kept for 24 h | 15 | 21 |
| Prescription gate (a string "true" counts) | 16 | 21 |
| Delivery address required before placing | 16 | existing + 21 |
| Instant / Eco Shared choice with fees | 16 | 21 |
| Order-level special instructions | existing | 21 |
| Totals from `quote` only | 16 | 21 |
| Idempotent place-order, and the sold-out 422 handled | 16 | 21 |
| Paystack link and confirmation | existing | existing |
| Friendly errors only | existing | 19 |
| Order summary shows options and notes | 17 | 21 |
| Reorder a past order | existing | **not supported (D15)** |

## Task Map

| Phase | Task | Area | Depends on |
|---|---|---|---|
| 0 | 0. Backups and staging copies | Server | — |
| 1 | 1. Merchant menu save, images, ordering, archive | Backend | 0 |
| 1 | 2. Category schema, compliance service, defaults | Backend | 0 |
| 1 | 3. Admin category editor (`test.caplogdeliveries.com`) | Admin | 2 |
| 1 | 4. Option, variant and stock tables | Backend | 0 |
| 1 | 5. Menu endpoints return options and variants | Backend | 4 |
| 1 | 6. Merchant option, variant, stock and image endpoints | Backend | 2, 4 |
| 1 | 7. Order line pricer, place order, idempotency | Backend | 4 |
| 1 | 8. Stock after payment, release, shortfall, low-stock alerts | Backend | 7 |
| 1 | 9. One fee calculator and the quote endpoint | Backend | 7 |
| 1 | 10. Options in merchant payloads, reorder, tracking | Backend | 7 |
| 1 | 11. Admin-created orders use the shared services | Backend + admin | 7, 9 |
| 2 | 12. Core Flutter models and shared fixture | `packages/core` | 5 |
| 2 | 13. Merchant app: schema-driven form, options, stock, fixes | Merchant app | 1, 6, 12 |
| 2 | 14. Passenger item-details sheet | Passenger app | 12 |
| 2 | 15. Cart lines with options | Passenger app | 12 |
| 2 | 16. Checkout on `quote`, fixes | Passenger app | 9, 15 |
| 2 | 17. Order displays show options | Both apps | 10, 12 |
| 3 | 18. Bot staging, test harness, shared fixture | Bot | 0, 12 |
| 3 | 19. Bot messaging foundations | Bot | 18 |
| 3 | 20. Bot browsing and item details with options | Bot | 5, 19 |
| 3 | 21. Bot cart and checkout parity | Bot | 9, 20 |
| 3 | 22. Late-payment refund notice on WhatsApp | Bot + backend | 8, 19 |
| 3 | 23. Passenger menu polish and dead-code removal | Passenger app | 14 |
| 3 | 24. Parity checks | App + bot | 16, 21 |
| 4 | 25. (Optional, not scheduled) WhatsApp Flows option picker | Bot + Meta | 21 |
| — | 26. Deploy and final verification | `backend_copy` + apps + bot | all chosen tasks |

---

### Task 0: Backups and staging copies

- [ ] **Step 1: Back up** (nothing here reads or writes `/var/www/backend`)

```bash
caplog_stamp=$(date +%Y%m%d-%H%M%S)
mkdir -p /root/caplog-backups
tar --exclude='./node_modules' --exclude='./vendor' --exclude='./storage/logs' \
  -czf "/root/caplog-backups/backend_copy-code-${caplog_stamp}.tgz" -C /var/www/backend_copy .
tar --exclude='./node_modules' -czf "/root/caplog-backups/whatsapp_bot-${caplog_stamp}.tgz" -C /var/www/whatsapp_bot .
mysqldump --single-transaction --routines caplog_production | gzip > "/root/caplog-backups/caplog_production-${caplog_stamp}.sql.gz"
ls -lh /root/caplog-backups | tail -3
```

- [ ] **Step 2: Staging copies and baselines**

```bash
cp -a /var/www/backend_copy "/tmp/caplog-options-stage-${caplog_stamp}"
cp -a /var/www/whatsapp_bot "/tmp/caplog-bot-stage-${caplog_stamp}"
cd "/tmp/caplog-options-stage-${caplog_stamp}" && php artisan test --no-ansi 2>&1 | tail -5
cd "/tmp/caplog-bot-stage-${caplog_stamp}" && node -v && npm test 2>&1 | tail -5
```

Record the backend and bot pass and fail counts. If `node -v` is below 18, Task 18 uses plain `assert` scripts instead of `node --test`.

---

## Phase 1 — Backend and admin

### Task 1: Merchant menu save, images, ordering, archive

**Files (stage):** `app/Http/Controllers/MerchantPortalController.php`, `app/Models/MenuItem.php`, `routes/api.php`, migration `2026_09_17_000001_archive_menu_items_and_protect_order_history.php`, test `tests/Feature/MerchantMenuManagementTest.php`

- [ ] **Step 1: Failing tests.**
  - Multipart `POST /merchant/menu` and `PUT /merchant/menu/{id}` with `metadata` as a JSON string return 200 and store the decoded array (B1).
  - A 4 MB JPEG is accepted (B5).
  - The merchant menu is ordered by category, then `sort_order`, then name (B6).
  - `DELETE /merchant/menu/{id}` archives: the item leaves both menus, its order items survive, and another merchant's item returns 404. `POST /merchant/menu/{id}/restore` brings it back, and `?filter=archived` lists it.
  - `requiresPrescription()` is false for `"false"`, `"0"`, `0` and `null`, true for `true`, `"true"`, `"1"` and `1` (B7).
  - A user with no merchant record gets 403, not 500.
- [ ] **Step 2: Decode string metadata** before validating:

```php
if (is_string($request->input('metadata'))) {
    $decoded = json_decode($request->input('metadata'), true);
    $request->merge(['metadata' => is_array($decoded) ? $decoded : null]);
}
```

  Fold top-level `requires_prep` and `prep_time_minutes` into `metadata`. Validation: `price` becomes `required|numeric|gt:0`, `description` gets `max:1000`, `category` gets `max:60` and is trimmed, and `image` becomes `nullable|image|mimes:jpeg,png,webp|max:5120`.
- [ ] **Step 3: Ordering.** Merchant menu `orderBy('category')->orderBy('sort_order')->orderBy('name')`; public menu ordered by `sort_order` then `name` before `groupBy`.
- [ ] **Step 4: Archive (B3).** The migration adds `softDeletes()` to `menu_items` and changes the `merchant_order_items.menu_item_id` foreign key to `restrictOnDelete()`, reading the constraint name from `information_schema` because MariaDB needs it. Add `SoftDeletes` to `MenuItem`, the `DELETE` and `restore` routes, and treat archived items as unavailable in `reorder` (using `withTrashed()` only to read the name).
- [ ] **Step 5:** Fix `requiresPrescription()` with `filter_var(..., FILTER_VALIDATE_BOOLEAN)`, and add a `merchantOrFail()` helper returning 403.
- [ ] **Step 6: GREEN.**

---

### Task 2: Category schema, compliance service, defaults

**Files (stage):** migration `2026_09_17_000002_add_item_schema_to_merchant_categories.php`, `app/Models/MerchantCategory.php`, new `app/Support/CategoryItemSchema.php`, new `app/Services/ItemSchemaCompliance.php`, new `app/Models/CategorySchemaChange.php`, `MerchantController::categories`, tests `tests/Unit/CategoryItemSchemaTest.php` and `tests/Feature/CategorySchemaSeedTest.php`

`ItemSchemaCompliance` lives here, not in Task 6, because Task 3 (impact counts) and Task 6 (enforcement) both need it.

- [ ] **Step 1: Migration.**
  - On `merchant_categories` add `slug` (string 60, unique, nullable at first), `description` (string 255, nullable), `is_active` (bool, default true), `item_schema` (json, nullable) and `updated_by` (nullable foreign key to `users`, `nullOnDelete`).
  - Create `category_schema_changes`: `id`, `merchant_category_id`, `user_id`, `before` (json), `after` (json), `created_at`.
  - Data step, written to be safe on data that is already correct:
    - give each existing row a slug by matching its name case-insensitively — "food" gives `food-drinks`, "pharm" gives `pharmacy` (this matches both the old "pharmarcy" spelling and the corrected "Pharmacy", and normalises the display name), "grocer" gives `grocery`, "fashion" or "cloth" gives `fashion`, and anything else gets `Str::slug($name)`;
    - create "Fashion & Clothing" **only when no row resolves to the `fashion` slug** — it already exists in `caplog_production` as id 4;
    - fill `item_schema` from the defaults table **only where it is null**, so a schema an admin has already edited is never overwritten;
    - then make `slug` not null.
- [ ] **Step 2: `CategoryItemSchema`** value object with `fromArray()`, `toArray()`, `defaultsFor(string $slug)`, `validate(): array` and `empty()` (options on, no rules):

```json
{
  "version": 1,
  "options_enabled": true,
  "variant_stock": "required",
  "require_item_image": true,
  "require_prep_time": false,
  "prescription_flag": false,
  "limits": {"max_groups": 10, "max_values_per_group": 30, "max_axes": 3, "max_variants": 100},
  "attributes": [
    {"key": "brand", "label": "Brand", "type": "text", "required": false},
    {"key": "material", "label": "Material", "type": "select", "choices": ["Cotton", "Polyester", "Denim"], "required": false}
  ],
  "option_templates": [
    {"key": "size", "name": "Size", "display_type": "chips", "min_select": 1, "max_select": 1,
     "is_stock_axis": true, "requirement": "required", "locked": true, "allow_custom_values": true,
     "values": [{"name": "XS"}, {"name": "S"}, {"name": "M"}, {"name": "L"}, {"name": "XL"}, {"name": "XXL"}]},
    {"key": "colour", "name": "Colour", "display_type": "swatch", "min_select": 1, "max_select": 1,
     "is_stock_axis": true, "requirement": "required", "locked": false, "allow_custom_values": true,
     "values": [{"name": "Black", "swatch_hex": "#111111"}, {"name": "White", "swatch_hex": "#FFFFFF"}]}
  ]
}
```

  Validation: unique slug keys; an axis template must have `min_select = max_select = 1`; no more than `limits.max_axes` axis templates; `variant_stock` may be `required` only when an axis template exists; every `select` attribute has choices; every `swatch_hex` matches `^#[0-9A-Fa-f]{6}$`.
- [ ] **Step 3: `ItemSchemaCompliance`.** `check(MenuItem $item): array` returns plain-language problems: a missing required group, a missing required attribute, a missing image, a missing prep time, or missing stock for a combination when `variant_stock` is `required`. `countAffected(MerchantCategory $c, CategoryItemSchema $candidate): array` returns a count plus up to 10 item names, for Task 3.
- [ ] **Step 4: Model.** Cast `item_schema` to array; add `schema(): CategoryItemSchema` falling back to `empty()`; add `scopeActive`; add a `booted()` hook that writes a `category_schema_changes` row whenever `item_schema` changes, using `auth()->id()`.
- [ ] **Step 5: Public list.** `GET /merchant-categories` returns only active categories with `id`, `name`, `slug`, `icon_url` and `sort_order`, and without `item_schema`. Merchant onboarding requires an active category.
- [ ] **Step 6: Tests**, including one that runs the data step twice and leaves exactly 4 categories with unchanged schemas. **GREEN.**

---

### Task 3: Admin category editor

**Files (stage):** `app/Http/Controllers/Admin/AdminMerchantController.php`, `routes/admin.php`, `resources/views/admin/merchants/categories.blade.php`, new `category-edit.blade.php`, new partial `partials/item-preview.blade.php`, test `tests/Feature/AdminCategorySchemaTest.php`

This page is served at **`https://test.caplogdeliveries.com/admin/merchants/categories`** (D14).

- [ ] **Step 1: Failing tests.**
  - `super-admin` and `ops-manager` can open and save; `city-manager` and `support-agent` get 403.
  - An invalid schema re-renders with field errors and changes nothing.
  - Adding a required template shows "N existing items will be marked Needs attention" (from `ItemSchemaCompliance::countAffected`) and saves only after confirming.
  - Icon upload is stored; deactivating works; delete stays blocked while merchants use the category.
  - The index shows slug, active state, merchant count, item count and **Edit**.
- [ ] **Step 2: Routes** inside `admin.role:super-admin,ops-manager`, moving the existing create and delete routes into the same group:

```php
Route::get('merchants/categories/{category}/edit', [AdminMerchantController::class, 'editCategory'])->name('merchants.categories.edit');
Route::put('merchants/categories/{category}', [AdminMerchantController::class, 'updateCategory'])->name('merchants.categories.update');
Route::post('merchants/categories/{category}/impact', [AdminMerchantController::class, 'categoryImpact'])->name('merchants.categories.impact');
Route::post('merchants/categories/{category}/toggle', [AdminMerchantController::class, 'toggleCategory'])->name('merchants.categories.toggle');
```

- [ ] **Step 3: Edit page**, as Bootstrap tabs matching the existing admin cards:
  1. **General:** name, slug (read-only after creation, with a confirmation to change), description, icon upload, sort order, active switch.
  2. **Item rules:** switches for options enabled, image required, prep time required and prescription flag; a `variant_stock` radio (Off / Optional / Required) with the help text "Required: merchants must enter stock for every size and colour combination"; the limit fields.
  3. **Option templates:** a repeatable card with key, name, display type, required/suggested, locked, allow custom values, **Count stock per value** (the axis flag, which forces min and max to 1), and a values table (name, swatch colour when the type is swatch, default price change) with reorder buttons.
  4. **Item details:** repeatable rows of key, label, type, choices (shown for `select`) and required.
  5. **Preview:** a server-rendered sample item showing the order of questions, required badges, swatches and the "from ₦" line.
- [ ] **Step 4: Saving.** Build a `CategoryItemSchema` from the nested inputs and validate it. If the change tightens anything (a new required template or attribute, `require_item_image`, or `variant_stock` raised to `required`), show the impact confirmation and save only with `confirm=1`. Record `updated_by`. After saving, dispatch `menu:refresh-compliance --category={id}`.
- [ ] **Step 5: Index page.** Add slug, an active badge, `withCount('merchants')` (replacing the per-row query), an item count, and **Edit** and **Activate/Deactivate** buttons. Keep **Delete** only at 0 merchants.
- [ ] **Step 6: GREEN**, including `AdminWebsiteSmokeTest`.

---

### Task 4: Option, variant and stock tables

**Files (stage):** migration `2026_09_17_000003_create_menu_item_options_variants_stock.php`, models `MenuItemOptionGroup`, `MenuItemOption`, `MenuItemVariant` and `StockMovement`, plus `MenuItem` and `MerchantOrderItem`, test `tests/Unit/MenuItemOptionModelTest.php`

- [ ] **Step 1: Migration**

```php
Schema::table('menu_items', function (Blueprint $t) {
    $t->boolean('track_stock')->default(false)->after('is_available');
    $t->integer('stock_quantity')->nullable()->after('track_stock'); // items with no axes
    $t->unsignedSmallInteger('low_stock_threshold')->default(3)->after('stock_quantity');
    $t->boolean('needs_attention')->default(false)->after('low_stock_threshold');
});
Schema::create('menu_item_option_groups', function (Blueprint $t) {
    $t->id();
    $t->foreignId('menu_item_id')->constrained()->cascadeOnDelete();
    $t->string('template_key', 40)->nullable();
    $t->string('name', 60);
    $t->string('display_type', 16)->default('chips');
    $t->unsignedTinyInteger('min_select')->default(0);
    $t->unsignedTinyInteger('max_select')->default(1);
    $t->boolean('is_stock_axis')->default(false);
    $t->unsignedSmallInteger('sort_order')->default(0);
    $t->timestamps();
});
Schema::create('menu_item_options', function (Blueprint $t) {
    $t->id();
    $t->foreignId('option_group_id')->constrained('menu_item_option_groups')->cascadeOnDelete();
    $t->string('name', 60);
    $t->decimal('price_delta', 12, 2)->default(0);
    $t->string('swatch_hex', 7)->nullable();
    $t->string('image_path')->nullable();
    $t->boolean('is_available')->default(true);
    $t->boolean('is_default')->default(false);
    $t->unsignedSmallInteger('sort_order')->default(0);
    $t->timestamps();
});
Schema::create('menu_item_variants', function (Blueprint $t) {
    $t->id();
    $t->foreignId('menu_item_id')->constrained()->cascadeOnDelete();
    $t->json('option_ids');                      // sorted ints
    $t->string('option_key', 191);               // "21,30"
    $t->string('sku', 64)->nullable();
    $t->decimal('price_override', 12, 2)->nullable();
    $t->integer('stock_quantity')->nullable();   // null = not counted
    $t->boolean('is_available')->default(true);
    $t->timestamps();
    $t->unique(['menu_item_id', 'option_key']);
});
Schema::create('stock_movements', function (Blueprint $t) {
    $t->id();
    $t->foreignId('menu_item_id')->constrained()->cascadeOnDelete();
    $t->foreignId('variant_id')->nullable()->constrained('menu_item_variants')->nullOnDelete();
    $t->foreignId('merchant_order_item_id')->nullable()->constrained()->nullOnDelete();
    $t->string('type', 16);                      // sale|return|restock|adjust
    $t->integer('quantity');                     // signed
    $t->integer('balance_after');
    $t->string('reason', 120)->nullable();
    $t->foreignId('user_id')->nullable()->constrained()->nullOnDelete();
    $t->timestamp('created_at')->useCurrent();
    $t->unique(['merchant_order_item_id', 'type']);
});
Schema::table('merchant_order_items', function (Blueprint $t) {
    $t->decimal('base_price', 12, 2)->nullable()->after('price');
    $t->decimal('options_total', 12, 2)->default(0)->after('base_price');
    $t->foreignId('variant_id')->nullable()->after('options_total')->constrained('menu_item_variants')->nullOnDelete();
    $t->json('selected_options')->nullable()->after('variant_id');
});
Schema::table('merchant_orders', function (Blueprint $t) {
    $t->boolean('stock_shortfall')->default(false)->after('status'); // D13
});
```

Movement types are `sale` (at payment), `return` (refund, cancel, decline, expiry), `restock` and `adjust`. The unique key on `(merchant_order_item_id, type)` makes `sale` and `return` idempotent, which matters because both `confirmPayment` and the Paystack webhook can confirm the same payment. Order items keep snapshots rather than depending on live option rows.

- [ ] **Step 2: Models.**
  - `MenuItem::optionGroups()`, `MenuItem::variants()`, `MenuItemOptionGroup::options()`, the casts, and `MenuItemOption::image_url` mirroring `MenuItem::image_url`.
  - `MenuItemVariant`: `isSellable()` is `is_available && (stock_quantity === null || stock_quantity > 0)`; `resolvedPrice(MenuItem $item)` is the override, or base plus the axis deltas; `static keyFor(array $ids)` sorts and joins with commas.
  - `MenuItem` appended attributes, computed only when the relations are loaded: `has_options`, `has_required_options`, `sellable`, `from_price` (the cheapest sellable combination plus the cheapest required add-ons), `low_stock` and `stock_left` (D9).
- [ ] **Step 3: Tests** for `keyFor` ordering, `resolvedPrice`, `isSellable`, `from_price` with and without variants, `sellable` for an item whose combinations are all out of stock, and cascade on hard delete. **GREEN.**

---

### Task 5: Menu endpoints return options and variants

**Files (stage):** `MerchantController::menu`, `show` and `trendingItems`; `MerchantPortalController::menu`; test `tests/Feature/MenuOptionsReadTest.php`

- [ ] **Step 1: Failing tests.**
  - The public menu matches the contract, including `variants`.
  - `stock_left` is hidden above the threshold, and the merchant menu includes the exact `stock_quantity`.
  - An item whose combinations are all out of stock keeps `is_available: true`, reports `sellable: false`, and is left out of the public menu. The merchant's own switch is never rewritten.
  - `?filter=needs_attention`, `low_stock` and `archived` work.
  - 30 items take at most 5 queries.
- [ ] **Step 2: Implement.** Eager-load `optionGroups.options` and `variants`; hide exact stock through a `toPublicArray()` helper; leave unsellable items out of public menus.
- [ ] **Step 3: GREEN.**

---

### Task 6: Merchant option, variant, stock and image endpoints

**Files (stage):** `MerchantPortalController` (`itemSchema`, `syncOptionGroups`, `syncVariants`, `adjustStock`, `toggleOption`, `uploadOptionImage`), `routes/api.php`, requests `SyncOptionGroupsRequest` and `SyncVariantsRequest`, test `tests/Feature/MerchantOptionEditingTest.php`

- [ ] **Step 1: Failing tests.**
  - `GET /merchant/item-schema` returns the category's schema and slug.
  - Group sync: creates, updates in place and deletes; rejects foreign IDs; applies the schema limits; rejects removing a `locked` template group; rejects a missing `required` template group ("Size is required for Fashion & Clothing items"); rejects custom values when `allow_custom_values` is false; requires axis groups to be 1/1; forbids axes when `variant_stock` is `off`; requires `price_delta` of at least 0.
  - Variant sync: each `option_ids` holds exactly one option from each axis group; when `variant_stock` is `required`, every combination of available axis options must be present with a non-null `stock_quantity`; at most 100 combinations; `price_override` above 0 when set; stock of at least 0.
  - Removing an axis option deletes the combinations that used it and re-runs compliance.
  - **Items with no axes:** `PUT /merchant/menu/{id}/variants` with `{"track_stock": true, "variants": []}` turns on item-level stock, and `POST /merchant/menu/{id}/stock` with `variant_id: null` sets it. This is the grocery case with no sizes.
  - Stock restock and adjust write `stock_movements` with the right `balance_after`; an adjust that would go below 0 returns 422.
  - Option image upload stores the file, returns `image_url`, rejects non-images and files over 5 MB, and 404s for another merchant's option.
  - Item create and update fail when schema-required attributes, the image or the prep time are missing, and the error names the field.
  - `needs_attention` is saved as `!empty(ItemSchemaCompliance::check($item))` after every item, group, variant or toggle save.
- [ ] **Step 2: Implement.** The sync methods run in `DB::transaction` with the item row locked; `adjustStock` locks the variant or item row, updates it and writes the ledger row.
- [ ] **Step 3: Routes** (merchant group):

```php
Route::get('/item-schema', [MerchantPortalController::class, 'itemSchema']);
Route::delete('/menu/{id}', [MerchantPortalController::class, 'archiveMenuItem']);
Route::post('/menu/{id}/restore', [MerchantPortalController::class, 'restoreMenuItem']);
Route::put('/menu/{id}/option-groups', [MerchantPortalController::class, 'syncOptionGroups']);
Route::put('/menu/{id}/variants', [MerchantPortalController::class, 'syncVariants']);
Route::post('/menu/{id}/stock', [MerchantPortalController::class, 'adjustStock']);
Route::post('/menu/options/{optionId}/toggle', [MerchantPortalController::class, 'toggleOption']);
Route::post('/menu/options/{optionId}/image', [MerchantPortalController::class, 'uploadOptionImage']);
```

- [ ] **Step 4:** Add `menu:refresh-compliance {--category=}` — with the option it recalculates `needs_attention` for that category's merchants, and without it for every item. Task 3 dispatches it with the option.
- [ ] **Step 5: GREEN.**

---

### Task 7: Order line pricer, place order, idempotency

**Files (stage):** new `app/Services/OrderLinePricer.php`, `CustomerOrderController::placeOrder` and `storePrescriptionPhoto`, migration `2026_09_17_000004_add_idempotency_and_source_to_merchant_orders.php`, tests `tests/Unit/OrderLinePricerTest.php` and `tests/Feature/PlaceOrderWithOptionsTest.php`

**Placing an order still moves no stock (D8), so the existing transaction stays exactly as it is:** Paystack is initialised inside it, and a gateway failure rolls everything back. `MediumAuditRemediationTest::test_flow7_paystack_failure_rollback_and_retry_endpoint` must still pass unchanged. Do not restructure this method.

- [ ] **Step 1: Failing tests.**

  `OrderLinePricer::price(MenuItem $item, array $optionIds, int $qty): PricedLine` returns `base_price`, `options_total`, `unit_price`, `variant` and `selected_options`, or a list of problems. It must:
  - name a missing required group ("Choose a Size for Classic Tee");
  - enforce `max_select`;
  - reject options belonging to another item, unavailable options and duplicates;
  - resolve the combination for axis options and report "Navy / S is sold out" when it is not sellable;
  - report "Only 2 left" when counted stock is below `qty`;
  - treat an item with no groups as base price only, so older clients keep working;
  - use `resolvedPrice` plus the add-on deltas.

  `placeOrder`:
  - two lines of the same item with different options create two order items with the right prices, `variant_id` and snapshots, and the Paystack amount matches;
  - a missing required group, a `quantity` of 51, or `special_instructions` over 500 characters each return 422;
  - **no `stock_movements` row is written and no stock changes**;
  - a sold-out combination is refused at placement as a courtesy check, even though stock only moves at payment;
  - a repeated `idempotency_key` from the same user returns the same order IDs and `authorization_url`, with no new rows and one Paystack call;
  - **a key whose earlier orders were all cancelled is treated as new**, so a customer retrying after a failed payment start gets a fresh order rather than a dead link;
  - a concurrent duplicate returns 409;
  - a multipart prescription photo is re-encoded, and a failed Paystack call leaves no orphaned file.
- [ ] **Step 2: Validation.**

```php
'items.*.quantity' => 'required|integer|min:1|max:50',
'items.*.options' => 'nullable|array|max:40',
'items.*.options.*' => 'integer|distinct',
'special_instructions' => 'nullable|string|max:500',
'idempotency_key' => 'nullable|string|max:64',
```

  Also read the `Idempotency-Key` header.
- [ ] **Step 3: Pricing.** Load items with `merchant`, `optionGroups.options` and `variants`. Price every line before the transaction, and throw one `ValidationException` listing all line problems under `items.{i}`. Save `price`, `base_price`, `options_total`, `variant_id` and `selected_options`, and compute the subtotal from `unit_price`.
- [ ] **Step 4: Idempotency (B4).**
  - The migration adds `idempotency_key` (string 64, nullable) with an index on `(customer_id, idempotency_key)`, `authorization_url` (text, nullable) and `source` (string 20, nullable, set from the request's `source` for Task 22).
  - Wrap the method in `Cache::lock("place-order:{$uid}:{$key}", 20)` — the cache driver is Redis, which supports locks — and return 409 "Your order is already being placed." when the lock is held.
  - Reuse an earlier response only when orders with that key exist from the last 24 hours **and at least one of them is not cancelled**. Otherwise treat the request as new.
  - Store the key and the authorization URL on every order in the group.
- [ ] **Step 5: Prescription hardening (B8).** Send the multipart path through the same inspect-and-re-encode pipeline as base64, and delete the stored file if the transaction throws.
- [ ] **Step 6: GREEN**, including `MultiVendorOrderTest`, `MediumAuditRemediationTest`, `SecurityAndPaymentAuditTest`, `MerchantOrderExpiryTest` and `ConsolidatedFindingRemediationTest`.

---

### Task 8: Stock after payment, release, shortfall, low-stock alerts

**Files (stage):** new `app/Services/StockService.php`, `CustomerOrderController::confirmPayment` and `cancel`, `PaystackWebhookController::processPaymentSuccess`, `MerchantOrderDispatcher::declinePendingOrder`, `ExpireUnconfirmedMerchantOrdersCommand`, the `OrderRefundService` call sites, test `tests/Feature/StockAfterPaymentTest.php`

This is the heart of D8. `StockService` has two entry points:
- `applySale(MerchantOrder $order): array` — called right after an order becomes `paid`, returning any shortfall lines.
- `returnStock(MerchantOrder $order, string $reason): void` — called when a paid order is cancelled, declined, expired or refunded.

- [ ] **Step 1: Failing tests.**
  - **Sale:** confirming payment decrements each counted combination and writes one `sale` row per order item. Confirming twice, or confirming through `confirmPayment` and then the webhook, changes stock only once.
  - Untracked items never change, and two lines of the same combination in one order are summed.
  - **Return:** customer cancel, merchant decline, paid-order expiry and any wallet refund each call `returnStock`, restoring the earlier numbers and writing `return` rows once.
  - **Unpaid orders** never write a movement, so an abandoned checkout leaves stock untouched — the case that covers 97 of the 107 orders in the live data.
  - **Shortfall (D13):** when stock ran out between placing and paying, the payment still succeeds, stock stops at 0 and never goes negative, the order gets `stock_shortfall = true`, the affected line names appear in the merchant and customer notifications, and the merchant's existing decline refunds the order in full.
  - **Late payment (B9):** a payment confirmed for an order already cancelled as "Abandoned unpaid checkout" leaves the order cancelled, refunds the amount to the wallet once through `OrderRefundService`, notifies the customer by FCM (and by WhatsApp for bot orders, Task 22), and writes **no** stock movement.
  - **Low stock:** a sale that takes a combination from above `low_stock_threshold` to at or below it sends the merchant one FCM `low_stock` message, and reaching 0 says "sold out". A merchant restock above the threshold re-arms the alert so the next drop notifies again, and a merchant's own `adjust` does not notify them.
- [ ] **Step 2: Implement.**
  - `applySale` runs in its own transaction after the payment transaction commits, locking the affected variant and item rows in ascending ID order, decrementing with a floor of 0, and writing `sale` rows. Never call it while a Paystack request is in flight.
  - `returnStock` reads the order items that have a `sale` row and no `return` row, locks, increments and writes `return` rows.
  - Guard `confirmPayment` and the webhook's marketplace branch so a cancelled order routes to the refund path instead of the sale path.
- [ ] **Step 3: GREEN.**

---

### Task 9: One fee calculator and the quote endpoint

**Files (stage):** new `app/Services/MarketplaceDeliveryFeeCalculator.php`, new `app/Http/Controllers/OrderQuoteController.php`, `MerchantController::deliveryEstimate`, `CustomerOrderController::placeOrder`, `routes/api.php`, tests `tests/Feature/DeliveryFeeConsistencyTest.php` and `tests/Feature/OrderQuoteTest.php`

- [ ] **Step 1: Failing tests.**
  - With `getRouteDistanceKm` mocked at 1.5× the straight-line distance, the estimate fee, the quote fee and the charged fee are identical (B2).
  - `POST /merchant-orders/quote` returns the contract shape; line problems do not cause a 422 and set `can_place_order: false`; a closed vendor is flagged; with no address `delivery.available` is false and `total` equals the subtotal; both `instant_fee` and `shared_fee` are present; `requires_prescription` is correct; nothing is written to the database and no stock moves; the route is limited to 60 requests per minute per user.
- [ ] **Step 2: Calculator.** `calculate(Collection $merchants, float $lat, float $lng, string $type): array` using `getRouteDistanceKm` and `DeliveryType::getSetting`, caching each distance for 10 minutes on coordinates rounded to 4 decimal places. Use it in both the estimate (keeping its existing response keys, which the apps read) and `placeOrder`, and delete the duplicated fallback numbers.
- [ ] **Step 3: Quote.** Reuse `OrderLinePricer` and the calculator, with no transaction, under `auth:sanctum` with `throttle:60,1`. There is no `POST /merchant-orders/{id}` route, so registration order does not matter.
- [ ] **Step 4: GREEN.**

---

### Task 10: Options in merchant payloads, reorder, tracking

**Files (stage):** `MerchantOrder::toMerchantPayload`, `CustomerOrderController::reorder`, the public tracking view, test `tests/Feature/OrderOptionsPayloadTest.php`

- [ ] **Step 1: Failing tests.** The merchant payload, the FCM `new_merchant_order` data and `GET /merchant-orders/{id}` each carry `selected_options`, `notes`, `variant_id` and `stock_shortfall`. `reorder` returns `options` and `selected_options` for valid lines; a sold-out combination or a deleted option goes to `unavailable` with a `reason`; a changed price goes to `changed`.
- [ ] **Step 2:** Implement `reorder` by re-running `OrderLinePricer`. The public tracking page shows "S · Navy" under each item name where it lists items.
- [ ] **Step 3: GREEN.**

---

### Task 11: Admin-created orders use the shared services

**Files (stage):** `app/Http/Controllers/Admin/AdminDeliveryController.php`, its create view, test `tests/Feature/AdminDeliveryOrderTest.php`

Fixes B10: this screen currently prices orders itself and knows nothing about options or stock.

- [ ] **Step 1: Failing tests.**
  - An admin-created order prices its lines through `OrderLinePricer`, so option prices apply and a sold-out combination is refused with a clear message.
  - Its delivery fee comes from `MarketplaceDeliveryFeeCalculator` using the merchant and delivery coordinates, not a typed-in `distance_km`.
  - Creating the order writes no stock movement; stock moves only if and when that order is paid, exactly as for app orders.
  - The item picker lists each item's options, and an item with required options cannot be added without choosing them.
- [ ] **Step 2: Implement.** Keep the screen's existing shape and permissions, and replace the arithmetic with the two services, adding option pickers per line. If the picker is too large for one pass, instead block items that have required options with "Add this item from the app or bot", and record that in the report.
- [ ] **Step 3: GREEN.**

---

## Phase 2 — Apps

### Task 12: Core Flutter models and shared fixture

**Files:** `packages/core/lib/models/menu_item.dart`, new `menu_item_option.dart`, `item_schema.dart` and `order_quote.dart`, `merchant_order.dart`, new `utils/money.dart` and `utils/option_availability.dart`, new fixture `packages/core/test/fixtures/menu_item_fashion.json`, tests

- [ ] **Step 1: Fixture.** One fashion item (Size S/M/L, Colour Navy/Black, Extras) whose combination table includes sold-out and low-stock cases, plus one food item with no combinations. Task 18 copies this file byte-for-byte into the bot.
- [ ] **Step 2: Failing tests.**
  - JSON round-trips for every new model.
  - **`MenuItem.toJson()` keeps `metadata`, `option_groups` and `variants`**, so a cart line restored after a restart can still be opened and edited (P2).
  - `OrderQuote.fromJson`.
  - `formatNaira(12500)` gives `"₦12,500"`.
  - `MerchantOrderItem.optionsSummary` gives `"S · Navy"`.
  - `OptionAvailability.selectable(item, selection)` matches the shared expected-results table, and `variantFor(selection)` resolves.
- [ ] **Step 3: Implement** defensively-parsing models, `OptionAvailability` exactly as the contract states, and `MenuItem.copyWith`.
- [ ] **Step 4: GREEN.**

---

### Task 13: Merchant app — schema-driven form, options, stock, fixes

**Files:** `apps/merchant_app/lib/screens/menu_item_form_screen.dart`, new `widgets/option_groups_editor.dart`, new `widgets/variant_stock_grid.dart`, new `providers/item_schema_provider.dart`, `screens/menu_manager_screen.dart`, `screens/bulk_add_menu_items_screen.dart`, tests

- [ ] **Step 1: Schema provider.** Fetch `GET /merchant/item-schema` once per session and cache it.
- [ ] **Step 2: Item form.** Send `metadata` as JSON including `metadata.attributes` built from the schema (text, number, dropdown, date, each marked required); stop sending `is_available`; show a `₦` prefix and no trailing `.0`; offer camera or gallery with `maxWidth: 1600`, `imageQuality: 85`, a 5 MB guard and a 4:3 preview (M2); require the image when the schema says so; require prep time when the schema says so; show the prescription switch only when `prescription_flag` is set (M4); add a category autocomplete over the merchant's existing categories (M1); add `mounted` checks, a discard-changes prompt, and **Delete item** (archive) with confirmation.
- [ ] **Step 3: Options editor.** New items start from the schema's required and suggested templates; locked groups have no delete button and a read-only name; values can be added only when `allow_custom_values` is set. Group fields: name, type, **Customer must choose**, "up to N", and **Count stock per value** (shown only when `variant_stock` is not `off`, and forcing 1/1). Option rows: name, "+₦" (hidden in axis groups, whose price comes from the combination), a swatch picker (12-colour palette plus a hex field), a **photo** (uploaded through the new option-image endpoint) and **In stock**. Validate inline to match Task 6.
- [ ] **Step 4: Stock.**
  - **With axes:** a combination grid with Stock, Price (override, hint "Uses ₦8,000"), SKU and an On switch; bulk "Set all stock to…" and "Fill column"; empty cells block saving when `variant_stock` is `required`; a count of combinations, blocking above 100 with "Too many combinations — remove some sizes or colours".
  - **Without axes:** a **Track stock for this item** switch with a single stock field, for grocery-style items.
  - Explain the timing once, near the stock controls: "Stock goes down when a customer pays, not when they start an order."
- [ ] **Step 5: Save sequence.** Item, then option groups, then combinations. On a partial failure keep the screen open, name the step that failed, and retry only that step onward.
- [ ] **Step 6: Menu manager (M3, B6).** Group by category from the map; add search, pull-to-refresh and an empty state with **Add your first item**; use a thin progress bar instead of the full shimmer; make the availability switch optimistic; add filter chips **All**, **Needs attention** (listing the problems), **Low stock** and **Archived** (with restore); show item chips "N options", "Low stock" and "Sold out"; and add a **Stock** quick sheet with per-combination restock and adjust.
- [ ] **Step 7: Bulk add (M5).** Strip thousands separators before splitting; never use a prep token as the category; drop blank rows; use `PopScope` while uploading and `mounted` after every `await`; afterwards show "Tap an item to add sizes, colours or stock", marking items **Needs attention** where the category requires more.
- [ ] **Step 8: Tests** for template pre-fill and locked groups, schema attribute fields, the combination grid limits, item-level stock, the partial-save retry, the stock sheet and the bulk parser. Run `flutter analyze` and `flutter test`.

---

### Task 14: Passenger item-details sheet

**Files:** new `apps/passenger_app/lib/widgets/item_details_sheet.dart` (replacing `_ItemDetailSheet`), `merchant_profile_screen.dart`, test `item_details_sheet_test.dart`

- [ ] **Step 1: Layout (P7).** A `DraggableScrollableSheet` (0.9 to 1.0) with a `CustomScrollView`. A 4:3 image with a close button, swapping to the selected option's photo when it has one, with a thumbnail strip when several do. Then the name; the price ("from ₦X" until the selection resolves one); badges (Rx, prep, Instant); "Only N left" for the resolved combination; the description; the schema attributes as a two-column list; the group sections; and a 120-character note field. A pinned bar holds a 48×48 quantity stepper (1 to min(50, stock left)) and "Add to cart · ₦{unit × qty}".
- [ ] **Step 2: Groups.** A header with a **Required** badge (✓ once satisfied) or "Optional · up to N". `chips` uses ChoiceChip or FilterChip; `swatch` uses 40 px circles with a name, a selected ring and a border for light colours; `list` uses Radio or Checkbox tiles with "+₦" trailing. Use `OptionAvailability` to disable and strike through values that are sold out or cannot combine, clear a conflicting earlier choice with a short hint ("Black isn't available in S"), enforce `max_select`, pre-select `is_default`, and auto-select a required group that has one selectable value.
- [ ] **Step 3: Add button.** While a required group is unanswered it reads "Choose Size" and tapping it scrolls to that group; for an unsellable item it is disabled and reads "Currently unavailable"; otherwise it returns a `CartSelection` (item, option IDs, snapshot, note, quantity, and a display-only unit price).
- [ ] **Step 4:** Edit mode from an `initial` selection, labelled "Update item".
- [ ] **Step 5: Menu card.** Items with options open the sheet from **ADD** and show "Customisable" plus a total quantity badge; "−" opens that item's cart lines; stepper targets are at least 44×44; sold-out items are greyed at the end of their category.
- [ ] **Step 6: Tests** for required gating, crossed-out combinations from the fixture, conflict clearing, the stock-capped quantity, the image swap and edit mode.

---

### Task 15: Cart lines with options

**Files:** `apps/passenger_app/lib/providers/cart_notifier.dart`, `main.dart`, test `cart_notifier_test.dart`

- [ ] **Step 1: Failing tests.** The line key `"$itemId|$sortedOptionIds|${note.trim()}"` separates different options and merges identical ones; `quantityOfItem` sums across lines; restore keeps options, notes, metadata and `requires_prescription` (P2); a v2 cart migrates to v3; `updateLine` merges into a matching key; `addSelection` persists once; and an add made before `restore()` finishes is not lost.
- [ ] **Step 2: Implement.** Key `_items` by line; give `CartItem` `optionIds`, `selectedOptions`, `note`, `lineKey` and a display-only `unitPrice`; persist `menuItem.toJson()` under `marketplace_cart_v3`; add `addSelection`, `decrementLine` and `updateLine`; delete `checkConflict`, `forceSwitch`, `CartConflict` and `widgets/cart_conflict_dialog.dart`; guard with a `_restored` completer.
- [ ] **Step 3:** Update every caller, including `preloadFromReorder`. **GREEN.**

---

### Task 16: Checkout on `quote`, fixes

**Files:** `apps/passenger_app/lib/screens/checkout_screen.dart`, `merchant_profile_screen.dart`, tests `checkout_payment_test.dart`, new `checkout_quote_test.dart` and `checkout_address_test.dart`

- [ ] **Step 1: Address required (P1).** Drop the Lagos defaults and make the coordinates nullable; show "Add a delivery address" with a CTA to `/delivery-address`; call only a real GPS fix "Current Location".
- [ ] **Step 2: Quote-driven totals (B2, P5).** Replace `_recalculateFee` with `_refreshQuote()`, guarded by a request sequence so a stale reply is ignored. Line prices, vendor subtotals, both delivery fees, the total and the prescription requirement all come from the quote; local numbers appear only as grey placeholders. Refresh on open, on cart change (400 ms debounce), on address change and on delivery-type change. Show `lines[].errors` under the line with **Change options** and **Remove**, and `warnings` in amber. Disable the CTA while `can_place_order` is false, showing the first blocking reason. If the quote fails, show "Couldn't refresh prices — tap to retry" and keep the CTA disabled.
- [ ] **Step 3: Line rows (P3).** Show the name, the options summary and the note; tap to edit; steppers act on the line key; group by `merchantId` and never use `_merchant` for a name; use `formatNaira` and 44×44 targets.
- [ ] **Step 4: Payload.** Each line sends `menu_item_id`, `quantity`, `options` and `notes`; the request also carries `delivery_type`, `special_instructions` and an `idempotency_key` (a `Random.secure()` hex string created once per checkout and reused on retry); the client `price` and `delivery_fee` fields go away; the success dialog shows the server `total`.
- [ ] **Step 5: Errors from placing.**
  - A 409 shows "Your order is already being placed…" and polls `GET /merchant-orders` once after 3 seconds.
  - A 422 naming a line (sold out, only N left, price changed) maps back to that line, shows it inline and refreshes the quote. This is the case where someone else paid for the last one first.
- [ ] **Step 6: Smaller fixes.** Use the fee labels "Instant" and "Eco Shared"; check the prescription is at most 5 MB and add `mounted` in `_pickPrescription`; make the "Accepts orders" badge follow `isOpen`; show a banner with **Remove items** for a closed vendor in the cart (P4). In `merchant_profile_screen.dart`, drop the viewed-store check from `_goToCheckout`, disable **ADD** with "Closed" and a "Closed — opens at …" banner, and parse route IDs with `int.tryParse`, showing the error state rather than an endless spinner (P6).
- [ ] **Step 7: Tests** for the no-address block, per-line quote errors, a stale quote, the payload fields and key reuse, vendor names, the 409 path and the sold-out 422 path.

---

### Task 17: Order displays show options

**Files:** merchant `order_detail_screen.dart`, `incoming_order_popup.dart`, `order_queue_screen.dart`; passenger `merchant_order_tracking_screen.dart` and the history row

- [ ] **Step 1:** Under each line, show the options summary and then the note in an amber "Note:" pill (M6). The popup and queue card read "2× Classic Tee (S · Navy)".
- [ ] **Step 2:** Show a banner on an order with `stock_shortfall`: for the merchant, "Some items are out of stock — decline to refund the customer"; for the customer, "The store is checking availability" (D13).
- [ ] **Step 3:** The passenger tracking and history screens show the same summary and the line price.
- [ ] **Step 4:** Widget tests for 0, 1 and 3 options, with and without a note, plus the shortfall banner. Run `flutter analyze` and `flutter test` for both apps.

---

## Phase 3 — WhatsApp bot parity and polish

### Task 18: Bot staging, test harness, shared fixture

**Files (bot stage):** `package.json`, new `test/`, new `test/fixtures/menu_item_fashion.json` (copied from Task 12), new `src/lib/optionAvailability.js`

- [ ] **Step 1: Harness.** Add `"test:unit": "node --test test/"` and include it in `npm test`; extend the existing mock transport in `whatsapp.js` to record every payload in `whatsapp.__sent`; let `marketplaceFlow` take its services from an injectable `deps` object defaulting to the current modules.
- [ ] **Step 2: Shared rule.** Port `OptionAvailability` to `src/lib/optionAvailability.js` and test it against the same expected-results table as Task 12, stored as `test/fixtures/option_availability_cases.json` and copied into the app repo so the Dart test loads the identical file.
- [ ] **Step 3: GREEN.**

---

### Task 19: Bot messaging foundations

**Files (bot stage):** `src/services/whatsapp.js`, `src/services/caplogApi.js`, `src/services/stateManager.js`, new `src/lib/paginate.js`, `money.js` and `friendlyError.js`, tests

- [ ] **Step 1: Failing tests.**
  - `paginate(rows, page)` never returns more than 10 rows, adding "➡️ More" (`PAGE_<ctx>_<n+1>`) and, from page 2, "⬅️ Back" within the same limit (W1).
  - `sendList` throws in tests when handed more than 10 rows.
  - `sendButtons` allows at most 3 buttons with 20-character titles, and trims the body to 1024 characters.
  - `formatNaira(12500)` gives "₦12,500".
  - `friendlyError(err)` never contains `err.message`; network failures become "We couldn't reach Caplog right now. Please try again in a moment."; only our own API's 422 messages pass through (W6).
- [ ] **Step 2: Implement.** Add `sendImage(to, link, caption)`; replace every raw error in `marketplaceFlow.js`; in `caplogApi` add `quoteOrder(payload, token)`, keep `option_groups`, `variants`, `has_options`, `has_required_options`, `from_price`, `low_stock`, `stock_left`, `metadata.attributes` and the category on each item, and make `createMarketplaceOrder` send `items[].options`, `items[].notes`, `delivery_type`, `special_instructions` and `idempotency_key` while dropping `price`, `delivery_fee` and `total_amount` (W5).
- [ ] **Step 3: Cart store (D10, W4).** Add `getCart`, `saveCart` and `clearCart` backed by the Redis key `cart:{phone}` with a 24-hour TTL (memory fallback as today), migrating any `session.data.cart` on first read. Replace `addToCart` with `addLine`, keyed `itemId|sortedOptionIds|note` exactly as the app, plus `updateLine` and `removeLine`.
- [ ] **Step 4: GREEN.**

---

### Task 20: Bot browsing and item details with options

**Files (bot stage):** `src/flows/marketplace/browse.js` and `itemOptions.js` (split out of `marketplaceFlow.js`), `src/routes/webhook.js`, tests

```
Stores (paged, open first) ──► Store
  └─ if >1 category: Categories (paged, "🔍 Search items") ──► Items (paged)
       └─ Item details: image + caption (name, price/"from", badges, details, "Only N left")
            ├─ no options ──► Quantity ──► Note ──► Confirm
            └─ options    ──► Group 1 ──► Group 2 … ──► Quantity ──► Note ──► Confirm ──► Cart
```

- [ ] **Step 1: Failing tests.** A 25-item store pages and never exceeds 10 rows; a multi-category menu asks for the category first (W3); "search tee" lists matches; item details send an image then the first question; a single-choice group with 3 or fewer selectable values uses buttons, 4 to 10 uses a list, and more than 10 pages; rows show "+₦500" and "Only 2 left"; unselectable values are left out and named in the body ("Sold out: Black in S"); optional groups offer "Skip"; multi-select loops with "✅ Done (2/3 chosen)" and stops at `max_select`; swatches are prefixed with the nearest colour emoji; an axis choice that leaves the next axis empty sends the customer back a step; quantity offers "1", "2" and "Other" and accepts 1 to min(50, stock left) (W2); notes are offered and capped at 120 characters; the confirm message shows the options summary and the **quote** price, with "🛒 Add to cart", "✏️ Change options" and "❌ Cancel"; *MENU* and *BACK* work everywhere; typed replies match by number or name, and anything else re-asks.
- [ ] **Step 2: Implement.** Session steps `MARKET_SELECT_CATEGORY`, `MARKET_SELECT_ITEMS`, `MARKET_ITEM_OPTION` (with `groupIndex`, `selection`, `page`), `MARKET_ITEM_QTY`, `MARKET_ITEM_NOTE` and `MARKET_ITEM_CONFIRM`; IDs prefixed `CAT_`, `ITEM_`, `OPT_<groupId>_<optionId>`, `OPT_SKIP_`, `OPT_DONE_`, `QTY_`, `NOTE_ADD`, `NOTE_SKIP`, `LINE_ADD`, `LINE_EDIT`, `LINE_CANCEL` and `PAGE_`; routed in `webhook.js`, with a 60-second per-merchant menu cache. Prescription items get the app's badge wording, using a boolean-ish check (W8).
- [ ] **Step 3: GREEN.**

---

### Task 21: Bot cart and checkout parity

**Files (bot stage):** `src/flows/marketplace/cart.js` and `checkout.js`, `src/routes/webhook.js`, tests

- [ ] **Step 1: Failing tests.**
  - **Cart:** grouped by store like the app, each line numbered with its options, note and **quote** price; subtotals from `quoteOrder` without an address; line problems inline ("⚠️ Navy / S is now sold out"); buttons "✅ Checkout", "➕ Add items" and "✏️ Edit cart".
  - **Edit cart:** pick a line, then "➕ 1", "➖ 1" or "More…" (Change options, Change note, Remove). Change options re-enters Task 20 pre-filled and replaces the line.
  - **Checkout order:** block on quote errors → prescription photo if required → address → delivery speed with the quote's two fees → instructions → review → place.
  - **Place order:** the idempotency key is created at review and reused, so a duplicate webhook or tap returns the same payment link; the message quotes the server `total` and `delivery_fee` only and lists each line's options; a sold-out 422 returns the customer to the cart with that line marked; the cart clears only on success (W5, W7).
  - **Consistency:** the fake API's recorded `quoteOrder` and `createMarketplaceOrder` bodies match the app's payload shape.
- [ ] **Step 2: Implement**, removing the local fee fallback and local totals, and keeping the existing Paystack wording and the comment about never starting a separate payment.
- [ ] **Step 3: GREEN**, updating `test_all_lifecycles.js` and `live_qa_runner.js`, or marking them skipped with a note when they need live credentials.

---

### Task 22: Late-payment refund notice on WhatsApp

**Files:** backend stage `app/Services/WhatsAppNotificationService.php`; bot stage wherever `notifyPaymentReceived` is delivered; tests on both sides

- [ ] **Step 1:** Add `notifyLatePaymentRefunded(MerchantOrder $order, float $amount)` following `notifyPaymentReceived`: "Your payment of ₦X for order #N arrived after the order expired, so it was refunded to your Caplog wallet. Reply 2 to order again." Messages outside WhatsApp's 24-hour window need an approved template, so reuse the existing template path if `notifyPaymentReceived` has one; otherwise send only inside the window and record in the report that a template must be approved in Meta Business Manager.
- [ ] **Step 2:** Task 8 calls this for orders whose `source` is `whatsapp_bot`. Tests on both sides.

---

### Task 23: Passenger menu polish and dead-code removal

**Files:** `merchant_profile_screen.dart`, `packages/core/lib/marketplace_widgets.dart`, `store_screen.dart`, `merchant_list_screen.dart`

- [ ] **Step 1:** Replace the filter chips with a sticky category bar that scrolls to each section and follows the scroll position, and remove the unused `TabController` (P7).
- [ ] **Step 2:** Add menu search over name, description and attribute values, with an empty state, matching the bot.
- [ ] **Step 3:** Use `formatNaira` everywhere, including `CartFAB` and its semantics label (`grep -rn "toStringAsFixed(0)" apps packages`).
- [ ] **Step 4:** Delete `store_screen.dart` and `merchant_list_screen.dart` after confirming nothing imports them (P8).
- [ ] **Step 5:** Run `flutter analyze` and `flutter test`.

---

### Task 24: Parity checks

**Files:** new `docs/superpowers/checklists/marketplace-app-bot-parity.md`, bot `test/parity.test.js`, passenger `test/parity_payload_test.dart`, shared `parity_order_request.json` in both repos

- [ ] **Step 1:** Move the parity checklist into the checklist file with a "verified on" column, including the reorder row marked as an accepted difference (D15).
- [ ] **Step 2:** Both clients build the order request for the same scripted cart — fashion S/Navy × 2 with a note, a food item × 1, the same address, Eco delivery, the same instructions — and must match `parity_order_request.json`, ignoring `idempotency_key`.
- [ ] **Step 3:** Both render the fixture's availability table identically.
- [ ] **Step 4:** Add a note at the top of `marketplaceFlow.js` and `checkout_screen.dart`: "Marketplace behaviour must stay in parity with the WhatsApp bot / passenger app — update docs/superpowers/checklists/marketplace-app-bot-parity.md and the parity fixtures when changing it."

---

## Phase 4 — Optional

### Task 25: (Optional, not scheduled) WhatsApp Flows option picker

**Skip unless the user asks for it (D11).** Recorded for future planning: WhatsApp Flows are Meta's form-style screens with radio buttons, checkboxes and dropdowns in one message, which would replace the step-by-step questions of Task 20 for items with three or more groups. It needs a Flow published in Meta Business Manager, an encrypted data-exchange endpoint on the bot, and a fallback to the Task 20 flow. Write a separate spec first.

---

### Task 26: Deploy and final verification

- [ ] **Step 1: Staging gates**

```bash
cd "/tmp/caplog-options-stage-${caplog_stamp}"
find app config routes database/migrations resources/views -newer /var/www/backend_copy/artisan -name '*.php' -print0 | xargs -0 -n1 php -l
php artisan test --no-ansi
php artisan route:list --no-ansi | grep -E "item-schema|option-groups|variants|/stock|options/\{optionId\}|merchant-orders/quote|categories/\{category\}"
cd "/tmp/caplog-bot-stage-${caplog_stamp}" && npm test
```

Expected: no syntax errors, no new failures against the Task 0 baseline on either side, and the new routes listed. `MediumAuditRemediationTest` must still pass without being edited.

- [ ] **Step 2: Deploy the backend — `/var/www/backend_copy` only.** List the changed files with `diff -rq` (excluding `vendor`, `node_modules`, `storage` and `bootstrap/cache`), show the list to the user, copy only those files, then:

```bash
cd /var/www/backend_copy
php artisan migrate --force
php artisan menu:refresh-compliance
php artisan config:cache && php artisan route:cache && php artisan view:cache
php artisan queue:restart
chown -R www-data:www-data storage bootstrap/cache
```

Expected: the four new migrations run; the category step leaves exactly the 4 existing categories with slugs and schemas and creates no duplicate Fashion row; the 7 existing items gain `needs_attention` where the new schemas require it and stay on sale (D12). **Do not run anything in `/var/www/backend`.**

- [ ] **Step 3: Deploy the bot.** Show the changed files, copy them to `/var/www/whatsapp_bot`, then run `npm ci --omit=dev && pm2 restart whatsapp-bot && pm2 logs whatsapp-bot --lines 30 --nostream`.
- [ ] **Step 4: Live smoke checks.**
  - **Admin at `https://test.caplogdeliveries.com`:** open Fashion & Clothing, check the preview, save unchanged; add a test attribute and confirm the impact count; revert it.
  - **Merchant app** (a test merchant in Fashion): create a T-shirt with Size S/M and Colour Navy/Black, stock S/Navy = 1 and the rest 0 or 5. Then:
    - the passenger app shows Black/S crossed out;
    - add S/Navy × 1 and place a ₦100-level test order — **stock is still 1** at this point;
    - pay it — stock becomes 0, the merchant gets the sold-out alert, and the item leaves the public menu;
    - cancel the paid order — stock returns to 1;
    - abandon a second order without paying and confirm stock never moves;
    - the merchant order screen shows "S · Navy".
  - **WhatsApp** from a test number: the same options in the same order, a quote total equal to the app's, a working payment link, and the same link on a repeated **Place order** tap.
  - `tail -n 50 storage/logs/laravel.log` and `pm2 logs whatsapp-bot` show no new errors.
- [ ] **Step 5: Apps.** Raise the passenger and merchant build numbers and set `min_required_build` (D4). Run the device smoke tests in the parity checklist, plus the merchant stock grid, item-level stock, **Needs attention**, archive and restore, bulk paste with `2,500`, and the no-address checkout block.
- [ ] **Step 6: Rollback reference.**

```bash
tar -xzf /root/caplog-backups/backend_copy-code-${caplog_stamp}.tgz -C /var/www/backend_copy
tar -xzf /root/caplog-backups/whatsapp_bot-${caplog_stamp}.tgz -C /var/www/whatsapp_bot && pm2 restart whatsapp-bot
gunzip -c /root/caplog-backups/caplog_production-${caplog_stamp}.sql.gz | mysql caplog_production
```

The schema changes are additive, so the old code runs against the new tables. Because stock moves only at payment, a code-only rollback simply stops stock from changing: counts go stale but never drift into nonsense, and no cleanup is needed. Restore the database only if a migration itself caused the problem, and never restore into `caplog`.

- [ ] **Step 7: Report.** The local `git diff --stat`; the deployed `backend_copy` and bot files; test counts before and after for the backend, bot and each app; the decisions applied (D1–D15); the verified parity checklist; and any skipped work with its reason, including a WhatsApp template approval or a deferred admin option picker (Task 11) if either applies.
