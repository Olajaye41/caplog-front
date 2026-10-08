# Competitive Gap Remediation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the money, workflow, dispatch-logic, and UI/UX gaps found when Caplog was compared against Bolt, Uber, Uber Eats, Glovo, and Chowdeck on 2026-09-16, so that riders are paid correctly, paid orders never get stuck, and the three apps behave the way users of those products expect.

**Architecture:** Backend changes are made in a staging copy of `/var/www/backend_copy`, test-first against the in-memory SQLite suite, then deployed with a code and database backup. `backend_copy` serves the live `caplog_production` database and is **not** a git repository, so the backup tarball is the only rollback. Flutter changes are made surgically in this worktree, which contains user-owned uncommitted changes that must be preserved. Tasks are ordered by harm: Phase 1 stops money loss and stuck orders, Phase 2 corrects dispatch and pricing logic, Phase 3 fixes app UX, and Phase 4 is optional refactoring.

**Tech Stack:** Laravel 12 / PHP 8.2+ / MySQL / database queue / Paystack / FCM; Flutter / Dart / `package:http` / `url_launcher` / `audioplayers`.

## Decisions to Confirm Before Starting

Each decision below has a default that the plan uses. Change the plan before executing if a default is wrong.

| # | Decision | Default used in this plan |
|---|---|---|
| D1 | Reverse the double payout already made on cash ride #19 (₦1,360 credited on a ₦1,600 cash fare)? | Only with explicit approval at Task 2, and only after checking whether the rider has already withdrawn it |
| D2 | What happens when the automatic card charge fails after delivery? | The ride stays `awaiting_confirmation` with `payment_status=failed`, the customer is prompted to pay as today, the rider is released for new offers, and admins are alerted after 24 hours |
| D3 | Minimum withdrawal amount | ₦5,000, which is what the driver app already tells riders |
| D4 | How long a merchant has to accept a paid order before it is auto-declined and refunded | 10 minutes, or 30 minutes for orders that need a prescription |
| D5 | Where refunds go | The customer's Caplog wallet, as `OrderRefundService` already does |
| D6 | Offer window length | Stays 45 seconds; the batch-offer dispatch spec (`docs/superpowers/specs/2026-09-16-batch-offer-dispatch-design.md`) owns any change |

## Out of Scope

- **Public tracking endpoint** and **no radius cap in rider matching.** Both are accepted design decisions.
- **Enforcing the 4-digit delivery code on the backend.** The code is deliberately shown on both the driver and customer screens, so the rider can always see it. Enforcing it would need a different design, where the recipient reads out a code the rider cannot see. That needs a product decision first.
- The batch-offer dispatch redesign, which has its own spec.

## Global Constraints

- Back up `/var/www/backend_copy` code and the `caplog_production` database before any remote change (Task 0).
- Never edit `/var/www/backend_copy` in place during development. Work in the staging copy and deploy in Task 17.
- Do not copy `.env` between directories, and do not touch `/var/www/backend` or `/var/www/whatsapp_bot` unless a task names them.
- Write a failing test before each backend behaviour change, run it green, then run the full suite: `php artisan test --no-ansi`.
- Wallet changes must stay idempotent. `wallet_transactions` has a unique key on `(wallet_id, ride_id, type)`, so each ride can have at most one `credit` and one `debit` per wallet.
- Never make a Paystack network call while holding a database row lock.
- User-facing text must never include raw exceptions, stack traces, or server responses.
- Keep existing `AppTheme` tokens and `ui_primitives.dart` components. Add no new colours.
- For local Flutter commands, use `DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer'`.
- Do not commit. At the end, report the exact local diff and the list of deployed remote files, and leave commits to the user.

## Task Map

| Phase | Task | Area | Depends on |
|---|---|---|---|
| 0 | 0. Backups and staging copy | Server | — |
| 1 | 1. Cash trips: take commission instead of paying out | Backend | 0 |
| 1 | 2. Reconcile ride #19 (gated on D1) | Data | 1, deployed |
| 1 | 3. Register the prescription-review and order-payment routes | Backend | 0 |
| 1 | 4. Charge saved cards automatically at delivery and release the rider | Backend | 0 |
| 1 | 5. Auto-decline and refund paid orders the merchant ignores | Backend | 0 |
| 1 | 6. Keep ringing on the merchant app while orders are pending | Merchant app | — |
| 2 | 7. Offers query must not drop offers under load | Backend | 0 |
| 2 | 8. Offer card: timer, pickup distance, recipient privacy, ready flag | Backend + driver app | 7 |
| 2 | 9. Real trip duration and pickup ETA | Backend + passenger app | 0 |
| 2 | 10. Earnings breakdown | Backend + driver app | 1 |
| 2 | 11. Withdrawal minimum and bank placeholder | Backend + driver app | 0 |
| 2 | 12. Charge cancellation fees to the saved card | Backend | 0 |
| 2 | 13. Recent-window ratings and riders rating customers | Backend + driver app | 8 |
| 3 | 14. Paystack checkout inside the app, with verification on return | Backend + passenger app | 3 |
| 3 | 15. Friendly error messages across all apps | Core + all apps | — |
| 4 | 16. (Optional) Split the largest screens | All apps | 15 |
| — | 17. Deploy and final verification | Server + apps | all chosen tasks |

---

### Task 0: Create backups and a staging copy

**Files:** none in the repo.

- [ ] **Step 1: Back up code and database**

```bash
caplog_stamp=$(date +%Y%m%d-%H%M%S)
mkdir -p /root/caplog-backups
tar --exclude='./node_modules' --exclude='./vendor' --exclude='./storage/logs' \
  -czf "/root/caplog-backups/backend_copy-code-${caplog_stamp}.tgz" -C /var/www/backend_copy .
mysqldump --single-transaction --routines caplog_production | gzip > "/root/caplog-backups/caplog_production-${caplog_stamp}.sql.gz"
ls -lh /root/caplog-backups | tail -2
```

