# jetson-llm

Pick a model, build an SD card image, flash it, boot the Jetson. It installs llama.cpp with
GPU (CUDA) support, downloads the model and starts a chat web page plus an OpenAI-compatible
API. You never type a command on the Jetson.

Everything is open source: [llama.cpp](https://github.com/ggml-org/llama.cpp) for inference
and open-weight models from Hugging Face.

| Board | JetPack | llama.cpp | Default model |
|---|---|---|---|
| Jetson Nano 4GB (2019) | 4.6.x (L4T R32) | Prebuilt CUDA 10.2 build b5050 ([kreier/llama.cpp-jetson.nano](https://github.com/kreier/llama.cpp-jetson.nano)) | gemma-3-1b |
| Jetson Nano 2GB | 4.6.x (L4T R32) | same | qwen2.5-0.5b |
| Jetson Orin Nano 8GB | 6 or newer | Built from source with CUDA on the Jetson | gemma-3-4b |

## Quick start

You need a computer with Docker Desktop (macOS) or a Linux PC, a 32 GB or bigger microSD card,
and about 30 GB of free disk space.

1. **Download NVIDIA's SD card image** for your board:
   - Jetson Nano: the JetPack 4.6.x SD card image (4GB or 2GB version) from the
     [JetPack archive](https://developer.nvidia.com/embedded/jetpack-archive).
   - Jetson Orin Nano: the SD card image from the [JetPack page](https://developer.nvidia.com/embedded/jetpack).
     Kits with old firmware need NVIDIA's firmware update before JetPack 6 boots.

2. **Pick a model** in `config.env`:

   ```sh
   MODEL=gemma-3-1b        # or auto, or any name from ./build-image.sh --list
   ```

3. **Build the image**:

   ```sh
   ./build-image.sh ~/Downloads/jetson-nano-jp461-sd-card-image.zip
   ```

   This writes `out/jetson-llm-<model>.img`. NVIDIA's image is left unchanged.

4. **Flash** that file to the microSD card with [balenaEtcher](https://etcher.balena.io/)
   or Raspberry Pi Imager ("Use custom").

5. **Boot the Jetson** and go through NVIDIA's first-boot setup once: license, user name,
   Wi-Fi or Ethernet. Use a screen and keyboard, or the micro-USB serial console if headless.

6. **Open `http://<jetson-name>.local:8080`** in a browser on the same network. It shows
   setup progress, then turns into the chat. The first setup takes about 5–15 minutes on a
   Nano, mostly the model download, or 30–60 minutes on an Orin Nano while llama.cpp compiles.

NVIDIA's first-boot setup stays in place on purpose: that is where you accept NVIDIA's license
and create your own user. jetson-llm waits for it to finish, then starts working.

## Models

```text
./build-image.sh --list
```

| Model | Size | Runs on | Notes |
|---|---|---|---|
| qwen2.5-0.5b | 469 MB | all | Fastest; fits the Nano 2GB |
| tinyllama-1.1b | 638 MB | all | Small classic chat model |
| gemma-3-1b | 769 MB | all | Best small all-rounder; default on the Nano 4GB |
| llama-3.2-1b | 771 MB | all | |
| qwen2.5-1.5b | 1066 MB | Nano 4GB, Orin | Stronger than 1B, still quick |
| qwen2.5-coder-1.5b | 1066 MB | Nano 4GB, Orin | Code helper |
| llama-3.2-3b | 1926 MB | Nano 4GB, Orin | Biggest that fits a Nano 4GB (slow there) |
| qwen2.5-3b | 2008 MB | Nano 4GB, Orin | |
| qwen3-1.7b-q8 | 1750 MB | Orin | Qwen3, thinking mode |
| gemma-3-4b | 2374 MB | Orin | Default on the Orin Nano |
| qwen3-4b | 2382 MB | Orin | |
| qwen2.5-7b | 4466 MB | Orin | |
| llama-3.1-8b | 4693 MB | Orin | |
| qwen3-8b | 4795 MB | Orin | Largest that fits 8 GB |

On the original Nano, a 1B model generates about 6 tokens per second. Qwen3 models need a newer
llama.cpp than the CUDA 10.2 build has, so they run only on Orin. If you pick a model that
doesn't fit the board, setup uses the default for that board and says so in the log.

Any other GGUF works too:

```sh
MODEL=custom
MODEL_URL=https://huggingface.co/<user>/<repo>/resolve/main/<file>.gguf
```

To add a preset, add a line to `models.conf`. Each model has its own license on Hugging Face
(Llama and Gemma have their own terms).

## After setup

On the Jetson (over SSH or the console):

```sh
jetson-llm status              # model, server state, addresses
jetson-llm models              # * = fits this board, d = already downloaded
sudo jetson-llm use qwen2.5-1.5b   # download another model and switch to it
jetson-llm logs                # follow setup and server logs
sudo jetson-llm restart        # after editing /opt/jetson-llm/config.env
```

Use the API from any program that talks to OpenAI:

```sh
curl http://jetson.local:8080/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"messages":[{"role":"user","content":"Hello!"}]}'
```

Set `API_KEY` in `config.env` if other people share your network. Without it, anyone on the
network can use the chat.

## Already have a running Jetson?

Skip the image and install on it directly:

```sh
git clone https://github.com/streboreziert/jetson-llm && cd jetson-llm
nano config.env
sudo ./install.sh
```

## Settings (`config.env`)

| Setting | Default | |
|---|---|---|
| `MODEL` | `auto` | Model name, `auto` or `custom` |
| `MODEL_URL` | | `.gguf` link for `MODEL=custom` |
| `CONTEXT` | `2048` | Context length; 4096–8192 is fine on an Orin Nano |
| `PORT` | `8080` | Web page and API port |
| `API_KEY` | | Password for the API and web page |
| `GPU_LAYERS` | `99` | Layers on the GPU (99 = all) |
| `HEADLESS` | `yes` | Boot to a text console from the second boot on, freeing about 1 GB of RAM |
| `SWAP_GB` | `4` | Swap file on boards with 4 GB or less |
| `LLAMA_CPP_REF` | `master` | llama.cpp branch or tag built on Orin |
| `EXTRA_ARGS` | | Extra `llama-server` flags |

## How it works

- `build-image.sh` unpacks NVIDIA's image, mounts its root partition (in a small Ubuntu Docker
  container on macOS), copies in `/opt/jetson-llm` and enables `jetson-llm-setup.service`.
- On boot, `setup.sh` waits for NVIDIA's first-boot setup and the internet, detects the board,
  installs llama.cpp (pinned prebuilt binaries checked by SHA-256 on the Nano, a CUDA build
  from source on Orin), downloads the model, then starts `jetson-llm.service`, which runs
  `llama-server` as an unprivileged `jetsonllm` user.
- Every step skips work already done, so if anything fails (no network, full disk), the
  service retries a minute later and continues where it stopped. The reason shows on the web page.

## Troubleshooting

- **The page doesn't open.** Try the Jetson's IP address instead of `.local`
  (`hostname -I` on the Jetson, or check your router). Some networks block `.local` names.
- **Stuck at "Waiting for NVIDIA's first-boot setup".** Finish the setup on the Jetson's screen
  or serial console.
- **The model server keeps restarting.** The model is probably too big. Run
  `sudo jetson-llm use gemma-3-1b`, or set `HEADLESS=yes` and reboot to free the desktop's memory.
- **Docker errors on macOS.** Docker Desktop has to be running. It needs about 30 GB of free space.

## Credits

- [llama.cpp](https://github.com/ggml-org/llama.cpp) (MIT)
- CUDA 10.2 builds for the Jetson Nano by Karl Kreier:
  [kreier/llama.cpp-jetson.nano](https://github.com/kreier/llama.cpp-jetson.nano)
- Models from Qwen, Google, Meta, TinyLlama and the GGUF conversions by ggml-org, bartowski and TheBloke

## License

MIT
