# jetson-llm

Turn a Jetson Nano or Orin Nano into a local LLM. Pick a model, flash the SD card, boot.

<p align="center">
  <img src="docs/assets/demo.gif" alt="Setup progress, then a chat reply" width="720">
</p>

## Quick start

1. Download NVIDIA's SD card image: JetPack 4.6.x for the Jetson Nano
   ([archive](https://developer.nvidia.com/embedded/jetpack-archive)), JetPack 6 for the Orin Nano
   ([JetPack](https://developer.nvidia.com/embedded/jetpack)).
2. Choose a model in `config.env` and build the image:

   ```sh
   git clone https://github.com/streboreziert/jetson-llm && cd jetson-llm
   ./build-image.sh ~/Downloads/jetson-nano-jp461-sd-card-image.zip
   ```

3. Flash `out/jetson-llm-<model>.img` to a 32 GB or larger card, boot, and finish NVIDIA's setup.
4. Open `http://<jetson-name>.local:8080`.

On a Mac, `build-image.sh` needs Docker Desktop. For a Jetson that's already set up (including
JetPack 7, which installs from an ISO), run `sudo ./install.sh` on the Jetson instead.

## Models

| Model | Size | Runs on |
|---|---:|---|
| `qwen2.5-0.5b` | 469 MB | all |
| `tinyllama-1.1b` | 638 MB | all |
| `gemma-3-1b` | 769 MB | all (default on the Nano) |
| `llama-3.2-1b` | 771 MB | all |
| `qwen2.5-1.5b` | 1.0 GB | Nano 4GB, Orin |
| `qwen2.5-coder-1.5b` | 1.0 GB | Nano 4GB, Orin |
| `llama-3.2-3b` | 1.9 GB | Nano 4GB, Orin |
| `qwen2.5-3b` | 2.0 GB | Nano 4GB, Orin |
| `qwen3-1.7b-q8` | 1.7 GB | Orin |
| `gemma-3-4b` | 2.3 GB | Orin (default) |
| `qwen3-4b` | 2.3 GB | Orin |
| `qwen2.5-7b` | 4.4 GB | Orin |
| `llama-3.1-8b` | 4.6 GB | Orin |
| `qwen3-8b` | 4.7 GB | Orin |

Or use any GGUF link with `MODEL=custom`. A model too big for the board is swapped for the default.

## More

- [Settings, commands and API](docs/configuration.md)
- [How it works and how it was tested](docs/how-it-works.md)
- [Troubleshooting](docs/troubleshooting.md)
- [Contributing](CONTRIBUTING.md)

Built on [llama.cpp](https://github.com/ggml-org/llama.cpp), with the Jetson Nano's CUDA 10.2 build from
[kreier/llama.cpp-jetson.nano](https://github.com/kreier/llama.cpp-jetson.nano).
MIT license. Not affiliated with NVIDIA.
