#!/usr/bin/env bash
# Run this ON the Pi after the first deploy.
# Creates the private settings folder, a systemd user service, and kiosk autostart.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG_DIR="${HOME}/.config/unplanned-life"
DATA_DIR="${HOME}/.local/share/unplanned-life"
UNIT_DIR="${HOME}/.config/systemd/user"
AUTOSTART_DIR="${HOME}/.config/autostart"

mkdir -p "${CONFIG_DIR}" "${DATA_DIR}" "${UNIT_DIR}" "${AUTOSTART_DIR}"
chmod 700 "${CONFIG_DIR}"

if [[ ! -f "${CONFIG_DIR}/settings.json" ]]; then
  cp "${ROOT}/pi/settings.example.json" "${CONFIG_DIR}/settings.json"
  chmod 600 "${CONFIG_DIR}/settings.json"
  echo "Created ${CONFIG_DIR}/settings.json"
  echo "Edit that file on the Pi. Put the Outlook ICS URL there. Do not copy it into git."
else
  echo "Keeping existing ${CONFIG_DIR}/settings.json"
fi

if [[ ! -x "${ROOT}/.venv/bin/python" ]]; then
  if ! python3 -m venv "${ROOT}/.venv"; then
    echo "Could not create the Python virtual environment." >&2
    echo "On the Pi, run: sudo apt install python3-venv python3-full" >&2
    exit 1
  fi
fi
"${ROOT}/.venv/bin/pip" install -r "${ROOT}/pi/requirements.txt"

cat > "${UNIT_DIR}/unplanned-life.service" <<EOF
[Unit]
Description=Unplanned Life glance server
After=network-online.target

[Service]
Type=simple
WorkingDirectory=${ROOT}/pi
Environment=UNPLANNED_SETTINGS=${CONFIG_DIR}/settings.json
Environment=UNPLANNED_CACHE=${DATA_DIR}/cache.sqlite
ExecStart=${ROOT}/.venv/bin/python ${ROOT}/pi/app.py
Restart=on-failure

[Install]
WantedBy=default.target
EOF

systemctl --user daemon-reload
systemctl --user enable --now unplanned-life.service

cat > "${AUTOSTART_DIR}/unplanned-life-kiosk.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Unplanned Life glance
Exec=${ROOT}/scripts/start-kiosk.sh
X-GNOME-Autostart-enabled=true
EOF

echo "Installed. Reboot the Pi to open the glance full screen."
echo "Dashboard: http://raspberrypi.local:5000/dashboard"
echo "Set apply_display_power to true in private settings when the monitor is attached."
