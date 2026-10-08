# Dispatch Logistics E2E Testing — Implementation Plan

**Status:** Draft for review
**Date:** 2026-09-16
**Audience:** Engineers and QA who will build and run the dispatch E2E suite

---

## Goal

Establish a repeatable end-to-end testing capability that exercises the full
dispatch lifecycle across the three Caplog apps (passenger, rider/driver,
merchant) from the perspective of every actor, covering both the **Logistics**
(parcel dispatch) and **Marketplace** (merchant order) flows, plus the
slow-network behaviours defined in the resilience design.

The plan is written so that the tests can be run **on demand, without touching
production data, and without a human relaying OTP codes**.

---

## Why this plan exists (what a manual attempt exposed)

A manual attempt to drive the three apps on an Android emulator surfaced four
blockers that any workable plan must solve. These are the design drivers below,
not incidental notes:

1. **The apps point at production.** All three `.env` files set
   `API_URL=https://apii.caplogdeliveries.com/api`. Real logins, real OTP costs,
   real orders, and real money (a live ₦4126 order was visible on the test
   account). E2E runs cannot happen here.
2. **Login is phone + password + real OTP (2FA).** The passenger and rider
   sign-in issues a 6-digit code over WhatsApp/SMS
   (`PassengerOtpController`/`DriverOtpController`). The code is stored only as a
   SHA-256 hash with a 5-minute expiry, so it cannot be read back, and a human
   had to relay it. This defeats automation.
3. **Three heavy Flutter apps overwhelm one emulator.** Running all three debug
   APKs concurrently drove the host CPU to saturation; input taps landed 20–40s
   late and a stray tap nearly hit "Cancel Order" on the live order. Automation
   needs a lighter target and deterministic input.
4. **The real domain model is not ride-hailing.** The passenger app is a
   **Logistics** (parcel: Route → Parcel → Confirm) plus **Marketplace**
   (food/shop order) app; the driver app is a delivery **Rider Dashboard** with
   an online/offline toggle gated on GPS. Scenarios must be written to this
   model, not a generic taxi model.

---

## System under test (as observed)

| Piece | Detail |
| --- | --- |
| Passenger app | `com.passenger.caplog` — tabs: **Logistics** (parcel dispatch) and **Marketplace** (merchant orders) |
| Rider/Driver app | `com.driver.caplog` — "Rider Dashboard", online/offline toggle, requires GPS fix to go online |
| Merchant app | `com.merchant.caplog` — order queue / fulfilment |
| Shared package | `packages/core` — `ApiClient`, `ApiService`, `Poller`, auth store, config |
| Backend | Laravel, prod at `apii.caplogdeliveries.com`; a copy exists on the VM at `/var/www/backend_copy` |
| Auth | Phone + password, then 6-digit OTP via WhatsApp/SMS; OTP hashed (SHA-256), 5-min expiry, rate-limited per phone+IP |
| OTP senders | `App\Services\Otp\*` — includes `LogOtpSender` (dev), `WhatsAppOtpSender`, `AfricasTalkingOtpSender`, chosen by `ChannelRoutingOtpSender` |
| Locale | Nigeria; currency Naira (₦); phone normalises to `+234…` |

---

## Strategy

Build **two complementary layers**, in priority order. Layer 1 gives fast,
deterministic, CI-friendly coverage of most scenarios. Layer 2 gives true
cross-app dispatch coverage that Layer 1 cannot express.

### Layer 1 — In-app integration tests (primary, per app)

Use Flutter's `integration_test` package (add `patrol` if native permission
dialogs need driving) to run each app against a **mock or staging** API. These
run headless on a single emulator or a real device, are deterministic, and gate
CI. They cover single-actor flows and all slow-network behaviour.

### Layer 2 — Cross-app dispatch harness (secondary, orchestrated)

A test orchestrator that drives the real dispatch loop across all three apps
against a **dedicated staging backend**, so a passenger request actually reaches
a rider and a merchant. Two options, pick per budget:

- **2a (recommended): API-level orchestration.** Drive the passenger/merchant/
  rider *through the backend API* (same endpoints the apps call) to assert the
  dispatch state machine end-to-end, and run the apps' UI integration tests
  (Layer 1) against the same staging data. Fast, scriptable, no OTP friction
  once the test-auth shim (below) exists.
- **2b (optional, highest fidelity): UI orchestration.** Run the three apps as
  **Flutter web** targets (all three have a `web/` dir) driven by Playwright in
  separate browser contexts. Web is far lighter than three Android emulators and
  gives deterministic DOM-level control. Use only for a small "golden path"
  smoke set — it is the most expensive to maintain.

---

## Prerequisites (must exist before writing tests)

These are backend/infra tasks. Without them the suite cannot be automated.

### P1. A non-production target

Stand up (or point at) a **staging** API with its own database, seeded with
disposable data. Add per-app build flavors / `.env.staging` so
`API_URL` points at staging. **No test may run against
`apii.caplogdeliveries.com`.**

