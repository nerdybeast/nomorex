#!/usr/bin/env bash
#
# Installs what scripts/web-shot.mjs needs: the Playwright npm package at the
# version pinned in package.json / package-lock.json, and the Chromium build
# that exact version drives. Safe to run any number of times; when everything
# is already in place it takes a second or two.
#
# Usage:
#   ./scripts/playwright-setup.sh            # also `npm run setup:playwright`
#   ./scripts/playwright-setup.sh --with-deps  # Linux: also apt-install Chromium's system libraries
#
# The version lives only in package.json. Bump it there (and run `npm install`
# to update the lockfile); every machine and cloud session follows.

set -euo pipefail

cd "$(dirname "$0")/.."

with_deps=()
case "${1:-}" in
  "") ;;
  --with-deps) with_deps=(--with-deps) ;;
  *) echo "unknown flag: $1" >&2; exit 2 ;;
esac

if ! command -v npm >/dev/null 2>&1; then
  echo "playwright-setup: npm not found. Install Node.js 20 or newer first." >&2
  exit 1
fi

pinned="$(node -p "require('./package-lock.json').packages['node_modules/playwright'].version")"
installed="$(node -p "try { require('./node_modules/playwright/package.json').version } catch { '' }")"

if [[ "$installed" != "$pinned" ]]; then
  echo "playwright-setup: installing playwright $pinned (found: ${installed:-none})"
  npm ci --no-audit --no-fund
fi

# Downloads only the browser revision this Playwright version expects, and is
# a no-op when it's already in the cache (~/.cache/ms-playwright or
# ~/Library/Caches/ms-playwright).
npx --no-install playwright install ${with_deps[@]+"${with_deps[@]}"} chromium

echo "playwright-setup: playwright $pinned and its Chromium are ready"
