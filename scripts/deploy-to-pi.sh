#!/usr/bin/env bash
# Copy the Pi app over SSH on the current Wi-Fi, apply setup, and restart
# the glance server and kiosk. Does not copy private settings or the SQLite cache.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LOCAL_DEPLOY="${ROOT}/scripts/pi-deploy.local"
PLIST="${ROOT}/ios/HabitCalendar/FirebaseConfig.plist"

ENV_PI_USER="${PI_USER-}"
ENV_PI_HOST="${PI_HOST-}"
ENV_REMOTE_DIR="${REMOTE_DIR-}"

if [[ -f "${LOCAL_DEPLOY}" ]]; then
  # Optional private Mac settings. Never commit this file.
  # shellcheck disable=SC1090
  source "${LOCAL_DEPLOY}"
fi

PI_USER="${ENV_PI_USER:-${PI_USER:-pi}}"
PI_HOST="${ENV_PI_HOST:-${PI_HOST:-}}"
if [[ -z "${PI_HOST}" && -f "${PLIST}" ]] && command -v /usr/libexec/PlistBuddy >/dev/null 2>&1; then
  PLIST_HOST="$(/usr/libexec/PlistBuddy -c 'Print :PI_HOST' "${PLIST}" 2>/dev/null || true)"
  if [[ -n "${PLIST_HOST}" && "${PLIST_HOST}" != "raspberrypi.local" ]]; then
    PI_HOST="${PLIST_HOST}"
  fi
fi
PI_HOST="${PI_HOST:-raspberrypi.local}"
REMOTE_DIR="${ENV_REMOTE_DIR:-${REMOTE_DIR:-/home/${PI_USER}/unplanned-life}}"
# Keep this short. macOS rejects long Unix socket paths, and TMPDIR is already long.
CONTROL_PATH="/tmp/ul-ssh-%C"

ssh_pi() {
  ssh -o ControlMaster=auto -o ControlPath="${CONTROL_PATH}" -o ControlPersist=120 \
    "${PI_USER}@${PI_HOST}" "$@"
}

cleanup() {
  ssh -o ControlPath="${CONTROL_PATH}" -O exit "${PI_USER}@${PI_HOST}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

echo "Deploying to ${PI_USER}@${PI_HOST}:${REMOTE_DIR}"
echo "Private settings and the SQLite cache stay on the Pi."
echo "Enter the Pi password once if SSH asks."

ssh_pi "mkdir -p '${REMOTE_DIR}/pi' '${REMOTE_DIR}/scripts' '${REMOTE_DIR}/sample'"

RSYNC_SSH="ssh -o ControlMaster=auto -o ControlPath=${CONTROL_PATH} -o ControlPersist=120"

rsync -az --delete \
  -e "${RSYNC_SSH}" \
  --exclude 'data/' \
  --exclude '.venv/' \
  --exclude '__pycache__/' \
  --exclude '.pytest_cache/' \
  --exclude 'settings.json' \
  --exclude 'settings.local.json' \
  --exclude 'settings.demo.json' \
  --exclude '*service-account*.json' \
  "${ROOT}/pi/" "${PI_USER}@${PI_HOST}:${REMOTE_DIR}/pi/"

rsync -az \
  -e "${RSYNC_SSH}" \
  --exclude 'pi-deploy.local' \
  "${ROOT}/scripts/" "${PI_USER}@${PI_HOST}:${REMOTE_DIR}/scripts/"

rsync -az \
  -e "${RSYNC_SSH}" \
  "${ROOT}/sample/" "${PI_USER}@${PI_HOST}:${REMOTE_DIR}/sample/"

ssh_pi bash -s <<EOF
set -euo pipefail
export XDG_RUNTIME_DIR="/run/user/\$(id -u)"
export DBUS_SESSION_BUS_ADDRESS="unix:path=\${XDG_RUNTIME_DIR}/bus"
cd '${REMOTE_DIR}'
chmod +x scripts/*.sh
UNPLANNED_DEFER_KIOSK=1 ./scripts/install-on-pi.sh
systemctl --user restart unplanned-life.service
for attempt in \$(seq 1 15); do
  if curl -fsS --max-time 1 http://127.0.0.1:5000/health >/dev/null 2>&1; then
    break
  fi
  if [[ "\${attempt}" == 15 ]]; then
    echo "Glance server did not become healthy." >&2
    journalctl --user -u unplanned-life.service -n 20 --no-pager >&2
    exit 1
  fi
  sleep 1
done
echo "Glance server is healthy at http://${PI_HOST}:5000/."
if ! systemctl --user restart unplanned-life-kiosk.service ||
   ! systemctl --user is-active --quiet unplanned-life-kiosk.service; then
  echo "The kiosk service failed to start." >&2
  journalctl --user -u unplanned-life-kiosk.service -n 20 --no-pager >&2
  exit 1
fi
echo "Kiosk service is running. If the wall is blank, check the display schedule and kiosk log."
EOF
