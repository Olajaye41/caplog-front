# Multi-category merchants: implementation plan

Date: 2026-10-05  
Status: reviewed and corrected (2026-10-05)  
Backend target: `/var/www/backend_copy` (test-production tree). `/var/www/backend` is live production and is not touched by this plan.

> **Line numbers** in references to `MerchantPortalController` and `AdminMerchantController` are
> approximate. Re-check against the actual file during each phase — they shift with every edit.

---

## Goal

A merchant can belong to several business categories (for example a supermarket that is both
Grocery and Pharmacy). Each menu item is tied to one of the merchant's categories, and that
category's item rules (image, prep time, attributes, option templates, variant stock, prescription)
apply to the item.

---

## Decisions (recommended defaults, accepted)

| # | Decision | Chosen |
|---|---|---|
| A | Where the category lives | **Item-level.** Schema rules are checked per item against its own category, not merged across the merchant. |
| B | Max categories per merchant | **3** |
| C | Re-approval | Adding a category flagged `requires_approval` sets an **approved** merchant back to `pending`. Suspended merchants stay suspended. Other changes take effect immediately. |
| D | Items without a category | Fall back to the merchant's **primary** category (decision D). |
| E | Removing a category that items use | **Block.** The merchant must re-assign those items first. |
| F | In-flight orders during re-approval | Block the category change while the merchant has active orders (`pending_payment`, `paid`, `preparing`, `ready_for_pickup`). Surface a clear error to the merchant. |
| G | Inactive primary | A merchant is **visible** if at least one of its categories is active. If every category is inactive, the merchant is hidden from all listings and `show` returns 404. |

---

## Definitions

- **Primary category**: `merchants.business_category_id`. This is the **single source of truth**
  for the primary. The pivot table records *membership* only; it has no `is_primary` column.
  Keeping one source removes the two-column disagreement that a dual-storage design creates.
- **Restricted category**: a `merchant_categories` row with `requires_approval = true`. Pharmacy
  is the first. This is an explicit column, not derived from `item_schema`.

---

## Constraints from the current codebase

- `merchants.business_category_id` is a NOT NULL FK with `cascadeOnDelete`. Deleting a category at
  the DB level deletes merchants. The migration (Phase 1.4) changes this to `restrictOnDelete`.
  Laravel cannot alter an FK in place; the migration must `dropForeign` by its constraint name and
  re-add it. This must also be tested on SQLite (staging uses in-memory SQLite).
- Old app builds send and read a single `business_category_id`. Those fields keep working.
- `ItemSchemaCompliance::check`, the merchant portal validators, and `/merchant/item-schema` all
  read `merchant->category` today. All four validator sites change in Phase 5.
- `EnsureMerchantApproved` blocks order actions for any non-`approved` merchant.
  Re-approval (decision C) therefore takes a merchant offline until an admin acts.
  Decision F blocks the category change if orders are in flight, so this window is bounded.
- `RefreshCategoryComplianceCommand` (`menu:refresh-compliance --category=<id>`) selects items
  via `merchant.business_category_id`. After Phase 5 it must use `effectiveCategory()` instead,
  or a schema change will refresh the wrong item set.
- The WhatsApp bot `caplogApi.js` passes `&category=<name>` to `GET /merchants`, but
  `MerchantController::index` validates and reads only `category_id`. The filter silently does
  nothing today. Phase 9 sends `category_id`.

---

## Phases

Each step lists its verification. Backend steps run on the staging copy
(`/root/staging/backend_copy`, in-memory SQLite) before any deploy.

---

### Phase 0: Baseline

0.1 Sync the staging copy from `backend_copy` and run the full PHPUnit suite.

- Verify: suite is green. Record the test count as the baseline.

---

### Phase 1: Schema

#### 1.1 Migration `create_merchant_category_merchant_table`

Pivot table records category membership; primary is stored only on `merchants`.

```
merchant_category_merchant
  id                    bigint unsigned, auto-increment, PK
  merchant_id           FK → merchants.id, cascade on delete
  merchant_category_id  FK → merchant_categories.id, restrict on delete
  timestamps
  UNIQUE (merchant_id, merchant_category_id)
```

