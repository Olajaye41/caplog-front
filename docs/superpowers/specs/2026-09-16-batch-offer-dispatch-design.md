# Batch-Offer Dispatch Redesign

**Status:** Draft for review
**Date:** 2026-09-16
**Depends on:** `retry-match` fix already deployed (`PassengerRideController::retryMatch`, `POST /rides/{ride}/retry-match`)

---

## Goal

Reduce the time it takes to match a ride/delivery request to an accepting
driver — especially in thin markets — without a ground-up rewrite of the
existing matching pipeline. Generalize the current one-driver-at-a-time offer
loop into a **tunable batch** offer loop: sequential (batch size 1) and full
broadcast (batch size = queue length) become the same mechanism at different
settings, so the change is additive and reversible.

---

## Current behavior (as implemented today)

All of this lives in `PassengerRideController` and `DriverRideController`
(`app/Http/Controllers/`) plus `DriverMatchingService`
(`app/Services/DriverMatchingService.php`).

1. **Queue construction** — `DriverMatchingService::buildDriverQueue()` finds
   every driver who is `offerable()` (active, online, approved, not
   suspended) with a live location-cache entry, computes haversine distance
   from pickup, sorts ascending, deduplicates same-location clusters, and
   returns an ordered list of driver IDs. No radius cap exists today.
2. **Offer loop** — `requestRide()` caches the queue plus three cursors:
   `offer_queue`, `offer_cursor` (starts at 0), `offer_started_at`,
   `offer_request_started_at`. Only the driver at `offer_queue[cursor]` is
   notified (single FCM push).
3. **Eligibility gate** — `shouldShowRideToDriver()` (private, in
   `DriverRideController`) is called on every `GET /driver/offers` poll and
   inside `accept()`/`decline()`. It walks the cursor forward past any
   candidate that has declined, gone ineligible, or exceeded
   `OFFER_WINDOW_SECONDS` (45s) — advancing one driver at a time — and stops
   the ride entirely (`cancelRideAfterNoAcceptance()`, no further offers) once
   the cursor exhausts the queue or `REQUEST_ACCEPTANCE_TIMEOUT_SECONDS` (360s)
   total elapses.
4. **Accept/decline** — `accept()` locks the ride row (`lockForUpdate()`),
   re-checks `shouldShowRideToDriver()` for the calling driver specifically,
   and assigns `driver_id`/`status=accepted` if they are the current
   cursor holder. `decline()` adds the caller to a `declined_drivers` cache
   list, checked by the eligibility walk.
5. **Dead end** — once the queue is exhausted or the timeout hits, the ride
   sits in `request_sent_to_admin` state (`cancelRideAfterNoAcceptance()`)
   with no further automated matching. (`retryMatch()`, added earlier this
   week, gives the passenger a manual way to rebuild the queue from
   scratch — it does not change how each attempt is offered.)

### The problem this causes

