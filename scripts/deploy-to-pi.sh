#!/usr/bin/env bash
# Copy the Pi app over SSH on the current Wi-Fi and restart it.
# Uses the Pi hostname. Does not copy private settings or the SQLite cache.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PI_USER="${PI_USER:-pi}"
PI_HOST="${PI_HOST:-raspberrypi.local}"
REMOTE_DIR="${REMOTE_DIR:-/home/${PI_USER}/unplanned-life}"

echo "Deploying to ${PI_USER}@${PI_HOST}:${REMOTE_DIR}"
echo "Private settings and the SQLite cache stay on the Pi."

ssh "${PI_USER}@${PI_HOST}" "mkdir -p '${REMOTE_DIR}/pi' '${REMOTE_DIR}/scripts' '${REMOTE_DIR}/sample'"

rsync -az --delete \
  --exclude 'data/' \
  --exclude '__pycache__/' \
  --exclude '.pytest_cache/' \
  --exclude 'settings.json' \
  --exclude 'settings.local.json' \
  --exclude 'settings.demo.json' \
  --exclude '*service-account*.json' \
  "${ROOT}/pi/" "${PI_USER}@${PI_HOST}:${REMOTE_DIR}/pi/"

rsync -az \
  "${ROOT}/scripts/" "${PI_USER}@${PI_HOST}:${REMOTE_DIR}/scripts/"

rsync -az \
  "${ROOT}/sample/" "${PI_USER}@${PI_HOST}:${REMOTE_DIR}/sample/"

ssh "${PI_USER}@${PI_HOST}" bash -s <<EOF
set -euo pipefail
cd '${REMOTE_DIR}/pi'
python3 -m pip install --user -r requirements.txt
if systemctl --user list-unit-files unplanned-life.service >/dev/null 2>&1; then
  systemctl --user restart unplanned-life.service || true
fi
if systemctl list-unit-files unplanned-life.service >/dev/null 2>&1; then
  sudo systemctl restart unplanned-life.service || true
fi
pgrep -f '${REMOTE_DIR}/pi/app.py' >/dev/null && pkill -f '${REMOTE_DIR}/pi/app.py' || true
nohup python3 '${REMOTE_DIR}/pi/app.py' >/tmp/unplanned-life.log 2>&1 &
echo "Glance restarted. Open the Pi screen or http://${PI_HOST}:5000/"
EOF
