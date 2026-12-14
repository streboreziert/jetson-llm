#!/bin/bash
# jetson-llm test suite. Runs on any Linux machine as root (it loop-mounts a fake SD card image):
#
#   sudo tests/run.sh
#
# 1. models   - model presets, board detection and config editing
# 2. image    - patches a fake Jetson SD card image and checks the result
# 3. firstboot - runs the whole first-boot setup on a simulated Jetson Nano, then a failure
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d /tmp/jetson-llm-test.XXXXXX)
port=18080
pass=0 failed=0

cleanup() {
    pkill -f "jl-test-health-$port" 2>/dev/null
    pkill -f "http.server $port" 2>/dev/null
    rm -rf "$work"
}
trap cleanup EXIT

ok() { pass=$((pass + 1)); printf '  \033[32m✓\033[0m %s\n' "$1"; }
bad() { failed=$((failed + 1)); printf '  \033[31m✗ %s\033[0m\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
check() { if eval "$2"; then ok "$1"; else bad "$1" "$2"; fi; }
eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected '$3', got '$2'"; fi; }
section() { printf '\n\033[1m%s\033[0m\n' "$1"; }

[ "$(id -u)" -eq 0 ] || { echo "Run as root: sudo tests/run.sh" >&2; exit 1; }
for tool in sfdisk jq mkfs.ext4 e2fsck python3 curl; do
    command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }
done

# A fake Jetson: board files under $work/sys, jetson-llm installed under $work/root.
fake_board() {  # L4T_MAJOR MEMTOTAL_KB COMPATIBLE
    rm -rf "$work/sys"
    mkdir -p "$work/sys/etc" "$work/sys/proc/device-tree"
    echo "# R$1 (release), REVISION: 7.1, GCID: 1, BOARD: test, EABI: aarch64" >"$work/sys/etc/nv_tegra_release"
    printf 'MemTotal:       %s kB\n' "$2" >"$work/sys/proc/meminfo"
    printf 'NVIDIA Jetson Test Kit\0' >"$work/sys/proc/device-tree/model"
    printf 'nvidia,test\0%s\0' "$3" >"$work/sys/proc/device-tree/compatible"
    echo 'root:x:0:0::/root:/bin/bash' >"$work/sys/etc/passwd"
}

# ---------------------------------------------------------------------------------------------
section "1. models"
fake_board 32 4058984 nvidia,tegra210
export JL_DIR=$repo/payload/opt/jetson-llm JL_SYSROOT=$work/sys
# shellcheck source=SCRIPTDIR/../payload/opt/jetson-llm/lib.sh
. "$JL_DIR/lib.sh"
# shellcheck disable=SC2034  # read by lib.sh
JL_MODELS=$repo/models.conf

eq "Nano 4GB: L4T release" "$(board_l4t_major)" 32
eq "Nano 4GB: RAM" "$(board_ram_gb)" 4
eq "Nano: CUDA arch" "$(board_cuda_arch)" 53
for kb_gb in 2026400:2 4058984:4 7805000:8; do
    printf 'MemTotal: %s kB\n' "${kb_gb%%:*}" >"$work/sys/proc/meminfo"
    eq "RAM ${kb_gb%%:*} kB rounds to ${kb_gb##*:} GB" "$(board_ram_gb)" "${kb_gb##*:}"
done