With one driver notified at a time and a fixed 45s window, worst-case time to
reach the *k*-th driver in the queue is `45 × (k-1)` seconds, capped at 360s
total. In a thin market (few drivers online, or a queue built with a small
radius/eligible set), the system can burn through its *entire* automated
budget offering to one or two drivers sequentially and then give up — this is
exactly what happened twice in manual testing this session (rides landed in
`request_sent_to_admin` after their single queued driver's window lapsed).

---

## Proposed design: batch offer window

### Core idea

Keep every existing mechanism — the ordered queue, the cursor, the two
timers, the cache keys, the transactional accept — and change exactly one
thing: **how many queue entries are "live" (notified and acceptable) at
once.** Instead of a single cursor index, track a **batch window**
`[cursor, cursor + batchSize)` over the same ordered queue.

- `batchSize = 1` → today's exact behavior (sequential, one driver, 45s each).
- `batchSize = queueLength` → full broadcast: every eligible driver notified
  at once, first to accept wins.
- Any value between → "broadcast to nearest K, then advance to the next K if
  none accept" — closer to how thin-market dispatch systems typically behave
  in practice, and avoids blasting every driver in a saturated city for every
  request.

The existing proximity ordering from `buildDriverQueue()` is preserved: a
batch is just a contiguous slice of that same sorted list, so the "closest
drivers see it first" property holds — it now just means "closest K see it
at once" rather than "closest 1."

### Why not just always broadcast to everyone?

Two reasons to keep it tunable rather than hardcoding full broadcast:

1. **Driver experience** — losing a race to another driver is a worse
   experience than simply not being offered a ride you were never going to
   get anyway (e.g., the 15th-closest driver in a dense city). A bounded
   batch keeps the "notified" set close to drivers who plausibly could have
   won it.
2. **Fan-out cost** — every driver in a batch gets an FCM push per round.
   Unbounded batch size in a dense market multiplies notification volume for
   no matching benefit (the 1st-place driver was always going to win).

Batch size should be small in dense markets (preserve ordering, limit
notification noise) and effectively unbounded in thin markets (maximize the
chance *someone* accepts before the window or overall timeout expires) — see
Configuration below.

---

## Data model changes

Add `offer_batch_size` (nullable int, default `null` = current behavior) to
the `delivery_types` table backing `DeliveryType::getSetting($deliveryType)`
— the same model `requestRide()` already reads `base_fare`, `price_per_km`,
`inclusive_km` from. This keeps batch size configurable per delivery type
(`instant` vs `shared`) without a code deploy, consistent with how pricing is
already tuned.

```php
Schema::table('delivery_types', function (Blueprint $table) {
    $table->unsignedTinyInteger('offer_batch_size')->nullable()->after('inclusive_km');
});
```

`null`/`0`/`1` all mean "sequential, batch size 1" — i.e. the migration ships
with **zero behavior change** until someone explicitly raises it.

---

## Code changes

### 1. `shouldShowRideToDriver(Ride $ride, int $driverId): bool`

Today this walks the cursor forward one driver at a time and returns true
only for the exact driver at `cursor`. Change the walk to operate on a batch
window:

- Compute `$batchSize = max(1, DeliveryType::getSetting($ride->delivery_type)->offer_batch_size ?? 1)`.
- The "current window" is `array_slice($queue, $cursor, $batchSize)`.
- A driver is eligible if their ID is in the current window **and** not in
  `declined_drivers` **and** still passes `driverEligibleForRide()`.
- Window expiry: still governed by `OFFER_WINDOW_SECONDS` from
  `offer_started_at`, but now applies to the whole window, not one driver —
  when it lapses (or every member of the window has declined/gone
  ineligible), advance `cursor` by `$batchSize` (not by 1) and reset
  `offer_started_at`.
- Exhaustion (`cursor >= count($queue)`) and the overall
  `REQUEST_ACCEPTANCE_TIMEOUT_SECONDS` check are unchanged.

### 2. `offers()` (driver polling endpoint)

Already calls `shouldShowRideToDriver($ride, $driverId)` per ride per driver
— this keeps working unmodified once #1 changes, since it's just asking "is
this ride currently offered to me," which is now true for anyone in the
window instead of only the single cursor holder.

### 3. Notification fan-out (in `requestRide()`, `retryMatch()`, and the
   cursor-advance path inside `shouldShowRideToDriver()`)

Currently sends **one** FCM push to `$queue[0]`. Change to loop over the
initial (or newly-advanced) window and push to each driver in it. Extract
this into a small private helper (e.g. `notifyOfferWindow(Ride $ride, array
$driverIds)`) since it's now called from three places (initial request,
retry, and cursor-advance) instead of one.

### 4. `accept()`

Already does the important part correctly: `Ride::lockForUpdate()` inside a
DB transaction, re-checked against `shouldShowRideToDriver()`. Once that
helper understands "window membership" instead of "exact cursor match," the
race between N simultaneous acceptors resolves the same way it does today for
N=1 vs a decline — first transaction to commit wins, everyone else gets the
existing `409 Ride already taken` / `offer_not_assigned` response. **No
change needed here beyond the eligibility check already changing in #1.**

### 5. `decline()`

Same story — already adds the caller to `declined_drivers`, checked by the
eligibility walk. No change needed beyond #1. Note: with broadcast batches,
an individual `decline()` no longer needs to advance the cursor itself — the
window only advances when every remaining member has declined/expired, which
`shouldShowRideToDriver()` already determines.

### 6. `retryMatch()` (already deployed)

No change needed — it rebuilds the queue and resets the cursor to 0; the
batch window logic in #1 applies automatically on the next poll.

---

## Rollout plan

1. **Migration + model default**: ship the `offer_batch_size` column,
   default `null`. Deploy with zero behavior change (verify via the existing
   sequential test suite before and after).
2. **Code changes (1–3 above)**: deploy behind the same default-null =
   batch-size-1 fallback, so this is also a no-op until configured.
