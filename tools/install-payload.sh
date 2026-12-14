#!/bin/bash
# Copies jetson-llm into a root filesystem (a mounted SD card image, or / on a running Jetson)
# and enables the first-boot setup service.
# Usage: tools/install-payload.sh ROOT_DIR [MODEL]
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
root=${1:?usage: install-payload.sh ROOT_DIR [MODEL]}
model=${2:-}
src=$repo/payload
dest=$root/opt/jetson-llm

mkdir -p "$dest/state" "$dest/models" "$dest/status" "$dest/bin" "$dest/lib" "$dest/web"
install -m 644 "$src/opt/jetson-llm/lib.sh" "$dest/"
install -m 755 "$src/opt/jetson-llm/setup.sh" "$src/opt/jetson-llm/run-server.sh" \
    "$src/opt/jetson-llm/jetson-llm" "$dest/"
install -m 644 "$repo/config.env" "$repo/models.conf" "$repo/VERSION" "$dest/"
mkdir -p "$dest/web"
install -m 644 "$src/opt/jetson-llm/web/index.html" "$dest/web/"
if [ -n "$model" ]; then
    sed -i "s|^MODEL=.*|MODEL=$model|" "$dest/config.env"
fi

units=$root/etc/systemd/system
mkdir -p "$units/multi-user.target.wants" "$root/usr/local/bin"
install -m 644 "$src/etc/systemd/system/jetson-llm-setup.service" \
    "$src/etc/systemd/system/jetson-llm.service" "$units/"
ln -sfn /etc/systemd/system/jetson-llm-setup.service "$units/multi-user.target.wants/jetson-llm-setup.service"
ln -sfn /opt/jetson-llm/jetson-llm "$root/usr/local/bin/jetson-llm"

if [ "$(id -u)" -eq 0 ]; then chown -R 0:0 "$dest"; fi
echo "  Installed jetson-llm $(cat "$dest/VERSION") with model $(sed -n 's/^MODEL=//p' "$dest/config.env")"