Backfill: for every row in `merchants`, insert one pivot row
`(merchant_id, business_category_id)`. No `is_primary` column.

#### 1.2 Migration `add_requires_approval_to_merchant_categories`

- Column `requires_approval` (bool, default false).
- Set to `true` for the `pharmacy` slug after adding the column.

#### 1.3 Migration `add_merchant_category_id_to_menu_items`

- Nullable `merchant_category_id` FK → `merchant_categories.id`, restrict on delete.
- Existing rows stay null (primary fallback, decision D).

#### 1.4 Migration `restrict_merchants_business_category_delete`

Change the `merchants.business_category_id` FK from `cascadeOnDelete` to `restrictOnDelete`.

Laravel cannot alter the existing FK in place. The migration must:
1. `$table->dropForeign('merchants_business_category_id_foreign');` (check the actual name with
   `SHOW CREATE TABLE merchants` on the staging DB).
2. Re-add: `$table->foreign('business_category_id')->references('id')->on('merchant_categories')->restrictOnDelete();`

SQLite does not enforce FK constraints at all, so the `down()` path only needs to be valid SQL;
test `up()` behavior in MySQL on the production DB dump before deploying.

#### 1.5 Models

- `Merchant::categories()` — `belongsToMany(MerchantCategory::class, 'merchant_category_merchant')`.
  No pivot extras.
- `Merchant::primaryCategory()` — shorthand for `category()` / `businessCategory()` (existing
  relation, unchanged).
- `MerchantCategory::merchants()` — through the pivot.
- `MenuItem::merchantCategory()` — `belongsTo(MerchantCategory::class, 'merchant_category_id')`.
- `MenuItem::effectiveCategory()` — returns `merchantCategory` if set, otherwise
  `merchant->primaryCategory`.

**Verify:**
- `up()` and `down()` run cleanly on staging.
- After backfill, every merchant has exactly one pivot row whose `merchant_category_id` equals
  `business_category_id`.
- A PHPUnit test verifies the backfill count and that no merchant is left without a pivot row.

---

### Phase 2: Listing hygiene

> This phase changes what customers see (hidden merchants) and is **not** additive. Count affected
> merchants on the production DB before deploying and confirm the impact is acceptable.

#### 2.1 Inactive-category visibility rules

- A merchant is **visible** (listing and direct `show`) if at least one of its pivot-listed
  categories is `is_active = true`.
- If every pivot category is inactive, the merchant is excluded from `index` and `trendingItems`,
  and `show` returns 404.
- `trendingItems` filters the item set to the same merchant pool.
- Old `category_id` filter is unchanged for now (Phase 3 migrates it).

Implementation in `MerchantController`:
- Replace the single `where('approval_status', 'approved')` in `index`/`trendingItems`/`show` with
  an additional `whereHas('categories', fn($q) => $q->where('is_active', true))`.

**Verify:**
- A test seeds a merchant whose only category is inactive and asserts it is absent from
  `GET /merchants` and `GET /merchants/{id}` returns 404.
- `AdminCategoryEditorTest` still passes.

---

### Phase 3: Discovery

#### 3.1 Multi-category filter

`index` and `trendingItems` filter by `category_id` through the pivot:

```php
$query->whereHas('categories', fn($q) => $q->where('merchant_category_merchant.merchant_category_id', $data['category_id']));
```

A merchant in two matching categories still appears once (no duplicates from join).

#### 3.2 Response shape

Add `categories: [{id, slug, name, is_primary_equivalent}]` to each merchant in all responses.
`is_primary_equivalent` is `true` when `category.id == merchant.business_category_id`.
The existing `category` and `category_name` keys remain and reflect the primary — old builds
continue to work without change.

**Verify:**
- A Grocery+Pharmacy merchant appears once under each `category_id` filter.
- A response to an old-style client (no `category_id`, or scalar `business_category_id` write)
  is unchanged.

---

### Phase 4: Merchant writes

#### 4.1 New payload