Expected: both files exist and are non-empty. Record `caplog_stamp` for Task 17.

- [ ] **Step 2: Create the staging copy and confirm the suite runs**

```bash
cp -a /var/www/backend_copy "/tmp/caplog-gap-stage-${caplog_stamp}"
cd "/tmp/caplog-gap-stage-${caplog_stamp}"
php artisan test --no-ansi 2>&1 | tail -5
```

Expected: the suite runs against in-memory SQLite (`phpunit.xml`). Record the baseline pass/fail counts; later tasks must not add failures.

---

## Phase 1 — Stop money loss and stuck orders

### Task 1: Cash trips take commission instead of paying out

**Problem:** `RidePaymentService::recordCashPayment()` calls `markSuccess()` → `creditDriverIfNeeded()`, which credits `fare × 0.85` to the rider's wallet even though the rider already holds the cash.

**Files (stage):**
- Create: `config/caplog.php`
- Modify: `app/Services/RidePaymentService.php` (`creditDriverIfNeeded`)
- Modify: `app/Http/Controllers/DriverRideController.php` (`offers`, `earnings`: replace the literal `0.85`)
- Create: `tests/Feature/CashCommissionSettlementTest.php`

**Settlement rule:** the rider is owed `fare × payout_rate`. On a cash trip they already collected `total`, which is `fare` minus any promo discount. The platform funds the promo, so the wallet change is `fare × payout_rate − total`. If that is negative, record a `debit` for the absolute value (commission owed). If it is positive, record a `credit` (promo top-up).

- [ ] **Step 1: Write the failing tests**

Cover these cases:
1. Cash, fare 1600, no promo → one `debit` of 240.00; balance goes from 0 to −240; no `credit` row.
2. Cash, fare 1600, promo 500 (total 1100) → one `credit` of 260.00.
3. Card, fare 1600 → one `credit` of 1360.00 (unchanged behaviour).
4. Calling `recordCashPayment()` twice → still exactly one wallet row for the ride.
5. `config(['caplog.driver_payout_rate' => 0.8])` → a card ride credits 1280.00.

Build rides the way `BatchOfferDispatchTest` builds users and drivers. Mock `FcmService` with Mockery.

- [ ] **Step 2: Run and verify RED**

```bash
php artisan test tests/Feature/CashCommissionSettlementTest.php --no-ansi
```

Expected: cases 1, 2 and 5 fail (a credit of 1360 is created and the rate is ignored).

- [ ] **Step 3: Add the config**

```php
<?php
// config/caplog.php
return [
    // Share of the fare paid to the rider; the remainder is platform commission.
    'driver_payout_rate' => (float) env('CAPLOG_DRIVER_PAYOUT_RATE', 0.85),
];
```

- [ ] **Step 4: Settle cash trips in `creditDriverIfNeeded`**

After the wallet is loaded and locked, and before the existing credit logic:

```php
$rate = (float) config('caplog.driver_payout_rate');

if ($ride->payment_channel === 'cash') {
    $delta = round(((float) $ride->fare * $rate) - (float) ($ride->total ?? $ride->fare), 2);
    if ($delta == 0.0) {
        return;
    }
    $type = $delta < 0 ? 'debit' : 'credit';
    $alreadySettled = $wallet->transactions()
        ->where('ride_id', $ride->id)
        ->where('type', $type)
        ->exists();
    if ($alreadySettled) {
        return;
    }
    $wallet->balance += $delta;
    $wallet->save();
    $wallet->transactions()->create([
        'type' => $type,
        'amount' => abs($delta),
        'ride_id' => $ride->id,
        'status' => 'completed',
        'reference' => "ride-{$ride->id}-cash-settlement",
        'description' => $delta < 0
            ? "Ride #{$ride->id} commission (cash collected)"
            : "Ride #{$ride->id} promo top-up (cash collected)",
    ]);
    $this->fcm->sendToUser($driver, [
        'title' => 'Cash trip settled',
        'body' => $delta < 0
            ? 'NGN ' . number_format(abs($delta), 2) . ' commission was deducted from your wallet.'
            : 'NGN ' . number_format($delta, 2) . ' promo top-up was added to your wallet.',
        'data' => ['type' => 'ride_cash_settled', 'ride_id' => (string) $ride->id],
    ]);
    return;
}
```

Then replace `$payout = ($ride->fare ?? 0) * 0.85;` with `$payout = round((float) ($ride->fare ?? 0) * $rate, 2);`.

- [ ] **Step 5: Replace the other hard-coded rates**

In `DriverRideController::offers()` and `earnings()`, replace `0.85` with `(float) config('caplog.driver_payout_rate')`. The `earnings()` SQL expression must bind the rate, not concatenate it: `DB::raw('COALESCE(fare, 0) * ?')` is not valid in `sum()`, so use `->get(['fare'])->sum(fn ($r) => (float) $r->fare * $rate)` or `selectRaw('SUM(COALESCE(fare,0) * ?) as total', [$rate])`.

Leave `RideCancellationService::DRIVER_COMPENSATION_RATE` alone; it is a separate policy.

- [ ] **Step 6: Run GREEN, then the full suite**

```bash
php artisan test tests/Feature/CashCommissionSettlementTest.php --no-ansi
php artisan test --no-ansi
grep -rn "0\.85" app/ | grep -v DRIVER_COMPENSATION_RATE
```

Expected: the new tests pass, there are no new failures, and grep finds no remaining payout literals.

- [ ] **Step 7: Show riders that cash trips are settled differently**

