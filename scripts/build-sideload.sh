#!/usr/bin/env bash
# Build ConductorMobile as an unsigned .ipa or a personal-team signed .ipa.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  ./scripts/build-sideload.sh
      Build an unsigned iOS device app and write build/ConductorMobile-unsigned.ipa.

  ./scripts/build-sideload.sh --signed
      Build and export a signed .ipa at build/ConductorMobile-signed.ipa.
      DEVELOPMENT_TEAM is read from the environment, or from
      Config/LocalSigning.xcconfig when the environment variable is empty.
      Set PRODUCT_BUNDLE_IDENTIFIER in the environment to override the app's
      bundle identifier, including over Config/LocalSigning.xcconfig.
      Set DEVICE_ID to also install the signed app on that device with devicectl.

Options:
  --signed    Require DEVELOPMENT_TEAM and produce a signed .ipa.
  -h, --help  Show this help.
EOF
}

SIGNED=0
for arg in "$@"; do
  case "$arg" in
    --signed)
      SIGNED=1
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown argument '$arg'" >&2
      usage >&2
      exit 2
      ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SIGNING_CONFIG="$REPO_ROOT/Config/LocalSigning.xcconfig"

# Keep the environment bundle identifier as script input, but clear the
# variable before xcodebuild runs: xcodebuild imports environment variables as
# build settings, and PRODUCT_BUNDLE_IDENTIFIER would override package targets
# such as SwiftTerm resource bundles. When a bundle identifier is given, build
# the Sideload configuration, which passes it as CONDUCTOR_BUNDLE_ID and maps it
# to PRODUCT_BUNDLE_IDENTIFIER in Config/Sideload.xcconfig for the app target.
BUNDLE_ID_INPUT="${PRODUCT_BUNDLE_IDENTIFIER:-}"
unset PRODUCT_BUNDLE_IDENTIFIER CONDUCTOR_BUNDLE_ID
CONFIGURATION_NAME=Release
if [[ -n "$BUNDLE_ID_INPUT" ]]; then
  CONFIGURATION_NAME=Sideload
fi