`onboardingProfile` and the business-info update accept `business_category_ids[]`:
- Required, 1–3 items, all `is_active`, all distinct.
- First item becomes the primary (`merchants.business_category_id`).
- Old scalar `business_category_id` still works; treated as a one-item list.

**Removing a category (decision E):**  
Before syncing the pivot, check that no `menu_items` row has a `merchant_category_id` equal to
any category being removed. If any exist, return 422:
`"Cannot remove category X: N items still belong to it. Re-assign them first."`

**Primary removal rule:**  
The primary (`business_category_id`) is the first element of `business_category_ids[]`. If the
caller omits the current primary from the array, the first element of the new array becomes the
primary. The caller controls this explicitly; the backend never silently picks a new primary.

**In-flight orders guard (decision F):**  
Before applying any category change, check whether the merchant has orders in status
`pending_payment`, `paid`, `preparing`, or `ready_for_pickup`. If so, return 422:
`"Cannot change categories while you have active orders. Please wait until they complete."`

All of the above run inside a single DB transaction.

#### 4.2 Re-approval (decision C, corrected)

After the pivot sync, if:
- the new set adds a category with `requires_approval = true` that was not already in the
  merchant's pivot, **and**
- the merchant's current `approval_status` is `'approved'`

then set `approval_status = 'pending'`.

Suspended merchants (`approval_status = 'suspended'`) are **not** touched by this logic. Adding a
restricted category while suspended keeps the status as `suspended`.

#### 4.3 Recompliance

After a category change:
- Run `ItemSchemaCompliance::refresh` on every item whose `effectiveCategory()` changed.
- Items with `merchant_category_id = null` use the primary, so they are included when the primary
  changes.
- Items with an explicit `merchant_category_id` that is still in the pivot are unaffected unless
  the schema of that specific category changed.

**Verify:**
- Legacy payload (scalar `business_category_id`) accepted without error.
- `business_category_ids[]` syncs the pivot correctly.
- Inactive, duplicate, or more-than-3 IDs → 422.
- Category in use by items cannot be removed → 422.
- In-flight orders block the change → 422.
- Adding Pharmacy to an `approved` merchant → `pending`, merchant drops from listings.
- Adding Pharmacy to a `suspended` merchant → stays `suspended`.
- Non-restricted change keeps `approved`.

---

### Phase 5: Item category and compliance

#### 5.1 Menu item writes

Create and update accept optional `merchant_category_id`:
- Must be present in the merchant's current pivot set, otherwise 422.
- Null is accepted and means primary (decision D).

#### 5.2 Schema resolution in compliance checks

`ItemSchemaCompliance::check` and all portal validator call-sites resolve the schema via
`$item->effectiveCategory()`. The four call-sites in `MerchantPortalController` (around lines 850,
933, 1040, 1286 — re-check during the work) all read `$merchant->category` or `$merchant->businessCategory`
today. Change each to `$item->effectiveCategory()`.

#### 5.3 `RefreshCategoryComplianceCommand` (fix existing bug)

The Artisan command `menu:refresh-compliance --category=<id>` currently selects items via
`merchant.business_category_id`, so it refreshes the wrong items once a merchant has multiple
categories. Change the filter to:

```php
$query->where(function ($q) use ($cat) {
    $q->where('merchant_category_id', $cat->id)
      ->orWhere(function ($q2) use ($cat) {
          $q2->whereNull('merchant_category_id')
             ->whereHas('merchant', fn($m) => $m->where('business_category_id', $cat->id));
      });
});
```

`AdminMerchantController::updateCategory` calls this command after a schema edit. It will now
refresh exactly the items governed by that category.

#### 5.4 `/merchant/item-schema` response

Keep existing top-level fields for the primary (backward compatibility), plus:

```json
"categories": [
  { "id": 1, "slug": "grocery", "name": "Grocery Store", "item_schema": { … } },
  { "id": 2, "slug": "pharmacy", "name": "Pharmacy",     "item_schema": { … } }
]
```

#### 5.5 Scoped recompliance on schema change

When a category's `item_schema` changes, `updateCategory` (and the command above) must refresh
only items whose `effectiveCategory().id == $category->id`.

