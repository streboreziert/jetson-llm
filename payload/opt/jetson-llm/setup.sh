#!/bin/bash
# First-boot setup, started by jetson-llm-setup.service. Each step skips work that is already
# done, so after a failure systemd simply runs the whole script again.
set -uo pipefail
JL_DIR=${JL_DIR:-/opt/jetson-llm}
# shellcheck source=lib.sh
. "$JL_DIR/lib.sh"
load_config
mkdir -p "$JL_STATE" "$JL_MODEL_DIR" "$JL_STATUS_DIR" "$JL_DIR/bin" "$JL_DIR/lib"

# While setting up, a tiny web page on $PORT shows progress. llama-server takes the port over at the end.
STATUS_PID=
start_status_page() {
    command -v python3 >/dev/null || return 0
    (cd "$JL_STATUS_DIR" && exec python3 -m http.server "$PORT" >/dev/null 2>&1) &
    STATUS_PID=$!
}
stop_status_page() {
    if [ -n "$STATUS_PID" ]; then
        kill "$STATUS_PID" 2>/dev/null
        wait "$STATUS_PID" 2>/dev/null
        STATUS_PID=
    fi
}
trap stop_status_page EXIT

fail() {
    JL_ERROR=1
    status "Setup stopped: $1" "${2:+$2 }It tries again in a minute. Details: journalctl -u jetson-llm-setup"
    sleep 60
    exit 1
}

log "jetson-llm $JL_VERSION setup starting"
step 1
write_page "Checking NVIDIA's first-boot setup"
start_status_page

if ! has_login_user; then
    status "Waiting for NVIDIA's first-boot setup" \
        "Finish it on the Jetson (license, user, Wi-Fi). This setup continues by itself afterwards."
    until has_login_user; do sleep 10; done
fi

step 2
if ! net_ok; then
    status "Waiting for internet" "Connect the Jetson to Wi-Fi or Ethernet."
    until net_ok; do sleep 10; done
fi
if ! command -v curl >/dev/null; then
    status "Installing curl" "NVIDIA's image doesn't include it; setup needs it for downloads."
    apt_install curl || fail "could not install curl" "apt-get failed; the log above shows why."
fi

L4T=$(board_l4t_major)
RAM=$(board_ram_gb)
[ -n "$L4T" ] || fail "this doesn't look like a Jetson" "/etc/nv_tegra_release is missing."
log "Board: $(board_model), L4T R$L4T, $RAM GB RAM"

resolve_model "$RAM" "$L4T" || fail "$M_NOTE"
if [ -n "$M_NOTE" ]; then log "Note: $M_NOTE"; fi
log "Model: $M_NAME ($M_URL)"
JL_SUBTITLE="$M_NAME on $(board_model) with $RAM GB"

setup_swap "$RAM" || log "Could not create the swap file; carrying on without it."

step 3
if [ ! -f "$JL_STATE/runtime-ok" ]; then
    if [ "$L4T" -le 32 ]; then
        status "Installing llama.cpp" "CUDA 10.2 build for the original Jetson Nano"
        install_nano_runtime || fail "could not install llama.cpp"
    else
        install_orin_runtime || fail "could not build llama.cpp" "The log above shows why."
    fi
    runtime_check || fail "llama.cpp is installed but does not start" "The log above shows why."
    touch "$JL_STATE/runtime-ok"
    log "llama.cpp is ready"
fi

step 4
download_model || fail "could not get the model"
use_model
ensure_service_user || fail "could not create the $JL_USER user"

if [ "$HEADLESS" = yes ] && [ "$(systemctl get-default)" != multi-user.target ]; then
    systemctl set-default multi-user.target >/dev/null 2>&1 &&
        log "The desktop is switched off from the next boot (HEADLESS=yes), which frees memory for the model."
fi

step 5
status "Loading $M_NAME" "This can take a few minutes the first time."
stop_status_page
systemctl daemon-reload
systemctl enable jetson-llm.service >/dev/null 2>&1
systemctl restart jetson-llm.service

# Wait until the model has loaded (llama-server answers /health with 200 once it is ready).
ready=no
for _ in $(seq 1 180); do
    if [ "$(curl -s -m 5 -o /dev/null -w '%{http_code}' "http://127.0.0.1:$PORT/health")" = 200 ]; then
        ready=yes; break
    fi
    if systemctl is-failed --quiet jetson-llm.service; then break; fi
    sleep 5
done
if [ "$ready" != yes ] && ! systemctl is-active --quiet jetson-llm.service; then
    journalctl -u jetson-llm.service -n 30 --no-pager >>"$JL_LOG" 2>&1
    systemctl stop jetson-llm.service
    start_status_page
    fail "the model server did not start" "Often this means the model is too big for this board's memory."
fi

touch "$JL_STATE/setup-done"
systemctl disable jetson-llm-setup.service >/dev/null 2>&1
log "Setup finished. Chat at $(chat_url)"
