# Slow-Network Resilience Design

**Status:** Approved for implementation
**Date:** 2026-08-26

## Goal

Make the passenger, driver, and merchant Flutter apps usable on slow or unreliable internet while they are online: tolerate delayed responses, retry only safe reads, preserve already-loaded information during refresh, and give users an actionable recovery path.

## Scope and non-goals

### In scope

- The shared `ApiClient` and `ApiService` networking paths used by all three apps.
- A 30-second request timeout instead of the current 15 seconds.
- One delayed retry for safe GET requests after a transport failure or HTTP 502/503/504.
- Consistent user-facing timeout and connection errors.
- Stale-content refresh behavior on the highest-use read screens.
- A missing global in-flight guard for driver ride-offer acceptance.
- Tests and builds that exercise all three apps.

### Out of scope

- Offline database persistence.
- Queuing ride, payment, order, or other mutations for later submission.
- Automatic retries for POST, PUT, DELETE, uploads, payments, ride requests, order actions, or preference updates.
- A new connectivity-monitoring dependency or persistent connectivity banner.
- Changes to backend APIs, database schema, polling intervals, or websocket behavior.
- Broad visual redesign or unrelated refactoring.

## Design principles

- A slow network is not the same as no network. The app may wait longer for a response, but it must not hide confirmed data while refreshing.
- Retry safety is determined by the operation, not by how convenient the retry is. Only GET requests are automatically retryable.
- A timeout is terminal for that request attempt. Automatically repeating a request after 30 seconds could make the user wait more than a minute without improving the result.
- Existing data is more useful than a blank loading state. Refresh errors must preserve it and explain its age.
- Existing authentication, status decoding, and response validation remain unchanged.

## Architecture

### Shared request policy

Add a focused network-policy helper under `packages/core/lib/` that is used by both `ApiClient` and `ApiService`.

The helper will:

1. Apply the caller's timeout (30 seconds by default).
2. For GET requests only, retry once after 500 ms when the request throws a `SocketException`/`http.ClientException` or returns status 502, 503, or 504.
3. Never retry `TimeoutException`, HTTP 4xx responses, or any non-GET operation.
4. Convert final timeout and transport failures into `ApiException` messages without exposing raw exception text or server HTML.
5. Leave normal response decoding and 401 handling to the existing clients.

Both clients will call the same helper for GETs and the same one-attempt error normalization for POST, PUT, DELETE, and uploads. Their public constructors and method signatures remain compatible; only the default timeout changes from 15 to 30 seconds.

The existing `Poller` remains the owner of polling cadence and its in-flight guard. It will not be changed.

### Read-state behavior

Each targeted screen will distinguish initial loading from refresh loading by whether useful data already exists:

- Initial load with no data: show the existing skeleton/spinner.
- Refresh with data: keep the existing list/cards/statistics visible and let the existing `RefreshIndicator` show progress.
- Refresh failure with data: keep the data and show a compact `NetworkErrorNotice` with a Retry action.
- Initial failure with no data: show the same notice in the empty/error state with a Retry action.

The shared `NetworkErrorNotice` will be added to `packages/core/lib/ui_primitives.dart`, use existing `AppTheme` and `SurfaceCard` tokens, expose a semantic Retry button, and support the stale-data message without adding a new dependency or color system. `DESIGN.md` will document the primitive.

### Targeted screens

Passenger app:

- `apps/passenger_app/lib/screens/merchant_list_screen.dart`
- `apps/passenger_app/lib/screens/ride_history_screen.dart`
- `apps/passenger_app/lib/screens/notifications_screen.dart`

Driver app:

- `apps/driver_app/lib/screens/dashboard_screen.dart`
- `apps/driver_app/lib/screens/earnings_screen.dart`
- `apps/driver_app/lib/screens/notifications_screen.dart`

Merchant app:

- `apps/merchant_app/lib/screens/dashboard_screen.dart`
- `apps/merchant_app/lib/screens/order_history_screen.dart`
- `apps/merchant_app/lib/screens/earnings_screen.dart`
- `apps/merchant_app/lib/screens/notifications_screen.dart`

Live ride tracking, driver navigation, merchant order queue, and merchant-order tracking already preserve state through `Poller` and are explicitly left alone.

### Mutation safety

The existing passenger ride-request and merchant order-confirmation guards remain unchanged. Driver offer acceptance will return immediately when any offer acceptance is already in flight, preventing a slow response from allowing a second offer to be accepted concurrently. No mutation will gain automatic retry behavior.

## User-facing errors

- Timeout: `The connection is taking longer than expected. Check your internet and try again.`
- Transport failure: `Unable to reach the server. Check your internet and try again.`
- Temporary server failure after the safe retry: `The service is temporarily unavailable. Please try again.`
- Refresh failure with existing data: `Couldn't refresh. Showing previously loaded information.`

The existing `userFacingError` utility may continue to handle non-network application errors. Raw `SocketException`, `ClientException`, timeout details, and HTML response bodies must not be displayed.

## Testing and verification

### Shared core tests

Use real `http.BaseClient` test implementations rather than mocking the retry helper itself. Cover:

- A GET transport failure followed by success makes exactly two attempts.
- A GET 503 followed by success makes exactly two attempts.
- A GET that reaches its timeout makes one attempt and returns the timeout `ApiException`.
- POST, PUT, DELETE, and upload failures make one attempt only.
- Both clients expose the same final timeout/transport messages.
- The `NetworkErrorNotice` renders the stale-data message and invokes Retry.

### App tests

Add representative widget/state coverage in each app proving that existing content remains visible while a refresh is loading or fails, and that the Retry action starts the load again. Add a driver acceptance-state test proving a second offer cannot be accepted while the first is pending.

### Full verification

- `flutter test --no-pub` in `packages/core`, `apps/passenger_app`, `apps/driver_app`, `apps/merchant_app`.
- `flutter analyze --no-pub` in the same four packages.
- Android debug builds for passenger, driver, and merchant apps.
- Unsigned iOS builds for passenger, driver, and merchant apps.
- `DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' git diff --check`.

No database migration, backend deployment, or production configuration change is required for this feature.

## Acceptance criteria

The design is complete when all of the following are true:

1. GET requests use the shared 30-second policy and retry at most once for the listed transient failures.
2. Mutation requests are never automatically retried.
3. A slow refresh never replaces existing useful content with a full-screen loader.
4. Every targeted screen offers a working Retry path after an initial or refresh failure.
5. Driver cannot submit a second offer acceptance while the first is pending.
6. All listed tests, analyzers, builds, and diff checks pass with no new dependency.