**Verify:**
- A pharmacy item in a merchant that also has Grocery requires NAFDAC; a grocery item does not.
- A null-category item uses the primary schema.
- A `merchant_category_id` not in the merchant's categories is rejected with 422.
- A schema change refreshes only the items under that category.
- Add cases to `MenuItemLifecycleTest`.

---

### Phase 6: Admin

#### 6.1 Category list and impact counts

Counts and impact queries in `AdminMerchantController` (around lines 74, 77, 114, 167) select
merchants via `business_category_id` today. Replace with pivot-based counts:

```php
MerchantCategory::withCount(['merchants' => fn($q) => $q->whereHas('categories', fn($q2) => $q2->where('merchant_category_merchant.merchant_category_id', $cat->id))])
```

#### 6.2 Destroy guard

The guard (around line 212) checks `$category->merchants()->exists()`, which already uses the pivot
after Phase 1.5. Confirm it does — if the existing relation still uses `business_category_id`,
add a second check on the pivot.

#### 6.3 `requires_approval` editor

Add `requires_approval` (checkbox) to the category create and edit forms in
`AdminMerchantController::createCategory` and `updateCategory`. Validate as `boolean`.

#### 6.4 Merchant detail page

Show all of a merchant's categories (pivot) and mark which one is primary
(`id == business_category_id`).

**Verify:**
- `AdminCategoryEditorTest` still passes.
- A new test: a merchant in two categories appears in the impact count for both.
- A new test: `requires_approval` round-trips through create and edit.

---

### Phase 7: Merchant app

#### 7.1 Category selection (onboarding and business info)

Multi-select in `merchant_onboarding_profile_screen.dart` and `merchant_business_info_screen.dart`:
- Limit 3. First selected becomes the primary (shown clearly in UI).
- If a selected category is `requires_approval`, show a banner:
  *"Adding [Pharmacy] will pause your account for admin review."*
- For a **previously approved** merchant pushed back to `pending` (decision C):
  show a dedicated status message on the dashboard/onboarding-status screen:
  *"Your account is under review because you added a restricted category. You cannot accept new
  orders until approved. Existing orders are unaffected."*
  Do not show the first-time onboarding flow; the merchant already completed it.

#### 7.2 Item category picker

In `menu_item_form_screen.dart`:
- Dropdown limited to the merchant's categories (from `/merchant/item-schema` `categories` array).
- Defaults to primary. Null is sent when the item is in the primary category.

In `bulk_add_menu_items_screen.dart`:
- Each row gets a `merchant_category_id` field alongside the existing free-text `category` (menu
  section). They are distinct fields: `category` is the menu section heading; `merchant_category_id`
  is the business-type category used for schema validation.
- The batch preset applies a default `merchant_category_id` as well as the existing default
  `category`.

#### 7.3 `item_schema_provider.dart`

Fetch and cache the `categories` array from `/merchant/item-schema`. Expose per-category schema
lookup. Clear cache on token change.

**Verify:**
- `flutter analyze` is clean.
- Manual run at 375px and 1024px on onboarding, business-info, item-edit, and bulk-add paths.
- Previously-approved merchant in `pending` state sees the correct message, not the onboarding flow.

---

### Phase 8: Passenger app

#### 8.1 `categories_screen.dart`

Build the sidebar exclusively from the backend `categories` array in the listing response.
Remove the local de-duplication from merchant name strings — that was a workaround for the old
single-value shape.

#### 8.2 `marketplace_hub_screen.dart`

Filter by `category_id` (integer), not by name string. A multi-category merchant appears under
each of its categories.

**Verify:**
- A Grocery+Pharmacy merchant appears in both category sidebars.
- `flutter analyze` is clean.

---

### Phase 9: WhatsApp bot (parity)

#### 9.1 `caplogApi.js` category filter (fix existing bug)

The current `&category=<name>` parameter is ignored by the backend (`index` only reads
`category_id`). Fix:

```js
if (category) {
  url += `&category_id=${encodeURIComponent(category.id)}`;
}
```

