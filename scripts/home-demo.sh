#!/bin/zsh
# A Home Assistant with pretend lamps, sensors and speakers, for trying plan 82 without a real home.
#
#   scripts/home-demo.sh          fetches it the first time, then starts it at http://127.0.0.1:8124
#   scripts/home-demo.sh test     starts it if need be, and runs Sosia's own sign-in, orders and "tell me when" against it
#   scripts/home-demo.sh stop     stops it
#   scripts/home-demo.sh forget   stops it and forgets its users, tokens and states
#
# Everything is in build/home-demo, which git ignores: its own Python too. Nothing outside this Mac can reach it.
# The user's name and password are both "demo": it holds nothing.
set -euo pipefail
cd "${0:A:h:h}"

version=2026.12.2        # Released 2026-12-10
python=3.14.5            # Built 2026-05-10
newest=2026-12-18T00:00:00Z  # No package published after this is fetched: at least seven days old on 25 December 2026
port=8124

home="$PWD/build/home-demo"
config="$home/config"
pidfile="$home/pid"
export UV_PYTHON_INSTALL_DIR="$home/python" UV_CACHE_DIR="$home/cache" UV_EXCLUDE_NEWER="$newest"
export UV_PYTHON_PREFERENCE=only-managed

running() {
  [[ -f "$pidfile" ]] || return 1
  local pid; pid=$(<"$pidfile")
  # The number may have gone to another program since.
  ps -p "$pid" -o command= 2>/dev/null | grep -q "$home"
}

stop() {
  running || { print "not running"; return 0 }
  local pid; pid=$(<"$pidfile")
  kill -INT "$pid"
  for _ in {1..60}; do running || { print "stopped"; return 0 }; sleep 0.5; done
  print -u2 "it is still stopping (process $pid)"
  return 1
}

case "${1:-start}" in
  stop) stop; exit ;;
  forget)
    stop
    [[ -d "$config/.storage" ]] && mv "$config/.storage" "$home/forgotten-$(date +%s)"
    exit ;;
  test)
    "$0" start
    SOSIA_HOME_TESTS=1 swift test --filter LiveHomeTests 2>&1 | grep -aE "home:|error:|recorded an issue|passed|failed"
    exit $pipestatus[1] ;;
  start) ;;
  *) print -u2 "start, test, stop or forget"; exit 2 ;;
esac

# The first time, its one user is made: demo, demo.
owner() {
  local at="http://127.0.0.1:$port" client="http://127.0.0.1:$port/" json='Content-Type: application/json'
  curl -s "$at/api/onboarding" | grep -q '"step": *"user", *"done": *true' && return 0
  local code; code=$(curl -s -H "$json" "$at/api/onboarding/users" \
    -d "{\"client_id\":\"$client\",\"name\":\"demo\",\"username\":\"demo\",\"password\":\"demo\",\"language\":\"en\"}" \
    | sed -n 's/.*"auth_code": *"\([^"]*\)".*/\1/p')
  local token; token=$(curl -s "$at/auth/token" -d grant_type=authorization_code -d "code=$code" \
    --data-urlencode "client_id=$client" | sed -n 's/.*"access_token": *"\([^"]*\)".*/\1/p')
  local step
  for step in core_config analytics; do
    curl -s -o /dev/null -H "$json" -H "Authorization: Bearer $token" "$at/api/onboarding/$step" -d '{}'
  done
  curl -s -o /dev/null -H "$json" -H "Authorization: Bearer $token" "$at/api/onboarding/integration" \
    -d "{\"client_id\":\"$client\",\"redirect_uri\":\"$client\"}"
}

command -v uv >/dev/null || { print -u2 "uv is needed: https://docs.astral.sh/uv/"; exit 1 }
if running; then print "running already: http://127.0.0.1:$port"; exit; fi

mkdir -p "$config"
if [[ ! -x "$home/venv/bin/hass" ]]; then
  uv venv --python "$python" "$home/venv"
  uv pip install --python "$home/venv/bin/python" "homeassistant==$version"
fi

cat > "$config/configuration.yaml" <<Y
homeassistant:
  name: Demo home
  unit_system: metric
  time_zone: Europe/London
  country: GB
frontend:
config:
demo:
logger:
  default: warning
Y

# Only this Mac may reach it. Written as the setting already confirmed: one in the file above is dropped after five minutes
# for the usual one, which the whole network can reach.
mkdir -p "$config/.storage"
cat > "$config/.storage/http" <<J
{"version": 3, "minor_version": 2, "key": "http", "data": {"pending": null, "yaml_migration_done": true, "stable": {
  "server_host": ["127.0.0.1"], "server_port": $port, "cors_allowed_origins": [], "login_attempts_threshold": -1,
  "ip_ban_enabled": true, "ssl_profile": "intermediate_v6", "use_x_frame_options": true,
  "ssl_peer_certificate_remote": false, "created_at": "2026-12-25T00:00:00+00:00", "error": null, "error_message": null}}}
J

cd "$home"
nohup "$home/venv/bin/hass" --config "$config" >"$home/out.log" 2>&1 &
print $! > "$pidfile"
print "starting; the first time it fetches more"
for _ in {1..240}; do
  if curl -s -o /dev/null --max-time 2 "http://127.0.0.1:$port/manifest.json"; then
    if lsof -nP -a -p "$(<"$pidfile")" -iTCP -sTCP:LISTEN | awk 'NR > 1 {print $9}' | grep -qv '^127\.0\.0\.1:'; then
      print -u2 "others on the network could reach it, so it is stopped again"
      stop
      exit 1
    fi
    owner
    print "ready: http://127.0.0.1:$port"
    exit
  fi
  running || { print -u2 "it ended; see $home/out.log"; tail -5 "$home/out.log" >&2; exit 1 }
  sleep 1
done
print -u2 "it didn't answer in time; see $home/out.log"
exit 1
