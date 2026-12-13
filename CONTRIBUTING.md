# Contributing

Thanks for helping. Bug reports from real hardware are the most valuable contribution, because
every board and JetPack version behaves a little differently.

## Reporting a problem

[Open an issue](https://github.com/streboreziert/jetson-llm/issues/new/choose) with:

- the board and JetPack version
- the output of `jetson-llm status`
- the end of `jetson-llm logs`, or `/opt/jetson-llm/state/setup.log`

## Development

Everything is Bash. You need `shellcheck`, plus `sfdisk`, `jq`, `unzip` and `e2fsprogs` to run the
tests on Linux.

```sh
make lint     # shellcheck every script
make test     # sudo tests/run.sh
```

The test suite needs no Jetson. It checks the model selection logic, patches a small fake SD card
image, and runs the whole first-boot setup on a simulated Nano with a fake llama.cpp and a local
model file. CI runs both commands on every push and pull request.

Guidelines:

- Keep `build-image.sh` working with macOS's built-in Bash 3.2. Scripts that run on the Jetson can
  use Bash 4.
- Every setup step must be safe to run again: check whether its work is done before doing it.
- Add a test to `tests/run.sh` for any behaviour you change.
- Write messages for the person watching the progress page: plain words, and say what to do next.

## Adding a model preset

Add one line to `models.conf`:

```text
name|min RAM GB|needs new llama.cpp|Hugging Face repo|file|size MB|about
```

- Check that the link resolves:
  `curl -sIL https://huggingface.co/<repo>/resolve/main/<file> | grep -i content-length`
- `size MB` is that content length divided by 1048576.
- Set `needs new llama.cpp` to `yes` when the model's architecture is newer than llama.cpp b5050
  (April 2025), which is the build the original Nano uses.
- Prefer Q4_K_M files from official or well-known GGUF publishers. Leave out gated repositories:
  the Jetson can't sign in to Hugging Face.
- Add the model to the table in `README.md` too.
