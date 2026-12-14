#!/bin/bash
# Shared helpers for jetson-llm. Sourced by setup.sh, run-server.sh and the jetson-llm command.

JL_DIR=${JL_DIR:-/opt/jetson-llm}
JL_SYSROOT=${JL_SYSROOT:-}   # tests point this at a fake /etc and /proc
JL_NET_CHECK_URL=${JL_NET_CHECK_URL:-https://huggingface.co}
JL_CONFIG=$JL_DIR/config.env
JL_MODELS=$JL_DIR/models.conf
JL_STATE=$JL_DIR/state
JL_MODEL_DIR=$JL_DIR/models
JL_STATUS_DIR=$JL_DIR/status
JL_LOG=$JL_STATE/setup.log
JL_USER=jetsonllm
# shellcheck disable=SC2034  # used by the jetson-llm command and setup.sh
JL_VERSION=$(cat "$JL_DIR/VERSION" 2>/dev/null || echo dev)

# Prebuilt llama.cpp (build b5050) with CUDA 10.2 for the original Jetson Nano, compiled with gcc 8.5
# by Karl Kreier: github.com/kreier/llama.cpp-jetson.nano. Pinned to one commit and checked by SHA-256.
NANO_BIN_URL=https://raw.githubusercontent.com/kreier/llama.cpp-jetson.nano/9caada5205f104c2b507b0b85c135f7f4fdf8e55/bin
NANO_BIN_FILES="
bin llama-server    bf57180473744653d243d6cd8715b6ee5f97e1154e9b6a486b52af3e08d9706b
bin llama-cli       42ff14c858b9c41b8410b4068b46c0a3cdbaa91777f10362999648a0c1b10cc1
lib libllama.so     da15d1f8a515abd69c46120211c5a3e42e3cf4d637168efa1db34909dae9cfbc
lib libggml.so      ef9c6010e42db9b94910ea18fe94de40bb394b51e875bd0513ef01fcd02c98b5
lib libggml-base.so caf87455682ef0c587384faba02dcb646accdb62311c01744ca35a572ae8fc9c
lib libggml-cpu.so  fe5e1aad10fb7603e5ba38f34a4e6ac61cc089b5557ae9204c2e56928bfe05a1
lib libggml-cuda.so c01d107a459f3bae6b2c850a88176176295a4cef7d6881f9128887fb20b258d1
"

# Settings and the M_* model variables are used by the scripts that source this file.
# shellcheck disable=SC2034
load_config() {
    MODEL=auto MODEL_URL='' CONTEXT=2048 PORT=8080 API_KEY='' GPU_LAYERS=99
    HEADLESS=yes SWAP_GB=4 LLAMA_CPP_REF=master EXTRA_ARGS='' CHAT_UI=jetson
    # shellcheck disable=SC1090
    if [ -r "$JL_CONFIG" ]; then . "$JL_CONFIG"; fi
    return 0
}

# set_config KEY VALUE - rewrites one line of config.env.
set_config() {
    local tmp
    tmp=$(mktemp) || return 1
    awk -v k="$1" -v v="$2" -v q="'" '
        $0 ~ "^" k "=" { print k "=" q v q; done = 1; next }
        { print }
        END { if (!done) print k "=" q v q }' "$JL_CONFIG" >"$tmp" && cat "$tmp" >"$JL_CONFIG"
    rm -f "$tmp"
}

log() {
    local line
    line="$(date '+%F %T') $*"
    echo "$line" >&2
    if [ -w "$JL_STATE" ]; then echo "$line" >>"$JL_LOG"; fi
}

html_escape() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g'; }
esc() { printf '%s' "$*" | html_escape; }

# ---- setup progress page --------------------------------------------------------------------
# setup.sh serves $JL_STATUS_DIR on $PORT while it works; llama-server takes the port over at the end.

JL_STEPS=("NVIDIA first-boot setup" "Internet connection" "Install llama.cpp" "Download the model" "Start the chat server")
JL_STEP=0       # current step, 1-based (0 = not started)
JL_PCT=''       # download progress in percent, shown as a bar
JL_ERROR=''     # non-empty when the current step failed
JL_SUBTITLE=''  # board and model, once known

# shellcheck disable=SC2034
step() { JL_STEP=$1 JL_PCT='' JL_ERROR=''; }

# write_page HEADLINE [DETAIL] - rewrites the progress page.
write_page() {
    [ -w "$JL_STATUS_DIR" ] || return 0
    local tmp=$JL_STATUS_DIR/.index.html i cls n=${#JL_STEPS[@]}
    {
        cat <<'EOF'
<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Setting up jetson-llm</title>
<link rel="icon" href="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 44 44'%3E%3Crect width='44' height='44' rx='10' fill='%231E6B47'/%3E%3Crect x='11' y='11' width='22' height='22' rx='3' fill='none' stroke='%23fff' stroke-width='2.5'/%3E%3Ccircle cx='22' cy='22' r='4' fill='%23D9AE4E'/%3E%3C/svg%3E">
<noscript><meta http-equiv="refresh" content="5"></noscript>
<style>
:root{--paper:#F6F7F5;--surface:#FFFFFF;--ink:#151A18;--muted:#5E6B65;--rule:#D8DED9;--mask:#1E6B47;--mask-ink:#FFFFFF;--pad:#B8862B;--err:#B42318;--code:#F0F3F1}
@media (prefers-color-scheme:dark){:root{--paper:#0E1512;--surface:#141E1A;--ink:#E9EFEB;--muted:#8FA096;--rule:#25332D;--mask:#3FB37A;--mask-ink:#06120C;--pad:#D9AE4E;--err:#F97066;--code:#0B110E}}
*{box-sizing:border-box}body{margin:0;background:var(--paper);color:var(--ink);font:16px/1.55 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Ubuntu,sans-serif;-webkit-font-smoothing:antialiased}
main{max-width:38rem;margin:0 auto;padding:3.5rem 1.25rem 3rem}
header{display:flex;gap:.9rem;align-items:center;margin-bottom:2.2rem}
.mark{flex:none}.mark .bg{fill:var(--mask)}.mark .ln{stroke:var(--mask-ink)}.mark .via{fill:var(--pad)}
h1{font-size:1.5rem;line-height:1.2;letter-spacing:-.02em;margin:0}.sub{margin:.2rem 0 0;color:var(--muted);font-size:.9rem}
ol{list-style:none;margin:0;padding:0}
li{position:relative;display:flex;gap:1rem;padding:0 0 1.6rem}
li:last-child{padding-bottom:0}
/* the steps are joined by a trace that fills in as each one finishes */
li:not(:last-child)::before{content:"";position:absolute;left:calc(.75rem - 1px);top:1.5rem;bottom:0;width:2px;border-radius:1px;background:var(--rule)}
li.done:not(:last-child)::before{background:var(--mask)}
li>div{flex:1;min-width:0}
.dot{flex:none;width:1.5rem;height:1.5rem;border-radius:50%;border:2px solid var(--rule);background:var(--paper);display:grid;place-items:center;font-size:.8rem;font-weight:700;color:var(--mask-ink);position:relative;z-index:1}
.done .dot{background:var(--mask);border-color:var(--mask)}.done .dot::after{content:"✓"}
.active .dot{border:2.5px solid var(--pad);border-top-color:transparent;animation:spin 1s linear infinite}
.error .dot{background:var(--err);border-color:var(--err);color:#fff}.error .dot::after{content:"!"}
b{font-weight:600}.todo b{color:var(--muted);font-weight:500}
li p{margin:.25rem 0 0}.d{color:var(--muted);font-size:.9rem;word-break:break-word}
.error p:first-of-type{color:var(--err)}
.bar{height:6px;background:var(--rule);border-radius:3px;margin-top:.7rem;overflow:hidden}.bar i{display:block;height:100%;background:var(--mask);border-radius:3px;transition:width .6s ease}
details{margin-top:2.2rem;border-top:1px solid var(--rule);padding-top:1rem}summary{cursor:pointer;color:var(--muted);font-size:.9rem}
pre{background:var(--code);border:1px solid var(--rule);border-radius:10px;padding:.8rem;font:12px/1.5 ui-monospace,SFMono-Regular,Menlo,monospace;white-space:pre-wrap;max-height:22rem;overflow:auto}
footer{margin-top:1.4rem;color:var(--muted);font-size:.85rem}
@keyframes spin{to{transform:rotate(360deg)}}
@media (prefers-reduced-motion:reduce){.active .dot{animation:none}.bar i{transition:none}}
</style></head>
<body><main id="jl-setup">
<header><svg class="mark" width="44" height="44" viewBox="0 0 44 44" aria-hidden="true"><rect class="bg" width="44" height="44" rx="10"/><rect class="ln" x="11" y="11" width="22" height="22" rx="3" fill="none" stroke-width="2.5"/><path class="ln" d="M16 4v6M22 4v6M28 4v6M16 34v6M22 34v6M28 34v6M4 16h6M4 22h6M4 28h6M34 16h6M34 22h6M34 28h6" stroke-width="2.5" stroke-linecap="round"/><circle class="via" cx="22" cy="22" r="4"/></svg>
<div><h1>Setting up your local LLM</h1>
EOF
        printf '<p class="sub">%s</p></div></header>\n<ol>\n' "$(esc "${JL_SUBTITLE:-jetson-llm}")"
        for ((i = 1; i <= n; i++)); do
            if ((i < JL_STEP)); then cls="done"
            elif ((i == JL_STEP)); then cls=active; [ -n "$JL_ERROR" ] && cls=error
            else cls=todo
            fi
            printf '<li class="%s"><span class="dot"></span><div><b>%s</b>' "$cls" "$(esc "${JL_STEPS[i - 1]}")"
            if ((i == JL_STEP)); then
                printf '<p>%s</p>' "$(esc "$1")"
                if [ -n "${2:-}" ]; then printf '<p class="d">%s</p>' "$(esc "$2")"; fi
                if [ -n "$JL_PCT" ]; then printf '<div class="bar"><i style="width:%s%%"></i></div>' "$JL_PCT"; fi
            fi
            printf '</div></li>\n'
        done
        printf '</ol>\n<details><summary>Setup log</summary><pre>%s</pre></details>\n' \
            "$(tail -n 40 "$JL_LOG" 2>/dev/null | html_escape)"
        cat <<'EOF'
<footer>This page updates by itself. When setup is done, the chat opens at this same address.</footer>
</main>
<script>
// Swap in the new page every 5 s without closing the log; once llama-server answers instead, load the chat.
setInterval(async () => {
  try {
    const html = await (await fetch(location.href, {cache: "no-store"})).text();
    if (!html.includes('id="jl-setup"')) return location.reload();
    const next = new DOMParser().parseFromString(html, "text/html").getElementById("jl-setup");
    const open = document.querySelector("details")?.open;
    document.getElementById("jl-setup").replaceWith(next);
    if (open) document.querySelector("details").open = true;
  } catch (e) { /* server is switching over; try again */ }
}, 5000);
</script>
</body></html>
EOF
    } >"$tmp" && mv -f "$tmp" "$JL_STATUS_DIR/index.html"
}

# status HEADLINE [DETAIL] - logs a step and shows it on the progress page.
status() {
    log "$1${2:+ - $2}"
    write_page "$1" "${2:-}"
}

# progress HEADLINE DETAIL - updates the page (and a terminal, if any) without filling the log.
progress() {
    write_page "$1" "$2"
    if [ -t 2 ]; then printf '\r%s: %s   ' "$1" "$2" >&2; fi
}

# ---- board -----------------------------------------------------------------------------------

# L4T major release: 32 = original Nano (JetPack 4), 35 = JetPack 5, 36 = JetPack 6, ...
board_l4t_major() {
    sed -n 's/^# R\([0-9][0-9]*\) .*/\1/p' "$JL_SYSROOT/etc/nv_tegra_release" 2>/dev/null | head -n 1
}

# RAM rounded up to whole GB: Nano 2GB -> 2, Nano 4GB -> 4, Orin Nano 8GB -> 8.
board_ram_gb() {
    awk '/^MemTotal:/ { printf "%d\n", ($2 + 1048575) / 1048576 }' "$JL_SYSROOT/proc/meminfo"
}

board_model() {
    if [ -r "$JL_SYSROOT/proc/device-tree/model" ]; then
        tr -d '\0' <"$JL_SYSROOT/proc/device-tree/model"
    else
        echo "unknown board"
    fi
}

board_cuda_arch() {
    case $(tr '\0' ' ' <"$JL_SYSROOT/proc/device-tree/compatible" 2>/dev/null) in
        *tegra234*) echo 87 ;;   # Orin
        *tegra194*) echo 72 ;;   # Xavier
        *tegra210*) echo 53 ;;   # Nano
        *) echo 87 ;;
    esac
}

# net_ok - true when the internet (Hugging Face) is reachable. NVIDIA's JetPack 4.6 image has wget
# but no curl, so this works with either.
net_ok() {
    if command -v curl >/dev/null; then
        curl -fsS -m 15 -o /dev/null "$JL_NET_CHECK_URL" 2>/dev/null
    else
        wget -q -T 15 -O /dev/null "$JL_NET_CHECK_URL" 2>/dev/null
    fi
}

has_login_user() {
    awk -F: '$3 >= 1000 && $3 < 60000 { found = 1 } END { exit !found }' "$JL_SYSROOT/etc/passwd"
}

# ---- models ----------------------------------------------------------------------------------

model_line() {
    grep -v '^[[:space:]]*#' "$JL_MODELS" | awk -F'|' -v n="$1" '$1 == n { print; exit }'
}

# model_fits LINE RAM_GB L4T_MAJOR - true if the board can run this models.conf line.
model_fits() {
    local min new
    min=$(echo "$1" | cut -d'|' -f2)
    new=$(echo "$1" | cut -d'|' -f3)
    [ "$2" -ge "$min" ] || return 1
    if [ "$new" = yes ] && [ "$3" -le 32 ]; then return 1; fi
    return 0
}

auto_model() {
    if [ "$1" -ge 8 ]; then echo gemma-3-4b
    elif [ "$1" -ge 4 ]; then echo gemma-3-1b
    else echo qwen2.5-0.5b
    fi
}

# shellcheck disable=SC2034
# resolve_model RAM_GB L4T_MAJOR - turns $MODEL / $MODEL_URL into M_NAME, M_FILE, M_URL, M_SIZE_MB.
# Sets M_NOTE when it had to pick a different model than asked.
resolve_model() {
    local ram=$1 l4t=$2 want=${MODEL:-auto} line
    M_NOTE=
    if [ "$want" = custom ]; then
        if [ -z "$MODEL_URL" ]; then M_NOTE="MODEL=custom needs MODEL_URL set to a .gguf link"; return 1; fi
        M_URL=$MODEL_URL
        M_FILE=$(basename "${MODEL_URL%%\?*}")
        M_NAME=${M_FILE%.gguf}
        M_SIZE_MB=0
        return 0
    fi
    [ "$want" = auto ] && want=$(auto_model "$ram")
    line=$(model_line "$want")
    if [ -z "$line" ]; then
        M_NOTE="There is no model called '$want' in models.conf, so using $(auto_model "$ram") instead."
        line=$(model_line "$(auto_model "$ram")")
    elif ! model_fits "$line" "$ram" "$l4t"; then
        M_NOTE="'$want' doesn't fit this board (${ram} GB RAM, L4T R$l4t), so using $(auto_model "$ram") instead."
        line=$(model_line "$(auto_model "$ram")")
    fi
    if [ -z "$line" ]; then M_NOTE="models.conf is missing the default model $(auto_model "$ram")"; return 1; fi
    M_NAME=$(echo "$line" | cut -d'|' -f1)
    M_FILE=$(echo "$line" | cut -d'|' -f5)
    M_SIZE_MB=$(echo "$line" | cut -d'|' -f6)
    M_URL="https://huggingface.co/$(echo "$line" | cut -d'|' -f4)/resolve/main/$M_FILE"
}

# list_models RAM_GB L4T_MAJOR - "*" marks models that fit, "d" models already downloaded.
list_models() {
    local name min new file size about fit have
    printf '     %-20s %8s  %s\n' MODEL SIZE ABOUT
    grep -v '^[[:space:]]*#' "$JL_MODELS" | grep '|' |
        while IFS='|' read -r name min new _ file size about; do
            fit=' ' have=' '
            if model_fits "$name|$min|$new" "$1" "$2"; then fit='*'; fi
            if [ -f "$JL_MODEL_DIR/$file" ]; then have='d'; fi
            printf '  %s%s %-20s %5s MB  %s\n' "$fit" "$have" "$name" "$size" "$about"
        done
    echo "  * fits this board   d downloaded"
}

is_gguf() { [ -s "$1" ] && [ "$(head -c 4 "$1" 2>/dev/null)" = GGUF ]; }

# download_model - fetches $M_URL into the models folder (resumes a partial download).
download_model() {
    local dest=$JL_MODEL_DIR/$M_FILE part need free pid have of=
    mkdir -p "$JL_MODEL_DIR"
    if is_gguf "$dest"; then log "Model file already here: $dest"; return 0; fi
    need=$(( ${M_SIZE_MB:-0} + 300 ))
    free=$(df -Pm "$JL_MODEL_DIR" | awk 'NR == 2 { print $4 }')
    if [ "$free" -lt "$need" ]; then
        status "Not enough disk space" "$M_NAME needs about $need MB but only $free MB is free."
        return 1
    fi
    [ "${M_SIZE_MB:-0}" -gt 0 ] && of=" of about $M_SIZE_MB MB"
    status "Downloading $M_NAME" "$M_URL"
    part=$dest.part
    curl -fsSL --retry 5 --retry-delay 5 --connect-timeout 20 -C - -o "$part" "$M_URL" &
    pid=$!
    while kill -0 "$pid" 2>/dev/null; do
        have=$(( $(stat -c %s "$part" 2>/dev/null || echo 0) / 1048576 ))
        if [ "${M_SIZE_MB:-0}" -gt 0 ]; then
            JL_PCT=$(( have * 100 / M_SIZE_MB ))
            [ "$JL_PCT" -le 99 ] || JL_PCT=99
        fi
        progress "Downloading $M_NAME" "$have MB$of"
        sleep 5
    done
    if [ -t 2 ]; then echo >&2; fi
    if ! wait "$pid"; then status "Download failed" "$M_URL"; return 1; fi
    if ! is_gguf "$part"; then
        status "The downloaded file is not a GGUF model" "$M_URL"
        rm -f "$part"
        return 1
    fi
    mv -f "$part" "$dest"
    JL_PCT=''
    log "Downloaded $dest"
}

# ---- llama.cpp ------------------------------------------------------------------------------

runtime_env() {
    export LD_LIBRARY_PATH="$JL_DIR/lib:/usr/local/cuda/lib64${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
}

runtime_check() {
    ( runtime_env; "$JL_DIR/bin/llama-server" --version ) >>"$JL_LOG" 2>&1
}

# apt_install PACKAGE... - installs packages; apt's own output goes to state/apt.log.
apt_install() {
    local i=0 alog=$JL_STATE/apt.log
    while fuser /var/lib/dpkg/lock-frontend /var/lib/dpkg/lock >/dev/null 2>&1; do
        if [ $((i % 12)) -eq 0 ]; then log "Waiting for another software update to finish"; fi
        i=$((i + 1))
        sleep 5
    done
    export DEBIAN_FRONTEND=noninteractive
    log "apt-get install $* (details: $alog)"
    # An unreachable extra repository makes "update" fail; the install below can still work.
    apt-get -o DPkg::Lock::Timeout=600 update -q >>"$alog" 2>&1
    if ! apt-get -o DPkg::Lock::Timeout=600 install -y -q "$@" >>"$alog" 2>&1; then
        tail -n 15 "$alog" >>"$JL_LOG"
        return 1
    fi
}

# Original Jetson Nano (JetPack 4, CUDA 10.2): pinned prebuilt binaries.
install_nano_runtime() {
    local tmp kind name sum
    tmp=$(mktemp -d) || return 1
    mkdir -p "$JL_DIR/bin" "$JL_DIR/lib"
    if ! ldconfig -p | grep -q 'libcurl\.so\.4 '; then apt_install libcurl4 || return 1; fi
    while read -r kind name sum; do
        [ -n "$name" ] || continue
        log "Fetching $name"
        if ! curl -fsSL --retry 5 --retry-delay 5 -o "$tmp/$name" "$NANO_BIN_URL/$name"; then
            log "Download of $name failed"; rm -rf "$tmp"; return 1
        fi
        if ! echo "$sum  $tmp/$name" | sha256sum -c --quiet - >/dev/null 2>&1; then
            log "Checksum mismatch for $name"; rm -rf "$tmp"; return 1
        fi
        install -m 755 "$tmp/$name" "$JL_DIR/$kind/$name"
    done <<<"$NANO_BIN_FILES"
    rm -rf "$tmp"
}

cmake_is_new_enough() {
    command -v cmake >/dev/null &&
        printf '%s\n' 3.18 "$(cmake --version | awk 'NR == 1 { print $3 }')" | sort -V -C
}

# Orin / Xavier (JetPack 5 and newer): build llama.cpp from source with CUDA.
install_orin_runtime() {
    local src=$JL_DIR/src/llama.cpp arch jobs blog=$JL_STATE/build.log
    arch=$(board_cuda_arch)
    jobs=$(( $(board_ram_gb) / 2 ))
    [ "$jobs" -ge 1 ] || jobs=1
    [ "$jobs" -le "$(nproc)" ] || jobs=$(nproc)
    export PATH=/usr/local/cuda/bin:$PATH

    status "Installing build tools" "git, cmake and a C++ compiler"
    apt_install git cmake build-essential || return 1
    if ! command -v nvcc >/dev/null; then
        status "Installing CUDA" "The image has no CUDA compiler, so installing nvidia-jetpack (large download)."
        apt_install nvidia-jetpack || return 1
    fi
    command -v nvcc >/dev/null || { log "nvcc still missing after installing nvidia-jetpack"; return 1; }
    if ! cmake_is_new_enough; then
        apt_install python3-pip && python3 -m pip install -q --upgrade cmake >>"$blog" 2>&1 || return 1
        hash -r
    fi
    if [ ! -d "$src/.git" ]; then
        rm -rf "$src"
        log "Cloning llama.cpp ($LLAMA_CPP_REF)"
        git clone -q --depth 1 --branch "$LLAMA_CPP_REF" https://github.com/ggml-org/llama.cpp "$src" >>"$blog" 2>&1 || return 1
    fi
    status "Building llama.cpp with CUDA" "This takes about 20-40 minutes on an Orin Nano."
    log "Compiler output: $blog"
    if ! cmake -S "$src" -B "$src/build" -DCMAKE_BUILD_TYPE=Release -DGGML_CUDA=ON \
        -DCMAKE_CUDA_ARCHITECTURES="$arch" -DBUILD_SHARED_LIBS=OFF -DLLAMA_CURL=OFF \
        -DLLAMA_BUILD_TESTS=OFF >>"$blog" 2>&1 ||
        ! cmake --build "$src/build" --config Release -j "$jobs" --target llama-server llama-cli >>"$blog" 2>&1; then
        tail -n 20 "$blog" >>"$JL_LOG"
        return 1
    fi
    mkdir -p "$JL_DIR/bin"
    install -m 755 "$src/build/bin/llama-server" "$src/build/bin/llama-cli" "$JL_DIR/bin/"
}

# ---- system ---------------------------------------------------------------------------------

# setup_swap RAM_GB - adds /swapfile on boards with 4 GB of RAM or less.
setup_swap() {
    [ "$1" -le 4 ] && [ "${SWAP_GB:-0}" -gt 0 ] || return 0
    if swapon --show=NAME --noheadings 2>/dev/null | grep -qx /swapfile; then return 0; fi
    if [ ! -f /swapfile ]; then
        log "Creating a ${SWAP_GB} GB swap file"
        if ! fallocate -l "${SWAP_GB}G" /swapfile || ! chmod 600 /swapfile || ! mkswap /swapfile >/dev/null; then
            rm -f /swapfile; return 1
        fi
    fi
    swapon /swapfile || return 1
    grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' >>/etc/fstab
}

ensure_service_user() {
    if ! id "$JL_USER" >/dev/null 2>&1; then
        useradd --system --no-create-home --home-dir "$JL_DIR" --shell /usr/sbin/nologin "$JL_USER" || return 1
    fi
    # The GPU device files on Jetson belong to the video group (render on newer releases).
    local g
    for g in video render; do
        if getent group "$g" >/dev/null; then usermod -aG "$g" "$JL_USER"; fi
    done
    if [ -n "$API_KEY" ]; then
        chgrp "$JL_USER" "$JL_CONFIG" && chmod 640 "$JL_CONFIG"
    fi
}

# use_model - records the resolved model as the one the server runs.
use_model() {
    printf '%s\n' "$JL_MODEL_DIR/$M_FILE" >"$JL_STATE/model-path"
    printf '%s\n' "$M_NAME" >"$JL_STATE/model-name"
}

chat_url() { echo "http://$(hostname).local:$PORT"; }