3. **Turn it on for `instant` only, small value first** (e.g. 3) in a single
   low-traffic city/testing window. Compare time-to-accept and
   admin-escalation rate against the sequential baseline (see Observability).
4. **Tune per delivery type** once data confirms the batch approach reduces
   escalations without a meaningful rise in "offer lost to another driver"
   complaints from drivers.
5. Consider whether `shared` delivery type should ever batch — arguably less
   urgent since those already tolerate longer waits by design; likely fine to
   leave at 1 initially.

This is intentionally staged so each step is independently revertible by
resetting `offer_batch_size` to `null`/`1` — no code rollback required after
step 2 ships.

---

## Observability

Track, per ride, before and after enabling batching:

- Time from `offer_request_started_at` to `accepted_at` (primary success
  metric — should drop).
- Count of rides reaching `request_sent_to_admin` (should drop).
- Count of `offer_not_assigned` / `Ride already taken` responses per ride
  (expected to rise slightly with batching — this is drivers losing races,
  not an error condition, but worth trending so it doesn't spike).
- FCM push volume per ride (expected to rise with batch size — cost/volume
  tradeoff to watch).

`recordOfferEvent()` already writes a `ride_events` row for `offer_offered`,
`offer_expired`, `offer_accepted`, etc. — extend the `offer_offered` event's
`meta` to include the full window (`driver_ids: [...]`, not just one ID) so
these metrics can be computed directly from existing event data without new
tables.

---

## Testing plan

Extend the E2E dispatch test plan (`2026-09-16-dispatch-e2e-testing-plan.md`,
scenarios L1–L10) with:

| ID | Scenario | Assertion |
| --- | --- | --- |
| B1 | Batch size 1 (default) | Byte-identical behavior to current sequential flow — regression guard |
| B2 | Batch size 3, single driver online | Ride still matches (batch of 1 effectively) |
| B3 | Batch size 3, 3 drivers online, one accepts | Exactly one acceptance persists; other two get `offer_not_assigned` on accept attempt |
| B4 | Batch size 3, all 3 decline | Cursor advances by 3, next window (if any) notified |
| B5 | Batch size 3, all 3 window-expire with no response | Same as B4 via timeout path instead of explicit decline |
| B6 | Concurrent accept race within a batch | Fire N simultaneous `POST /driver/accept` for the same ride; assert exactly one `200`, rest `409` |
| B7 | `retryMatch()` after a batch exhausts | New batch window built from cursor 0, notifies up to `batchSize` drivers |
| B8 | `offer_batch_size` null/0 | Falls back to 1, no crash |

B1 and B6 are the two that matter most before this ships anywhere near
production traffic — B1 proves no regression, B6 proves the concurrency
story that the whole design leans on.

---

## Open questions

1. **Batch size per city/market, not just per delivery type?** The
   `delivery_types` table is global; if driver density varies a lot by city,
   a single `instant` batch size may be too small for busy cities and too
   large for quiet ones. Worth deciding whether to key this off `Merchant`/
   ride `city` instead, or accept one global tuning knob for v1.
2. **Does `buildDriverQueue()` need a radius cap once batching is live?**
   Today it has none — sorts *every* eligible driver by distance with no
   cutoff. That's fine at batch size 1 (only the closest one ever matters),
   but at large batch sizes it could start including genuinely far-away
   drivers in a broadcast. Suggest adding a radius cap as a companion change,
   separate from this doc, before setting batch size high.
3. **Driver-app UX for "you lost the race."** Confirm the driver app already
   handles the existing `409` on accept gracefully (it must, since declines
   and sequential timeouts already produce equivalent states today) — but
   worth an explicit design pass on the message shown, since batching makes
   this outcome much more frequent than it is today.
4. **Should `decline()` still matter once batching is broadcast-sized?** With
   a large batch, an explicit decline from one driver has little effect on
   overall matching speed (the window advances on window-expiry or
   all-declined regardless). Low priority, but worth confirming the UI still
   makes sense for drivers who explicitly decline within a broadcast.

---

## Acceptance criteria

1. `offer_batch_size` unset/1 reproduces current sequential behavior exactly
   (test B1 passes byte-for-byte against the pre-change test suite).
2. A batch of N drivers can race to accept with exactly one winner under
   concurrent load (test B6).
3. Time-to-accept and admin-escalation-rate metrics are visible per ride via
   existing `ride_events` data, no new infrastructure required.
4. Rollout is config-only after the code ships — no further deploy needed to
   tune or revert batch size.