In `apps/driver_app/lib/screens/wallet_screen.dart`, make sure `debit` rows whose description contains "commission" render with the existing debit styling. Check whether a code change is needed before making one. No other app change is required, because the push notification explains the deduction.

---

### Task 2: Reconcile ride #19 (only with approval — D1)

**Files:** none; this is a one-off data correction.

- [ ] **Step 1: Inspect the rider's wallet (read-only)**

```bash
cd /var/www/backend_copy
php artisan tinker --execute='$r=App\Models\Ride::find(19); $w=App\Models\User::find($r->driver_id)->wallet; echo json_encode(["fare"=>$r->fare,"total"=>$r->total,"balance"=>$w->balance,"tx"=>$w->transactions()->latest()->take(20)->get(["id","type","amount","status","ride_id","description","created_at"])]);'
```

- [ ] **Step 2: Stop and ask the user**

Report the balance, and any withdrawals completed since ride #19. Explain that the correction is a single `debit` equal to `ride.total`, which brings the rider to the state Task 1 would have produced. Continue only if the user approves.

- [ ] **Step 3: Apply the approved correction**

```bash
php artisan tinker --execute='DB::transaction(function(){ $r=App\Models\Ride::find(19); $w=App\Models\User::find($r->driver_id)->wallet()->lockForUpdate()->first(); if($w->transactions()->where("ride_id",19)->where("type","debit")->exists()){ echo "already corrected"; return; } $amt=(float)$r->total; $w->balance-=$amt; $w->save(); $w->transactions()->create(["type"=>"debit","amount"=>$amt,"ride_id"=>19,"status"=>"completed","reference"=>"ride-19-cash-correction","description"=>"Correction: ride #19 was paid in cash"]); echo "debited ".$amt; });'
```

Expected: `debited <total>`. Running it again prints `already corrected`.

---

### Task 3: Register the prescription-review and order-payment routes

**Problem:** the merchant app calls `POST /merchant/orders/{id}/prescription-review`, but the route does not exist, so paid prescription orders can never be accepted. `CustomerOrderController::confirmPayment()` and `retryPayment()` exist but are also not routed.

**Files (stage):**
- Modify: `routes/api.php`
- Create: `tests/Feature/UnroutedOrderEndpointsTest.php`

- [ ] **Step 1: Write the failing tests**

1. A merchant approves a prescription on a pending, paid order → 200, `prescription_status=approved`; `confirmOrder` then succeeds.
2. A merchant rejects one → the order becomes `cancelled`, and one wallet refund `credit` exists for the customer.
3. A different merchant → 404.
4. A customer calls `POST /api/merchant-orders/{id}/confirm-payment` on their own order → 200; another customer → 404.
5. `POST /api/merchant-orders/{id}/retry-payment` → 200 with an `authorization_url` key (mock `PaystackService`).

- [ ] **Step 2: Verify RED** — all return 404.

- [ ] **Step 3: Add the routes**

Inside the `merchant.approved` group, next to `/orders/{id}/confirm`:

```php
Route::post('/orders/{id}/prescription-review', [MerchantPortalController::class, 'reviewPrescription']);
```

In the customer section, next to `/merchant-orders/{id}/cancel`:

```php
Route::post('/merchant-orders/{id}/confirm-payment', [CustomerOrderController::class, 'confirmPayment']);
Route::post('/merchant-orders/{id}/retry-payment', [CustomerOrderController::class, 'retryPayment']);
```

- [ ] **Step 4: Harden `reviewPrescription` while it is being enabled**

Load the order inside `DB::transaction` with `lockForUpdate()`, and re-check `status === 'pending'` under the lock. This matches `confirmOrder` and `declineOrder`, and prevents an approve and a reject racing each other.

- [ ] **Step 5: GREEN, full suite, and route check**

```bash
php artisan test tests/Feature/UnroutedOrderEndpointsTest.php --no-ansi
php artisan test --no-ansi
php artisan route:list --path=merchant --no-ansi | grep -E "prescription|payment"
```

- [ ] **Step 6: Merchant app check**

Run `apps/merchant_app/test/order_detail_prescription_test.dart`. Confirm that after an approval, `OrderDetailScreen` enables **Accept** without a manual refresh. `reviewPrescription` already calls `refresh()`; verify that the detail screen rebuilds from the provider rather than from a stale argument.

---

### Task 4: Charge saved cards automatically at delivery and release the rider

**Problem:** on card trips, payment waits for the customer to tap "Package delivered & pay". Until then the rider is unpaid, and because `awaiting_confirmation` counts as an active trip, they receive no instant offers for up to 24 hours.

**Files (stage):**
- Modify: `app/Http/Controllers/DriverRideController.php` (`completeTrip`, non-merchant branch; `offers` busy check)
- Modify: `app/Services/DriverMatchingService.php` (busy-rider query)
- Modify: every other rider-busy query found by the grep in Step 3
- Create: `app/Console/Commands/AlertStaleAwaitingConfirmationCommand.php`
- Modify: `app/Console/Kernel.php`
- Create: `tests/Feature/AutoChargeOnDeliveryTest.php`

- [ ] **Step 1: Write the failing tests**

1. A card ride whose `payment_method_id` is a saved card with an authorization code: `completeTrip` → status `completed`, `payment_status=succeeded`, and the rider is credited. Mock `PaystackService::chargeAuthorization` to return success.
2. The same ride with the charge declined → status `awaiting_confirmation`, `payment_status=failed`, and the customer receives a push of type `delivery_payment_failed`.
3. After case 2, `buildDriverQueue('instant', …)` **includes** that rider.
4. A cash ride in `awaiting_confirmation` → that rider is still **excluded** (they must confirm the cash first).
5. `paystack_open` rides are unchanged → `awaiting_confirmation`, `payment_status=pending`.
6. The Paystack call happens after the row lock is released. Assert that the mock is invoked outside the transaction by checking `DB::transactionLevel() === 0` inside the mock callback.

