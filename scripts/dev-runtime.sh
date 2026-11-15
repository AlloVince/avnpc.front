#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SELF="$ROOT/scripts/dev-runtime.sh"
LABEL="com.allovince.dev.avnpc.front"
DOMAIN="gui/$(id -u)"
PORT="${PORT:-18348}"
CONTENT_ROOT="${CONTENT_ROOT:-$ROOT/../avnpc.content/source}"
LOG="${LOG:-/tmp/avnpc.front-dev.log}"

job_exists() {
  launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1
}

repo_listeners() {
  local pid cwd ports port
  while IFS= read -r pid; do
    [ -n "$pid" ] || continue
    cwd="$(lsof -a -p "$pid" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' || true)"
    if [[ "$cwd" == "$ROOT" || "$cwd" == "$ROOT/"* ]]; then
      ports="$(lsof -nP -a -p "$pid" -iTCP -sTCP:LISTEN -Fn 2>/dev/null | sed -nE 's/^n.*:([0-9]+)$/\1/p' || true)"
      for port in $ports; do printf '%s %s\n' "$pid" "$port"; done
    fi
  done < <(lsof -nP -a -c node -iTCP -sTCP:LISTEN -Fp 2>/dev/null | sed -n 's/^p//p' | sort -u)
}

healthy() {
  curl -fsS --max-time 3 "http://127.0.0.1:$PORT/" >/dev/null
}

state() {
  local listeners count managed=false
  listeners="$(repo_listeners)"
  count="$(printf '%s\n' "$listeners" | sed '/^$/d' | wc -l | tr -d ' ')"
  job_exists && managed=true

  if [ "$managed" = false ] && [ "$count" -eq 0 ]; then
    echo "stopped"
    return 3
  fi

  if [ "$managed" = true ] && [ "$count" -eq 1 ] &&
     printf '%s\n' "$listeners" | awk -v port="$PORT" '$2 == port {ok=1} END {exit !ok}'; then
    if healthy; then
      echo "running: 127.0.0.1:$PORT"
      return 0
    fi
    echo "degraded: listener is up but HTTP smoke failed"
    return 1
  fi

  if [ "$managed" = false ]; then
    echo "degraded: unmanaged listener(s)"
  elif [ "$count" -eq 0 ]; then
    echo "degraded: launchd job exists without the canonical HTTP listener"
  else
    echo "degraded: unexpected or ambiguous listeners"
  fi
  [ -n "$listeners" ] && printf '%s\n' "$listeners"
  return 1
}

case "${1:-}" in
  run)
    node_bin="${2:?missing node bin}"
    export PATH="$ROOT/node_modules/.bin:$node_bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    export CONTENT_ROOT
    cd "$ROOT"
    exec pnpm dev
    ;;
  start)
    test -d "$CONTENT_ROOT" || { echo "missing CONTENT_ROOT: $CONTENT_ROOT" >&2; exit 1; }
    rc=0
    state >/tmp/avnpc.front-status.$$ 2>&1 || rc=$?
    if [ "$rc" -eq 0 ]; then
      cat /tmp/avnpc.front-status.$$
      rm -f /tmp/avnpc.front-status.$$
      exit 0
    fi
    if [ "$rc" -eq 1 ] && ! job_exists; then
      cat /tmp/avnpc.front-status.$$ >&2
      rm -f /tmp/avnpc.front-status.$$
      exit 1
    fi
    rm -f /tmp/avnpc.front-status.$$
    job_exists && launchctl remove "$LABEL" >/dev/null 2>&1 || true
    node_bin="$(dirname "$(realpath "$(command -v node)")")"
    : >"$LOG"
    launchctl submit -l "$LABEL" -o "$LOG" -e "$LOG" -- "$SELF" run "$node_bin"
    for _ in {1..100}; do
      sleep 0.2
      rc=0
      state >/tmp/avnpc.front-status.$$ 2>&1 || rc=$?
      if [ "$rc" -eq 0 ]; then
        cat /tmp/avnpc.front-status.$$
        rm -f /tmp/avnpc.front-status.$$
        exit 0
      fi
    done
    echo "failed to start; see $LOG" >&2
    tail -80 "$LOG" >&2 || true
    rm -f /tmp/avnpc.front-status.$$
    exit 1
    ;;
  stop)
    listeners="$(repo_listeners)"
    if ! job_exists; then
      if [ -n "$listeners" ]; then
        echo "degraded: unmanaged listener(s); refusing to stop them" >&2
        printf '%s\n' "$listeners" >&2
        exit 1
      fi
      echo "stopped"
      exit 0
    fi
    launchctl remove "$LABEL"
    for _ in {1..75}; do
      sleep 0.2
      [ -z "$(repo_listeners)" ] && { echo "stopped"; exit 0; }
    done
    echo "degraded: managed job stopped but listener remains" >&2
    repo_listeners >&2
    exit 1
    ;;
  restart)
    "$0" stop
    "$0" start
    ;;
  status)
    rc=0
    state || rc=$?
    [ "$rc" -eq 3 ] && exit 0
    exit "$rc"
    ;;
  logs)
    touch "$LOG"
    exec tail -f "$LOG"
    ;;
  *)
    echo "usage: $0 {start|stop|restart|status|logs}" >&2
    exit 2
    ;;
esac
