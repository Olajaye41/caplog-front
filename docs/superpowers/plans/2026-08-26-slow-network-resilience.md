# Slow-Network Resilience Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended; unavailable in this session) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make all three Flutter apps tolerate slow or unreliable online connections without duplicating mutations or hiding already-loaded information.

**Architecture:** Add one platform-safe shared request policy used by `ApiClient` and `ApiService`. It gives requests a 30-second timeout, retries only safe GET transport/temporary-server failures once, and normalizes final transport errors. Add a shared retry notice and change only the identified read screens to preserve stale content during refresh; add one missing driver offer-acceptance guard.

**Tech Stack:** Dart 3.6+, Flutter, `package:http`, Flutter Test, existing `AppTheme`/`SurfaceCard` primitives.

## Global Constraints

- No offline persistence, connectivity-monitoring dependency, or queued mutation.
- GET requests retry at most once after 500 ms for transport errors or HTTP 502/503/504.
- A full request timeout is terminal and is not retried automatically.
- POST, PUT, DELETE, uploads, payments, rides, order actions, and preference updates make one attempt only.
- Preserve existing authentication, response decoding, 401 handling, polling cadence, websocket behavior, and design tokens.
- Do not expose raw socket errors, timeout details, HTML bodies, credentials, or server diagnostics in UI.
- Do not modify backend code, database schema, or unrelated screens.
- Use `DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer'` for local Flutter commands.

---

### Task 1: Add failing shared-network policy tests

**Files:**
- Create: `packages/core/test/network_request_test.dart`
- Modify: `packages/core/test/core_test.dart:25-38`

**Interfaces:**
- The tests define `getWithSafeRetry` and `executeOnce` from `packages/core/lib/network_request.dart`.
- `getWithSafeRetry` accepts a `Future<http.Response> Function()` and a `Duration timeout`.
- `executeOnce<T>` accepts a `Future<T> Function()` and a `Duration timeout`.

- [ ] **Step 1: Write the failing tests**

Create `network_request_test.dart` with these tests. The request closures are real asynchronous transports; they do not mock the policy helper:

```dart
import 'dart:async';

import 'package:core/api_exception.dart';
import 'package:core/network_request.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;

void main() {
  test('GET retries one transport failure and returns the next response', () async {
    var attempts = 0;
    final response = await getWithSafeRetry(
      timeout: const Duration(milliseconds: 50),
      request: () async {
        attempts++;
        if (attempts == 1) throw http.ClientException('connection reset');
        return http.Response('{}', 200);
      },
    );
    expect(response.statusCode, 200);
    expect(attempts, 2);
  });

  test('GET retries one temporary server response', () async {
    var attempts = 0;
    final response = await getWithSafeRetry(
      timeout: const Duration(milliseconds: 50),
      request: () async {
        attempts++;
        return http.Response('{}', attempts == 1 ? 503 : 200);
      },
    );
    expect(response.statusCode, 200);
    expect(attempts, 2);
  });

  test('GET timeout is terminal and produces a safe ApiException', () async {
    var attempts = 0;
    await expectLater(
      getWithSafeRetry(
        timeout: const Duration(milliseconds: 10),
        request: () {
          attempts++;
          return Completer<http.Response>().future;
        },
      ),
      throwsA(isA<ApiException>().having(
        (error) => error.message,
        'message',
        'The connection is taking longer than expected. Check your internet and try again.',
      )),
    );
    expect(attempts, 1);
  });

  test('one-attempt requests never retry a transport failure', () async {
    var attempts = 0;
    await expectLater(
      executeOnce<void>(
        timeout: const Duration(milliseconds: 50),
        request: () async {
          attempts++;
          throw http.ClientException('offline');
        },
      ),
      throwsA(isA<ApiException>().having(
        (error) => error.message,
        'message',
        'Unable to reach the server. Check your internet and try again.',
      )),
    );
    expect(attempts, 1);
  });
}
```

Update the existing timeout test in `core_test.dart` to expect `ApiException` with the same timeout message instead of a raw `TimeoutException`.

- [ ] **Step 2: Run the focused tests and verify RED**

```bash
cd packages/core
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' flutter test --no-pub test/network_request_test.dart test/core_test.dart
```

Expected: compilation/test failure because `network_request.dart` and its helpers do not exist yet.

- [ ] **Step 3: Commit only the test changes**

```bash
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' git add packages/core/test/network_request_test.dart packages/core/test/core_test.dart
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' git commit -m "test: define slow network request policy"
```