- [ ] **Step 2: Verify RED.**

- [ ] **Step 3: Release riders on non-cash `awaiting_confirmation`**

```bash
grep -rn "ACTIVE_DRIVER_STATUSES\|'awaiting_confirmation'" app/ | grep -v "PassengerRideController.php.*active("
```

For each query that decides whether a **rider** is busy (`DriverMatchingService::buildDriverQueue`, `DriverRideController::offers` `$hasActive`, `driverEligibleForRide`, and `AdvanceRideOfferQueueCommand` if it uses the list for eligibility), replace the plain `whereIn('status', ACTIVE_DRIVER_STATUSES)` with:

```php
->where(function ($q) {
    $q->whereIn('status', ['accepted', 'arrived_pickup', 'on_trip'])
      ->orWhere(function ($q) {
          $q->where('status', 'awaiting_confirmation')
            ->where('payment_channel', 'cash');
      });
})
```

Leave `PassengerRideController::active()` unchanged, because the customer still needs to see the ride.

- [ ] **Step 4: Charge after the transaction in `completeTrip`**

Keep the transaction as it is, but have the non-merchant branch return the ride instead of the HTTP response. After the transaction commits:

```php
if ($ride->status === 'awaiting_confirmation'
    && $ride->payment_channel !== 'cash'
    && $ride->payment_channel !== 'paystack_open'
    && $ride->payment_method_id) {
    $method = \App\Models\PaymentMethod::where('user_id', $ride->passenger_id)
        ->whereKey($ride->payment_method_id)
        ->first();
    if ($method && $method->type === 'card' && $method->paystack_authorization_code) {
        try {
            $result = $this->payments->charge($ride, $method);
        } catch (\Throwable $e) {
            \Log::warning('Auto-charge at delivery failed', ['ride_id' => $ride->id, 'error' => $e->getMessage()]);
            $result = ['success' => false];
        }
        if (!($result['success'] ?? false)) {
            $this->fcm->sendToUser($ride->passenger, [
                'title' => 'Payment needed',
                'body' => 'We could not charge your card for this delivery. Please pay in the app.',
                'data' => ['type' => 'delivery_payment_failed', 'ride_id' => (string) $ride->id],
            ]);
        }
        $ride->refresh();
    }
}
```

`charge()` already completes the ride and credits the rider on success through `markSuccess()`. Keep the existing "Delivery proof uploaded" push only for rides still in `awaiting_confirmation` after this block.

- [ ] **Step 5: Add a stale-confirmation alert (D2)**

`rides:alert-stale-awaiting-confirmation {--hours=24}` finds non-cash rides in `awaiting_confirmation` whose `updated_at` is older than the limit and have not been alerted before (cache key `ride:{id}:stale_confirm_alerted`). It sends `FcmService::sendToAdmins` with type `admin_payment_overdue`. Schedule it `->hourly()` in `app/Console/Kernel.php`. It must not change ride state.

- [ ] **Step 6: GREEN and full suite.**

- [ ] **Step 7: Passenger app check**

In `apps/passenger_app/lib/screens/live_tracking_screen.dart`, the `completed` case (around line 1493) must route to `/trip-done` with the payment already settled. `trip_completed_rating_screen.dart` must skip the pay step when `payment_status == 'succeeded'`. Add a widget test to `apps/passenger_app/test/` for "ride arrives already paid → rating shown, no pay button".

---

### Task 5: Auto-decline and refund paid orders the merchant ignores

**Files (stage):**
- Modify: `app/Services/MerchantOrderDispatcher.php` (add `declinePendingOrder`; move `reassignGroupPrimaryIfNeeded` here from the controller)
- Modify: `app/Http/Controllers/MerchantPortalController.php` (`declineOrder` delegates to the dispatcher)
- Create: `app/Console/Commands/ExpireUnconfirmedMerchantOrdersCommand.php`
- Modify: `app/Console/Kernel.php`
- Create: `tests/Feature/MerchantOrderExpiryTest.php`

- [ ] **Step 1: Confirm the timestamp column**

```bash
grep -rln "paid_at" database/migrations
```

If `merchant_orders.paid_at` exists, measure the timeout from it, falling back to `created_at` when it is null. If it does not exist, use `created_at` only.

- [ ] **Step 2: Write the failing tests (D4)**

1. A paid, pending order 11 minutes old → `declined`, `cancellation_reason='Merchant did not respond in time'`, a wallet refund credit exists, and both customer and merchant receive a push.
2. The same order 9 minutes old → unchanged.
3. A prescription order 11 minutes old → unchanged; at 31 minutes → declined.
4. An unpaid pending order → unchanged; this command only handles paid orders.
5. Running the command twice → one refund.
6. The merchant's manual `declineOrder` still behaves as before (reuse the existing assertions in `MultiVendorOrderTest`).

- [ ] **Step 3: Verify RED.**

- [ ] **Step 4: Extract the decline logic**

Move the transaction body of `MerchantPortalController::declineOrder` into:

```php
public function declinePendingOrder(int $orderId, ?int $merchantId, ?\App\Models\User $actor, string $reason): ?MerchantOrder
```

It locks the order (scoped to `$merchantId` when that is given) and returns `null` if the order is no longer `pending`, instead of throwing. It sets `declined`, `cancelled_at`, `cancelled_by_user_id` and `cancellation_reason`, calls `reassignGroupPrimaryIfNeeded`, and refunds through `OrderRefundService::refundOrderToWallet`. The controller keeps its current 422 by throwing when it gets `null` back, and keeps its push and WhatsApp notifications.

- [ ] **Step 5: Add the command**