### P2. A test-only OTP path

On staging only, add a deterministic OTP path for whitelisted test phone
numbers so automation never waits on WhatsApp. Options, in order of preference:

1. **Static code for whitelisted numbers.** For numbers on a
   `OTP_TEST_NUMBERS` allow-list, accept a fixed code (e.g. `000000`) and skip
   the SMS/WhatsApp send. Smallest change, confined to staging config.
2. **Bind `OtpSenderInterface` to `LogOtpSender` on staging** and expose the
   issued code to the test harness through a guarded internal endpoint
   (staging-auth only) or the log the harness can read. `LogOtpSender` already
   exists for exactly this dev purpose.

This must be gated by environment so it can never ship to production.

### P3. Seed + reset fixtures

An idempotent seeder (Laravel seeder or artisan command) that creates:

- Test passenger, test rider (online-capable), test merchant, each with known
  phone + password on the OTP allow-list.
- A merchant with a known catalogue for Marketplace tests.
- Known pickup/dropoff coordinates in the operating city (Calabar/Lagos).
- A `reset` command to return staging to a clean baseline between runs.

### P4. Deterministic location

For rider "go online" and tracking, the rider client needs a controllable GPS
fix. In integration tests, inject a fake location provider; on a device/emulator
use `adb emu geo fix <lon> <lat>` **issued immediately before** the app requests
location (the Play-Store system image only surfaced the mock fix when set right
before the request).

### P5. One clean device profile

For any emulator-based run, use a **single** emulator with an 8GB+ data
partition and run **one app at a time** under test (Layer 1), or use web targets
(Layer 2b). Do not run three Android debug apps at once.

---

## Scenario catalogue (mapped to the real model)

Each scenario lists the actors and the assertion. IDs are stable for tracking.

### A. Logistics parcel dispatch (passenger ↔ rider)

| ID | Scenario | Key assertion |
| --- | --- | --- |
| L1 | Create parcel request: set pickup (Route), set destination, enter parcel details, confirm | Request created; state `pending`/searching |
| L2 | Rider online → receives offer → accepts | Offer delivered to online rider; single accept wins |
| L3 | Rider navigates to pickup → confirms pickup | State transitions `accepted → picked_up` |
| L4 | Rider delivers → confirms drop-off | State `delivered`; passenger sees completion |
| L5 | Passenger cancels before rider accepts | No fee; request closed |
| L6 | Passenger cancels after accept | Fee/penalty per business rule; rider notified |
| L7 | Rider declines / times out | Re-dispatch to next rider |
| L8 | Double-accept race (two riders) | Exactly one acceptance persists (in-flight guard) |
| L9 | No rider available | Graceful timeout + user messaging |
| L10 | Live tracking updates during transit | Poller updates position; stale data preserved on refresh failure |

### B. Marketplace order dispatch (passenger ↔ merchant ↔ rider)

| ID | Scenario | Key assertion |
| --- | --- | --- |
| M1 | Browse merchant → add items → checkout → place order | Order created; merchant notified |
| M2 | Merchant accepts → prepares → marks ready | State machine advances; timestamps recorded |
| M3 | Rider auto-assigned on "ready" → picks up at merchant | Rider offer issued; pickup confirmed |
| M4 | Rider delivers → passenger confirms receipt | Order `delivered`; history updated |
| M5 | Merchant rejects order | Full refund path; passenger notified |
| M6 | Item out of stock | Substitute/partial/cancel path; correct refund |
| M7 | Passenger cancels pre-prep vs post-prep | Full vs partial refund per rule |
| M8 | Multi-vendor / group order (observed "Multi-Vendor Primary") | Combined delivery fee; each vendor tracked |
| M9 | Double order submission (rapid tap) | One order created (idempotency) |
| M10 | Payment failure at checkout | Order not created; retry path |

### C. Slow-network resilience (all apps) — from the resilience design

| ID | Scenario | Key assertion |
| --- | --- | --- |
| N1 | GET transport failure then success | Exactly 2 attempts |
| N2 | GET 503 then success | Exactly 2 attempts |
| N3 | GET hits 30s timeout | 1 attempt, timeout `ApiException` |
| N4 | POST/PUT/DELETE/upload failure | 1 attempt only, never auto-retried |
| N5 | Refresh-with-data fails | Existing content stays; `NetworkErrorNotice` + Retry |
| N6 | Initial load fails (no data) | Skeleton → notice → Retry works |
| N7 | User-facing error strings | Exact strings from design; no raw exception/HTML |
| N8 | Rider double-accept while first in flight | Second acceptance blocked |

### D. Session / lifecycle edge cases

| ID | Scenario | Key assertion |
| --- | --- | --- |
| E1 | App backgrounded/killed mid-flow → relaunch | Active job restored |
| E2 | Rider offline (GPS/network lost) → recovers | Status reflects correctly; auto-recover |
| E3 | Location permission denied → granted | Pickup autofills after grant |
| E4 | Token/session expiry | Re-auth path, no data loss |

