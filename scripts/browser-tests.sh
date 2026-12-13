#!/usr/bin/env bash
#
# Runs every test marked @TestOn('browser') in headless Chrome, compiled to
# Wasm (what Chromium users load). `flutter test` skips these files, so this is
# the only place they run. CI's checks job and verify.sh both call it.
#
# Usage:
#   ./scripts/browser-tests.sh          # Wasm, as CI runs them
#   ./scripts/browser-tests.sh --js     # the JavaScript compiler instead
#
# Chrome: whatever Flutter finds (CHROME_EXECUTABLE, an installed Chrome or
# Chromium), else the Chromium Playwright installed (cloud sessions have it,
# from scripts/cloud-setup.sh). Exits 3 when there's no Chrome at all, so
# verify.sh can report the stage as unproven rather than failed.

set -euo pipefail

cd "$(dirname "$0")/.."

compiler=(--wasm)
case "${1:-}" in
  "") ;;
  --js) compiler=() ;;
  *) echo "unknown flag: $1" >&2; exit 2 ;;
esac

# The Chromium the repo's pinned Playwright drives (./scripts/playwright-setup.sh),
# else the newest Playwright Chromium in the cache, on Linux or macOS.
playwright_chromium() {
  local dir pinned
  pinned="$(node -e "console.log(require('./node_modules/playwright').chromium.executablePath())" 2>/dev/null || true)"
  if [[ -n "$pinned" && -x "$pinned" ]]; then
    echo "$pinned"
    return
  fi
  for dir in "$HOME/.cache/ms-playwright" "$HOME/Library/Caches/ms-playwright"; do
    [[ -d "$dir" ]] || continue
    find "$dir" -maxdepth 6 -path '*/chromium-[0-9]*' \( \
      -path '*/chrome-linux*/chrome' -o \
      -path '*/Contents/MacOS/Chromium' -o \
      -path '*/Contents/MacOS/Google Chrome for Testing' \
    \) -type f 2>/dev/null | sort -V | tail -1
  done | tail -1
}

has_chrome() {
  [[ -n "${CHROME_EXECUTABLE:-}" ]] && return 0
  [[ -d "/Applications/Google Chrome.app" ]] && return 0
  command -v google-chrome >/dev/null 2>&1 || command -v google-chrome-stable >/dev/null 2>&1 \
    || command -v chromium >/dev/null 2>&1 || command -v chromium-browser >/dev/null 2>&1
}

if ! has_chrome; then
  chromium="$(playwright_chromium)"
  if [[ -z "$chromium" ]]; then
    echo "No Chrome or Chromium found (set CHROME_EXECUTABLE, or install Playwright's Chromium)." >&2
    exit 3
  fi
  export CHROME_EXECUTABLE="$chromium"
  echo "Using Playwright's Chromium: $CHROME_EXECUTABLE"
fi

files=()
while IFS= read -r f; do files+=("$f"); done < <(grep -rl "^@TestOn('browser')" test | sort)
if [[ ${#files[@]} -eq 0 ]]; then
  echo "No @TestOn('browser') tests."
  exit 0
fi

flutter test --platform chrome ${compiler[@]+"${compiler[@]}"} "${files[@]}"