Signature: `merchant-orders:expire-unconfirmed {--minutes=10} {--prescription-minutes=30}`. It selects `status='pending'` and `payment_status='paid'` orders past the matching cutoff, and calls `declinePendingOrder($id, null, null, 'Merchant did not respond in time')` for each. It notifies the customer ("{store} didn't respond, so we refunded you to your Caplog wallet") and the merchant ("Order #{id} expired because it wasn't accepted in time"). Schedule it `->everyMinute()->withoutOverlapping()`.

- [ ] **Step 6: GREEN and full suite.**

- [ ] **Step 7: Show the deadline to merchants**

In `apps/merchant_app/lib/screens/order_queue_screen.dart`, show a countdown on each incoming order card ("Auto-declines in 7:42"). Base it on `paid_at ?? created_at` from the order payload, and the 10- or 30-minute limit. If the order payload does not include `paid_at`, add it to `MerchantOrder::toMerchantPayload()`. Use the existing `AppTheme.warning` for under 3 minutes. Add a widget test.

---

### Task 6: Keep ringing on the merchant app while orders are pending

**Files:**
- Modify: `apps/merchant_app/lib/providers/order_queue_provider.dart`
- Modify: `apps/merchant_app/lib/screens/order_queue_screen.dart` (mute control)
- Create: `apps/merchant_app/test/order_alert_ringing_test.dart`

- [ ] **Step 1: Write the failing test**

Inject a start/stop callback pair into the provider for tests, defaulting to `RingtoneService.start` / `RingtoneService.stop`. Assert that:
- the refresh result going from 0 to 1 or more `pending` orders → start is called once;
- going back to 0 → stop is called;
- muting → stop is called and start is not called again until a **new** pending order ID appears.

- [ ] **Step 2: Verify RED.**

```bash
cd apps/merchant_app && DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' flutter test test/order_alert_ringing_test.dart
```

- [ ] **Step 3: Implement**

After each successful fetch in `OrderQueueProvider`, compute the set of `pending` order IDs:
- If it is non-empty and contains an ID not in the muted set → start.
- If it is empty → stop, and clear the muted set.

`mute()` adds the current pending IDs to the muted set and stops. Call stop in `dispose()`. `RingtoneService` lives in `package:core`, and its asset is already bundled there.

- [ ] **Step 4: Add the mute control**

Add a "Silence" `TextButton.icon` in the incoming-orders section header, visible only while ringing.

- [ ] **Step 5: GREEN, and run the existing merchant tests.**

- [ ] **Step 6: Manual device check**

With the app in the foreground, a new paid order rings until it is accepted, declined, or silenced. In the background, the existing max-importance push still sounds.

---

## Phase 2 — Dispatch and pricing logic

### Task 7: The offers query must not drop offers under load

**Problem:** `DriverRideController::offers()` loads the 10 newest `requested` rides in the whole city and only then filters to the ones offered to this rider.

**Files (stage):** `app/Http/Controllers/DriverRideController.php`, `tests/Feature/RideFlowReliabilityTest.php` (add a case).

- [ ] **Step 1: Failing test**

Create 12 newer `requested` rides offered to other riders, plus 1 older ride whose queue window contains rider A. `GET /driver/offers` as rider A must return the older ride.

- [ ] **Step 2: Implement**

```php
$rides = Ride::with($with)
    ->where('status', 'requested')
    ->whereIn('delivery_type', $types)
    ->where('created_at', '>=', now()->subSeconds(self::OFFER_QUEUE_TTL_SECONDS))
    ->orderBy('created_at', 'desc')
    ->lazy(50)
    ->filter(fn (Ride $ride) => $this->shouldShowRideToDriver($ride, $u->id))
    ->take(10)
    ->collect();
```

Then remove the now-duplicate `shouldShowRideToDriver` check inside the `map`. The `created_at` bound matches the offer-queue cache lifetime, so rides older than that could never be offered anyway.

- [ ] **Step 3: GREEN and full suite.**

---

### Task 8: Offer card — timer, pickup distance, recipient privacy, ready flag

**Files:**
- Stage: `app/Http/Controllers/DriverRideController.php` (`offers` payload)
- Local: `apps/driver_app/lib/screens/dashboard_screen.dart` (`RideOfferCard`)
- Local: `apps/driver_app/test/dashboard_offer_card_test.dart` (create)

- [ ] **Step 1: Backend payload changes (test first, in `RideFlowReliabilityTest`)**
  - Remove `recipient_phone` from the offer payload. The accept response still returns the full ride, and the navigation screen reads from that.
  - Add `'is_ready_immediately' => $merchantOrder?->status === 'ready_for_pickup'`.
  - Replace the hard-coded `'rating' => 4.8` with `null` for now. Task 13 supplies the real value.
  - Assert that `recipient_phone` is absent, `is_ready_immediately` is a boolean, and `passenger.rating` is null.

- [ ] **Step 2: Confirm navigation still has the phone after accept**

In `apps/driver_app/lib/screens/navigation_screen.dart`, confirm that the recipient phone shown during the trip comes from the accepted ride (`_ride`), not the offer map. If it comes from the offer, switch it to `_ride['recipient_phone']`.

- [ ] **Step 3: Failing widget tests for `RideOfferCard`**
  - An offer with `offer_expires_at` 45 seconds ahead → the countdown shows 45, not 25.
  - `pickup_distance_km: 1.2` → "1.2 km to pickup" appears above the pickup address.
  - `is_ready_immediately: true` → the "READY IMMEDIATELY" badge appears without any text in `package_description`.
  - No recipient phone text is rendered.

