#!/bin/bash
# StudyDock installer for macOS 14 or later.
#
#   curl -fsSL https://raw.githubusercontent.com/EdwardWritesCodeIGuess/StudyDock2/main/install.sh | bash
#
# It downloads the latest ready-made app, puts it in Applications, and opens it.
# If no ready-made app is available it builds one from source instead (that needs
# Apple's free command-line tools, which macOS offers to install for you).
# Your existing schoolwork is kept. A previous StudyDock.app is moved to the Trash, not deleted.
#
# Options:  --build   always build from source      --no-open   don't open the app afterwards
set -euo pipefail

REPO="EdwardWritesCodeIGuess/StudyDock2"
BUILD=0
OPEN=1
for ARG in "$@"; do
  case "$ARG" in
    --build) BUILD=1 ;;
    --no-open) OPEN=0 ;;
    *) echo "Unknown option: $ARG" >&2; exit 2 ;;
  esac
done

step() { printf '\n\033[1m==> %s\033[0m\n' "$1"; }
fail() { printf '\n\033[1mStudyDock was not installed.\033[0m %s\n' "$1" >&2; exit 1; }

[[ "$(uname -s)" == "Darwin" ]] || fail "StudyDock is a Mac app."
MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
[[ "$MAJOR" -ge 14 ]] || fail "StudyDock needs macOS 14 or later. This Mac has $(sw_vers -productVersion)."

WORK="$(mktemp -d "${TMPDIR:-/tmp/}studydock-install.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# When this script sits inside a copy of the source, build that copy.
HERE=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; fi
SOURCE=""
if [[ -n "$HERE" && -f "$HERE/Package.swift" ]]; then SOURCE="$HERE"; fi

NEW_APP=""
if [[ "$BUILD" == "0" && -z "$SOURCE" ]]; then
  step "Downloading StudyDock"
  if curl -fsSL "https://github.com/$REPO/releases/latest/download/StudyDock.zip" -o "$WORK/StudyDock.zip" \
     && ditto -x -k "$WORK/StudyDock.zip" "$WORK/app" && [[ -d "$WORK/app/StudyDock.app" ]]; then
    NEW_APP="$WORK/app/StudyDock.app"
  else
    echo "No ready-made download was found. Building from source instead."
  fi
fi

if [[ -z "$NEW_APP" ]]; then
  if ! xcode-select -p >/dev/null 2>&1 || ! command -v swift >/dev/null 2>&1; then
    xcode-select --install >/dev/null 2>&1 || true
    fail "Building needs Apple's command-line tools. A window just opened offering to install them. Click Install, wait for it to finish, then run this installer again."
  fi
  if [[ -z "$SOURCE" ]]; then
    step "Getting the source"
    git clone --quiet --depth 1 "https://github.com/$REPO.git" "$WORK/source" || fail "The source could not be downloaded. Check your internet connection and try again."
    SOURCE="$WORK/source"
  fi
  step "Building StudyDock (about a minute)"
  bash "$SOURCE/Scripts/build-mac.sh" || fail "The build did not finish. The messages above say why."
  NEW_APP="$SOURCE/build/StudyDock.app"
fi

# Check a clean copy: folders synced by iCloud add file attributes that would fail the check.
mkdir -p "$WORK/checked"
ditto --norsrc --noextattr "$NEW_APP" "$WORK/checked/StudyDock.app"
xattr -cr "$WORK/checked/StudyDock.app" 2>/dev/null || true
NEW_APP="$WORK/checked/StudyDock.app"
codesign --verify --deep --strict "$NEW_APP" 2>/dev/null || fail "The app failed its integrity check, so it was not installed."

# STUDYDOCK_DEST installs somewhere other than Applications (used for testing the installer).
DEST="${STUDYDOCK_DEST:-/Applications}"
mkdir -p "$DEST" 2>/dev/null || true
if [[ ! -w "$DEST" ]]; then DEST="$HOME/Applications"; mkdir -p "$DEST"; fi

if [[ -e "$DEST/StudyDock.app" ]] && pgrep -x StudyDock >/dev/null 2>&1; then
  step "Closing the StudyDock that is open"
  osascript -e 'tell application id "com.edwardlink.StudyDock" to quit' >/dev/null 2>&1 || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x StudyDock >/dev/null 2>&1 || break; sleep 1; done
  pgrep -x StudyDock >/dev/null 2>&1 && fail "StudyDock is still open. Quit it (⌘Q), then run this installer again."
fi

step "Installing into $DEST"
STAGED="$DEST/.StudyDock-installing.$$"
rm -rf "$STAGED"
ditto --norsrc --noextattr "$NEW_APP" "$STAGED"
if [[ -e "$DEST/StudyDock.app" ]]; then
  mkdir -p "$HOME/.Trash"
  mv "$DEST/StudyDock.app" "$HOME/.Trash/StudyDock (replaced $(date +%Y-%m-%d\ %H.%M.%S)).app"
  echo "The previous StudyDock was moved to the Trash."
fi
mv "$STAGED" "$DEST/StudyDock.app"
xattr -dr com.apple.quarantine "$DEST/StudyDock.app" 2>/dev/null || true

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$DEST/StudyDock.app/Contents/Info.plist" 2>/dev/null || echo "")"
step "StudyDock $VERSION is installed"
echo "Find it in $DEST, or with Spotlight (⌘Space, then type StudyDock)."
if [[ "$OPEN" == "1" ]]; then open "$DEST/StudyDock.app"; echo "Opening it now. A short welcome guide will walk you through the rest."; fi