pick() {  # MODEL RAM L4T -> "name" or "name!" when it fell back
    MODEL=$1 MODEL_URL=${4:-}
    resolve_model "$2" "$3" || { echo "error"; return; }
    echo "$M_NAME${M_NOTE:+!}"
}
eq "auto on Nano 2GB" "$(pick auto 2 32)" qwen2.5-0.5b
eq "auto on Nano 4GB" "$(pick auto 4 32)" gemma-3-1b
eq "auto on Orin Nano" "$(pick auto 8 36)" gemma-3-4b
eq "fitting model is kept" "$(pick qwen2.5-1.5b 4 32)" qwen2.5-1.5b
eq "too big for Nano falls back" "$(pick qwen2.5-7b 4 32)" "gemma-3-1b!"
eq "Qwen3 on old Nano falls back" "$(pick qwen3-1.7b-q8 4 32)" "gemma-3-1b!"
eq "Qwen3 on Orin is kept" "$(pick qwen3-8b 8 36)" qwen3-8b
eq "unknown name falls back" "$(pick nope 8 36)" "gemma-3-4b!"
eq "custom without URL is an error" "$(pick custom 4 32)" error
eq "custom URL gives a file name" "$(pick custom 4 32 'https://x.y/a/b/My-Model.Q4.gguf?download=1')" My-Model.Q4

bad_lines=$(grep -v '^[[:space:]]*#' "$repo/models.conf" | grep '|' | awk -F'|' 'NF != 7 || $2 !~ /^[0-9]+$/ || $6 !~ /^[0-9]+$/ || ($3 != "yes" && $3 != "no") || $5 !~ /\.gguf$/')
eq "models.conf lines are well formed" "$bad_lines" ""
for m in qwen2.5-0.5b gemma-3-1b gemma-3-4b; do
    check "default model $m is in models.conf" "[ -n \"\$(model_line $m)\" ]"
done

# NVIDIA's JetPack 4.6 image has wget but no curl: the internet check must work with wget alone.
mkdir -p "$work/nocurl"
printf '#!/bin/sh\nexit 0\n' >"$work/nocurl/wget"; chmod +x "$work/nocurl/wget"
check "internet check works with wget when curl is missing" "(PATH=$work/nocurl; net_ok)"
printf '#!/bin/sh\nexit 4\n' >"$work/nocurl/wget"
check "internet check fails when wget can't connect" "! (PATH=$work/nocurl; net_ok)"

cp "$repo/config.env" "$work/config.env"
# shellcheck disable=SC2034  # read by lib.sh
JL_CONFIG=$work/config.env
set_config MODEL_URL 'https://a.b/c?x=1&y=2'
set_config MODEL custom
eq "set_config writes values that source back" "$(. "$work/config.env"; echo "$MODEL $MODEL_URL")" "custom https://a.b/c?x=1&y=2"

# ---------------------------------------------------------------------------------------------
section "2. image"
img=$work/sd-blob.img
truncate -s 40M "$img"
printf 'label: gpt\nstart=2048, size=4096, name=TBC\nstart=8192, size=65536, name=APP\n' | sfdisk -q "$img" >/dev/null 2>&1
truncate -s 32M "$work/app.ext4"
mkfs.ext4 -q -F "$work/app.ext4"
mkdir -p "$work/mnt"
mount -o loop "$work/app.ext4" "$work/mnt"
mkdir -p "$work/mnt/etc" "$work/mnt/opt" "$work/mnt/usr/local/bin"
echo '# R32 (release), REVISION: 7.1, BOARD: t210ref' >"$work/mnt/etc/nv_tegra_release"
umount "$work/mnt"
dd if="$work/app.ext4" of="$img" bs=512 seek=8192 conv=notrunc status=none
python3 -c "import zipfile,sys; zipfile.ZipFile(sys.argv[1],'w',zipfile.ZIP_DEFLATED).write(sys.argv[2],'sd-blob.img')" \
    "$work/image.zip" "$img"

out=$work/out.img
if command -v unzip >/dev/null; then input=$work/image.zip; else input=$img; fi
if MIN_IMAGE_BYTES=1000000 "$repo/tools/inject-image.sh" "$input" "$out" qwen2.5-1.5b >"$work/inject.log" 2>&1; then
    ok "inject-image.sh patched $(basename "$input")"
else
    bad "inject-image.sh failed" "$(tail -n 3 "$work/inject.log")"
