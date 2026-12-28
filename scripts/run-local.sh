#!/usr/bin/env bash
# Run the glance and dashboard on this computer with the sample calendar.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "${ROOT}/pi"
python3 -m pip install --user -r requirements.txt
export UNPLANNED_LOCAL=1
export UNPLANNED_ICS_FILE="${ROOT}/sample/demo.ics"
export UNPLANNED_CACHE="${ROOT}/pi/data/cache.sqlite"
export UNPLANNED_DASHBOARD_PASSWORD="${UNPLANNED_DASHBOARD_PASSWORD:-demo}"
echo "Glance:    http://127.0.0.1:5000/"
echo "Dashboard: http://127.0.0.1:5000/dashboard  password: ${UNPLANNED_DASHBOARD_PASSWORD}"
exec python3 app.py
