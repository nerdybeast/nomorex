#!/usr/bin/env bash
#
# Proves a change the way CI does, in the same order: generated files, analyze, widget tests,
# browser tests on Wasm, migrations (reset + lint + pgTAP tests), E2E, web build, and a
# signed-in Playwright screenshot of that build (scripts/web-shot.mjs). Built for Claude Code on the web,
# where the SessionStart hook has already installed the toolchain, but it runs
# anywhere those tools exist.
#
# Usage:
#   ./scripts/verify.sh                 # everything
#   ./scripts/verify.sh --no-e2e        # skip the (slow) E2E suite
#   ./scripts/verify.sh --no-db         # skip supabase reset + lint
#   ./scripts/verify.sh --no-web        # skip the web build
#
# WARNING: the db stage runs `supabase db reset`, which drops and recreates the
# LOCAL database. It never passes --linked; never point it at a hosted project.

set -uo pipefail

cd "$(dirname "$0")/.."

RUN_DB=true
RUN_E2E=true
RUN_WEB=true
for arg in "$@"; do
  case "$arg" in
    --no-db) RUN_DB=false ;;
    --no-e2e) RUN_E2E=false ;;
    --no-web) RUN_WEB=false ;;
    *) echo "unknown flag: $arg" >&2; exit 2 ;;
  esac
done

ENV_FILE=".env.local.json"
results=()
failed=false

# stage <name> <command...> — runs it, records pass/fail, keeps going so one
# failure doesn't hide the rest.
stage() {
  local name="$1"; shift
  echo ""
  echo "=== $name"
  if "$@"; then
    results+=("PASS  $name")
  else
    results+=("FAIL  $name")
    failed=true
  fi
}

skip() { results+=("SKIP  $1 ($2)"); }

need_docker() { docker info >/dev/null 2>&1; }

stage "generated files up to date" ./scripts/check-generated.sh
stage "flutter analyze" flutter analyze
stage "flutter test" flutter test
# @TestOn('browser') files, which `flutter test` skips, in Chrome on Wasm.
# Exit 3 means no Chrome here, which is unproven rather than failed.
browser_tests() {
  ./scripts/browser-tests.sh
  local rc=$?
  if [[ $rc -eq 3 ]]; then
    skip "browser tests (Chrome, Wasm)" "no Chrome or Chromium found — NOT proven"
    return 0
  fi
  [[ $rc -eq 0 ]] && results+=("PASS  browser tests (Chrome, Wasm)") || { results+=("FAIL  browser tests (Chrome, Wasm)"); failed=true; }
  return 0
}
echo ""
echo "=== browser tests (Chrome, Wasm)"
browser_tests
stage "import_pipeline package (dart test)" bash -c 'cd packages/import_pipeline && dart pub get >/dev/null && dart analyze --fatal-infos && dart test'
stage "genkit_apple_intelligence package (flutter test)" bash -c 'cd packages/genkit_apple_intelligence && flutter pub get >/dev/null && flutter analyze --fatal-infos && flutter test'
stage "genkit_mlkit_genai package (flutter test)" bash -c 'cd packages/genkit_mlkit_genai && flutter pub get >/dev/null && flutter analyze --fatal-infos && flutter test'

if [[ "$RUN_DB" == true ]]; then
  if need_docker; then
    stage "supabase db reset (local)" supabase db reset
    stage "supabase db lint" supabase db lint
    # pgTAP tests under supabase/tests/. --local is the default; spelled out
    # because --linked would run them against a hosted project.
    stage "supabase test db (local)" supabase test db --local
  else
    skip "migrations" "Docker unavailable — NOT proven"
  fi
else
  skip "migrations" "--no-db"
fi

if [[ "$RUN_E2E" == true ]]; then
  if need_docker; then
    if [[ "$(uname)" == Darwin ]]; then
      # Local Mac: the macOS desktop target, which needs no virtual display.
      stage "E2E (integration_test)" ./scripts/e2e.sh --reset
    elif command -v xvfb-run >/dev/null 2>&1; then
      # Linux desktop needs a display; xvfb provides it (as in CI).
      stage "E2E (integration_test)" xvfb-run -a ./scripts/with-keyring.sh ./scripts/e2e.sh linux --reset
    else
      skip "E2E" "xvfb-run not installed — NOT proven"
    fi
  else
    skip "E2E" "Docker unavailable — NOT proven"
  fi
else
  skip "E2E" "--no-e2e"
fi

# Edge functions: fmt, lint, type-check, unit tests (deno task check).
# Same Deno version as CI and the edge runtime. Falls back to the pinned Docker
# image when Deno isn't installed.
DENO_VERSION="$(grep -m1 'deno-version:' .github/actions/setup-deno/action.yml | awk '{print $2}')"
deno_check_docker() {
  docker run --rm -v "$PWD/supabase/functions/$1:/app" -w /app \
    "denoland/deno:$DENO_VERSION" deno task check
}
for fn in ai ai-import-cleanup; do
  if command -v deno >/dev/null 2>&1; then
    stage "edge function $fn (deno task check)" bash -c "cd supabase/functions/$fn && deno task check"
  elif need_docker; then
    stage "edge function $fn (deno task check, docker)" deno_check_docker "$fn"
  else
    skip "edge function $fn" "neither Deno nor Docker available — NOT proven"
  fi
done

if [[ "$RUN_WEB" == true ]]; then
  if [[ -f "$ENV_FILE" ]]; then
    stage "flutter build web --debug" flutter build web --debug --dart-define-from-file="$ENV_FILE"
  else
    # Same placeholder values CI uses: this only proves the target compiles.
    stage "flutter build web --debug" flutter build web --debug \
      --dart-define=SUPABASE_URL=https://placeholder.supabase.co \
      --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_placeholder
  fi
  # Proves scripts/web-shot.mjs still works: Playwright installed, sign-in as
  # a@a.com through the real form, a screenshot of Home. Needs the local stack
  # (the build above points at it), so only with .env.local.json and Docker.
  if [[ ! -f "$ENV_FILE" ]]; then
    skip "web-shot (Playwright)" "no .env.local.json, so the build can't sign in — NOT proven"
  elif ! need_docker; then
    skip "web-shot (Playwright)" "Docker unavailable — NOT proven"
  elif [[ ! -d node_modules/playwright ]]; then
    skip "web-shot (Playwright)" "Playwright not installed; run ./scripts/playwright-setup.sh — NOT proven"
  else
    stage "web-shot (Playwright)" node scripts/web-shot.mjs /shell/home "$(mktemp -d)/home.png"
  fi
else
  skip "web build" "--no-web"
  skip "web-shot (Playwright)" "--no-web"
fi

echo ""
echo "=== Summary"
printf '  %s\n' "${results[@]}"

if [[ "$failed" == true ]]; then
  exit 1
fi
