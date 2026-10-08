# Caplog Production Remediation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Close the remaining backend-copy, dependency, mobile reliability, test coverage, artifact, and host-hardening findings without changing business data or unrelated application behavior.

**Architecture:** Treat `/var/www/backend` as the verified source for audited Laravel security behavior, but stage all synchronization and dependency changes in temporary copies before touching live directories. Add regression tests before copying implementations, deploy with code/database rollback artifacts, and verify both public virtual hosts after migration. Apply local Flutter fixes surgically in the existing worktree because it contains user-owned uncommitted changes that must be preserved.

**Tech Stack:** Laravel 10/PHP 8.3/MySQL/Nginx/systemd/Composer; Flutter/Dart/http/flutter_secure_storage.

## Global Constraints

- Back up `/var/www/backend_copy` code and its `caplog_production` database before any remote mutation.
- Do not copy `.env`, package-provider integrations, or unrelated admin/package code between backends.
- Preserve business data; the only authorized database mutations are reviewed migrations and migration-table records.
- Write or import a failing regression test before each behavior change, then run the focused test green before the full suite.
- Do not disable password/root SSH access until an alternate key is verified from this workstation in a second session.
- Do not commit the dirty local worktree; report the exact diff and leave commit decisions to the user.

---

### Task 1: Create rollback points and an isolated remote staging tree

**Files:**
- Create remotely: `/var/backups/caplog/code/backend_copy_${caplog_stamp}.tar.gz`
- Create remotely: `/var/backups/caplog/database/caplog_production_${caplog_stamp}_pre-remediation.sql.gz`
- Create remotely: `/tmp/caplog-backend-copy-stage-${caplog_stamp}/`

**Interfaces:**
- Consumes: current live `/var/www/backend_copy` and Laravel database configuration.
- Produces: integrity-checked rollback archives and a non-live test target.

- [ ] **Step 1: Record current database migration state and public HTTP status**

```bash
cd /var/www/backend_copy
php artisan migrate:status --no-ansi
curl -sS -o /dev/null -w '%{http_code}\n' https://test.caplogdeliveries.com/admin/login
curl -sS -o /dev/null -w '%{http_code}\n' https://apii.caplogdeliveries.com/
```

- [ ] **Step 2: Create code and database backups**

```bash
install -d -m 0700 /var/backups/caplog/code /var/backups/caplog/database
caplog_stamp=$(date -u +%Y%m%dT%H%M%SZ)
tar --exclude=vendor --exclude=storage/logs --exclude=storage/framework/cache -czf "/var/backups/caplog/code/backend_copy_${caplog_stamp}.tar.gz" -C /var/www backend_copy
mysqldump --protocol=socket --single-transaction --quick --routines --triggers caplog_production | gzip -9 > "/var/backups/caplog/database/caplog_production_${caplog_stamp}_pre-remediation.sql.gz"
gzip -t "/var/backups/caplog/code/backend_copy_${caplog_stamp}.tar.gz"
gzip -t "/var/backups/caplog/database/caplog_production_${caplog_stamp}_pre-remediation.sql.gz"
```

- [ ] **Step 3: Create the staging tree without secrets or runtime state changes**

```bash
cp -a /var/www/backend_copy "/tmp/caplog-backend-copy-stage-${caplog_stamp}"
```

Expected: live code and database remain unchanged; both gzip integrity checks exit 0.

### Task 2: Add backend-copy security regression coverage (RED)

**Files:**
- Create remotely in stage: `tests/Feature/SecurityHardeningTest.php` from the verified primary test.
- Modify remotely in stage: `tests/Feature/RideFlowReliabilityTest.php` by merging the primary security cases while retaining package-provider tests.

**Interfaces:**
- Consumes: verified tests from `/var/www/backend/tests/Feature`.
- Produces: coverage for OTP rejection, sensitive serialization, notification role/read isolation, communications authorization, payment reference validation, nearby-driver privacy, SOS ownership, and merchant idempotency.

- [ ] **Step 1: Copy the security test and merge non-duplicated ride cases into the stage**

```bash
cp /var/www/backend/tests/Feature/SecurityHardeningTest.php "/tmp/caplog-backend-copy-stage-${caplog_stamp}/tests/Feature/SecurityHardeningTest.php"
```

- [ ] **Step 2: Run focused tests and verify they fail for the expected vulnerable behavior**

```bash
cd "/tmp/caplog-backend-copy-stage-${caplog_stamp}"
php artisan test tests/Feature/SecurityHardeningTest.php --no-ansi
php artisan test --filter='unrelated user|nearby|sos|paystack|idempotent' --no-ansi
```

Expected: failures demonstrate the production OTP bypass, role spoofing/read mutation, missing model hiding, participant authorization, privacy, SOS, or payment gaps—not bootstrap or database configuration errors.

