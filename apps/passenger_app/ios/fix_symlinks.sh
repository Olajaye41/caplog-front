#!/bin/bash
# fix_symlinks_local.sh — Build .symlinks on local disk, then copy to VMware share.
# Usage: bash fix_symlinks_local.sh <app_ios_dir>
#   e.g. bash fix_symlinks_local.sh "/Volumes/VMware Shared Folders/dashboard/logistics/apps/passenger_app/ios"

set -e

IOS_DIR="${1:?Usage: $0 <app_ios_dir>}"
APP_DIR="$(dirname "$IOS_DIR")"
PLUGINS_FILE="$APP_DIR/.flutter-plugins"
XCCONFIG="$IOS_DIR/Flutter/Generated.xcconfig"

# Use a local temp directory on the real Mac filesystem
LOCAL_BUILD="/tmp/flutter_symlinks_build_$$"
rm -rf "$LOCAL_BUILD"
mkdir -p "$LOCAL_BUILD/plugins"

echo "=== Building .symlinks locally at $LOCAL_BUILD ==="

# ── 1. Read FLUTTER_ROOT from Generated.xcconfig ────────────────────────
FLUTTER_ROOT=""
if [ -f "$XCCONFIG" ]; then
  FLUTTER_ROOT=$(grep '^FLUTTER_ROOT=' "$XCCONFIG" | cut -d= -f2)
fi
if [ -z "$FLUTTER_ROOT" ]; then
  FLUTTER_BIN=$(which flutter 2>/dev/null || true)
  if [ -n "$FLUTTER_BIN" ]; then
    FLUTTER_ROOT="$(cd "$(dirname "$(dirname "$FLUTTER_BIN")")" && pwd)"
  fi
fi
echo "Flutter root: $FLUTTER_ROOT"

# ── 2. Copy each plugin from .flutter-plugins ───────────────────────────
if [ ! -f "$PLUGINS_FILE" ]; then
  echo "ERROR: $PLUGINS_FILE not found. Run 'flutter pub get' first."
  exit 1
fi

COUNT=0
while IFS='=' read -r name path; do
  # Skip comments and blank lines
  [[ "$name" =~ ^#.* ]] && continue
  [[ -z "$name" ]] && continue

  # Trim trailing slash and whitespace
  path="${path%/}"
  path="${path%"${path##*[![:space:]]}"}"

  if [ ! -d "$path" ]; then
    echo "  SKIP $name (not found: $path)"
    continue
  fi

  # Only copy if the plugin has an ios directory (relevant for pod install)
  if [ -d "$path/ios" ] || [ -d "$path/darwin" ]; then
    echo "  COPY $name"
    cp -R "$path" "$LOCAL_BUILD/plugins/$name"
    COUNT=$((COUNT + 1))
  else
    echo "  SKIP $name (no ios/ or darwin/ directory)"
  fi
done < "$PLUGINS_FILE"

# ── 3. Create flutter SDK symlink (just the ios engine bits) ─────────────
if [ -n "$FLUTTER_ROOT" ] && [ -d "$FLUTTER_ROOT" ]; then
  echo "  LINK flutter SDK"
  # We need the full SDK accessible, but only need a reference
  # Create a marker directory; the Podfile resolves FLUTTER_ROOT from xcconfig
  mkdir -p "$LOCAL_BUILD/flutter"
  # Copy just the ios-podhelper and engine files CocoaPods needs
  if [ -d "$FLUTTER_ROOT/packages/flutter_tools" ]; then
    mkdir -p "$LOCAL_BUILD/flutter/packages"
    cp -R "$FLUTTER_ROOT/packages/flutter_tools" "$LOCAL_BUILD/flutter/packages/"
  fi
fi

echo ""
echo "=== Built $COUNT iOS plugins locally. Now copying to VMware share... ==="

# ── 4. Remove old .symlinks and copy from local ─────────────────────────
rm -rf "$IOS_DIR/.symlinks" 2>/dev/null || true
cp -R "$LOCAL_BUILD" "$IOS_DIR/.symlinks"

echo "=== Verifying ==="
ls "$IOS_DIR/.symlinks/plugins/" | head -20
FINAL_COUNT=$(ls -1 "$IOS_DIR/.symlinks/plugins/" 2>/dev/null | wc -l | tr -d ' ')
echo ""
echo "=== Done! $FINAL_COUNT plugins in .symlinks/plugins/ ==="

# Cleanup local build
rm -rf "$LOCAL_BUILD"
