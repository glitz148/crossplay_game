#!/usr/bin/env bash
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
GODOT=${GODOT:-godot}
LOG_DIR=$(mktemp -d)
relay_pid=""
host_pid=""
client_pids=""

cleanup() {
  for pid in $client_pids $host_pid $relay_pid; do
    if [ -n "$pid" ]; then
      kill "$pid" 2>/dev/null || true
    fi
  done
  if [ "${KEEP_LOGS:-0}" = "1" ]; then
    echo "LOG_DIR=$LOG_DIR"
  else
    rm -rf "$LOG_DIR"
  fi
}
trap cleanup EXIT

cd "$ROOT" || exit 1
timeout 420 "$GODOT" --headless --path . res://relay/relay_server.tscn -- --bind=127.0.0.1 > "$LOG_DIR/relay.log" 2>&1 &
relay_pid=$!
sleep 1
timeout 420 "$GODOT" --headless --path . res://tests/online_test.tscn -- --role=host --players=4 > "$LOG_DIR/host.log" 2>&1 &
host_pid=$!

code=""
for _ in $(seq 1 100); do
  code=$(sed -n 's/.*ROOM_CODE=\([A-Z0-9]*\).*/\1/p' "$LOG_DIR/host.log" | head -1)
  if [ -n "$code" ]; then
    break
  fi
  sleep 0.1
done

if [ -z "$code" ]; then
  cat "$LOG_DIR/relay.log" "$LOG_DIR/host.log"
  exit 1
fi

for i in 1 2 3; do
  timeout 420 "$GODOT" --headless --path . res://tests/online_test.tscn -- --role=client --code="$code" --players=4 --client-index="$i" > "$LOG_DIR/client$i.log" 2>&1 &
  client_pids="$client_pids $!"
done

status=0
for pid in $client_pids; do
  wait "$pid" || status=1
done
wait "$host_pid" || status=1

for log in "$LOG_DIR"/*.log; do
  echo "=== $(basename "$log") ==="
  cat "$log"
  if grep -qE 'SCRIPT ERROR|ERROR:|TEST FAIL' "$log"; then
    status=1
  fi
done

exit "$status"
