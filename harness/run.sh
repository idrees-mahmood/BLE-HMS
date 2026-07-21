#!/usr/bin/env bash
# Run the Mac supervisor for the FYP harness.
#
# What this does:
#   1. Build the Swift BLE proxy in release mode if the binary is
#      missing or older than its sources.
#   2. Optionally `flutter clean` the site_runner (use --clean).
#   3. `flutter run -d macos` on harness/site_runner.
#
# The supervisor will automatically spawn the just-built proxy via
# BleProxySpawner once a scenario begins.
#
# Usage:
#   bash harness/run.sh                  # incremental build, no clean
#   bash harness/run.sh --clean          # flutter clean first (slow)
#   bash harness/run.sh --rebuild-proxy  # force-rebuild the Swift proxy
#   bash harness/run.sh --no-build-proxy # skip proxy build entirely
#                                          (e.g. you built it manually)
#
# The director must already be running. From the repository root:
#   cd harness/director
#   HOME_PC_TOKEN='<token>' dart run bin/director.dart serve --port 8085 \
#     --db-dir /tmp/fyp-director-events --scenarios-dir ../scenarios/example
# This script brings up the local hardware stack.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROXY_DIR="$REPO_ROOT/tools/ble-proxy"
SITE_RUNNER="$REPO_ROOT/harness/site_runner"
# PROXY_BIN is resolved AFTER the build via `swift build --show-bin-path`
# (Swift sometimes places binaries at .build/<triple>/release/<name>
# with .build/release as a symlink that may or may not exist depending
# on Swift version / build state). We don't hard-code .build/release.
PROXY_BIN=""

DO_CLEAN=0
REBUILD_PROXY=0
BUILD_PROXY=1
for arg in "$@"; do
  case "$arg" in
    --clean)           DO_CLEAN=1 ;;
    --rebuild-proxy)   REBUILD_PROXY=1 ;;
    --no-build-proxy)  BUILD_PROXY=0 ;;
    -h|--help)
      sed -n '2,25p' "$0"
      exit 0
      ;;
    *)
      echo "harness/run.sh: unknown arg '$arg' — try --help" >&2
      exit 1
      ;;
  esac
done

# Sanity: we're only useful on macOS (the proxy is CoreBluetooth).
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "harness/run.sh: this script targets macOS." >&2
  echo "On Linux, start the director from harness/director:" >&2
  echo "  HOME_PC_TOKEN='<token>' dart run bin/director.dart serve --port 8085 --db-dir /tmp/fyp-director-events --scenarios-dir ../scenarios/example" >&2
  exit 2
fi

echo "=== FYP supervisor (Mac) ==="
echo "  Repo:        $REPO_ROOT"
echo "  Site runner: $SITE_RUNNER"
echo ""

# ── Build the proxy ──────────────────────────────────────────────────
if [[ $BUILD_PROXY -eq 1 ]]; then
  if ! command -v swift >/dev/null 2>&1; then
    echo "harness/run.sh: 'swift' not found. Install Xcode command-line tools:" >&2
    echo "  xcode-select --install" >&2
    exit 3
  fi

  # Always invoke `swift build` — it's a no-op (~0.1s) when nothing
  # changed, and the prior find-newer freshness check was unreliable
  # (mtimes can lie depending on git checkout / SwiftPM cache state),
  # which made `git pull && bash harness/run.sh` silently keep
  # spawning a stale binary. Worth the 0.1s.
  if [[ $REBUILD_PROXY -eq 1 ]]; then
    echo "[run.sh] swift package clean + rebuild (forced)..."
    (cd "$PROXY_DIR" && swift package clean && swift build -c release)
  else
    echo "[run.sh] swift build -c release (incremental)..."
    (cd "$PROXY_DIR" && swift build -c release)
  fi

  # Resolve the canonical bin path AFTER the build.
  PROXY_BIN_DIR="$(cd "$PROXY_DIR" && swift build -c release --show-bin-path)"
  PROXY_BIN="$PROXY_BIN_DIR/ble-proxy"
  echo "[run.sh] swift bin path: $PROXY_BIN_DIR"
  echo "[run.sh] proxy: $PROXY_BIN"
fi

# ── Verify the binary actually exists before flutter ──────────────────
# Belt-and-braces: --show-bin-path returns a path; if Swift's build
# layout changed under our feet (or --no-build-proxy was passed and
# the binary is genuinely missing) we want a clear error here, not
# a confusing one from inside the Flutter app.
if [[ -z "${PROXY_BIN:-}" ]]; then
  PROXY_BIN="$(cd "$PROXY_DIR" && swift build -c release --show-bin-path 2>/dev/null)/ble-proxy"
fi
if [[ ! -x "$PROXY_BIN" ]]; then
  echo "harness/run.sh: ble-proxy binary missing at $PROXY_BIN" >&2
  echo "  Build it: cd tools/ble-proxy && swift build -c release" >&2
  echo "  Or re-run: bash harness/run.sh --rebuild-proxy" >&2
  exit 4
fi
echo "[run.sh] verified: $PROXY_BIN ($(stat -f%z "$PROXY_BIN") bytes)"

# ── Optional flutter clean ───────────────────────────────────────────
if [[ $DO_CLEAN -eq 1 ]]; then
  echo "[run.sh] flutter clean..."
  (cd "$SITE_RUNNER" && flutter clean)
fi

# ── Run the supervisor ───────────────────────────────────────────────
# Export an absolute path so BleProxySpawner doesn't have to guess
# (flutter run cwds into the package dir, so a relative path would
# resolve to harness/site_runner/tools/ble-proxy/... which doesn't
# exist).
export FYP_BLE_PROXY_BIN="$PROXY_BIN"

echo "[run.sh] FYP_BLE_PROXY_BIN=$FYP_BLE_PROXY_BIN"
echo "[run.sh] flutter run -d macos..."
echo ""
cd "$SITE_RUNNER"
exec flutter run -d macos
