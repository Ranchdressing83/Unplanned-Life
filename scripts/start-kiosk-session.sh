#!/usr/bin/env bash
# Start the kiosk from the desktop session. Safe to run more than once.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=${XDG_RUNTIME_DIR}/bus}"

if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
  for socket in "${XDG_RUNTIME_DIR}"/wayland-*; do
    if [[ -S "${socket}" ]]; then
      WAYLAND_DISPLAY="$(basename "${socket}")"
      export WAYLAND_DISPLAY
      break
    fi
  done
fi

# The wall calendar owns display power. Idle blanking would hide it during on hours.
pkill -x swayidle >/dev/null 2>&1 || true

systemctl --user import-environment \
  WAYLAND_DISPLAY DISPLAY XAUTHORITY XDG_SESSION_TYPE XDG_CURRENT_DESKTOP XDG_RUNTIME_DIR \
  >/dev/null 2>&1 || true

if systemctl --user start unplanned-life-kiosk.service >/dev/null 2>&1; then
  exit 0
fi

exec "${ROOT}/scripts/start-kiosk.sh"
