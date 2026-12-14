# Troubleshooting

Start with these two commands on the Jetson, over SSH or on its console:

```sh
jetson-llm status
jetson-llm logs
```

## Building the image

**"Docker is installed but not running"**: start Docker Desktop and wait until it says it is
running, then try again.

**"No /etc/nv_tegra_release in the image"**: the file isn't a Jetson SD card image. Use the
`.zip` downloaded from NVIDIA, not the SDK Manager or the JetPack 7 ISO.

**Not enough space**: the unpacked image takes up to about 30 GB. Free up space or clone the repo
onto a bigger disk.

## First boot

**The page at `http://<name>.local:8080` doesn't open**
- Use the Jetson's IP address instead: `hostname -I` on the Jetson, or check your router's
  device list. Some networks, and some Android phones, don't resolve `.local` names.
- Make sure your computer is on the same network as the Jetson.

**Stuck at "Waiting for NVIDIA's first-boot setup"**: finish NVIDIA's setup on the Jetson's
screen, or headless over the micro-USB serial console (`screen /dev/tty.usbmodem* 115200` on a Mac).

**Stuck at "Waiting for internet"**: the original Jetson Nano has no built-in Wi-Fi. Plug in
Ethernet or a supported USB Wi-Fi adapter.

**"Not enough disk space"**: use a bigger microSD card (32 GB minimum, 64 GB recommended for the
larger models) or choose a smaller model.

**"could not install curl"**: apt couldn't reach Ubuntu's servers. Check the network, then look at
`/opt/jetson-llm/state/apt.log`. Setup retries by itself.

**The llama.cpp build fails on Orin**: the end of the compiler output is in
`/opt/jetson-llm/state/setup.log`, and all of it is in `/opt/jetson-llm/state/build.log`. Make sure JetPack's
CUDA is installed (`nvcc --version`). You can pin a known-good version with
`LLAMA_CPP_REF=<tag>` in `/opt/jetson-llm/config.env`, then run `sudo jetson-llm setup`.

## Running

**The server keeps restarting**: the model is probably too large for the free memory.
- Switch to a smaller model: `sudo jetson-llm use gemma-3-1b`
- Reboot once with `HEADLESS=yes` (the default), so the desktop stops using memory.
- Lower `CONTEXT` in `/opt/jetson-llm/config.env`, then run `sudo jetson-llm restart`.

**Answers are slow**: check that the GPU is used. The log line `offloaded N/N layers to GPU` in
`jetson-llm logs` should show all layers. On a Nano, 1B models give about 6 tokens per second;
3B models are much slower.

**Changed `config.env` but nothing happened**: run `sudo jetson-llm restart`. If you changed `MODEL`,
use `sudo jetson-llm use <model>` instead, which also downloads the model.

## Starting over

```sh
sudo jetson-llm setup      # runs every step again; finished work is reused
```

To reinstall llama.cpp as well, delete `/opt/jetson-llm/state/runtime-ok` first.

Still stuck? [Open an issue](https://github.com/streboreziert/jetson-llm/issues/new/choose) with the
output of `jetson-llm status` and the end of `jetson-llm logs`.