- [ ] **Step 4: Implement in `dashboard_screen.dart`**
  - `_readRemainingSeconds` (lines 1467–1473): clamp to `_readInt(offer['offer_window_seconds']) ?? 45`, not `25`. Change the `?? 25` fallbacks at lines 1471 and 1493 to `45`.
  - Read `pickup_distance_km` and render it as the first, most prominent row, using `_OfferDetailRow` with `Icons.near_me_rounded`, together with the approximate minutes at 2.5 min/km. Keep trip distance as a secondary row.
  - `isReadyImmediately = offer['is_ready_immediately'] == true`. Keep the old `package_description` text match only as a fallback until Task 17 has deployed the backend, then delete it in the same task.
  - Remove `recipientPhone` from `recipientParts`.

- [ ] **Step 5: GREEN, and run the existing driver tests.**

---

### Task 9: Real trip duration and pickup ETA

**Files:**
- Stage: `app/Services/DriverMatchingService.php`, `app/Http/Controllers/PassengerRideController.php` (`availableOptions`, `estimateRide`), a test in `RideFlowReliabilityTest`
- Local: `apps/passenger_app/lib/screens/ride_selection_screen.dart`, `apps/passenger_app/test/ride_selection_screen_test.dart`

- [ ] **Step 1: Failing tests**
  - With `Http::fake` returning a Directions response of 5200 m / 780 s, `POST /rides/estimate` returns `distance_km=5.2` and `duration_mins=13`.
  - With no API key, it returns `distance_km = haversine × 1.35` and `duration_mins = round(distance × 2.5)`, which matches today's behaviour.
  - With one offerable rider 2 km from pickup, each option in `GET /rides/options` has `pickup_eta_minutes` of 2 or more. With no riders, it is `null`.

- [ ] **Step 2: Add `getRouteMetrics()`**

```php
public const MINUTES_PER_KM_FALLBACK = 2.5;

/** @return array{distance_km: float, duration_mins: int} */
public function getRouteMetrics(float $lat1, float $lng1, float $lat2, float $lng2): array
```

Use cache key `route_metrics:%.4f:%.4f:%.4f:%.4f` with a 24-hour lifetime. Read `routes.0.legs.0.distance.value` and `routes.0.legs.0.duration.value`. The fallback is the existing 1.35 × haversine distance with `duration = round(distance × MINUTES_PER_KM_FALLBACK)`. `getRouteDistanceKm()` becomes `return $this->getRouteMetrics(...)['distance_km'];`, so existing callers are unchanged.

- [ ] **Step 3: Use the metrics**
  - `estimateRide`: take `duration_mins` from `getRouteMetrics`, with a minimum of 4.
  - `availableOptions`: after building the queue, read `Cache::get("driver:{$queue[0]}:loc")` and set `'pickup_eta_minutes' => max(2, (int) round($haversineKm * 1.35 * self::MINUTES_PER_KM_FALLBACK))`, or `null` if there is no queue. Keep `eta_minutes` for compatibility.

- [ ] **Step 4: Passenger app**

On each delivery option in `ride_selection_screen.dart`, show "Rider ~N min away" from `pickup_eta_minutes` when present, and "No riders nearby" when `available == false`. Keep the delivery-time label as it is. Add a test.

- [ ] **Step 5: GREEN on both sides.**

---

### Task 10: Earnings breakdown

**Files:** stage `DriverRideController::earnings` and a test; local `apps/driver_app/lib/screens/earnings_screen.dart` and `apps/driver_app/test/earnings_loading_test.dart`.

- [ ] **Step 1: Failing test**

`GET /driver/earnings` returns `week_total` (unchanged), plus `today_total`, `month_total`, `week_trip_count`, `cash_collected_week`, `commission_week`, and `trips`: the last 20 completed rides with `id`, `completed_at`, `fare`, `payout`, `payment_channel`. All amounts use `config('caplog.driver_payout_rate')`.

- [ ] **Step 2: Implement**

Compute the totals from completed rides in one query with conditional sums (`selectRaw` with bound dates and rate).

- [ ] **Step 3: Driver app**

Extend `earnings_screen.dart` to show Today / This week / This month tiles, and a "Cash collected vs commission" row, using the existing stat-card component. Keep reading `week_total` so the screen works against an older backend. Update the existing loading test and add one for the new tiles.

- [ ] **Step 4: GREEN.**

---

### Task 11: Withdrawal minimum and bank placeholder

**Files:** stage `app/Http/Controllers/WalletController.php` and a test; local `apps/driver_app/lib/screens/payment_settings_screen.dart` and `wallet_screen.dart`.

- [ ] **Step 1: Failing tests**
  - Withdrawing ₦4,999 → 422 (D3).
  - The summary with no bank on file returns `bank: null`, not "GTBank 0000000000".
  - The summary returns `min_withdrawal: 5000`.

- [ ] **Step 2: Implement**
  - Add `private const MIN_WITHDRAWAL = 5000;` and use it in validation (`min:` . self::MIN_WITHDRAWAL) and in the `payment_info` text.
  - Return `bank` as `null` when `bank_account` is empty.
  - Change the error from `['error' => 'Insufficient']` to `['message' => 'Your available balance is lower than this amount.']`.

- [ ] **Step 3: Driver app**
  - Read `min_withdrawal` from the summary instead of the literal text at `payment_settings_screen.dart:67`.
  - When `bank` is null, replace the withdraw button with "Add bank account", which routes to the existing bank settings.
  - Validate the amount on the client before sending.

- [ ] **Step 4: GREEN on both sides.**

---

### Task 12: Charge cancellation fees to the saved card

**Files:** stage `app/Services/RideCancellationService.php`, new `app/Jobs/CollectCancellationFee.php`, and a test.

