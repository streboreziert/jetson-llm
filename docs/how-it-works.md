# How jetson-llm works

## Building the image

`build-image.sh` takes NVIDIA's SD card image (`.zip`, `.img` or `.img.xz`) and writes a patched
copy to `out/`. NVIDIA's download is never modified.

1. The image is unpacked to `out/jetson-llm-<model>.img`.
2. The root partition, which NVIDIA names `APP`, is found in the GPT partition table and
   loop-mounted. On macOS this runs in a short-lived `ubuntu:22.04` Docker container started with
   `--privileged`, because only Linux can mount the ext4 root file system. On Linux it runs
   directly with `sudo`.
3. `tools/install-payload.sh` copies in:

   ```text
   /opt/jetson-llm/
     setup.sh, run-server.sh, jetson-llm, lib.sh
     config.env, models.conf, VERSION
     bin/ lib/ models/ state/ status/        (filled at first boot)
   /etc/systemd/system/jetson-llm-setup.service   (enabled)
   /etc/systemd/system/jetson-llm.service
   /usr/local/bin/jetson-llm -> /opt/jetson-llm/jetson-llm
   ```

Nothing else in the image changes. NVIDIA's first-boot wizard, partition resizing and drivers all
work as usual.

## First boot

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/setup-page-dark.png">
    <img src="assets/setup-page-light.png" alt="The setup progress page" width="520">
  </picture>
</p>

`jetson-llm-setup.service` runs `setup.sh`. It works through five steps and shows them on a
progress page, a small static page served on the chat port by Python's `http.server`:

| Step | What happens |
|---|---|
| 1. NVIDIA first-boot setup | On first boot the Jetson starts in NVIDIA's wizard (`nv-oem-config.target`), where only you can accept NVIDIA's license, so this step is never skipped or automated. When you finish the wizard it switches to the normal system target, and that starts jetson-llm's setup. Setup also checks that a login user exists. |
| 2. Internet connection | Waits until Hugging Face is reachable, using `curl` or `wget`. NVIDIA's JetPack 4.6 image has no `curl`, so setup installs it with apt. |
| 3. Install llama.cpp | **L4T R32 (original Nano):** downloads prebuilt CUDA 10.2 binaries of llama.cpp b5050 from [kreier/llama.cpp-jetson.nano](https://github.com/kreier/llama.cpp-jetson.nano), pinned to a commit, and checks each file against its SHA-256 hash. **L4T R35 and newer (Orin, Xavier):** installs build tools, then compiles llama.cpp with `-DGGML_CUDA=ON` for the board's GPU (sm_87 on Orin, sm_72 on Xavier). |
| 4. Download the model | Resumable download from Hugging Face. The file must start with the `GGUF` magic bytes and there must be enough free disk space first. |
| 5. Start the chat server | Creates the unprivileged `jetsonllm` user (in the `video` group for GPU access), enables `jetson-llm.service` and waits for `/health` to report the model as loaded. |

Board detection reads `/etc/nv_tegra_release` (L4T release), `/proc/meminfo` (RAM, rounded up
to whole GB) and `/proc/device-tree` (board name and GPU generation).

### Model choice

`MODEL=auto` picks `qwen2.5-0.5b` on 2 GB boards, `gemma-3-1b` on 4 GB and `gemma-3-4b` on 8 GB.
A named model that needs more RAM than the board has is swapped for the automatic pick, and so is
a model that needs a newer llama.cpp than the Nano's CUDA 10.2 build. The swap is noted in the
setup log. `jetson-llm use` refuses instead of swapping, because there you are choosing directly.

### Memory

On boards with 4 GB or less, setup adds a swap file (`SWAP_GB`). With `HEADLESS=yes` it switches
the default boot target to the text console, which frees about 1 GB of shared CPU/GPU memory from
the next boot on.

### Logs

| File | Contents |
|---|---|
| `/opt/jetson-llm/state/setup.log` | One line per setup step. Also shown on the progress page |
| `/opt/jetson-llm/state/apt.log` | Full apt output |
| `/opt/jetson-llm/state/build.log` | llama.cpp compiler output (Orin) |
| `journalctl -u jetson-llm` | The running server |

### Failures and retries

Each step checks whether its work is already done: the runtime is marked done, the model file is
checked, and a partial download resumes. If a step fails, the progress page shows the error for a
minute, `setup.sh` exits non-zero, and systemd starts it again. When everything is done, setup
writes `state/setup-done` and disables its own service.

## Running

`jetson-llm.service` runs `run-server.sh` as `jetsonllm`, which starts:

```sh
llama-server -m <model> --host 0.0.0.0 --port $PORT -ngl $GPU_LAYERS -c $CONTEXT --alias <model name> [--api-key $API_KEY] $EXTRA_ARGS
```

`llama-server` serves the OpenAI-compatible API under `/v1` and, through `--path`, the chat page in
`/opt/jetson-llm/web/index.html`. That page is a single file with no outside dependencies, so it
works without internet. It talks to `/v1/chat/completions` with streaming, keeps the conversation in
the browser, and asks for the API key when the server needs one. Set `CHAT_UI=llama` to use
llama.cpp's built-in page instead. The service
restarts automatically if it stops.

## How it was tested

- `tests/run.sh` (49 checks, run by CI on every push) covers model selection, patching a small fake
  SD card image, and a simulated first boot that includes a failure.
- NVIDIA's real JetPack 4.6.1 image for the Jetson Nano was patched with `build-image.sh` and booted
  under ARM emulation, with QEMU running the real systemd and showing 4 GB of RAM. The root partition was
  enlarged as NVIDIA's wizard does on a real card, and the wizard's own handover commands were run.
  Setup then installed curl, verified and installed the CUDA 10.2 llama.cpp build against NVIDIA's
  libraries, downloaded `qwen2.5-0.5b` and started the server. The server answered an OpenAI-style chat
  request. After a reboot the server came back on its own without running setup again.
  `sudo jetson-llm setup` reran cleanly. The chat page was served by that same llama.cpp build and
  streamed a reply in a real browser. Emulation has no GPU, so llama.cpp fell back to the CPU there.

## Security notes

- The server listens on your whole network. Set `API_KEY` on shared networks. When a key is set,
  `config.env` is made readable only by root and the `jetsonllm` group.
- The server runs as an unprivileged system user with no login shell.
- The prebuilt Nano binaries are checked by SHA-256 before installing. On Orin, llama.cpp is
  built from the official repository.
- Model files come from the Hugging Face repositories listed in `models.conf` (or your `MODEL_URL`).
