# Security

If you find a security problem, please report it privately to the maintainer
([streboreziert](https://github.com/streboreziert) on GitHub) instead of opening a public issue.

Things to know when running jetson-llm:

- The chat page and API listen on your whole local network. Set `API_KEY` in `config.env` on
  shared networks, and don't forward the port to the internet.
- The server runs as the unprivileged `jetsonllm` user.
- The prebuilt llama.cpp binaries for the original Nano are checked against pinned SHA-256 hashes
  before they are installed.
