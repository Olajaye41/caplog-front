# Consolidated Finding Remediation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use `executing-plans` to implement this plan task-by-task.

**Goal:** Fix audit findings 1–2 and 5–17 in both Laravel deployments and the three Flutter apps while deliberately leaving findings 3 and 4 unchanged.

**Architecture:** Make fresh production rollback artifacts, reproduce each defect in an isolated Laravel staging tree, and deploy only green, reviewed changes to `/var/www/backend` and `/var/www/backend_copy`. Keep the existing Flutter design system and make only contract, state, and reliability changes required by the audit. Merchant payloads expose merchandise value as `order_amount`/`subtotal`; they omit `total` and `delivery_fee`.

**Tech Stack:** Laravel 12, PHP 8.3, MySQL, Nginx, Composer, Flutter/Dart.

## Constraints and acceptance criteria

- Finding 3 (city-manager authorization) and finding 4 (company-bike approval bypass) are excluded; do not edit their controller logic.
- Back up both code trees, the production database, and currently public driver documents before live mutation; integrity-check every archive.
- Add failing regression tests before production behavior changes, then run focused and full suites green.
- Preserve `.env` files, secrets, package-provider differences, and all unrelated user changes.
- Keep SSH password and root access enabled as previously requested.
- Production keeps `--no-dev`; `/var/www/backend_copy` is the isolated verification host with runnable dev tests.

### Task 1: Capture baseline and rollback artifacts

**Files/targets:** `/var/www/backend`, `/var/www/backend_copy`, production MySQL database, `storage/app/public/driver_documents`.

- [ ] Record git/file hashes, migration state, service health, routes, and HTTP health.
- [ ] Create timestamped code, database, and document archives under `/var/backups/caplog` and verify them.
- [ ] Clone the backend into a non-live staging directory and install development dependencies there.

**Verify:** archives pass `gzip -t`/`tar -tzf`; database dump is non-empty; live health is unchanged.

### Task 2: Add regression tests and prove RED

**Files:** staged `tests/Feature/*` plus model/unit tests where appropriate.

- [ ] Cover config-cached Google/social values and authenticated driver-document access.
- [ ] Cover saved-bank channel alignment, percentage promo arithmetic/limits/redemptions, and zero-item rejection.
- [ ] Cover concurrent/idempotent merchant confirmation and Paystack verification ownership/amount/currency/purpose/channel/reference reuse.
- [ ] Cover approved-document onboarding, per-user global-notification reads, coordinate ranges, merchant payload semantics, and neutral callback wording.

**Verify:** each focused test fails for the expected current behavior, not bootstrap/configuration errors.

### Task 3: Fix configuration and sensitive driver documents

**Files:** `config/services.php`, `AuthController.php`, admin delivery/trip/order Blade templates, `routes/web.php`, `DriverOnboardingController.php`, admin onboarding controller/views.

- [ ] Move Google Maps and Google/Apple client IDs behind `config()` and remove runtime `env()` access.
- [ ] Store new driver documents on a private disk and serve them only through an authenticated, authorized admin endpoint.
- [ ] Add `pending_documents` to the existing onboarding review list without changing city-manager authorization.

**Verify:** cached config resolves required values; anonymous document requests are denied; authorized admin access works.

### Task 4: Fix payments, promotions, and order integrity

**Files:** `RidePaymentService.php`, `RidePaymentController.php`, `PaymentMethodController.php`, `CustomerOrderController.php`, `MerchantPortalController.php`, related models/migrations.

- [ ] Align saved-bank charges with the accepted `paystack_open` channel.
- [ ] Treat `percent` promos consistently and enforce/redemption-record limits atomically.
- [ ] Reject orders whose submitted items resolve to zero valid items.
- [ ] Lock merchant confirmations and make ride/commission creation idempotent.
- [ ] Verify Paystack card-verification metadata, ownership, amount, currency, channel, reusable authorization, and single-use reference.

**Verify:** focused payment, promo, and merchant-order tests pass, including repeated/concurrent requests.

### Task 5: Fix onboarding, notification, coordinates, payload, and callback semantics

**Files:** onboarding and notification controllers/migrations, coordinate validators, `MerchantOrder.php`, callback route/controller.

- [ ] Require every required driver document to be approved before onboarding advances.
- [ ] Track reads of global notifications per user and role without mutating another user's state.
- [ ] Apply latitude/longitude bounds to all audited request entry points.
- [ ] Emit `order_amount` and `subtotal` for merchants; omit `total` and `delivery_fee` from merchant payloads.
- [ ] Replace unverified callback success claims with explicit pending-verification wording.

**Verify:** focused tests prove each invariant and migrations are reversible.

### Task 6: Update Flutter consumers surgically

**Files:** shared merchant-order model; merchant order queue/detail/history/popup; driver document onboarding; merchant notifications and related tests.

- [ ] Parse and display `order_amount`/`subtotal` for merchant merchandise value without using `total`.
- [ ] Prevent duplicate confirmation taps while a request is pending.
- [ ] Require approved document statuses in the driver flow and render existing pending/rejected states using current design tokens.
- [ ] Replace static merchant notifications with the existing authenticated notification API and read actions.

**Verify:** focused tests, all package/app tests, formatting, and analyzers pass; no new design token or unrelated visual refactor is introduced.

### Task 7: Stage, deploy, migrate, and quarantine diagnostics

**Files/targets:** both backend trees, their Composer/vendor state, new migrations, public driver-document directory, ad-hoc root scripts.

- [ ] Run syntax, route, focused, and full tests in isolated staging.
- [ ] Deploy exact reviewed files to both backends, preserve environment/provider differences, run migrations once per database, rebuild caches, and restart workers/PHP as needed.
- [ ] Move existing public driver documents to the private location and archive ad-hoc diagnostic scripts outside application trees without deleting evidence.
- [ ] Keep production dependencies `--no-dev`; retain a runnable full test suite on `backend_copy`.

**Verify:** migration status clean; queues/services active; configs cached; anonymous media access blocked; both public hosts healthy.

### Task 8: Full audit closure review

- [ ] Run backend full suites, Composer audit/validate, Flutter tests/analyzers, syntax/routes/migrations, and targeted HTTP checks from fresh state.
- [ ] Compare files governing findings 3 and 4 to baseline to prove they were not modified.
- [ ] Re-read all 17 findings and record pass evidence for 1–2 and 5–17, explicit exclusions for 3–4, backup paths/checksums, and any remaining external constraint.

**Verify:** every completion claim cites fresh command output; no finding is marked fixed solely from code inspection.
