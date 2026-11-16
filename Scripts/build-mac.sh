#!/bin/bash
# Builds build/StudyDock.app. Needs only Apple's command-line tools (xcode-select --install).
#   UNIVERSAL=1            build for Apple silicon and Intel (needs full Xcode)
#   STUDYDOCK_SDK=<path>   force a specific macOS SDK
#   CODE_SIGN_IDENTITY=…   sign with a Developer ID instead of ad-hoc
set -euo pipefail
cd "$(dirname "$0")/.."

LOG="$(mktemp "${TMPDIR:-/tmp/}studydock-build-log.XXXXXX")"
ARGS=(-c release)
if [[ "${UNIVERSAL:-0}" == "1" ]]; then ARGS+=(--arch arm64 --arch x86_64); fi

try_build() { swift build "${ARGS[@]}" "$@" >"$LOG" 2>&1; }

# Newer command-line-tools SDKs expect SwiftUI compiler plugins that only ship with full Xcode.
needs_plugins() { grep -qs "SwiftUIMacros" "$1"/System/Library/Frameworks/SwiftUI.framework/Modules/SwiftUI.swiftmodule/*.swiftinterface; }
has_xcode() { [[ "$(xcode-select -p 2>/dev/null)" == *.app/* ]]; }

# Installed SDKs (real folders only), ones that work without Xcode first, newest first within each group.
CANDIDATES=()
if ! has_xcode; then
  for SDK in $(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX[0-9]*.sdk 2>/dev/null | sort -r); do
    [[ -L "$SDK" ]] || { needs_plugins "$SDK" || CANDIDATES+=("$SDK"); }
  done
fi

EXTRA=()
BUILT=0
if [[ -n "${STUDYDOCK_SDK:-}" ]]; then
  EXTRA=(--sdk "$STUDYDOCK_SDK" --build-system native)
  try_build "${EXTRA[@]}" && BUILT=1
else
  DEFAULT_SDK="$(xcrun --show-sdk-path 2>/dev/null || true)"
  if has_xcode || [[ -z "$DEFAULT_SDK" ]] || ! needs_plugins "$DEFAULT_SDK"; then
    try_build && BUILT=1
  fi
  if [[ "$BUILT" != "1" ]]; then
    for SDK in ${CANDIDATES[@]+"${CANDIDATES[@]}"}; do
      if try_build --sdk "$SDK" --build-system native; then EXTRA=(--sdk "$SDK" --build-system native); BUILT=1; break; fi
      if try_build --sdk "$SDK"; then EXTRA=(--sdk "$SDK"); BUILT=1; break; fi
    done
  fi
  # Last resort: the default SDK, in case the check above was wrong about it.
  if [[ "$BUILT" != "1" ]] && try_build; then BUILT=1; fi
fi
if [[ "$BUILT" != "1" ]]; then
  echo "StudyDock could not be built. The last compiler output was:" >&2
  grep -E "error" "$LOG" | head -20 >&2 || tail -40 "$LOG" >&2
  echo "If this Mac only has Apple's command-line tools, installing Xcode from the App Store fixes most build problems." >&2
  exit 1
fi
BIN_PATH="$(swift build "${ARGS[@]}" ${EXTRA[@]+"${EXTRA[@]}"} --show-bin-path)"
rm -f "$LOG"

STAGING="$(mktemp -d "${TMPDIR:-/tmp/}studydock-build.XXXXXX")"
trap 'rm -rf "$STAGING"' EXIT
APP="$STAGING/StudyDock.app"
mkdir -p build "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_PATH/StudyDock" "$APP/Contents/MacOS/StudyDock"
cp Configuration/Info.plist "$APP/Contents/Info.plist"
cp Resources/StudyDock.icns "$APP/Contents/Resources/StudyDock.icns"

# A local build uses ad-hoc signing; set CODE_SIGN_IDENTITY for Developer ID signing.
xattr -cr "$APP"
SIGN_ARGS=(--force --sign "${CODE_SIGN_IDENTITY:--}" --entitlements Configuration/StudyDock.entitlements)
if [[ "${CODE_SIGN_IDENTITY:--}" != "-" ]]; then SIGN_ARGS+=(--options runtime --timestamp); fi
codesign "${SIGN_ARGS[@]}" "$APP"
codesign --verify --deep --strict "$APP"
rm -rf build/StudyDock.app
ditto --norsrc --noextattr "$APP" build/StudyDock.app
printf 'Built %s/build/StudyDock.app\n' "$PWD"