### Task 3: Synchronize only audited Laravel security behavior (GREEN)

**Files:**
- Modify remotely in stage: `app/Http/Controllers/{AuthController,CommunicationController,DriverOtpController,DriverRideController,ForgotPasswordController,NotificationController,PassengerOtpController,PassengerRideController,RidePaymentController,SosController}.php`
- Modify remotely in stage: `app/Services/{FcmService,MerchantOrderDispatcher,RidePaymentService}.php`
- Modify remotely in stage: `app/Models/{Driver,Merchant,Ride}.php`
- Modify remotely in stage: `config/{cors,sanctum,session}.php`
- Create remotely in stage: `database/migrations/2026_08_25_000001_harden_payment_idempotency.php`

**Interfaces:**
- Consumes: matching verified files in `/var/www/backend`.
- Produces: the same audited security invariants in `backend_copy`, without changing `.env`, `config/services.php`, or package-provider code.

- [ ] **Step 1: Copy the exact audited files from primary into stage**

```bash
for caplog_path in app/Http/Controllers/AuthController.php app/Http/Controllers/CommunicationController.php app/Http/Controllers/DriverOtpController.php app/Http/Controllers/DriverRideController.php app/Http/Controllers/ForgotPasswordController.php app/Http/Controllers/NotificationController.php app/Http/Controllers/PassengerOtpController.php app/Http/Controllers/PassengerRideController.php app/Http/Controllers/RidePaymentController.php app/Http/Controllers/SosController.php app/Services/FcmService.php app/Services/MerchantOrderDispatcher.php app/Services/RidePaymentService.php app/Models/Driver.php app/Models/Merchant.php app/Models/Ride.php config/cors.php config/sanctum.php config/session.php database/migrations/2026_08_25_000001_harden_payment_idempotency.php; do cp "/var/www/backend/$caplog_path" "/tmp/caplog-backend-copy-stage-${caplog_stamp}/$caplog_path"; done
```

- [ ] **Step 2: Verify syntax and route compatibility**

```bash
find app config database/migrations -name '*.php' -print0 | xargs -0 -n1 php -l
php artisan route:list --no-ansi
```

- [ ] **Step 3: Run focused security tests green, then the full stage suite**

```bash
php artisan test tests/Feature/SecurityHardeningTest.php --no-ansi
php artisan test --no-ansi
```

Expected: all imported security cases and all existing package-provider cases pass.

### Task 4: Update vulnerable Composer dependencies in staging

**Files:**
- Modify remotely in stage: `composer.json` only if a supported major-version constraint is required.
- Modify remotely in stage: `composer.lock`
- Replace remotely in stage: `vendor/` through Composer.

**Interfaces:**
- Consumes: live Composer constraints plus official Laravel upgrade guidance.
- Produces: a lockfile with zero production security advisories or a documented package-level blocker.

- [ ] **Step 1: Resolve all patches allowed by current constraints**

```bash
cd "/tmp/caplog-backend-copy-stage-${caplog_stamp}"
COMPOSER_ALLOW_SUPERUSER=1 composer update --with-all-dependencies --no-interaction
COMPOSER_ALLOW_SUPERUSER=1 composer audit --locked --no-dev --format=summary --no-interaction
```

- [ ] **Step 2: If Laravel 10 is the remaining blocker, apply only the official Laravel 11/12 upgrade-guide changes required by this application**

```bash
COMPOSER_ALLOW_SUPERUSER=1 composer update --with-all-dependencies --no-interaction
php artisan about --only=environment --no-ansi
php artisan test --no-ansi
```

- [ ] **Step 3: Verify dependency and application health**

```bash
COMPOSER_ALLOW_SUPERUSER=1 composer validate --strict --no-interaction
COMPOSER_ALLOW_SUPERUSER=1 composer audit --locked --no-dev --format=summary --no-interaction
php artisan test --no-ansi
```

Expected: Composer validation passes, production advisory count is zero, and the full suite passes. Stop rather than deploy if a supported upgrade requires application changes outside this plan.

### Task 5: Deploy backend-copy remediation and migrate safely

**Files:**
- Modify remotely: the staged audited files, `composer.json`, `composer.lock`, and `vendor/` under `/var/www/backend_copy`.
- Create remotely: `/etc/systemd/system/caplog-queue-copy.service` only if no existing worker consumes the copy database queue.

**Interfaces:**
- Consumes: fully green staging tree and rollback archives.
- Produces: hardened public backend-copy hosts with applied migrations and active queue processing.

- [ ] **Step 1: Put only backend-copy into maintenance mode and deploy staged files**

```bash
cd /var/www/backend_copy
caplog_maintenance_secret=$(openssl rand -hex 24)
php artisan down --retry=30 --secret="$caplog_maintenance_secret"
rsync -a --delete --exclude=.env --exclude=storage --exclude=config/services.php "/tmp/caplog-backend-copy-stage-${caplog_stamp}/" /var/www/backend_copy/
```