### Task 2: Implement the platform-safe network policy

**Files:**
- Create: `packages/core/lib/network_request.dart`
- Create: `packages/core/lib/network_error.dart`
- Create: `packages/core/lib/network_error_io.dart`
- Create: `packages/core/lib/network_error_stub.dart`

**Interfaces:**
- `getWithSafeRetry({required Future<http.Response> Function() request, required Duration timeout})` returns the final response.
- `executeOnce<T>({required Future<T> Function() request, required Duration timeout})` returns one request result without retrying.
- `isTransportError(Object error)` is private to the conditional platform adapter and recognizes `http.ClientException` plus native `SocketException`.

- [ ] **Step 1: Add the conditional transport-error adapter**

`network_error.dart` delegates to `network_error_io.dart` when `dart:io` exists and otherwise uses `network_error_stub.dart`. The IO file returns true for `http.ClientException` or `SocketException`; the stub returns true for `http.ClientException` only. This keeps web builds supported without weakening native socket handling.

- [ ] **Step 2: Implement the helper after the RED tests**

Implement `network_request.dart` with constants for the approved messages, a 500 ms delay, and `{502, 503, 504}`. `getWithSafeRetry` loops at most twice, retries only the first transport/transient response, never retries `TimeoutException`, and converts final transport failures to `ApiException`. `executeOnce<T>` applies the timeout and converts final timeout/transport failures without retrying. Non-network exceptions are rethrown.

- [ ] **Step 3: Run the focused tests and verify GREEN**

```bash
cd packages/core
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' flutter test --no-pub test/network_request_test.dart test/core_test.dart
```

Expected: all focused tests pass with exact retry counts and safe messages.

- [ ] **Step 4: Commit the helper**

```bash
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' git add packages/core/lib/network_request.dart packages/core/lib/network_error.dart packages/core/lib/network_error_io.dart packages/core/lib/network_error_stub.dart
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' git commit -m "feat: add safe slow-network request policy"
```

### Task 3: Route both shared clients through the policy

**Files:**
- Modify: `packages/core/lib/api_client.dart:1-67`
- Modify: `packages/core/lib/api_service.dart:1-75`
- Modify: `packages/core/test/network_request_test.dart`

**Interfaces:**
- `ApiClient` and `ApiService` keep their existing constructors and methods.
- Their default `timeout` changes to `const Duration(seconds: 30)`.
- GET methods call `getWithSafeRetry`; every other method calls `executeOnce` exactly once.

- [ ] **Step 1: Add client integration tests before changing clients**

Add these real-transport tests to `network_request_test.dart`:

```dart
import 'dart:typed_data';

import 'package:core/api_client.dart';
import 'package:core/api_service.dart';

test('ApiClient retries GET but not POST', () async {
  final transport = _QueuedClient([
    http.Response('{}', 503),
    http.Response('{}', 200),
  ]);
  final api = ApiClient(
    baseUrl: 'https://example.test',
    client: transport,
    timeout: const Duration(milliseconds: 50),
  );

  await api.get('/health');
  expect(transport.requests, 2);

  final failing = _ThrowingClient();
  final failingApi = ApiClient(
    baseUrl: 'https://example.test',
    client: failing,
    timeout: const Duration(milliseconds: 50),
  );
  await expectLater(failingApi.post('/write', {}), throwsA(isA<ApiException>()));
  expect(failing.requests, 1);
});

test('ApiService uses the same GET retry policy', () async {
  dotenv.loadFromString(envString: 'API_URL=https://example.test');
  final transport = _QueuedClient([
    http.Response('{}', 504),
    http.Response('{}', 200),
  ]);
  final api = ApiService(
    client: transport,
    timeout: const Duration(milliseconds: 50),
  );

  await api.get('/health');
  expect(transport.requests, 2);
});

test('ApiService upload makes one attempt on transport failure', () async {
  dotenv.loadFromString(envString: 'API_URL=https://example.test');
  final transport = _ThrowingClient();
  final api = ApiService(
    client: transport,
    timeout: const Duration(milliseconds: 50),
  );

  await expectLater(
    api.uploadFile(
      '/documents',
      bytes: Uint8List.fromList(<int>[1, 2, 3]),
      filename: 'document.jpg',
      fieldName: 'document',
    ),
    throwsA(isA<ApiException>()),
  );
  expect(transport.requests, 1);
});

class _QueuedClient extends http.BaseClient {
  _QueuedClient(this.responses);

  final List<http.Response> responses;
  var requests = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests++;
    final response = responses.removeAt(0);
    return http.StreamedResponse(
      Stream<List<int>>.value(response.bodyBytes),
      response.statusCode,
      headers: response.headers,
    );
  }
}

class _ThrowingClient extends http.BaseClient {
  var requests = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests++;
    throw http.ClientException('offline');
  }
}
```

