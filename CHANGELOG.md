# Changelog

## 0.4.0 - 2026-12-14

- Simpler look everywhere. The chat page is black and white with just the model name, the
  conversation and a message box. The setup page is a plain checklist with a thin progress line.
- Shorter README: what it is, a demo, quick start and models. Settings, commands and the API moved
  to `docs/configuration.md`.
- New demo recorded on NVIDIA's Jetson Nano image under emulation.

## 0.3.0 - 2026-12-14

- New chat page served from the Jetson, replacing llama.cpp's default one. It streams replies,
  renders markdown and code blocks with a copy button, folds Qwen3 "thinking" away, shows tokens
  per second, keeps the conversation in the browser, has settings (instructions, creativity,
  reply length, API key), and works in light and dark mode and on phones. `CHAT_UI=llama` brings
  back llama.cpp's own page.
- The setup page and banner were redesigned to match, with colors taken from circuit boards and the
  steps joined by a trace.
- An animated demo at the top of the README: setup progress, then a reply recorded on NVIDIA's
  Jetson Nano image under emulation.
- Cleaner terminal output from `build-image.sh` and `jetson-llm status`.

## 0.2.1 - 2026-12-14

Found by booting NVIDIA's real JetPack 4.6.1 Jetson Nano image under ARM emulation:

- **Fix:** NVIDIA's image has no `curl`, so setup waited at "Waiting for internet" forever. It now
  checks the network with `wget` when curl is missing, then installs curl with apt.
- apt and compiler output now go to `state/apt.log` and `state/build.log`, so the setup log and
  progress page show only the steps (or the error when something fails).
- The docs explain how setup starts when NVIDIA's first-boot wizard finishes, and how the project was tested.
- Tests: 48 checks, including the internet check without curl.

## 0.2.0 - 2026-12-13

- New setup progress page: a step list with checkmarks, a download progress bar, light and dark
  themes, and a collapsible log. It updates live and turns into the chat when setup is done.
- Failed steps are marked red on the page, with the reason.
- `jetson-llm --version`.
- Test suite (`tests/run.sh`, 46 checks) covering model selection, SD image patching, and a
  simulated first boot including a failure. CI runs ShellCheck and the tests on every push.
- New README, plus documentation in `docs/` (how it works, troubleshooting).
- Documented the JetPack 7.x path for the Orin Nano: install from NVIDIA's ISO, then `install.sh`.
- Contributor guide, issue and pull request templates.

## 0.1.0 - 2026-12-13

- First release: `build-image.sh` patches NVIDIA's Jetson SD card image to set itself up on first
  boot. It installs llama.cpp with CUDA (pinned prebuilt build on the original Nano, source build
  on Orin), downloads the chosen model and serves a chat page and an OpenAI-compatible API.
- 14 model presets, `auto` and `custom` models.
- `jetson-llm` command: `status`, `models`, `use`, `logs`, `restart`, `setup`.
- `install.sh` for Jetsons that are already set up.
