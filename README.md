<p align="center">
  <img src="docs/assets/banner.svg" alt="jetson-llm: pick a model, flash the card, boot, chat" width="100%">
</p>

<p align="center">
  <a href="https://github.com/streboreziert/jetson-llm/actions/workflows/ci.yml"><img src="https://github.com/streboreziert/jetson-llm/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="MIT license"></a>
  <img src="https://img.shields.io/badge/Jetson-Nano%20%7C%20Orin%20Nano-76B900?logo=nvidia&logoColor=white" alt="Jetson Nano and Orin Nano">
  <img src="https://img.shields.io/badge/runtime-llama.cpp%20%2B%20CUDA-informational" alt="llama.cpp with CUDA">
</p>

<p align="center">
  <a href="#quick-start">Quick start</a> ·
  <a href="#models">Models</a> ·
  <a href="#using-it">Using it</a> ·
  <a href="docs/how-it-works.md">How it works</a> ·
  <a href="docs/troubleshooting.md">Troubleshooting</a>
</p>

---

**jetson-llm** turns NVIDIA's official Jetson SD card image into one that sets up a local LLM on
its own. Pick a model, build the image, flash it and boot. The Jetson installs
[llama.cpp](https://github.com/ggml-org/llama.cpp) with GPU acceleration, downloads the model
and serves a chat page and an OpenAI-compatible API on your network. You never type a command
on the Jetson.

<p align="center">
  <img src="docs/assets/demo.gif" alt="The setup progress page fills in step by step, then the chat page answers a question" width="720">
  <br><sub>First boot on NVIDIA's Jetson Nano image: setup progress, then the chat. The reply was recorded under emulation without a GPU, so a real Nano answers several times faster.</sub>
</p>

> [!NOTE]
> **Tested on NVIDIA's real Jetson Nano image.** `build-image.sh` patched the official JetPack 4.6.1
> SD card image. That system was then booted under ARM emulation (QEMU and systemd-nspawn) with
> 4 GB of RAM and taken through NVIDIA's first-boot handover. Setup installed llama.cpp, downloaded
> a model and answered a chat request through the API. After a reboot it went straight back to the
> chat. Emulation has no GPU, so CUDA itself still needs a real board; every other part of the path
> has been exercised.

## Features

- **No terminal on the Jetson.** Setup runs at first boot and reports progress in your browser.
- **GPU on the original Nano too.** The 2019 Jetson Nano is stuck on CUDA 10.2. It gets a pinned,
  checksum-verified CUDA build of llama.cpp, so models run on the GPU instead of the CPU.
- **14 tested model presets** from 0.5B to 8B (Qwen, Gemma, Llama), or any GGUF link.
- **Picks safely.** A model too big for the board is swapped for one that fits, with a note in the log.
- **Recovers by itself.** Each step resumes where it stopped after a network drop or reboot.
- **A clean chat page** that works in light and dark mode and on phones, with streaming replies,
  code blocks you can copy, and collapsible "thinking" for Qwen3.
- **An OpenAI-compatible API**, so existing apps and SDKs work unchanged.
- **Runs unprivileged** as a `jetsonllm` user, with an optional API key.
- **Switch models later** with one command: `sudo jetson-llm use qwen2.5-1.5b`.

## Supported hardware

| Board | Software | llama.cpp | Default model |
|---|---|---|---|
| Jetson Nano 4GB (2019) | JetPack 4.6.x SD card image | Prebuilt CUDA 10.2 build, pinned by SHA-256 | `gemma-3-1b` |
| Jetson Nano 2GB | JetPack 4.6.x SD card image | Same | `qwen2.5-0.5b` |
| Jetson Orin Nano 8GB | JetPack 6.x SD card image | Built on the board with CUDA | `gemma-3-4b` |
| Jetson Orin Nano 8GB | JetPack 7.x (installed from NVIDIA's ISO) | Built on the board with CUDA | `gemma-3-4b`, using [`install.sh`](#already-running-jetson) |

> [!NOTE]
> From JetPack 7.2, NVIDIA installs the Orin Nano from an ISO on a USB stick, not from an SD card
> image. Install JetPack that way, then run `sudo ./install.sh` on the Jetson. You get the same
> setup without building an image.

## Quick start

**You need:** a Mac with [Docker Desktop](https://www.docker.com/products/docker-desktop/) or a Linux PC,
a microSD card of 32 GB or more, and about 30 GB of free disk space.

1. **Download NVIDIA's SD card image** for your board: for the Jetson Nano, the JetPack 4.6.x image
   from the [JetPack archive](https://developer.nvidia.com/embedded/jetpack-archive). For the Orin Nano,
   the JetPack 6 image from the [JetPack page](https://developer.nvidia.com/embedded/jetpack).

2. **Get jetson-llm and pick a model:**

   ```sh
   git clone https://github.com/streboreziert/jetson-llm && cd jetson-llm
   ./build-image.sh --list          # see the models
   nano config.env                  # set MODEL=..., or leave MODEL=auto
   ```

3. **Build the image:**

   ```sh
   ./build-image.sh ~/Downloads/jetson-nano-jp461-sd-card-image.zip
   ```

   This writes `out/jetson-llm-<model>.img` and leaves NVIDIA's download unchanged.

4. **Flash** `out/jetson-llm-<model>.img` with [balenaEtcher](https://etcher.balena.io/) or Raspberry Pi Imager.

5. **Boot** and finish NVIDIA's first-boot setup once: the license, your user name, and Wi-Fi or
   Ethernet. Use a screen and keyboard, or the micro-USB serial console.

6. **Open `http://<jetson-name>.local:8080`** on any device on the same network.

On a Nano, first-time setup takes about 5–15 minutes, mostly the model download. On an Orin Nano
it takes 30–60 minutes, because llama.cpp is compiled on the board.

> [!TIP]
> NVIDIA's first-boot setup is kept on purpose. That is where you accept NVIDIA's license and create
> your own user and password. jetson-llm waits for it to finish, then takes over.

## Models

| Model | Size | Runs on | Notes |
|---|---:|---|---|
| `qwen2.5-0.5b` | 469 MB | all | Fastest. Fits the Nano 2GB |
| `tinyllama-1.1b` | 638 MB | all | Small classic chat model |
| `gemma-3-1b` | 769 MB | all | Best small all-rounder. Default on the Nano 4GB |
| `llama-3.2-1b` | 771 MB | all | |
| `qwen2.5-1.5b` | 1.0 GB | Nano 4GB, Orin | Stronger than the 1B models, still quick |
| `qwen2.5-coder-1.5b` | 1.0 GB | Nano 4GB, Orin | Coding help |
| `llama-3.2-3b` | 1.9 GB | Nano 4GB, Orin | Largest that fits a Nano 4GB (slow there) |
| `qwen2.5-3b` | 2.0 GB | Nano 4GB, Orin | |
| `qwen3-1.7b-q8` | 1.7 GB | Orin | Qwen3, thinking mode |
| `gemma-3-4b` | 2.3 GB | Orin | Default on the Orin Nano |
| `qwen3-4b` | 2.3 GB | Orin | Qwen3, thinking mode |
| `qwen2.5-7b` | 4.4 GB | Orin | |
| `llama-3.1-8b` | 4.6 GB | Orin | |
| `qwen3-8b` | 4.7 GB | Orin | Largest that fits 8 GB |

All are Q4_K_M GGUF files from Hugging Face, except where the name says otherwise. On the original
Nano, a 1B model generates about 6 tokens per second. Qwen3 needs a newer llama.cpp than the
Nano's CUDA 10.2 build, so it runs only on Orin.

To run any other GGUF file:

```sh
MODEL=custom
MODEL_URL=https://huggingface.co/<user>/<repo>/resolve/main/<file>.gguf
```

Each model comes with its own license; Llama and Gemma have their own terms.

## Using it

Open `http://<jetson-name>.local:8080` on any phone or computer on your network.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/chat-dark.png">
    <img src="docs/assets/chat-light.png" alt="The jetson-llm chat page with a question and the model's answer" width="720">
  </picture>
</p>

The same address also serves the API, so any OpenAI client works:

```python
from openai import OpenAI

client = OpenAI(base_url="http://jetson.local:8080/v1", api_key="none")  # or your API_KEY
reply = client.chat.completions.create(
    model="gemma-3-1b",
    messages=[{"role": "user", "content": "Explain PWM in one paragraph."}],
)
print(reply.choices[0].message.content)
```

On the Jetson itself:

```text
jetson-llm status                  model, server state and addresses
jetson-llm models                  presets; * = fits this board, d = downloaded
sudo jetson-llm use <model|url>    download another model and switch to it
jetson-llm logs                    follow setup and server logs
sudo jetson-llm restart            apply edits to /opt/jetson-llm/config.env
sudo jetson-llm setup              run first-boot setup again
```

## Configuration

Edit `config.env` before building the image. On a running Jetson, the file is at `/opt/jetson-llm/config.env`.

| Setting | Default | Description |
|---|---|---|
| `MODEL` | `auto` | Preset name, `auto` (pick for the board) or `custom` |
| `MODEL_URL` | | `.gguf` link used when `MODEL=custom` |
| `CONTEXT` | `2048` | Context length in tokens. 4096–8192 is fine on an Orin Nano |
| `PORT` | `8080` | Port for the chat page and API |
| `API_KEY` | | Requires this key for the API and chat. Empty means open to your network |
| `CHAT_UI` | `jetson` | `jetson` for the jetson-llm chat page, `llama` for llama.cpp's built-in one |
| `GPU_LAYERS` | `99` | Model layers to put on the GPU (99 = all) |
| `HEADLESS` | `yes` | Boot to a text console from the second boot on. Frees about 1 GB of RAM |
| `SWAP_GB` | `4` | Swap file size on boards with 4 GB or less |
| `LLAMA_CPP_REF` | `master` | llama.cpp branch or tag to build on Orin |
| `EXTRA_ARGS` | | Extra `llama-server` flags |

## How it works

```mermaid
flowchart LR
    subgraph PC["On your computer"]
        direction TB
        A["NVIDIA SD card image"] --> B["build-image.sh<br/>adds jetson-llm"] --> C["jetson-llm-model.img"]
    end
    subgraph J["On the Jetson, first boot"]
        direction TB
        D["NVIDIA first-boot setup<br/>license, user, Wi-Fi"] --> E["Install llama.cpp<br/>with CUDA"] --> F["Download the model"] --> G["Chat page and API<br/>on port 8080"]
    end
    PC -- "flash and boot" --> J
```

`build-image.sh` mounts the image's root partition (inside a small Docker container on a Mac) and
adds `/opt/jetson-llm` plus two systemd services. At boot, `jetson-llm-setup.service` waits for
NVIDIA's setup and the network, detects the board, installs llama.cpp, downloads the model and
hands over to `jetson-llm.service`, which runs `llama-server`.
[docs/how-it-works.md](docs/how-it-works.md) covers the details.

## Already running Jetson?

Skip the image and install straight onto the Jetson:

```sh
git clone https://github.com/streboreziert/jetson-llm && cd jetson-llm
nano config.env
sudo ./install.sh                   # or: sudo ./install.sh --model qwen2.5-1.5b
```

## Development

```sh
make lint     # shellcheck every script
make test     # 49 tests: model logic, image patching, a simulated first boot (needs sudo)
```

```text
build-image.sh              builds the SD card image (macOS through Docker, or Linux)
install.sh                  installs on a running Jetson
config.env, models.conf     settings and model presets
payload/opt/jetson-llm/     what goes onto the Jetson: setup, server launcher, jetson-llm command
payload/opt/jetson-llm/web/ the chat page
payload/etc/systemd/        the setup and server services
tools/                      image patching helpers
tests/run.sh                test suite, also run by CI on every push
```

Contributions are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md), including how to add a model preset.

## Credits

- [llama.cpp](https://github.com/ggml-org/llama.cpp) by Georgi Gerganov and contributors (MIT)
- CUDA 10.2 builds of llama.cpp for the Jetson Nano by Karl Kreier:
  [kreier/llama.cpp-jetson.nano](https://github.com/kreier/llama.cpp-jetson.nano)
- Models from Qwen, Google, Meta and TinyLlama, with GGUF conversions by ggml-org, bartowski and TheBloke

## License

[MIT](LICENSE) © 2026 Roberts Treize. NVIDIA, Jetson and JetPack are trademarks of NVIDIA
Corporation. This project is not affiliated with NVIDIA.
