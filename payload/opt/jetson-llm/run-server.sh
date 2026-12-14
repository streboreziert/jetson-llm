#!/bin/bash
# Started by jetson-llm.service: runs llama-server with the model that setup (or `jetson-llm use`) picked.
JL_DIR=${JL_DIR:-/opt/jetson-llm}
# shellcheck source=lib.sh
. "$JL_DIR/lib.sh"
load_config

model=$(cat "$JL_STATE/model-path" 2>/dev/null)
name=$(cat "$JL_STATE/model-name" 2>/dev/null)
if [ ! -f "$model" ]; then
    echo "No model downloaded yet. Run: sudo jetson-llm setup" >&2
    exit 1
fi

runtime_env
args=(-m "$model" --host 0.0.0.0 --port "$PORT" -ngl "$GPU_LAYERS" -c "$CONTEXT")
if [ -n "$name" ]; then args+=(--alias "$name"); fi
if [ -n "$API_KEY" ]; then args+=(--api-key "$API_KEY"); fi
# CHAT_UI=jetson serves jetson-llm's own chat page; CHAT_UI=llama keeps llama.cpp's built-in one.
if [ "${CHAT_UI:-jetson}" != llama ] && [ -f "$JL_DIR/web/index.html" ]; then args+=(--path "$JL_DIR/web"); fi

# EXTRA_ARGS is split into separate flags on purpose.
# shellcheck disable=SC2086
exec "$JL_DIR/bin/llama-server" "${args[@]}" $EXTRA_ARGS
