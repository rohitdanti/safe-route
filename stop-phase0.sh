#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PID_DIR="$ROOT_DIR/.run/pids"

if [[ -d "$PID_DIR" ]]; then
  for pid_file in "$PID_DIR"/*.pid; do
    [[ -e "$pid_file" ]] || continue

    name="$(basename "$pid_file" .pid)"
    pid="$(cat "$pid_file")"

    if kill -0 "$pid" 2>/dev/null; then
      echo "[stop] $name (pid $pid)"
      kill "$pid" || true
    else
      echo "[skip] $name is not running"
    fi

    rm -f "$pid_file"
  done
fi

echo "[infra] Stopping Docker Compose dependencies"
docker compose --env-file "$ROOT_DIR/.env.shared" -f "$ROOT_DIR/infra/docker/docker-compose.yml" down

echo "Phase 0 stack stopped."
