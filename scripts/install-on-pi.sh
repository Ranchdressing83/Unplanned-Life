#!/usr/bin/env bash
# Idempotent Pi setup. Safe to run from deploy-to-pi.sh or by hand on the Pi.
# Creates private settings if missing, systemd user units, lingering, and
# desktop autostart for labwc, wayfire, and X11.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG_DIR="${HOME}/.config/unplanned-life"
DATA_DIR="${HOME}/.local/share/unplanned-life"
UNIT_DIR="${HOME}/.config/systemd/user"
AUTOSTART_DIR="${HOME}/.config/autostart"
LABWC_DIR="${HOME}/.config/labwc"
WAYFIRE_INI="${HOME}/.config/wayfire.ini"
MARKER_BEGIN="# BEGIN Unplanned Life kiosk"
MARKER_END="# END Unplanned Life kiosk"

mkdir -p "${CONFIG_DIR}" "${DATA_DIR}" "${UNIT_DIR}" "${AUTOSTART_DIR}" "${LABWC_DIR}"
chmod 700 "${CONFIG_DIR}"
chmod +x "${ROOT}/scripts/start-kiosk.sh" "${ROOT}/scripts/start-kiosk-session.sh" \
  "${ROOT}/scripts/install-on-pi.sh" "${ROOT}/scripts/deploy-to-pi.sh" 2>/dev/null || true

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

if ! command -v wlopm >/dev/null 2>&1; then
  echo "wlopm is not installed. Wayland blanking needs the Raspberry Pi OS desktop tools." >&2
fi

export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=${XDG_RUNTIME_DIR}/bus}"

cat > "${UNIT_DIR}/unplanned-life.service" <<EOF
[Unit]
Description=Unplanned Life glance server
After=network-online.target

[Service]
Type=simple
WorkingDirectory=${ROOT}/pi
Environment=UNPLANNED_SETTINGS=${CONFIG_DIR}/settings.json
Environment=UNPLANNED_CACHE=${DATA_DIR}/cache.sqlite
Environment=XDG_RUNTIME_DIR=/run/user/%U
ExecStart=${ROOT}/.venv/bin/python ${ROOT}/pi/app.py
Restart=always
RestartSec=3

[Install]
WantedBy=default.target
EOF

cat > "${UNIT_DIR}/unplanned-life-kiosk.service" <<EOF
[Unit]
Description=Unplanned Life kiosk browser
After=unplanned-life.service
PartOf=graphical-session.target

[Service]
Type=simple
WorkingDirectory=${ROOT}
Environment=XDG_RUNTIME_DIR=/run/user/%U
ExecStart=${ROOT}/scripts/start-kiosk.sh
Restart=on-failure
RestartSec=3

[Install]
WantedBy=default.target
EOF

systemctl --user daemon-reload
systemctl --user enable --now unplanned-life.service
systemctl --user enable unplanned-life-kiosk.service

if command -v loginctl >/dev/null 2>&1; then
  if ! loginctl enable-linger "$(id -un)" >/dev/null 2>&1; then
    sudo -n loginctl enable-linger "$(id -un)" >/dev/null 2>&1 || \
      echo "Could not enable lingering. The glance server may wait for a login after reboot." >&2
  fi
fi

write_marked_block() {
  local file="$1"
  local block="$2"
  mkdir -p "$(dirname "${file}")"
  touch "${file}"
  local tmp
  tmp="$(mktemp)"
  awk -v begin="${MARKER_BEGIN}" -v end="${MARKER_END}" '
    $0 == begin { skip=1; next }
    $0 == end { skip=0; next }
    !skip { print }
  ' "${file}" > "${tmp}"
  {
    cat "${tmp}"
    printf '\n%s\n%s\n%s\n' "${MARKER_BEGIN}" "${block}" "${MARKER_END}"
  } > "${file}"
  rm -f "${tmp}"
}

disable_idle_blanking() {
  local file="$1"
  [[ -f "${file}" ]] || return 0
  local tmp
  tmp="$(mktemp)"
  while IFS= read -r line || [[ -n "${line}" ]]; do
    if [[ "${line}" == *swayidle* && "${line}" != \#* ]]; then
      printf '# Unplanned Life owns display power: %s\n' "${line}"
    else
      printf '%s\n' "${line}"
    fi
  done < "${file}" > "${tmp}"
  mv "${tmp}" "${file}"
}

LABWC_BLOCK="${ROOT}/scripts/start-kiosk-session.sh &"
write_marked_block "${LABWC_DIR}/autostart" "${LABWC_BLOCK}"
disable_idle_blanking "${LABWC_DIR}/autostart"

if [[ -f "${WAYFIRE_INI}" ]] || pgrep -x wayfire >/dev/null 2>&1; then
  touch "${WAYFIRE_INI}"
  if ! grep -q 'unplanned_life_kiosk' "${WAYFIRE_INI}"; then
    if grep -q '^\[autostart\]' "${WAYFIRE_INI}"; then
      tmp="$(mktemp)"
      awk -v cmd="${ROOT}/scripts/start-kiosk-session.sh" '
        { print }
        /^\[autostart\]/ && !done { print "unplanned_life_kiosk = " cmd; done=1 }
      ' "${WAYFIRE_INI}" > "${tmp}"
      mv "${tmp}" "${WAYFIRE_INI}"
    else
      printf '\n[autostart]\nunplanned_life_kiosk = %s\n' \
        "${ROOT}/scripts/start-kiosk-session.sh" >> "${WAYFIRE_INI}"
    fi
  fi
fi

cat > "${AUTOSTART_DIR}/unplanned-life-kiosk.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Unplanned Life glance
Exec=${ROOT}/scripts/start-kiosk-session.sh
X-GNOME-Autostart-enabled=true
EOF

# Stop a leftover manual Chromium so the supervised kiosk can own the profile.
pkill -f -- "--user-data-dir=${CONFIG_DIR}/chromium" >/dev/null 2>&1 || true

if systemctl --user restart unplanned-life-kiosk.service >/dev/null 2>&1; then
  echo "Kiosk service restarted."
else
  echo "Kiosk will start with the next desktop session."
fi

echo "Installed. The glance server and kiosk start after reboot without a login on the Pi."
echo "Dashboard: http://$(hostname).local:5000/dashboard"
echo "Set apply_display_power to true in private settings when the monitor is attached."