- [ ] **Step 2: Run the integration tests and verify RED**

```bash
cd packages/core
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' flutter test --no-pub test/network_request_test.dart
```

Expected: the client integration tests fail because the clients still use direct 15-second requests.

- [ ] **Step 3: Make the minimal client changes**

Import `network_request.dart` and change each default timeout to 30 seconds. In both clients, route GET through:

```dart
final response = await getWithSafeRetry(
  request: () => _client.get(_uri(path), headers: _headers()),
  timeout: timeout,
);
return _decode(response);
```

Route POST, PUT, and DELETE through `executeOnce<http.Response>` with the existing request construction. In `ApiService.uploadFile`, route `_client.send(request)` through `executeOnce<http.StreamedResponse>` and keep uploads non-retryable.

- [ ] **Step 4: Run all core tests and verify GREEN**

```bash
cd packages/core
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' flutter test --no-pub
```

Expected: all existing and new core tests pass with no raw transport-error output.

- [ ] **Step 5: Commit the client integration**

```bash
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' git add packages/core/lib/api_client.dart packages/core/lib/api_service.dart packages/core/test/network_request_test.dart
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' git commit -m "feat: use resilient requests in shared clients"
```

### Task 4: Add the shared slow-network error notice

**Files:**
- Modify: `packages/core/lib/ui_primitives.dart:70-145`
- Create: `packages/core/test/network_error_notice_test.dart`
- Modify: `DESIGN.md:55-74`

**Interfaces:**
- `NetworkErrorNotice({required String message, required VoidCallback onRetry, bool stale = false})` is a stateless shared widget.
- It renders a `SurfaceCard` and semantic Material Retry button.
- When `stale` is true, it renders exactly `Couldn't refresh. Showing previously loaded information.` and ignores the raw error message.

- [ ] **Step 1: Write the failing widget test**

```dart
import 'package:core/ui_primitives.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('stale notice preserves the safe message and retries', (tester) async {
    var retried = false;
    await tester.pumpWidget(
      MaterialApp(
        home: NetworkErrorNotice(
          message: 'raw socket detail',
          stale: true,
          onRetry: () => retried = true,
        ),
      ),
    );

    expect(find.text("Couldn't refresh. Showing previously loaded information."), findsOneWidget);
    expect(find.text('raw socket detail'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Retry'));
    expect(retried, isTrue);
  });
}
```

- [ ] **Step 2: Run the widget test and verify RED**

```bash
cd packages/core
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' flutter test --no-pub test/network_error_notice_test.dart
```

Expected: compilation failure because `NetworkErrorNotice` does not exist.

- [ ] **Step 3: Implement the widget with existing design tokens**

Add `NetworkErrorNotice` after `SurfaceCard`. Use `SurfaceCard`, `AppTheme.error`, a readable `Text`, and:

```dart
TextButton.icon(
  onPressed: onRetry,
  icon: const Icon(Icons.refresh_rounded),
  label: const Text('Retry'),
)
```

Wrap the button in `Semantics(button: true, label: 'Retry', child: ...)`. For `stale: true`, use the exact stale-data copy from the spec. Do not add new colors, fonts, shadows, or dependencies.

- [ ] **Step 4: Update the design contract and verify GREEN**

Document the primitive in `DESIGN.md`, then run the focused widget test and full core suite. Expected: both pass.

- [ ] **Step 5: Commit the primitive**

```bash
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' git add packages/core/lib/ui_primitives.dart packages/core/test/network_error_notice_test.dart DESIGN.md
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' git commit -m "feat: add shared network error notice"
```

### Task 5: Preserve stale content in the passenger app

**Files:**
- Modify: `apps/passenger_app/lib/screens/merchant_list_screen.dart`
- Modify: `apps/passenger_app/lib/screens/ride_history_screen.dart`
- Modify: `apps/passenger_app/lib/screens/notifications_screen.dart`
- Modify: `apps/passenger_app/test/widget_test.dart`