- [ ] **Step 2: Apply migration and rebuild caches**

```bash
COMPOSER_ALLOW_SUPERUSER=1 composer install --no-dev --optimize-autoloader --no-interaction
php artisan migrate --force --no-ansi
php artisan optimize:clear --no-ansi
php artisan config:cache --no-ansi
php artisan route:cache --no-ansi
chown -R www-data:www-data storage bootstrap/cache
find storage bootstrap/cache -type d -exec chmod 0775 {} +
find storage bootstrap/cache -type f -exec chmod 0664 {} +
php artisan up
```

- [ ] **Step 3: Run post-deploy verification**

```bash
php artisan test --no-ansi
php artisan migrate:status --no-ansi
curl -sS -o /dev/null -w '%{http_code}\n' https://test.caplogdeliveries.com/admin/login
curl -sS -o /dev/null -w '%{http_code}\n' https://apii.caplogdeliveries.com/
```

Expected: all tests pass, no migration is pending, and both public hosts return their expected successful status.

### Task 6: Apply the audited dependency lock to primary

**Files:**
- Modify remotely: `/var/www/backend/composer.json`, `/var/www/backend/composer.lock`, and `/var/www/backend/vendor/`.

**Interfaces:**
- Consumes: the green dependency set from Task 4.
- Produces: identical secure dependency versions on both backends.

- [ ] **Step 1: Back up primary code and copy only Composer manifests from the green stage**

```bash
tar --exclude=vendor --exclude=storage/logs -czf "/var/backups/caplog/code/backend_${caplog_stamp}_pre-dependencies.tar.gz" -C /var/www backend
cp "/tmp/caplog-backend-copy-stage-${caplog_stamp}/composer.json" /var/www/backend/composer.json
cp "/tmp/caplog-backend-copy-stage-${caplog_stamp}/composer.lock" /var/www/backend/composer.lock
```

- [ ] **Step 2: Install and verify primary**

```bash
cd /var/www/backend
COMPOSER_ALLOW_SUPERUSER=1 composer install --no-dev --optimize-autoloader --no-interaction
php artisan optimize:clear --no-ansi
php artisan config:cache --no-ansi
php artisan route:cache --no-ansi
systemctl restart caplog-queue.service
php artisan test --no-ansi
COMPOSER_ALLOW_SUPERUSER=1 composer audit --locked --no-dev --format=summary --no-interaction
```

Expected: full tests pass, queue is active, and production advisory count is zero.

### Task 7: Close local API hardening gaps using TDD

**Files:**
- Modify: `packages/core/test/core_test.dart`
- Modify: `packages/core/lib/api_client.dart`
- Modify: `packages/core/lib/api_service.dart`

**Interfaces:**
- Consumes: `ApiClient`, `ApiService`, and `AuthRepository`.
- Produces: awaited unauthorized cleanup and sanitized, consistent response exceptions.

- [ ] **Step 1: Add failing tests**

```dart
test('unauthorized responses wait for persisted token deletion', () async {
  final deletionStarted = Completer<void>();
  final releaseDeletion = Completer<void>();
  final storage = _DelayedSecureStorage(deletionStarted, releaseDeletion);
  await AuthRepository.instance.init(secureStorage: storage);
  await AuthRepository.instance.saveAuth('persisted-token', null);
  final api = ApiClient(
    baseUrl: 'https://example.test',
    client: _StaticClient(http.Response('{"message":"Unauthorized"}', 401)),
  );

  var completed = false;
  final request = api.get('/private').whenComplete(() => completed = true);
  await deletionStarted.future;
  expect(completed, isFalse);
  releaseDeletion.complete();
  await expectLater(request, throwsException);
  expect(await storage.read(key: 'auth_token'), isNull);
});

test('api service does not expose a non-json response body', () async {
  final service = ApiService(
    client: _StaticClient(http.Response('<html>sentinel-secret</html>', 500)),
  );
  await expectLater(
    service.get('health'),
    throwsA(
      isA<ApiException>()
          .having((error) => error.message, 'message', 'Invalid response from server')
          .having((error) => error.toString(), 'public text', isNot(contains('sentinel-secret'))),
    ),
  );
});
```

- [ ] **Step 2: Run focused tests RED**

```bash
cd packages/core
flutter test test/core_test.dart
```

- [ ] **Step 3: Make decoding asynchronous and use `ApiException` without raw bodies**

```dart
Future<dynamic> _decode(http.Response response) async {
  if (response.statusCode == 401) {
    await AuthRepository.instance.clear();
    AuthRepository.instance.onUnauthorized?.call();
  }
  throw ApiException('Invalid response from server');
}
```

- [ ] **Step 4: Run focused and full core tests GREEN**