- [ ] **Step 1: Failing tests**
  - Late cancellation by a customer with a default card that has an authorization code → after the job runs, Paystack is charged ₦500 and the customer's wallet has the existing `debit` plus a matching `credit` ("Cancellation fee paid by card"), so the balance nets to 0.
  - Declined charge → the wallet `debit` remains, and there is no credit.
  - No saved card → the job does nothing.

- [ ] **Step 2: Implement**

After `cancel()`'s transaction commits, and only when `$cancellationFee > 0`, dispatch `CollectCancellationFee::dispatch($rideId, $passengerId, $fee)->afterCommit()`. In the job, find the passenger's default card (`is_default` true, `type` card, with an authorization code), then call `PaystackService::chargeAuthorization($email, $code, (int) round($fee * 100), ['ride_id' => …, 'purpose' => 'cancellation_fee'])`. Build the email the same way as `RidePaymentService::charge()`. On success, lock the wallet and create the offsetting `credit`. The existing `(wallet, ride, credit)` unique key keeps this idempotent. Set `$tries = 1`, so a declined card is never retried.

- [ ] **Step 3: Update the cancellation dialog**

In `live_tracking_screen.dart` and `ride_selection_screen.dart`, add "A ₦500 fee applies after 2 minutes" to the cancel dialog when a rider has been assigned for more than 120 seconds. Read `accepted_at` from the ride payload.

- [ ] **Step 4: GREEN.**

---

### Task 13: Recent-window ratings and riders rating customers

**Files:**
- Stage: new migration `database/migrations/2026_09_16_100000_add_customer_rating_to_rides.php`; `app/Models/Ride.php`; `PassengerRideController::rateDriver`; `DriverRideController` (new `rateCustomer` method, and `offers` rating); `routes/api.php`; a test
- Local: `apps/driver_app/lib/screens/completed_trip_detail_screen.dart` and the post-delivery flow in `navigation_screen.dart`; a driver test

- [ ] **Step 1: Migration**

Add nullable columns to `rides`:
- `customer_rating` (unsignedTinyInteger)
- `customer_review` (string 500)
- `customer_rated_at` (timestamp)

Add them to `$fillable` if the model uses it for these writes.

- [ ] **Step 2: Failing tests**
  - `POST /driver/rate-customer` (inside `driver.approved`) with `{ride_id, rating 1–5, feedback?}` → only the assigned rider, only when the ride is `completed`, only once (422 on a second attempt).
  - The offer payload's `passenger.rating` = average `customer_rating` over the customer's last 100 rated rides, or `null` if there are none.
  - A rider's `driver.rating` after `rateDriver` = average of their **last 500** `passenger_rating` values, not all-time.

- [ ] **Step 3: Implement**
  - `rateDriver`: `Ride::where('driver_id', …)->whereNotNull('passenger_rating')->latest('passenger_rated_at')->limit(500)->pluck('passenger_rating')->avg()`.
  - `rateCustomer`: validate, check ownership, status and not-yet-rated, then save.
  - `offers`: compute the customer rating per passenger, cached for 10 minutes under `customer_rating:{userId}`.

- [ ] **Step 4: Driver app**

After cash confirmation or completion, show a skippable "Rate the customer" sheet with 1–5 stars and optional notes, using existing components. Also add it to `completed_trip_detail_screen.dart` for unrated trips. The offer card already shows "New" when the rating is 0 or null (`dashboard_screen.dart:1127`). Add a widget test.

- [ ] **Step 5: GREEN on both sides.**

---

## Phase 3 — App UX

### Task 14: Paystack checkout inside the app, with verification on return

**Files:**
- Local: `apps/passenger_app/lib/screens/checkout_screen.dart` (around lines 387–490), `trip_completed_rating_screen.dart` (the ride checkout call around line 391), `apps/passenger_app/test/checkout_payment_test.dart`
- Stage: `routes/web.php` (`/paystack/callback`), `CustomerOrderController::placeOrder` / `retryPayment`, `RidePaymentController::startOpenChannelCheckout`

- [ ] **Step 1: Find how the WhatsApp bot pays**

```bash
grep -rn "merchant-orders\|callback_url\|paystack" /var/www/whatsapp_bot --include=*.js --include=*.ts | head
```

Record whether bot payments go through `placeOrder` or through their own initialization. The callback page must keep its WhatsApp wording for bot payments only.

- [ ] **Step 2: Mark the payment source (test first)**

For app-originated initializations, append `?source=app` to `callback_url`. Where a request can come from either the app or the bot, distinguish them using what Step 1 found. In the `/paystack/callback` view, when `source=app`, replace every "Reply MENU/SUPPORT on WhatsApp" sentence with "You can return to the Caplog app now." Add a feature test that requests the callback with and without `source=app` and asserts the wording.

- [ ] **Step 3: Open checkout inside the app**

In `checkout_screen.dart` and `trip_completed_rating_screen.dart`, change `LaunchMode.externalApplication` to `LaunchMode.inAppBrowserView`, falling back to `externalApplication` if `launchUrl` returns false.

- [ ] **Step 4: Verify on return**

Make the screen a `WidgetsBindingObserver`. When `AppLifecycleState.resumed` fires after a checkout was launched:
- for marketplace orders, call `POST /merchant-orders/{id}/confirm-payment` (from Task 3);
- for rides, call `POST /rides/{ride}/payment/confirm` with the stored reference.

Show a "Confirming payment…" state during the call. Route to order tracking or the rating screen on success. On failure, show "Payment not confirmed yet" with **Check again** and **Pay again** buttons; **Pay again** calls `retry-payment` for orders. Make at most one automatic call per resume.

- [ ] **Step 5: Tests**

Widget tests covering: resume → confirm call made once → navigates on `paid`; resume → still pending → both buttons shown. Use the existing test API fakes in `checkout_payment_test.dart`.

- [ ] **Step 6: GREEN on both sides.**

---

### Task 15: Friendly error messages across all apps