---

## Implementation phases

### Phase 0 — Infra (blocks everything)
1. Stand up staging API + DB (P1).
2. Add `.env.staging` / build flavor per app pointing at staging.
3. Implement env-gated test-OTP path (P2).
4. Write seeder + reset command (P3).
5. Document how to point an app build at staging.

**Exit:** a build of each app can log in against staging with a fixed OTP and
seeded credentials, no WhatsApp involved.

### Phase 1 — Layer 1 harness per app
1. Add `integration_test` (+ `patrol` if needed) to each app's `dev_dependencies`.
2. Add a networking seam: allow `ApiClient`/`ApiService` base URL + a mock
   `http.BaseClient` to be injected for tests (the resilience design already
   uses real `http.BaseClient` test implementations — reuse that approach).
3. Add a fake location provider seam for the rider app.
4. Implement the **slow-network suite (N1–N8)** first — it is self-contained,
   needs no cross-app orchestration, and directly discharges the resilience
   design's acceptance criteria.

**Exit:** `flutter test integration_test/` green per app; N1–N8 covered.

### Phase 2 — Single-actor UI flows (Layer 1)
1. Passenger: L1, L5, L6, M1, M7, M9, M10, E1, E3, E4.
2. Rider: L2–L4, L7, E2 (with injected location + seeded offers on staging).
3. Merchant: M2, M5, M6, M8 (merchant side).

**Exit:** each app's happy path + cancellations + payment/permission edges green.

### Phase 3 — Layer 2a cross-app dispatch (API orchestration)
1. Build an orchestrator (Dart test or a small Node/pytest harness) that, via
   the staging API, plays: passenger creates → rider accepts → transitions →
   completion, asserting the dispatch state machine for L1–L10 and M1–M8
   end-to-end.
2. Assert the **race conditions** (L8, M9, N8) with concurrent requests.

**Exit:** full dispatch lifecycle verified across actors on staging.

### Phase 4 — (Optional) Layer 2b golden-path web smoke
1. Build all three apps as Flutter web against staging.
2. Playwright script drives three browser contexts through one golden Logistics
   run and one golden Marketplace run.

**Exit:** a single cross-app UI smoke test runnable in CI nightly.

### Phase 5 — CI + reporting
1. Wire Phases 1–3 into CI (per-app jobs + orchestration job) against an
   ephemeral staging DB seeded/reset per run.
2. Emit JUnit/Allure results; capture screenshots on failure.
3. Nightly Phase 4 smoke.

---

## Test infrastructure details

- **Networking seam:** inject base URL + `http.BaseClient`. Mock responses drive
  N1–N8 deterministically; staging drives L/M/E flows.
- **Location seam:** rider app takes a `LocationProvider` interface; tests inject
  a fixed fix; device runs use `adb emu geo fix` right before the request.
- **Idempotency assertions (L8/M9/N8):** fire concurrent requests from the
  harness and assert exactly one write persisted.
- **Data hygiene:** every Layer 2/3 run begins with `seed:reset` so runs are
  independent and repeatable.

---

## Guardrails (non-negotiable)

- **Never run against production.** CI must fail closed if `API_URL` contains
  `apii.caplogdeliveries.com`.
- **Test-OTP and `LogOtpSender` exposure are staging-only**, environment-gated,
  and must not be shippable to production.
- **No test mutates a real user's orders or wallet.** Only seeded test accounts.
- Secrets (staging keys, VM access) stay out of the repo and out of logs.

---

## Acceptance criteria

The capability is complete when all of the following hold:

1. Each app has an `integration_test` suite that runs against staging (or mocks)
   with **no human OTP relay**.
2. The slow-network suite (N1–N8) passes and satisfies the resilience design's
   acceptance criteria.
3. Single-actor flows (Phase 2) pass for all three apps.
4. The cross-app dispatch orchestration (Phase 3) verifies L1–L10 and M1–M8
   end-to-end on staging, including the race conditions.
5. CI runs Phases 1–3 on every PR against an ephemeral, seeded staging DB and
   fails closed if pointed at production.
6. A documented runbook lets a new engineer execute the full suite from a clean
   checkout.

---

## Open questions for the team

1. Is there an existing staging/QA backend, or must one be provisioned? (The
   only non-prod artifact found was the `backend_copy` on the VM.)
2. Preferred test-OTP mechanism — static code for allow-listed numbers, or
   `LogOtpSender` + a guarded read endpoint?
3. Business rules to encode as assertions: cancellation-fee thresholds, refund
   splits (pre/post prep), re-dispatch timeout, multi-vendor fee combination.
4. Is `patrol` acceptable as a dependency for native permission dialogs, or
   should we stay on stock `integration_test`?
5. Do we want Phase 4 (web UI smoke), or is API-level cross-app orchestration
   (Phase 3) sufficient fidelity for cross-app coverage?