**Interfaces:**
- Existing screen constructors and routes remain unchanged.
- Each load method keeps its last successful data when a refresh fails.
- Initial loaders are shown only when the relevant data collection is empty.

- [ ] **Step 1: Add the passenger state regression test**

Extend `apps/passenger_app/test/widget_test.dart` with a widget test that builds `NetworkErrorNotice(stale: true)` beside a seeded “Previously loaded ride” child, taps Retry, and asserts both the child and Retry callback remain available. This is the shared state contract consumed by all three passenger screens.

- [ ] **Step 2: Run the passenger test and verify the notice contract remains GREEN**

```bash
cd apps/passenger_app
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' flutter test --no-pub
```

Expected: the new test passes because Task 4 supplies the shared notice; the screen changes in the next step are then verified through analyzer, full app tests, and the final build matrix.

- [ ] **Step 3: Update the three screen states minimally**

For merchant list, add a nullable `_error`, clear only `_error` at the start of `_fetchMerchants`, set it from `userFacingError(e)` in `catch`, and leave `_merchants` untouched. Render the shimmer only for `_loading && _merchants.isEmpty`; render `NetworkErrorNotice(stale: _merchants.isNotEmpty, onRetry: ...)` above the existing grid when an error exists.

For ride history and notifications, keep their existing collections on refresh failure, change the full loader condition to `loading && collection.isEmpty`, and replace inline error text with `NetworkErrorNotice` using `stale: collection.isNotEmpty` and the existing load method as Retry callback.

- [ ] **Step 4: Run passenger tests and analyzer**

```bash
cd apps/passenger_app
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' flutter test --no-pub
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' flutter analyze --no-pub
```

Expected: all tests pass and analyzer reports no issues.

- [ ] **Step 5: Commit the passenger changes**

```bash
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' git add apps/passenger_app/lib/screens/merchant_list_screen.dart apps/passenger_app/lib/screens/ride_history_screen.dart apps/passenger_app/lib/screens/notifications_screen.dart apps/passenger_app/test/widget_test.dart
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' git commit -m "feat: preserve passenger data during refresh"
```

### Task 6: Preserve stale content and guard driver acceptance

**Files:**
- Modify: `apps/driver_app/lib/screens/dashboard_screen.dart`
- Modify: `apps/driver_app/lib/screens/earnings_screen.dart`
- Modify: `apps/driver_app/lib/screens/notifications_screen.dart`
- Modify: `apps/driver_app/test/widget_test.dart`

**Interfaces:**
- Driver dashboard offer acceptance returns immediately if `_acceptingId != null`.
- Driver statistics gain one `_hasLoadedStats` boolean solely to distinguish initial loading from refresh loading.
- Existing offer/stat/earnings/notification data is never cleared by a failed refresh.

- [ ] **Step 1: Add the driver acceptance regression test**

Add a focused test fixture for the acceptance guard. It must invoke the acceptance callback twice while the first future is pending, then assert the transport receives one request. Use a real `ApiClient` with a queued `http.BaseClient`; do not test a mock guard in isolation.

- [ ] **Step 2: Run the driver test and verify RED**

```bash
cd apps/driver_app
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' flutter test --no-pub
```

Expected: the new test fails because `_acceptOffer` currently allows another offer while `_acceptingId` is non-null.

- [ ] **Step 3: Implement the minimal driver changes**

Add `if (_acceptingId != null) return;` as the first executable line of `_acceptOffer`.

Change dashboard offers to show the full loader only when `_loadingOffers && _offers.isEmpty`; on refresh failure preserve `_offers` and report a stale notice when it is non-empty. Add `_hasLoadedStats`, set it after a successful stats response, and show the stats loader only when `_loadingStats && !_hasLoadedStats`.

Apply the same collection-preserving loader/error pattern to earnings and notifications. Keep the existing offer ringtone behavior for the last successful offer list and do not alter polling cadence.

- [ ] **Step 4: Run driver tests and analyzer**

```bash
cd apps/driver_app
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' flutter test --no-pub
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' flutter analyze --no-pub
```

Expected: all tests pass and analyzer reports no issues.

- [ ] **Step 5: Commit the driver changes**

```bash
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' git add apps/driver_app/lib/screens/dashboard_screen.dart apps/driver_app/lib/screens/earnings_screen.dart apps/driver_app/lib/screens/notifications_screen.dart apps/driver_app/test/widget_test.dart
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' git commit -m "feat: preserve driver data on slow refresh"
```

### Task 7: Preserve stale content in the merchant app