# Resolve the team from the environment first, then from the gitignored
# xcconfig. Do not source the file; read only the DEVELOPMENT_TEAM setting.
RESOLVED_TEAM="${DEVELOPMENT_TEAM:-}"
if [[ -z "$RESOLVED_TEAM" && -f "$SIGNING_CONFIG" ]]; then
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%//*}"
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    if [[ "$line" =~ ^DEVELOPMENT_TEAM[[:space:]]*=[[:space:]]*(.*)$ ]]; then
      value="${BASH_REMATCH[1]}"
      value="${value%"${value##*[![:space:]]}"}"
      RESOLVED_TEAM="$value"
    fi
  done < "$SIGNING_CONFIG"
fi

# Check the team before looking for tools, so this holds on hosts without Xcode.
if [[ "$SIGNED" -eq 1 && -z "$RESOLVED_TEAM" ]]; then
  echo "error: --signed requires DEVELOPMENT_TEAM to be set in the environment or in Config/LocalSigning.xcconfig" >&2
  exit 1
fi

require_tool() {
  local tool="$1"
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "error: required tool '$tool' was not found on PATH" >&2
    exit 1
  fi
}

require_tool xcodegen
require_tool xcodebuild
require_tool zip
if [[ "$SIGNED" -eq 1 && -n "${DEVICE_ID:-}" ]]; then
  require_tool xcrun
fi

cd "$REPO_ROOT"

BUILD_DIR="$REPO_ROOT/build"
DERIVED_DATA="$BUILD_DIR/DerivedData"
UNSIGNED_IPA="$BUILD_DIR/ConductorMobile-unsigned.ipa"
SIGNED_IPA="$BUILD_DIR/ConductorMobile-signed.ipa"
ARCHIVE_PATH="$BUILD_DIR/ConductorMobile.xcarchive"
EXPORT_DIR="$BUILD_DIR/signed-export"
EXPORT_OPTIONS="$BUILD_DIR/ExportOptions.plist"
IPA_STAGING="$BUILD_DIR/ipa-staging"

print_build_summary() {
  local ipa="$1"
  local relative_path="${ipa#"$REPO_ROOT"/}"
  local size
  size="$(du -h "$ipa" | cut -f1 | tr -d '[:space:]')"
  echo "Wrote $relative_path"
  echo "IPA size: $size"
  if [[ "$SIGNED" -eq 0 ]]; then
    echo "Next: Import into SideStore, or re-sign with your own tools."
  else
    echo 'Next: Install with Xcode › Devices or `DEVICE_ID=… ./scripts/build-sideload.sh --signed`.'
  fi
  echo "Reminder: free Apple ID signatures expire after 7 days; re-sign and reinstall to keep the app running."
}

xcodegen generate

XCODE_ARGS=(
  -project ConductorMobile.xcodeproj
  -scheme ConductorMobile
  -configuration "$CONFIGURATION_NAME"
  -destination 'generic/platform=iOS'
  -derivedDataPath "$DERIVED_DATA"
  -skipPackagePluginValidation
)

if [[ -n "${BUNDLE_ID_INPUT}" ]]; then
  XCODE_ARGS+=("CONDUCTOR_BUNDLE_ID=${BUNDLE_ID_INPUT}")
fi
if [[ -n "$RESOLVED_TEAM" ]]; then
  XCODE_ARGS+=("DEVELOPMENT_TEAM=${RESOLVED_TEAM}")
fi

if [[ "$SIGNED" -eq 0 ]]; then
  xcodebuild "${XCODE_ARGS[@]}" \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    build

  APP_PATH="$DERIVED_DATA/Build/Products/${CONFIGURATION_NAME}-iphoneos/ConductorMobile.app"
  if [[ ! -d "$APP_PATH" ]]; then
    echo "error: build succeeded but $APP_PATH was not produced" >&2
    exit 1
  fi

  rm -rf "$IPA_STAGING"
  rm -f "$UNSIGNED_IPA"
  mkdir -p "$IPA_STAGING/Payload"
  cp -R "$APP_PATH" "$IPA_STAGING/Payload/"
  (
    cd "$IPA_STAGING"
    zip -qry "$UNSIGNED_IPA" Payload
  )
  rm -rf "$IPA_STAGING"
else
  rm -rf "$ARCHIVE_PATH" "$EXPORT_DIR"
  rm -f "$SIGNED_IPA"

  XCODE_ARGS+=("CODE_SIGN_STYLE=Automatic")
  xcodebuild "${XCODE_ARGS[@]}" \
    -archivePath "$ARCHIVE_PATH" \
    -allowProvisioningUpdates \
    archive

  ARCHIVE_APP="$ARCHIVE_PATH/Products/Applications/ConductorMobile.app"
  if [[ ! -d "$ARCHIVE_APP" ]]; then
    echo "error: archive succeeded but $ARCHIVE_APP was not produced" >&2
    exit 1
  fi

  cat > "$EXPORT_OPTIONS" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key>
  <string>development</string>
  <key>signingStyle</key>
  <string>automatic</string>
  <key>teamID</key>
  <string>${RESOLVED_TEAM}</string>
  <key>compileBitcode</key>
  <false/>
  <key>stripSwiftSymbols</key>
  <true/>
  <key>destination</key>
  <string>export</string>
</dict>
</plist>
EOF

  xcodebuild \
    -exportArchive \
    -archivePath "$ARCHIVE_PATH" \
    -exportPath "$EXPORT_DIR" \
    -exportOptionsPlist "$EXPORT_OPTIONS" \
    -allowProvisioningUpdates

  EXPORTED_IPA="$EXPORT_DIR/ConductorMobile.ipa"
  if [[ ! -f "$EXPORTED_IPA" ]]; then
    echo "error: export succeeded but $EXPORTED_IPA was not produced" >&2
    exit 1
  fi
  cp "$EXPORTED_IPA" "$SIGNED_IPA"

  if [[ -n "${DEVICE_ID:-}" ]]; then
    echo "Installing signed app on device $DEVICE_ID"
    xcrun devicectl device install app --device "$DEVICE_ID" "$ARCHIVE_APP"
  fi
fi

if [[ "$SIGNED" -eq 0 ]]; then
  print_build_summary "$UNSIGNED_IPA"
else
  print_build_summary "$SIGNED_IPA"
fi
