#!/usr/bin/env bash
# Copy the Pi app over SSH on the current Wi-Fi and restart it.
# Uses the Pi hostname. Does not copy private settings or the SQLite cache.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PI_USER="${PI_USER:-pi}"
PI_HOST="${PI_HOST:-raspberrypi.local}"
REMOTE_DIR="${REMOTE_DIR:-/home/${PI_USER}/unplanned-life}"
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
  "${ROOT}/scripts/" "${PI_USER}@${PI_HOST}:${REMOTE_DIR}/scripts/"

rsync -az \
  -e "${RSYNC_SSH}" \
  "${ROOT}/sample/" "${PI_USER}@${PI_HOST}:${REMOTE_DIR}/sample/"

ssh_pi bash -s <<EOF
set -euo pipefail
cd '${REMOTE_DIR}'
if [[ ! -x .venv/bin/python ]]; then
  if ! python3 -m venv .venv; then
    echo "Could not create the Python virtual environment." >&2
    echo "On the Pi, run: sudo apt install python3-venv python3-full" >&2
    exit 1
  fi
fi
.venv/bin/pip install -r pi/requirements.txt
if systemctl --user cat unplanned-life.service >/dev/null 2>&1; then
  systemctl --user restart unplanned-life.service
elif systemctl cat unplanned-life.service >/dev/null 2>&1; then
  sudo -n systemctl restart unplanned-life.service
else
  pkill -f '${REMOTE_DIR}/pi/app.py' || true
  nohup '${REMOTE_DIR}/.venv/bin/python' '${REMOTE_DIR}/pi/app.py' >/tmp/unplanned-life.log 2>&1 &
fi
for attempt in \$(seq 1 15); do
  if curl -fsS --max-time 1 http://127.0.0.1:5000/health >/dev/null; then
    break
  fi
  if [[ "\${attempt}" == 15 ]]; then
    echo "Glance server did not become healthy." >&2
    exit 1
  fi
  sleep 1
done
echo "Glance restarted. Open the Pi screen or http://${PI_HOST}:5000/"
EOF
