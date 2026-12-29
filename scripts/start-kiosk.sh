#!/usr/bin/env bash
# Full-screen local glance. Waits for the local server, then opens Chromium.
set -euo pipefail

URL="http://127.0.0.1:5000/"
for _ in $(seq 1 60); do
  if curl -fsS "${URL}health" >/dev/null 2>&1; then
    break
  fi
  sleep 1
done

export DISPLAY="${DISPLAY:-:0}"
systemctl --user import-environment DISPLAY WAYLAND_DISPLAY XAUTHORITY 2>/dev/null || true
xset s off || true
xset dpms 0 0 0 || true
xset +dpms || true
xset s noblank || true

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

exec "${BROWSER}" \
  --kiosk \
  --noerrdialogs \
  --disable-infobars \
  --check-for-update-interval=31536000 \
  --user-data-dir="${HOME}/.config/unplanned-life/chromium" \
  "${URL}"