**Files:**
- Create: `packages/core/lib/user_message.dart`; export it from `packages/core/lib/core.dart`
- Create: `packages/core/test/user_message_test.dart`
- Modify: every user-visible call site found in Step 3 (71 at the time of review) in `apps/*/lib`

- [ ] **Step 1: Failing test**

```dart
expect(userMessage(ApiException('Your card was declined.')), 'Your card was declined.');
expect(userMessage(Exception('SocketException: Failed host lookup')), 'Something went wrong. Please try again.');
expect(userMessage(StateError('x'), fallback: 'Unable to withdraw right now.'), 'Unable to withdraw right now.');
```

- [ ] **Step 2: Implement**

```dart
import 'api_exception.dart';

String userMessage(Object error, {String fallback = 'Something went wrong. Please try again.'}) {
  if (error is ApiException && error.message.trim().isNotEmpty) return error.message;
  return fallback;
}
```

`ApiException` messages are already sanitized by the slow-network work (`network_request.dart`), so they are safe to show.

- [ ] **Step 3: Replace the call sites**

```bash
grep -rnE "(Unable to|Failed to|Error)[^']*: ?\\\$\{?(e|err|error)\b" apps/*/lib | grep -v debugPrint
```

Change each **user-visible** string (in `Text`, `SnackBar`, dialogs, or state fields rendered in the UI) from `'Unable to withdraw: $err'` to `userMessage(err, fallback: 'Unable to withdraw right now.')`. Keep each site's original wording in its fallback. Leave `debugPrint` and logging calls unchanged.

- [ ] **Step 4: Verify**

Re-run the grep; the only matches left should be `debugPrint` or logging lines. Then:

```bash
for app in driver_app merchant_app passenger_app; do (cd apps/$app && DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' flutter analyze && flutter test); done
(cd packages/core && flutter test)
```

Update any existing test that asserted the old raw text.

---

## Phase 4 — Optional

### Task 16: (Optional) Split the largest screens

Do this only if the user confirms it. AGENTS.md discourages refactoring that has not been requested.

**Targets:**

| File | Lines |
|---|---|
| `apps/passenger_app/lib/screens/live_tracking_screen.dart` | 3,098 |
| `apps/driver_app/lib/screens/navigation_screen.dart` | 2,826 |
| `apps/passenger_app/lib/screens/ride_selection_screen.dart` | 2,789 |
| `apps/passenger_app/lib/screens/home_screen.dart` | 2,666 |

- [ ] **Step 1:** For one screen at a time, make sure widget tests cover its main states before touching it. Add tests where they are missing.
- [ ] **Step 2:** Move private `StatelessWidget` classes and pure `_build*` helpers that take no state into `lib/screens/<screen>/` part files or widget files. Do not change behaviour, state ownership, or public routes.
- [ ] **Step 3:** Run `flutter analyze` and `flutter test` after each screen. Stop at the first screen that needs any behaviour change to split.

---

### Task 17: Deploy and final verification

- [ ] **Step 1: Final staging gate**

```bash
cd "/tmp/caplog-gap-stage-${caplog_stamp}"
find app config routes database/migrations -name '*.php' -newer /var/www/backend_copy/artisan -print0 | xargs -0 -n1 php -l
php artisan test --no-ansi
php artisan route:list --no-ansi | grep -E "prescription-review|confirm-payment|retry-payment|rate-customer"
```

Expected: no syntax errors, no new test failures compared with the Task 0 baseline, and all four routes listed.

- [ ] **Step 2: Deploy the changed files**

List the changed files with `diff -rq /var/www/backend_copy "/tmp/caplog-gap-stage-${caplog_stamp}"`, excluding `vendor`, `node_modules`, `storage` and `bootstrap/cache`. Show the list to the user, then copy only those files. Then:

```bash
cd /var/www/backend_copy
grep -q CAPLOG_DRIVER_PAYOUT_RATE .env || echo 'CAPLOG_DRIVER_PAYOUT_RATE=0.85' >> .env
php artisan migrate --force
php artisan config:cache && php artisan route:cache
php artisan queue:restart
chown -R www-data:www-data storage bootstrap/cache
php artisan schedule:list --no-ansi
```

Expected: the migration from Task 13 runs, and the schedule lists `merchant-orders:expire-unconfirmed` and `rides:alert-stale-awaiting-confirmation`.

- [ ] **Step 3: Live smoke checks (read-only where possible)**
  - `curl -s -o /dev/null -w '%{http_code}' https://<backend_copy host>/api/app-update` → 200.
  - `tail -n 50 storage/logs/laravel.log` shows no new errors after one scheduler minute.
  - Task 2 is executed only if D1 was approved.

- [ ] **Step 4: Apps**

For each app, run `flutter analyze` and `flutter test`. Then do a physical-device smoke test of:
- a cash ride (commission appears in the rider's wallet);
- a card ride (auto-charged, rider immediately gets new offers);
- a prescription order (approve → accept);
- an ignored order (auto-declined and refunded at 10 minutes);
- merchant ringing and silence;
- the offer card (45-second timer, pickup distance, no recipient phone);
- Paystack in-app checkout with return and verification.

- [ ] **Step 5: Rollback reference**

If something breaks:

```bash
tar -xzf /root/caplog-backups/backend_copy-code-${caplog_stamp}.tgz -C /var/www/backend_copy
gunzip -c /root/caplog-backups/caplog_production-${caplog_stamp}.sql.gz | mysql caplog_production
```

Restore the database only if a migration or data change caused the problem, because restoring it discards everything written since the backup.

- [ ] **Step 6: Report**

Report the local `git diff --stat`, the deployed remote files, test counts before and after, which decisions (D1–D6) were applied, and any skipped tasks with the reason.