fi
dd if="$out" of="$work/check.ext4" bs=512 skip=8192 count=65536 status=none
check "file system is still clean" "e2fsck -fn '$work/check.ext4' >/dev/null 2>&1"
mount -o loop,ro "$work/check.ext4" "$work/mnt"
r=$work/mnt
check "scripts are installed and executable" "[ -x $r/opt/jetson-llm/setup.sh ] && [ -x $r/opt/jetson-llm/jetson-llm ] && [ -x $r/opt/jetson-llm/run-server.sh ]"
check "setup service is enabled" "[ \"\$(readlink $r/etc/systemd/system/multi-user.target.wants/jetson-llm-setup.service)\" = /etc/systemd/system/jetson-llm-setup.service ]"
check "jetson-llm command is on PATH" "[ \"\$(readlink $r/usr/local/bin/jetson-llm)\" = /opt/jetson-llm/jetson-llm ]"
eq "chosen model is written to config.env" "$(sed -n 's/^MODEL=//p' "$r/opt/jetson-llm/config.env")" qwen2.5-1.5b
eq "files belong to root" "$(find "$r/opt/jetson-llm" ! -user 0 | wc -l)" 0
check "VERSION is installed" "[ -s $r/opt/jetson-llm/VERSION ]"
check "chat page is installed" "grep -q 'Ask your Jetson anything' $r/opt/jetson-llm/web/index.html"
umount "$work/mnt"
check "other partitions are untouched" "cmp -s <(dd if='$img' bs=512 skip=2048 count=4096 status=none) <(dd if='$out' bs=512 skip=2048 count=4096 status=none)"
cp "$img" "$work/plain.img"
truncate -s 32M "$work/plain.ext4" && mkfs.ext4 -q -F "$work/plain.ext4"
dd if="$work/plain.ext4" of="$work/plain.img" bs=512 seek=8192 conv=notrunc status=none
check "an image without Jetson files is refused" "! MIN_IMAGE_BYTES=1 '$repo/tools/inject-image.sh' '$work/plain.img' '$work/bad.img' >/dev/null 2>&1"

# ---------------------------------------------------------------------------------------------
section "3. firstboot"
fake_board 32 4058984 nvidia,tegra210
"$repo/tools/install-payload.sh" "$work/root" gemma-3-1b >/dev/null
J=$work/root/opt/jetson-llm
sed -i "s/^PORT=.*/PORT=$port/; s/^SWAP_GB=.*/SWAP_GB=0/" "$J/config.env"
python3 -c "open('$work/model.gguf','wb').write(b'GGUF' + bytes(2_000_000))"

# Test-only overrides: a fake llama.cpp, a local model file and no system user changes.
mv "$J/lib.sh" "$J/lib-real.sh"
cat >"$J/lib.sh" <<EOF
. "$J/lib-real.sh"
install_nano_runtime() { log "test: fake llama.cpp"; printf '#!/bin/sh\\necho llama-server "\$@"\\n' >"\$JL_DIR/bin/llama-server"; chmod +x "\$JL_DIR/bin/llama-server"; }
ensure_service_user() { log "test: skip user"; }
eval "\$(declare -f resolve_model | sed '1s/resolve_model/real_resolve_model/')"
resolve_model() { real_resolve_model "\$@" || return 1; M_URL=file://$work/model.gguf; M_SIZE_MB=2; }
EOF

# Shims: systemctl records calls and "starts" a server that answers /health; sleep is fast.
mkdir -p "$work/shim"
cat >"$work/shim/systemctl" <<EOF
#!/bin/bash
echo "\$*" >>"$work/systemctl.log"
case "\$1 \${2:-}" in
    "get-default "*) echo graphical.target ;;
    "is-failed "*) exit 1 ;;
    "is-active "*) exit 0 ;;
    "restart jetson-llm.service")
        nohup python3 -c "
import http.server  # jl-test-health-$port
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(s): s.send_response(200 if s.path == '/health' else 404); s.end_headers()
    def log_message(*a): pass
http.server.HTTPServer(('127.0.0.1', $port), H).serve_forever()" jl-test-health-$port >/dev/null 2>&1 &
        ;;
