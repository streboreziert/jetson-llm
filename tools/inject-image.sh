#!/bin/bash
# Writes jetson-llm into a copy of NVIDIA's Jetson SD card image. Needs Linux and root;
# build-image.sh runs it inside Docker on a Mac.
# Usage: tools/inject-image.sh INPUT(.zip|.img|.img.xz) OUTPUT.img [MODEL]
set -euo pipefail
in=${1:?usage: inject-image.sh INPUT OUTPUT.img [MODEL]}
out=${2:?usage: inject-image.sh INPUT OUTPUT.img [MODEL]}
model=${3:-}
here=$(cd "$(dirname "$0")" && pwd)

echo "==> Unpacking $(basename "$in") (a few minutes)"
case $in in
    *.zip) unzip -p "$in" '*.img' >"$out" ;;
    *.xz) xz -dc "$in" >"$out" ;;
    *.img) cp --sparse=always "$in" "$out" ;;
    *) echo "Don't know this file type: $in (use the .zip from NVIDIA, a .img or a .img.xz)" >&2; exit 1 ;;
esac
size=$(stat -c %s "$out")
if [ "$size" -lt "${MIN_IMAGE_BYTES:-1000000000}" ]; then
    echo "The unpacked image is only $size bytes. Is this NVIDIA's SD card image?" >&2
    rm -f "$out"; exit 1
fi

echo "==> Finding the root partition (APP)"
json=$(sfdisk --json "$out" 2>/dev/null)
start=$(jq -r '.partitiontable.partitions[] | select(.name == "APP") | .start' <<<"$json" | head -n 1)
if [ -z "$start" ]; then start=$(jq -r '.partitiontable.partitions[0].start' <<<"$json"); fi
sector=$(jq -r '.partitiontable.sectorsize // 512' <<<"$json")

mnt=$(mktemp -d)
mount -o loop,offset=$((start * sector)) "$out" "$mnt"
trap 'umount "$mnt" 2>/dev/null; rmdir "$mnt" 2>/dev/null' EXIT
if [ ! -f "$mnt/etc/nv_tegra_release" ]; then
    echo "No /etc/nv_tegra_release in the image. Is this a Jetson SD card image?" >&2
    exit 1
fi
echo "    $(head -n 1 "$mnt/etc/nv_tegra_release")"

echo "==> Adding jetson-llm"
"$here/install-payload.sh" "$mnt" "$model"
sync
echo "==> Wrote $out"
