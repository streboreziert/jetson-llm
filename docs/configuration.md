# Settings, commands and API

## Settings

Edit `config.env` before building the image. On a running Jetson the file is
`/opt/jetson-llm/config.env`; apply changes with `sudo jetson-llm restart`.

| Setting | Default | |
|---|---|---|
| `MODEL` | `auto` | A model from `./build-image.sh --list`, `auto` (picked for the board) or `custom` |
| `MODEL_URL` | | `.gguf` link used with `MODEL=custom` |
| `CONTEXT` | `2048` | Context length in tokens. 4096 to 8192 suits the Orin Nano |
| `PORT` | `8080` | Port for the chat page and the API |
| `API_KEY` | | Requires this key for the API and chat. Empty means open to your network |
| `CHAT_UI` | `jetson` | `jetson` for the jetson-llm chat page, `llama` for llama.cpp's own |
| `GPU_LAYERS` | `99` | Model layers on the GPU (99 = all) |
| `HEADLESS` | `yes` | Boot to a text console from the second boot on. Frees about 1 GB of RAM |
| `SWAP_GB` | `4` | Swap file size on boards with 4 GB or less |
| `LLAMA_CPP_REF` | `master` | llama.cpp branch or tag built on Orin |
| `EXTRA_ARGS` | | Extra `llama-server` flags |

## Commands on the Jetson

```text
jetson-llm status                  model, server state and addresses
jetson-llm models                  models that fit this board
sudo jetson-llm use <model|url>    download another model and switch to it
jetson-llm logs                    follow the setup and server logs
sudo jetson-llm restart            apply changes to config.env
sudo jetson-llm setup              run first-boot setup again
```

## API

The chat address also serves an OpenAI-compatible API under `/v1`:

```python
from openai import OpenAI

client = OpenAI(base_url="http://jetson.local:8080/v1", api_key="none")  # or your API_KEY
reply = client.chat.completions.create(
    model="gemma-3-1b",
    messages=[{"role": "user", "content": "Explain PWM in one paragraph."}],
)
print(reply.choices[0].message.content)
```

## Building and testing

```sh
./build-image.sh --list     # models
make lint                   # shellcheck every script
make test                   # tests (Linux, needs sudo)
```
