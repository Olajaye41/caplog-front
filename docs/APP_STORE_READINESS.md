# App Store Readiness

This repo is configured for local development, simulator builds, and the next release-hardening pass. Before submitting to App Store Connect, complete the product/account items below.

## Required Environment

- Set `GOOGLE_MAPS_API_KEY` for native builds.
  - Android reads it from `android/local.properties` or the `GOOGLE_MAPS_API_KEY` environment variable.
  - iOS reads it from `ios/Flutter/GoogleMaps.xcconfig` or a CI-provided xcconfig override.
- Set Firebase values with `--dart-define` or CI secrets:
  - `FIREBASE_API_KEY`
  - `FIREBASE_APP_ID`
  - `FIREBASE_MESSAGING_SENDER_ID`
  - `FIREBASE_PROJECT_ID`
  - `FIREBASE_AUTH_DOMAIN`
  - `FIREBASE_STORAGE_BUCKET`
  - `FIREBASE_MEASUREMENT_ID`
- For web deployments, create `web/env.js` from `web/env.js.example` during deployment.

## Store Submission Checklist

- Use final Apple bundle IDs and Android application IDs before provisioning.
- Create release signing assets in Apple Developer and Play Console; do not commit certificates, profiles, keystores, or service-account files.
- Restrict Google Maps and Firebase browser keys by app bundle ID, SHA certificate fingerprint, and web referrer as appropriate.
- Complete App Store Connect privacy nutrition labels from the real data flows in the backend and apps.
- Verify whether app-level `PrivacyInfo.xcprivacy` files are required for collected data beyond third-party SDK manifests.
- Review iOS background modes. Passenger and driver currently declare location-related modes; keep only modes that are actively used and explainable during review.
- Review Android background location and foreground service declarations against Play Console policy requirements.
- Replace placeholder versioning with release version/build numbers for each submitted app.
- Run a physical-device smoke test for location, notifications, auth, maps, order/ride lifecycle, and offline/error states.
