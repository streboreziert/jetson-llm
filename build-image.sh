#!/bin/bash
# Builds a ready-to-flash SD card image: NVIDIA's official Jetson image plus jetson-llm.
#
#   ./build-image.sh ~/Downloads/jetson-nano-jp461-sd-card-image.zip
#   ./build-image.sh <image> --model qwen2.5-1.5b     (overrides MODEL in config.env)
#   ./build-image.sh --list                            (shows the models)
#
# Works on macOS (needs Docker Desktop running) and Linux. Writes out/jetson-llm-<model>.img.
set -euo pipefail
repo=$(cd "$(dirname "$0")" && pwd)

if [ -t 1 ]; then B=$'\033[1m' G=$'\033[32m' D=$'\033[2m' RED=$'\033[31m' R=$'\033[0m'; else B='' G='' D='' RED='' R=''; fi
die() { printf '%sError:%s %s\n' "$RED" "$R" "$*" >&2; exit 1; }
usage() { sed -n '2,8s/^# \{0,1\}//p' "$0"; }

list_models() {
    local name min new size about runs
    echo "Models for MODEL= in config.env (or --model NAME):"
    echo
    printf '  %-20s %8s  %-16s %s\n' NAME SIZE "RUNS ON" ABOUT
    printf '  %-20s %8s  %-16s %s\n' auto "" "any" "picks one for the board"
    printf '  %-20s %8s  %-16s %s\n' custom "" "any" "any .gguf link in MODEL_URL"
    grep -v '^[[:space:]]*#' "$repo/models.conf" | grep '|' |
        while IFS='|' read -r name min new _ _ size about; do
            if [ "$new" = yes ] || [ "$min" -ge 8 ]; then runs="Orin Nano"
            elif [ "$min" -ge 4 ]; then runs="Nano 4GB, Orin"
            else runs="all"
            fi
            printf '  %-20s %5s MB  %-16s %s\n' "$name" "$size" "$runs" "$about"
        done
}

image='' model=''
while [ $# -gt 0 ]; do
    case $1 in
        -l | --list) list_models; exit 0 ;;
        -m | --model) [ $# -ge 2 ] || die "--model needs a name"; model=$2; shift 2 ;;
        -h | --help) usage; exit 0 ;;
        -*) usage >&2; die "unknown option $1" ;;
        *) image=$1; shift ;;
    esac
done
[ -n "$image" ] || { usage >&2; exit 1; }
[ -f "$image" ] || die "no such file: $image"
case $image in
    *.iso | *.ISO)
        die "that's an installer ISO (JetPack 7 and newer). Install JetPack from it on the Jetson, then run 'sudo ./install.sh' there." ;;
esac

# Check the model name before spending minutes on the image.
if [ -z "$model" ]; then
    model=$(sed -n "s/^MODEL=//p" "$repo/config.env" | tail -n 1 | tr -d "\"'")
fi
case $model in
    auto) ;;
    custom)
        url=$(sed -n "s/^MODEL_URL=//p" "$repo/config.env" | tail -n 1 | tr -d "\"'")
        [ -n "$url" ] || die "MODEL=custom needs MODEL_URL in config.env" ;;
    *)
        grep -v '^[[:space:]]*#' "$repo/models.conf" | cut -d'|' -f1 | grep -qx "$model" ||
            die "unknown model '$model'. See: ./build-image.sh --list" ;;
esac

in_dir=$(cd "$(dirname "$image")" && pwd)
in_name=$(basename "$image")
mkdir -p "$repo/out"
out_name=jetson-llm-$model.img
free_gb=$(df -Pk "$repo/out" | awk 'NR == 2 { print int($4 / 1048576) }')
if [ "$free_gb" -lt 30 ]; then
    echo "Warning: only $free_gb GB free here. The unpacked image needs up to about 30 GB." >&2
fi

printf '%sBuilding %s%s from %s\n\n' "$B" "$out_name" "$R" "$in_name"
if [ "$(uname -s)" = Linux ] && command -v sfdisk >/dev/null && command -v jq >/dev/null &&
    command -v unzip >/dev/null && command -v xz >/dev/null; then
    sudo_cmd=
    [ "$(id -u)" -eq 0 ] || sudo_cmd=sudo
    $sudo_cmd "$repo/tools/inject-image.sh" "$in_dir/$in_name" "$repo/out/$out_name" "$model"
    $sudo_cmd chown "$(id -u):$(id -g)" "$repo/out/$out_name"
else
    command -v docker >/dev/null ||
        die "Docker is needed to edit the Linux image on this computer. Install Docker Desktop, start it, and run this again."
    docker info >/dev/null 2>&1 || die "Docker is installed but not running. Start Docker Desktop and run this again."
    # The image's root file system is Linux ext4, so a small Ubuntu container (privileged, for the
    # loop mount) opens it and copies the files in.
    tty_flag=''
    [ -t 1 ] && tty_flag=-t
    docker run --rm --privileged $tty_flag \
        -v "$repo":/repo -v "$in_dir":/in:ro \
        ubuntu:22.04 bash -c '
            set -e
            apt-get update -qq >/dev/null
            DEBIAN_FRONTEND=noninteractive apt-get install -y -qq fdisk jq unzip xz-utils >/dev/null
            /repo/tools/inject-image.sh "/in/$1" "/repo/out/$2" "$3"' \
        _ "$in_name" "$out_name" "$model"
fi

size=$(du -h "$repo/out/$out_name" | cut -f1)
cat <<EOF

${G}Done.${R} ${B}out/$out_name${R} ${D}($size)${R}

Next:
  1. Flash it to a microSD card of 32 GB or more with balenaEtcher or Raspberry Pi Imager.
  2. Boot the Jetson and finish NVIDIA's first-boot setup: license, user name, Wi-Fi.
  3. Open ${B}http://<jetson-name>.local:8080${R} to watch setup finish, then chat.
EOF
