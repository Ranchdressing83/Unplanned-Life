#!/usr/bin/env bash
# Full-screen local glance. Restarts Chromium if it exits or crashes.
# Independent of any SSH session: uses the local desktop Wayland/X11 sockets.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
URL="http://127.0.0.1:5000/"
PROFILE="${HOME}/.config/unplanned-life/chromium"
LOCK_DIR="${HOME}/.config/unplanned-life"
LOCK_FILE="${LOCK_DIR}/kiosk.lock"
RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"

mkdir -p "${LOCK_DIR}" "${PROFILE}"
exec 9>"${LOCK_FILE}"
if ! flock -n 9; then
  echo "Unplanned Life kiosk is already running."
  exit 0
fi

export XDG_RUNTIME_DIR="${RUNTIME_DIR}"
if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
  for socket in "${RUNTIME_DIR}"/wayland-*; do
    if [[ -S "${socket}" ]]; then
      WAYLAND_DISPLAY="$(basename "${socket}")"
      export WAYLAND_DISPLAY
      break
    fi
  done
fi
if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
  export DISPLAY="${DISPLAY:-:0}"
fi

display_ready() {
  if [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
    [[ -S "${RUNTIME_DIR}/${WAYLAND_DISPLAY}" ]] && return 0
  fi
  [[ -n "${DISPLAY:-}" ]] && xset q >/dev/null 2>&1
}

for _ in $(seq 1 90); do
  if display_ready && curl -fsS "${URL}health" >/dev/null 2>&1; then
    break
  fi
  if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
    for socket in "${RUNTIME_DIR}"/wayland-*; do
      if [[ -S "${socket}" ]]; then
        WAYLAND_DISPLAY="$(basename "${socket}")"
        export WAYLAND_DISPLAY
        break
      fi
    done
  fi
  sleep 1
done

if ! display_ready; then
  echo "Kiosk could not find a desktop display. Check that Raspberry Pi OS desktop auto-login is enabled." >&2
  exit 1
fi

if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
  xset s off >/dev/null 2>&1 || true
  xset dpms 0 0 0 >/dev/null 2>&1 || true
  xset +dpms >/dev/null 2>&1 || true
  xset s noblank >/dev/null 2>&1 || true
fi

BROWSER=""
for candidate in chromium-browser chromium google-chrome; do
  if command -v "${candidate}" >/dev/null 2>&1; then
    BROWSER="${candidate}"
    break
  fi
done

if [[ -z "${BROWSER}" ]]; then
  echo "Chromium is not installed." >&2
  exit 1
fi

profile_in_use() {
  pgrep -f -- "--user-data-dir=${PROFILE}" >/dev/null 2>&1
}

clear_stale_profile_locks() {
  if profile_in_use; then
    return 0
  fi
  rm -f \
    "${PROFILE}/SingletonLock" \
    "${PROFILE}/SingletonSocket" \
    "${PROFILE}/SingletonCookie"
}

stop_profile_browser() {
  if profile_in_use; then
    pkill -f -- "--user-data-dir=${PROFILE}" >/dev/null 2>&1 || true
    sleep 1
  fi
}

while true; do
  if ! display_ready || ! curl -fsS "${URL}health" >/dev/null 2>&1; then
    sleep 2
    continue
  fi
  stop_profile_browser
  clear_stale_profile_locks
  OZONE=(--ozone-platform=x11)
  if [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
    OZONE=(--ozone-platform=wayland)
  fi
  "${BROWSER}" \
    --kiosk \
    --noerrdialogs \
    --disable-infobars \
    --no-first-run \
    --disable-session-crashed-bubble \
    --hide-crash-restore-bubble \
    --disable-restore-session-state \
    --disable-features=Translate,TranslateUI \
    --password-store=basic \
    --check-for-update-interval=31536000 \
    --user-data-dir="${PROFILE}" \
    "${OZONE[@]}" \
    "${URL}" || true
  sleep 2
done
