# Shorebird Over-the-air (OTA) Code Updates Guide

This repository is configured for Over-the-air (OTA) Dart code and asset updates across all three Flutter applications using **[Shorebird](https://shorebird.dev)**:
- **Driver App** (`apps/driver_app`)
- **Merchant App** (`apps/merchant_app`)
- **Passenger App** (`apps/passenger_app`)

---

## 1. Overview & Architecture

### How OTA Code Push Works
1. **Base Release**: When building a new version of the app for production (Google Play, Apple App Store, or direct distribution), build it using `shorebird release`.
2. **Instant Patches**: When fixing bugs, tweaking UI, updating business logic, or modifying assets, you run `shorebird patch` instead of submitting a whole new build to app store review.
3. **Seamless Client Updates**: 
   - On app launch, `AppUpdatePrompt.triggerOtaCheck(context)` checks for patches in the background without blocking the splash screen or UI.
   - If an OTA patch is available, Shorebird downloads and stages it silently.
   - The user is notified that an update is installed, and the patch takes effect on the next restart.
   - Users can also manually check for updates in the app menu or settings screen via `OtaUpdateInfoWidget`.

### Core Components
| File Path | Description |
|---|---|
| `packages/core/lib/app_update/shorebird_update_service.dart` | Encapsulates `ShorebirdUpdater` with release/debug guards, current patch queries, download logic, and restart notifications. |
| `packages/core/lib/app_update/ota_update_info_widget.dart` | UI widget that displays current version, active patch number (e.g. `Patch #1`), and a "Check for updates" action. |
| `packages/core/lib/app_update/app_update_prompt.dart` | Unified startup hook combining native store checks (`/app-update`) with background OTA patch checks. |
| `apps/*/shorebird.yaml` | Shorebird configuration per app containing the unique `app_id` and update settings. |

---

## 2. Prerequisites & Setup

### Install Shorebird CLI
On macOS or Linux:
```bash
curl --proto '=https' --tlsv1.2 -sSf https://raw.githubusercontent.com/shorebirdtech/install/main/install.sh | bash
```
Verify the installation:
```bash
shorebird --version
shorebird doctor
```

### Authenticate
Log in to your Shorebird account (or team organization):
```bash
shorebird login
```

---

## 3. Shorebird Configuration

Each app has its own `shorebird.yaml` located at the root of the app:

| App | Configuration Path | Bundle / App ID |
|---|---|---|
| **Driver App** | `apps/driver_app/shorebird.yaml` | `com.driver.caplog` |
| **Merchant App** | `apps/merchant_app/shorebird.yaml` | `com.merchant.caplog` |
| **Passenger App** | `apps/passenger_app/shorebird.yaml` | `com.passenger.caplog` |

### Linking to Your Shorebird Account

Each app is pre-configured with a placeholder `shorebird.yaml` registered in `pubspec.yaml`. To link each app to your active Shorebird account or organization, choose one of these two options:

**Option A (Via CLI):**
Run `shorebird init --force` in each app directory:
```bash
# Driver App
cd apps/driver_app && shorebird init --force

# Merchant App
cd ../merchant_app && shorebird init --force

# Passenger App
cd ../passenger_app && shorebird init --force
```

**Option B (Via Shorebird Web Console):**
1. Go to [console.shorebird.dev](https://console.shorebird.dev) and click **Create App**.
2. Create an app for each target (Driver, Merchant, Passenger).
3. Copy the generated App ID (UUID) and paste it into the respective `app_id` field in:
   - `apps/driver_app/shorebird.yaml`
   - `apps/merchant_app/shorebird.yaml`
   - `apps/passenger_app/shorebird.yaml`

---

## 4. Creating Releases

Shorebird patches can only be delivered to devices running a Shorebird release of the same base version. Whenever you update native code (e.g. plugins, Gradle, Podfile, AndroidManifest, Info.plist), create a new release:

### Android Releases & Architecture Options

Shorebird works seamlessly across all CPU architectures (`arm64-v8a`, `armeabi-v7a`, `x86_64`).

1. **Google Play Store (Recommended - Android App Bundle `.aab`)**:
   ```bash
   shorebird release android
   ```
   - Builds an App Bundle (`.aab`).
   - Google Play automatically generates optimized per-device split APKs for each user's device architecture.
   - **Shorebird OTA patches work on all devices** installed via App Bundles.

2. **Direct APK Distribution (Sideloaded / `--artifact=apk`)**:
   - **Note**: Do *not* pass `--split-per-abi` directly to `shorebird release`.
   - **Universal APK** (contains all architectures in a single APK file):
     ```bash
     shorebird release android --artifact=apk
     ```
   - **Architecture-Specific Single APK** (e.g., `arm64` only for smaller file size):
     ```bash
     shorebird release android --artifact=apk --target-platform=android-arm64
     ```

### iOS Release
```bash
# Example: Passenger App
cd apps/passenger_app
shorebird release ios
```

---

## 5. Deploying Over-the-air (OTA) Code Patches

When you make Dart code, layout, or asset changes and want to deploy them immediately to users over the air:

### Patch Android
```bash
cd apps/driver_app
shorebird patch android
```

### Patch iOS
```bash
cd apps/passenger_app
shorebird patch ios
```

You can target specific tracks (e.g. `beta`, `staging`) if configured:
```bash
shorebird patch android --track=beta
```

---

## 6. Verifying & Monitoring Patches

1. **In App**:
   - Open the menu or settings screen in the updated app.
   - The footer displays the app version and patch number (e.g., `Caplog Rider v1.1.6 (Patch #1)`).
   - Tapping **Check for updates** triggers an immediate check and displays status feedback via SnackBar.
2. **Shorebird Console**:
   - Visit [console.shorebird.dev](https://console.shorebird.dev) to view patch delivery status, download counts, and crash reports.
3. **Rollback**:
   - If an issue is discovered with a patch, you can instantly disable or roll it back from the Shorebird Console without pushing new code.