**Files:**
- Modify: `apps/merchant_app/lib/screens/dashboard_screen.dart`
- Modify: `apps/merchant_app/lib/screens/order_history_screen.dart`
- Modify: `apps/merchant_app/lib/screens/earnings_screen.dart`
- Modify: `apps/merchant_app/lib/screens/notifications_screen.dart`
- Modify: `apps/merchant_app/test/widget_test.dart`

**Interfaces:**
- Merchant dashboard uses `_stats != null` to distinguish loaded statistics from its initial state.
- Merchant earnings gains one `_hasLoaded` boolean because zero-valued earnings are valid data.
- Merchant order history and notifications preserve their existing collections across refresh errors.

- [ ] **Step 1: Add merchant stale-content regression coverage**

Extend `apps/merchant_app/test/widget_test.dart` with a widget test that renders a seeded order/stat child beside `NetworkErrorNotice(stale: true)`, taps Retry, and asserts the seeded content remains present.

- [ ] **Step 2: Run merchant tests and verify the notice contract remains GREEN**

```bash
cd apps/merchant_app
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' flutter test --no-pub
```

Expected: the new test passes because Task 4 supplies the shared notice; the screen changes in the next step are then verified through analyzer, full app tests, and the final build matrix.

- [ ] **Step 3: Apply the existing-data state pattern**

For dashboard, use `_loadingStats && _stats == null` for the initial loader and retain `_stats` on errors. For order history, use `_loading && _orders.isEmpty`. For earnings, add `_hasLoaded` and use `_loading && !_hasLoaded`. For notifications, use `_loading && _notifications.isEmpty`.

Each error state must render `NetworkErrorNotice` with `stale: true` when data exists and the existing load method as Retry callback. Do not change order-queue polling or its existing confirmation guard.

- [ ] **Step 4: Run merchant tests and analyzer**

```bash
cd apps/merchant_app
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' flutter test --no-pub
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' flutter analyze --no-pub
```

Expected: all tests pass and analyzer reports no issues.

- [ ] **Step 5: Commit the merchant changes**

```bash
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' git add apps/merchant_app/lib/screens/dashboard_screen.dart apps/merchant_app/lib/screens/order_history_screen.dart apps/merchant_app/lib/screens/earnings_screen.dart apps/merchant_app/lib/screens/notifications_screen.dart apps/merchant_app/test/widget_test.dart
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' git commit -m "feat: preserve merchant data during refresh"
```

### Task 8: Run the complete QA matrix

**Files:**
- No source changes; verify all files modified in Tasks 1–7.

**Interfaces:**
- No public API changes beyond the internal shared helper and shared widget.

- [ ] **Step 1: Run all unit/widget tests**

```bash
for qa_dir in packages/core apps/passenger_app apps/driver_app apps/merchant_app; do
  cd "/Users/danson-g/caplog-front/$qa_dir"
  DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' flutter test --no-pub
  cd /Users/danson-g/caplog-front
done
```

Expected: every package reports all tests passed.

- [ ] **Step 2: Run all analyzers**

```bash
for qa_dir in packages/core apps/passenger_app apps/driver_app apps/merchant_app; do
  cd "/Users/danson-g/caplog-front/$qa_dir"
  DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' flutter analyze --no-pub
  cd /Users/danson-g/caplog-front
done
```

Expected: `No issues found!` for all four packages.

- [ ] **Step 3: Build Android debug artifacts**

```bash
for app_dir in passenger_app driver_app merchant_app; do
  cd "/Users/danson-g/caplog-front/apps/$app_dir"
  DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' flutter build apk --debug --no-pub
  cd /Users/danson-g/caplog-front
done
```

Expected: each app produces `build/app/outputs/flutter-apk/app-debug.apk`.

- [ ] **Step 4: Build unsigned iOS artifacts**

```bash
for app_dir in passenger_app driver_app merchant_app; do
  cd "/Users/danson-g/caplog-front/apps/$app_dir"
  DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' flutter build ios --release --no-codesign --no-pub
  cd /Users/danson-g/caplog-front
done
```

Expected: each app produces `build/ios/iphoneos/Runner.app` without UIScene or analyzer errors.

- [ ] **Step 5: Check the final diff**

```bash
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' git diff --check
DEVELOPER_DIR='/Applications/Xcode 2.app/Contents/Developer' git status --short
```

Expected: no whitespace errors; only intended slow-network files are part of the implementation commits. Existing unrelated worktree changes remain untouched.
