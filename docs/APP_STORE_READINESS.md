# App Store Readiness

This repo is configured for local development, simulator builds, and the next release-hardening pass. Before submitting to App Store Connect, complete the product/account items below.

## Required Environment

- App Store Connect currently requires iOS/iPadOS uploads to be built with the iOS 26 SDK or later, included in Xcode 26 or later.
  - Check the active Xcode with `xcodebuild -version` and `xcodebuild -showsdks`.
  - The active SDK must show `iphoneos26.0` or newer before creating the upload archive.
  - If a newer Xcode is installed but not active, switch with `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`, adjusting the path as needed.
- Passenger iOS bundle ID: `com.passenger.caplog`; Apple team ID in the Xcode project: `56LF7GTYAN`.
- Merchant iOS bundle ID: `com.merchant.caplog`; Apple team ID in the Xcode project: `56LF7GTYAN`.
- Set `GOOGLE_MAPS_API_KEY` for native builds.
  - Android reads it from `android/local.properties` or the `GOOGLE_MAPS_API_KEY` environment variable.
  - iOS reads it from `ios/Flutter/GoogleMaps.xcconfig` or a CI-provided xcconfig override.
- Set release environment values with `--dart-define` or CI secrets. Local `.env` files are for development only and are not bundled into the passenger app.
  - `API_URL`
  - `PUSHER_KEY`
  - `PUSHER_CLUSTER`
  - `GOOGLE_CLIENT_ID`
  - `AGORA_APP_ID`
  - `FIREBASE_API_KEY`
  - `FIREBASE_APP_ID`
  - `FIREBASE_MESSAGING_SENDER_ID`
  - `FIREBASE_PROJECT_ID`
  - `FIREBASE_AUTH_DOMAIN`
  - `FIREBASE_STORAGE_BUCKET`
  - `FIREBASE_MEASUREMENT_ID`
  - `FIREBASE_VAPID_KEY` for web builds
- For web deployments, create `web/env.js` from `web/env.js.example` during deployment.

## Passenger iOS Build Checks

- Do not upload archives built with Xcode 16 / iOS 18 SDK; App Store Connect rejects them with `Validation failed (409)`.
- From `apps/passenger_app`, run `flutter pub get`.
- From `apps/passenger_app/ios`, run `pod install` whenever `Podfile.lock`, plugins, or `pubspec.lock` change.
- Verify the unsigned iOS compile with `flutter build ios --release --no-codesign`.
- For TestFlight/App Store, archive with Xcode 26+ and Apple distribution signing, then upload the IPA from Xcode Organizer, Transporter, or CI.
- Keep `aps-environment` build-configured: Debug uses `development`; Profile and Release use `production`.

## Merchant iOS Build Checks

- From `apps/merchant_app`, run `flutter pub get`.
- From `apps/merchant_app/ios`, run `pod install` whenever `Podfile.lock`, plugins, or `pubspec.lock` change.
- Provide `GOOGLE_MAPS_API_KEY` through `ios/Flutter/GoogleMaps.xcconfig` or a CI xcconfig override before testing address picking.
- Verify the unsigned iOS compile with `flutter build ios --release --no-codesign`.
- Keep merchant push notifications configured with `Runner/Runner.entitlements`: Debug uses `aps-environment=development`; Profile and Release use `aps-environment=production`.
- Keep merchant protected-resource purpose strings aligned with the shipped features:
  - Location is used only while the app is open to set or confirm the merchant business address.
  - Camera and photo library access support store profile, banner, logo, and menu item image uploads.
- Keep `BYPASS_PERMISSION_LOCATION_ALWAYS=1` enabled for `geolocator_apple` unless the merchant app intentionally adds background location behavior.
- Before uploading the merchant IPA, run `scripts/validate_merchant_ipa.sh path/to/merchant.ipa` from the repo root to confirm the IPA is `com.merchant.caplog` and contains the required location/camera purpose strings.

## Store Submission Checklist

- Use final Apple bundle IDs and Android application IDs before provisioning.
- Create release signing assets in Apple Developer and Play Console; do not commit certificates, profiles, keystores, or service-account files.
- Restrict Google Maps and Firebase browser keys by app bundle ID, SHA certificate fingerprint, and web referrer as appropriate.
- Complete App Store Connect privacy nutrition labels from the real data flows in the backend and apps.
- Verify whether app-level `PrivacyInfo.xcprivacy` files are required for collected data beyond third-party SDK manifests.
- Confirm the merchant notification permission prompt is shown at the correct moment in the product flow before relying on incoming-order alerts in production.
- Review iOS background modes. Passenger currently declares remote notifications, VoIP, and audio; keep only modes that are actively used and explainable during review.
- Review Android background location and foreground service declarations against Play Console policy requirements.
- Replace placeholder versioning with release version/build numbers for each submitted app.
- Run a physical-device smoke test for location, notifications, auth, maps, order/ride lifecycle, and offline/error states.
