#!/usr/bin/env bash
#
# Points .env.local.json at the local Supabase stack that's running now.
#
# Usage:
#   ./scripts/local-env.sh            # write the running stack's URL and key
#   ./scripts/local-env.sh --print    # print "<url> <publishable key>" only
#
# Run it after `supabase start` on a new branch or worktree: each has its own
# stack, with its own port and data ([experimental.stack] in
# supabase/config.toml). The URL is compiled into the app, so rebuild after.
# scripts/e2e.sh runs it for you. Other fields in the file are kept; the file
# is gitignored.
set -euo pipefail

cd "$(dirname "$0")/.."
FILE=.env.local.json

# The new stack takes --env; the classic one, which CI and cloud sessions use,
# only -o env. They quote the values differently.
if ! status="$(supabase status --env --output-format text 2>/dev/null)" || ! grep -q '^API_URL=' <<<"$status"; then
  status="$(supabase status -o env 2>/dev/null || true)"
fi
value() { sed -n "s/^$1=[\"']\{0,1\}\([^\"']*\)[\"']\{0,1\}\$/\1/p" <<<"$status"; }
url="$(value API_URL)"
key="$(value PUBLISHABLE_KEY)"
if [[ -z "$url" || -z "$key" ]]; then
  echo "The local Supabase stack for this branch isn't running. Start it with: supabase start" >&2
  exit 1
fi

if [[ "${1:-}" == "--print" ]]; then
  echo "$url $key"
  exit 0
fi

python3 -I - "$FILE" "$url" "$key" <<'PY'
import json, os, sys

path, url, key = sys.argv[1:]
data = {}
if os.path.exists(path):
    with open(path) as f:
        data = json.load(f)
old = data.get("SUPABASE_URL")
data.setdefault("APP_ENV", "local")
data["SUPABASE_URL"] = url
data["SUPABASE_PUBLISHABLE_KEY"] = key
with open(path, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
print(f"{path}: {old or '(new)'} -> {url}" if old != url else f"{path} already points at {url}")
PY
