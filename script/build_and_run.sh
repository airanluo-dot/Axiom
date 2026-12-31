#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
MODE="${1:-run}"
case "$MODE" in run|--debug|--logs|--telemetry|--verify) ;; *) echo "Usage: $0 [--debug|--logs|--telemetry|--verify]" >&2; exit 2;; esac
if [[ "$MODE" == --verify ]]; then
  if pgrep -x Axiom >/dev/null; then
    echo "An existing Axiom process would invalidate the launch check." >&2
    exit 1
  fi
else
  pkill -x Axiom >/dev/null 2>&1 || true
fi
./script/package_app.sh debug
APP_BUNDLE="$ROOT_DIR/dist/Axiom.app"
if [[ "$MODE" == --debug ]]; then exec lldb -- "$APP_BUNDLE/Contents/MacOS/Axiom"; fi
/usr/bin/open -n "$APP_BUNDLE"
case "$MODE" in
  --logs) exec /usr/bin/log stream --info --style compact --predicate 'process == "Axiom"';;
  --telemetry) exec /usr/bin/log stream --info --style compact --predicate 'subsystem == "io.github.airanluo-dot.Axiom"';;
  --verify) sleep 2; pgrep -x Axiom >/dev/null;;
esac

