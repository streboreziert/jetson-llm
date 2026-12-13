#!/bin/bash
# Installs jetson-llm on a Jetson that is already set up, instead of flashing a new SD card.
#
#   git clone <this repo> && cd jetson-llm
#   nano config.env                 # pick MODEL
#   sudo ./install.sh               # or: sudo ./install.sh --model qwen2.5-1.5b
set -euo pipefail
repo=$(cd "$(dirname "$0")" && pwd)

[ "$(id -u)" -eq 0 ] || { echo "Run it with sudo: sudo ./install.sh" >&2; exit 1; }
[ -f /etc/nv_tegra_release ] || { echo "This doesn't look like a Jetson (no /etc/nv_tegra_release)." >&2; exit 1; }

model=
if [ "${1:-}" = --model ]; then model=${2:?--model needs a name}; fi

"$repo/tools/install-payload.sh" / "$model"
rm -f /opt/jetson-llm/state/setup-done
systemctl daemon-reload
systemctl stop jetson-llm.service 2>/dev/null || true
systemctl enable jetson-llm-setup.service >/dev/null 2>&1
systemctl restart jetson-llm-setup.service

port=$(sed -n 's/^PORT=//p' /opt/jetson-llm/config.env | tail -n 1 | tr -d "\"'")
echo
echo "Setup runs in the background. Watch it at http://$(hostname).local:${port:-8080}"
echo "or in the terminal with: jetson-llm logs"