Pass a category object `{id, name}` through the call chain instead of a name string.

Remove the hardcoded fallback on the bot's merchant mapping:

```js
// Before (wrong):
category: m.category?.name || (m.business_category_id === 2 ? 'Pharmacy' : 'Store'),
// After:
category: m.categories?.find(c => c.is_primary_equivalent)?.name || m.category?.name || 'Store',
```

#### 9.2 `browse.js`

Replace name-substring matching with ID matching. Use the `categories` array from the listing
response.

**Verify:**
- `node --test` on browse and category tests. Call `stateManager.close()` in `test.after` per the
  test memory to avoid the Redis harness quirk.
- A test proves the `category_id` parameter reaches the API call.

---

### Phase 10: Rollout

10.1 Take a DB backup and a code tarball of `backend_copy` before Phase 1 migrations run.

10.2 Deploy order: migrations first, then backend, then apps. Notes by phase:
- **Phase 1** (new tables, new columns, backfill): additive; old builds continue working.
- **Phase 2** (hide merchants with inactive categories): a **behaviour change**. Count how many
  merchants would be hidden on the production data before deploying. Confirm with the user.
- **Phase 3** (new `categories` key in responses): additive; old builds ignore it.
- **Phase 4+** (new write payload): additive (old scalar still accepted).

10.3 Each deploy to `backend_copy` and each pm2 restart of the bot requires explicit approval.
Hand the user the exact command; do not run it directly.

---

## Test plan summary

| Area | New tests |
|---|---|
| Schema | Backfill: one pivot row per merchant matching `business_category_id` |
| Schema | FK restrict: deleting a category with merchants fails |
| Listing | Merchant with one inactive category → hidden from `index`, 404 on `show` |
| Listing | Merchant with one active and one inactive category → still visible |
| Listing | Merchant in two categories → appears once per filter, not duplicated |
| Merchant writes | Legacy scalar payload accepted |
| Merchant writes | `business_category_ids[]` syncs pivot correctly |
| Merchant writes | >3, duplicate, or inactive IDs → 422 |
| Merchant writes | Adding Pharmacy to `approved` merchant → `pending` |
| Merchant writes | Adding Pharmacy to `suspended` merchant → still `suspended` |
| Merchant writes | Removing category while items use it → 422 |
| Merchant writes | In-flight orders block category change → 422 |
| Items | `merchant_category_id` not in merchant's pivot → 422 |
| Items | Per-item schema: pharmacy item needs NAFDAC, grocery item does not |
| Items | Null-category item uses primary schema |
| Items | Schema change on one category refreshes only that category's items |
| Admin | Impact counts span the pivot |
| Admin | `requires_approval` flag round-trips through create/edit |
| Bot | `caplogApi.js` sends `category_id`, not `category=<name>` |
| Compliance command | Selects items by `effectiveCategory`, not `business_category_id` |

---

## Out of scope

- Removing `merchants.business_category_id` (deprecate after old builds are retired).
- Grouping the public menu by business category. The existing free-text `category` menu section
  stays unchanged.
- Changing the commission model. It stays per merchant.
- Enforcing the `category` free-text field (menu section). It stays free text.

---

## Open risks

1. **Re-approval queue.** A merchant that adds Pharmacy goes offline until admin approves.
   Confirm the admin team can handle that queue promptly, especially during peak hours.
2. **Menu section vs. business category in the UI.** Two fields named "category" exist in the
   item form. Labels must be distinct everywhere:
   - *Menu section* (free text, for menu grouping)
   - *Business category* (dropdown from merchant's categories, for schema rules)
3. **Admin Blade views not yet reviewed.** Some views probably read `business_category_id` or
   `category.name` directly from the model. Audit them in Phase 6 before deploying.
4. **FK constraint name.** The exact name of `merchants_business_category_id_foreign` must be
   confirmed on the production DB before writing the Phase 1.4 migration.
5. **SQLite FK behaviour.** SQLite ignores FK constraints in the test suite. The restrict
   behaviour in Phase 1.4 must be integration-tested against a MySQL clone of the production
   schema before deploying.
