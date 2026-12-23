#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN_DIR="${GALENE_DEV_TOOLS:-$ROOT_DIR/.cache/flake-tools}/bin"
if [[ "$BIN_DIR" != /* ]]; then
  BIN_DIR="$ROOT_DIR/$BIN_DIR"
fi
ERRORS=0
source "$ROOT_DIR/Scripts/dev-tools.env"

problem() {
  echo "error: $*" >&2
  ERRORS=$((ERRORS + 1))
}

check_prerequisites() {
  local version major minor
  if [ "$(uname -s)" != Darwin ]; then
    problem "Building Galene requires macOS 26 or newer."
    return
  fi
  [ "$(uname -m)" = arm64 ] || problem "Use a native Apple Silicon terminal, without Rosetta."
  version="$(sw_vers -productVersion)"
  major="${version%%.*}"
  if [ "$major" -lt 26 ]; then
    problem "Building Galene requires macOS 26 or newer; found $version."
  else
    echo "macOS: $version ($(uname -m))"
  fi

  if version="$(swift --version 2>/dev/null)"; then
    echo "$version"
    version="$(printf '%s\n' "$version" | sed -n 's/.*Swift version \([0-9.]*\).*/\1/p' | head -n 1)"
    IFS=. read -r major minor _ <<< "$version"
    if [ "${major:-0}" -lt 6 ] || { [ "${major:-0}" -eq 6 ] && [ "${minor:-0}" -lt 3 ]; }; then
      problem "Swift 6.3 or newer is required; update the Command Line Tools."
    fi
  else
    problem "Swift is unavailable; install the Command Line Tools with xcode-select --install."
  fi

  if version="$(xcrun --sdk macosx --show-sdk-version 2>/dev/null)"; then
    echo "macOS SDK: $version"
    major="${version%%.*}"
    [ "$major" -ge 26 ] || problem "The selected macOS SDK must be version 26 or newer."
  else
    problem "No usable macOS SDK is selected."
  fi

  if version="$(python3 --version 2>/dev/null)"; then
    echo "$version"
  else
    problem "Python 3 is required for Dev install path checks and tooling tests."
  fi
}

tool_version() {
  case "$1" in
    swiftformat) "$2" --version ;;
    swiftlint) "$2" version ;;
  esac
}

check_tool() {
  local tool="$1" expected="$2" actual
  if actual="$(tool_version "$tool" "$BIN_DIR/$tool" 2>/dev/null)" && [ "$actual" = "$expected" ]; then
    echo "$tool: $actual ($BIN_DIR/$tool)"
  else
    problem "$tool $expected is missing from $BIN_DIR; run make setup."
  fi
}

check_signing() {
  local identity="${GALENE_SIGNING_IDENTITY:-Galene Dev}"
  if security find-identity -v -p codesigning 2>/dev/null | awk -v identity="$identity" '$2 == identity || index($0, "\"" identity "\"") { found = 1 } END { exit !found }'; then
    echo "Development signing identity: $identity"
  else
    echo "warning: No code-signing identity named \"$identity\". Dev will use ad-hoc signing; the optional local certificate helps retain permissions across rebuilds." >&2
  fi
}

print_paths() {
  local config_base="${XDG_CONFIG_HOME:-$HOME/.config}"
  local state_base="${XDG_STATE_HOME:-$HOME/.local/state}"
  local dev_app="${GALENE_DEV_INSTALL_DIR:-$HOME/Applications}/${GALENE_DEV_APP_NAME:-Galene Dev}.app"
  local release_app="${GALENE_RELEASE_APP:-/Applications/Galene.app}" app
  case "$config_base" in /*) ;; *) config_base="$HOME/.config" ;; esac
  case "$state_base" in /*) ;; *) state_base="$HOME/.local/state" ;; esac
  echo "Development tools: $BIN_DIR"
  echo "Release settings: $config_base/galene/settings.luau"
  echo "Dev settings: $config_base/galene-dev/settings.luau"
  echo "Dev state: $state_base/galene-dev"
  for app in "$dev_app" "$release_app"; do
    if [ -d "$app" ]; then
      echo "Installed app: $app"
    else
      echo "App not installed: $app"
    fi
  done
}

check_nix() {
  if version="$(nix --version 2>/dev/null)"; then
    echo "$version"
  else
    problem "Nix is unavailable; install Lix from https://lix.systems/install/ and run make setup."
  fi
}

case "${1:-doctor}" in
  doctor)
    check_nix
    check_prerequisites
    check_tool swiftformat "$SWIFTFORMAT_VERSION"
    check_tool swiftlint "$SWIFTLINT_VERSION"
    check_signing
    print_paths
    [ "$ERRORS" -eq 0 ]
    ;;
  *)
    echo "Usage: Scripts/doctor.sh [doctor]" >&2
    exit 64
    ;;
esac
