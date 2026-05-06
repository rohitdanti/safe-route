#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG_DIR="$ROOT_DIR/.run/logs"
PID_DIR="$ROOT_DIR/.run/pids"

mkdir -p "$LOG_DIR" "$PID_DIR"

port_in_use() {
  lsof -iTCP:"$1" -sTCP:LISTEN -t &>/dev/null
}

start_background() {
  local name="$1"
  local workdir="$2"
  local command="$3"
  local port="${4:-}"
  local pid_file="$PID_DIR/${name}.pid"
  local log_file="$LOG_DIR/${name}.log"

  if [[ -f "$pid_file" ]]; then
    local old_pid
    old_pid="$(cat "$pid_file")"
    if kill -0 "$old_pid" 2>/dev/null; then
      echo "[skip] $name is already running (pid $old_pid)"
      return
    fi
    rm -f "$pid_file"
  fi

  if [[ -n "$port" ]] && port_in_use "$port"; then
    echo "[skip] $name — port $port is already in use"
    return
  fi

  echo "[start] $name"
  (
    cd "$workdir"
    nohup bash -lc "$command" >"$log_file" 2>&1 &
    echo $! >"$pid_file"
  )
}

echo "Starting Phase 0 stack from: $ROOT_DIR"

echo "[infra] Starting Docker Compose dependencies"
docker compose --env-file "$ROOT_DIR/.env.shared" -f "$ROOT_DIR/infra/docker/docker-compose.yml" up -d

start_background "graphql-gateway"    "$ROOT_DIR/services/graphql-gateway"    "pnpm dev"                                 4000
start_background "auth-service"        "$ROOT_DIR/services/auth-service"        "pnpm dev"                                 4001
start_background "parking-service"     "$ROOT_DIR/services/parking-service"     "gradle bootRun"                           8081
start_background "reservation-service" "$ROOT_DIR/services/reservation-service" "gradle bootRun"                           8082
start_background "payment-service"     "$ROOT_DIR/services/payment-service"     "gradle bootRun"                           8083
start_background "operator-service"    "$ROOT_DIR/services/operator-service"    "gradle bootRun"                           8084
start_background "route-service"       "$ROOT_DIR/services/route-service"       "go run ./cmd/server"                      8085
start_background "notification-worker" "$ROOT_DIR/services/notification-worker" "\"$ROOT_DIR/.venv/bin/python\" main.py"

echo
echo "Phase 0 startup triggered."
echo "Logs: $LOG_DIR"
echo "PIDs: $PID_DIR"
echo
echo "Quick checks:"
echo "  curl http://localhost:4000/internal/health"
echo "  curl http://localhost:4001/internal/health"
echo "  curl http://localhost:8081/internal/health"
echo "  curl http://localhost:8082/internal/health"
echo "  curl http://localhost:8083/internal/health"
echo "  curl http://localhost:8084/internal/health"
echo "  curl http://localhost:8085/internal/health"