esac
exit 0
EOF
# setup.sh waits 60 s after a failure; keep that 3 s so the test can read the error page.
# shellcheck disable=SC2016
printf '#!/bin/sh\nif [ "$1" = 60 ]; then exec /bin/sleep 3; fi\nexec /bin/sleep 0.2\n' >"$work/shim/sleep"
chmod +x "$work/shim/systemctl" "$work/shim/sleep"

run_setup() {
    (cd / && JL_DIR=$J JL_SYSROOT=$work/sys JL_NET_CHECK_URL=file:///etc/hostname PATH=$work/shim:$PATH \
        timeout 60 bash "$J/setup.sh" >"$work/setup.out" 2>&1; echo $? >"$work/setup.rc") &
}
page() { curl -s -m 2 "http://127.0.0.1:$port/" | tr -d '\n'; }
wait_for() {  # TEXT - waits up to 10 s for the progress page to contain TEXT
    local _
    for _ in $(seq 1 50); do page | grep -q "$1" && return 0; /bin/sleep 0.2; done
    return 1
}

run_setup
check "progress page waits for NVIDIA's first-boot setup" "wait_for \"Waiting for NVIDIA\""
check "progress page marks step 1 as running" "page | grep -q '<li class=\"active\"><span class=\"dot\"></span><div><b>NVIDIA first-boot setup'"
echo 'jetson:x:1000:1000::/home/jetson:/bin/bash' >>"$work/sys/etc/passwd"
for _ in $(seq 1 100); do [ -f "$work/setup.rc" ] && break; /bin/sleep 0.2; done
eq "setup finishes with exit code 0" "$(cat "$work/setup.rc" 2>/dev/null)" 0
check "model was downloaded" "[ -s $J/models/gemma-3-1b-it-Q4_K_M.gguf ] && [ ! -e $J/models/gemma-3-1b-it-Q4_K_M.gguf.part ]"
eq "server is pointed at the model" "$(cat "$J/state/model-name")" gemma-3-1b
check "setup is marked done" "[ -f $J/state/setup-done ]"
check "server was enabled and started" "grep -q '^enable jetson-llm.service' $work/systemctl.log && grep -q '^restart jetson-llm.service' $work/systemctl.log"
check "setup service disabled itself" "grep -q '^disable jetson-llm-setup.service' $work/systemctl.log"
check "desktop switched off for next boot" "grep -q '^set-default multi-user.target' $work/systemctl.log"
eq "llama-server gets the right flags" "$(JL_DIR=$J bash "$J/run-server.sh")" \
    "llama-server -m $J/models/gemma-3-1b-it-Q4_K_M.gguf --host 0.0.0.0 --port $port -ngl 99 -c 2048 --alias gemma-3-1b --path $J/web"
eq "jetson-llm --version" "$(JL_DIR=$J JL_SYSROOT=$work/sys bash "$J/jetson-llm" --version)" "jetson-llm $(cat "$repo/VERSION")"
pkill -f "jl-test-health-$port"
/bin/sleep 0.5

# Failure: the model download breaks. Setup must show the error and exit non-zero so systemd retries.
rm -f "$J/state/setup-done" "$J/models/"* "$work/setup.rc" "$work/model.gguf"
run_setup
check "progress page shows the failure" "wait_for 'Setup stopped: could not get the model'"
check "failed step is marked red" "page | grep -q '<li class=\"error\"><span class=\"dot\"></span><div><b>Download the model'"
for _ in $(seq 1 100); do [ -f "$work/setup.rc" ] && break; /bin/sleep 0.2; done
check "setup exits non-zero so systemd retries" "[ \"\$(cat $work/setup.rc)\" != 0 ]"
check "setup is not marked done" "[ ! -f $J/state/setup-done ]"

# ---------------------------------------------------------------------------------------------
printf '\n%d passed, %d failed\n' "$pass" "$failed"
[ "$failed" -eq 0 ]