```bash
flutter test test/core_test.dart
flutter test
flutter analyze
```

Expected: tests pass and core analyzer reports no issues.

### Task 8: Remove Flutter analyzer findings surgically

**Files:**
- Modify only files named by `flutter analyze` under `apps/passenger_app/lib`, `apps/driver_app/lib`, and `apps/merchant_app/lib`.

**Interfaces:**
- Consumes: current analyzer diagnostics.
- Produces: zero analyzer errors, warnings, or informational diagnostics without visual or business-flow changes.

- [ ] **Step 1: Apply analyzer-supported mechanical fixes and inspect the diff**

```bash
for app in apps/passenger_app apps/driver_app apps/merchant_app; do (cd "$app" && dart fix --apply); done
git diff --stat
```

- [ ] **Step 2: Manually fix remaining unused declarations, impossible null comparisons, unreachable cases, and async-context guards one diagnostic at a time**

```dart
if (!context.mounted) return;
```

- [ ] **Step 3: Verify every app**

```bash
for app in apps/passenger_app apps/driver_app apps/merchant_app; do (cd "$app" && flutter analyze && flutter test); done
```

Expected: all three analyzers exit 0 with `No issues found!` and all tests pass.

### Task 9: Remove audit artifacts and verify permissions

**Files:**
- Remove remotely only: AppleDouble `._*`, `*.orig`, and audited `*.bak*` code artifacts under both backend trees after code archives exist.

**Interfaces:**
- Consumes: verified code backups from Tasks 1 and 6.
- Produces: clean test discovery and no duplicate source artifacts.

- [ ] **Step 1: Enumerate exact artifact targets and confirm each is covered by a backup**

```bash
find /var/www/backend /var/www/backend_copy -type f \( -name '._*' -o -name '*.bak*' -o -name '*.orig' \) -print
```

- [ ] **Step 2: Remove only the enumerated files and verify permissions**

```bash
find /var/www/backend /var/www/backend_copy -type f \( -name '._*' -o -name '*.bak*' -o -name '*.orig' \) -delete
find /var/www/backend /var/www/backend_copy -xdev -type f -perm -0002 -print
```

Expected: artifact search and world-writable-file search return no paths; full backend tests emit no discovery warning.

### Task 10: Harden SSH only after alternate access verification

**Files:**
- Modify remotely only after key verification: `/etc/ssh/sshd_config.d/99-caplog-hardening.conf`

**Interfaces:**
- Consumes: existing `/root/.ssh/authorized_keys` and a matching local private key.
- Produces: key-only administrative access with root password login disabled.

- [ ] **Step 1: Compare key fingerprints and open a second key-authenticated SSH session**

```bash
ssh-keygen -lf /root/.ssh/authorized_keys
ssh -o PasswordAuthentication=no root@76.13.252.47 true
```

- [ ] **Step 2: If and only if Step 1 succeeds, install hardening and reload SSH**

```text
PermitRootLogin prohibit-password
PasswordAuthentication no
PubkeyAuthentication yes
```

```bash
sshd -t
systemctl reload ssh
ssh -o PasswordAuthentication=no root@76.13.252.47 true
sshd -T | grep -E '^(passwordauthentication|permitrootlogin) '
```

Expected: the second key-authenticated session remains usable, password authentication is `no`, and root login is `prohibit-password`. If no local key matches, leave SSH unchanged and request the user's public key rather than risk lockout.

### Task 11: Final verification gate

**Files:**
- No additional changes.

**Interfaces:**
- Consumes: all previous task outputs.
- Produces: evidence-backed closure report and explicit external credential/off-host-backup blockers.

- [ ] **Step 1: Run complete backend gates**

```bash
for d in /var/www/backend /var/www/backend_copy; do cd "$d"; php artisan test --no-ansi; php artisan migrate:status --no-ansi; COMPOSER_ALLOW_SUPERUSER=1 composer audit --locked --no-dev --format=summary --no-interaction; done
systemctl is-active caplog-queue.service
systemctl is-active caplog-queue-copy.service
```

- [ ] **Step 2: Run complete local gates**

```bash
cd packages/core && flutter analyze && flutter test
for app in apps/passenger_app apps/driver_app apps/merchant_app; do (cd "$app" && flutter analyze && flutter test); done
git diff --check
git status --short
```

- [ ] **Step 3: Re-run public and configuration checks**

```bash
curl -sS -o /dev/null -w '%{http_code}\n' https://test.caplogdeliveries.com/admin/login
curl -sS -o /dev/null -w '%{http_code}\n' https://apii.caplogdeliveries.com/
curl -sS -o /dev/null -w '%{http_code}\n' https://admin.caplogdeliveries.com/.env
```

Expected: all automated gates pass, both backends have no pending migration/advisory, queue services are active, public hosts are healthy, and the environment file remains blocked.
