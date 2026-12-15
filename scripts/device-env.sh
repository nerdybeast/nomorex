#!/usr/bin/env bash
#
# Points .env.device.json at the local Supabase stack on this machine's
# current LAN address, so a phone on the same Wi-Fi can reach it.
#
# Usage:
#   ./scripts/device-env.sh              # detect the address and update the file
#   ./scripts/device-env.sh 192.168.1.5  # use this address instead
#   ./scripts/device-env.sh --check      # say whether the file is current; change nothing
#
# A phone can't use 127.0.0.1 (that's the phone itself), and the Mac's address
# changes with the network or the router's lease, so run this after switching
# networks, then rebuild: the URL is compiled into the app
# (flutter run --flavor local --dart-define-from-file=.env.device.json).
#
# The publishable key comes from the running stack (`supabase status`), and
# any other fields already in the file are kept. The file is gitignored.
set -euo pipefail

cd "$(dirname "$0")/.."
FILE=.env.device.json
PORT=54321

check=false
ip=""
case "${1:-}" in
  --check) check=true ;;
  -h | --help) sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  "") ;;
  *) ip="$1" ;;
esac

# This machine's address on the LAN: the interface the default route uses.
detect_ip() {
  if [[ "$(uname)" == "Darwin" ]]; then
    local iface
    iface="$(route -n get default 2>/dev/null | awk '/interface:/ {print $2}')"
    [[ -n "$iface" ]] && ipconfig getifaddr "$iface" 2>/dev/null && return
    ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null
  else
    ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i = 1; i < NF; i++) if ($i == "src") print $(i + 1)}'
  fi
}

if [[ -z "$ip" ]]; then
  ip="$(detect_ip || true)"
  if [[ -z "$ip" ]]; then
    echo "Couldn't find this machine's LAN address. Are you on a network? Pass it: $0 <ip>" >&2
    exit 1
  fi
fi
url="http://$ip:$PORT"

if $check; then
  current="$(python3 -I -c 'import json, sys; print(json.load(open(sys.argv[1])).get("SUPABASE_URL", ""))' "$FILE" 2>/dev/null || true)"
  if [[ "$current" == "$url" ]]; then
    echo "$FILE is current: $url"
  else
    echo "$FILE points at ${current:-nothing}, but this machine is at $url. Run $0 to update it." >&2
    exit 1
  fi
  exit 0
fi

if ! status_json="$(supabase status -o json 2>/dev/null)"; then
  echo "The local Supabase stack isn't running. Start it with: supabase start" >&2
  exit 1
fi

python3 -I - "$FILE" "$url" "$status_json" <<'PY'
import json, os, sys

path, url, status = sys.argv[1], sys.argv[2], json.loads(sys.argv[3])
key = status.get("PUBLISHABLE_KEY") or status.get("ANON_KEY")
if not key:
    sys.exit("supabase status didn't report a publishable key.")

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

if ! curl -s -o /dev/null --max-time 3 "$url/rest/v1/"; then
  echo "Warning: $url doesn't answer from this machine. Check the firewall lets port $PORT in." >&2
fi
echo "Rebuild the app on the phone to pick it up."
