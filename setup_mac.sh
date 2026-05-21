#!/bin/bash
echo "🧹 Cleaning up generated files and absolute paths tied to the previous PC..."

# Remove IDE and build folders that tie the project to a specific PC
find . -name ".dart_tool" -type d -exec rm -rf {} + 2>/dev/null
find . -name "build" -type d -exec rm -rf {} + 2>/dev/null
find . -name ".flutter-plugins" -type f -delete 2>/dev/null
find . -name ".flutter-plugins-dependencies" -type f -delete 2>/dev/null
find . -name "local.properties" -type f -delete 2>/dev/null

# Clean up iOS specific dependencies that get cached using absolute paths
find ios -name "Pods" -type d -exec rm -rf {} + 2>/dev/null
find ios -name ".symlinks" -type d -exec rm -rf {} + 2>/dev/null
find ios -name "Podfile.lock" -type f -delete 2>/dev/null

echo "📦 Restoring packages for packages/core..."
cd packages/core
flutter clean
flutter pub get
cd ../..

echo "📦 Restoring packages for apps/driver_app..."
cd apps/driver_app
flutter clean
flutter pub get
cd ../..

echo "📦 Restoring packages for apps/passenger_app..."
cd apps/passenger_app
flutter clean
flutter pub get
cd ../..

echo "✅ Done! The project is now configured for this device and ready to build/run."
