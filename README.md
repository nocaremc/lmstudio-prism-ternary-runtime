# Prism Ternary-Bonsai Runtime for LM Studio

Run PrismML's group-128 `Q2_0` Ternary-Bonsai models with NVIDIA CUDA inside LM Studio.

This project packages Prism's forked `llama.cpp` release as an LM Studio Engine Protocol runtime. It does **not** redistribute LM Studio, model weights, or compiled Prism binaries. The installer downloads Prism's release directly from its official GitHub repository and builds the local runtime from an official LM Studio runtime already installed on your machine.

> **Vibe-coded, then tested for real.** This repository was built through an AI-assisted, hands-on debugging session. The scripts were subsequently exercised against the actual runtime, model, text API, and vision API rather than being published on vibes alone.

## Status

- Tested with LM Studio `0.4.19` build 2
- Tested with LM Studio CUDA 12 runtime `2.25.0`
- Tested with Prism `llama.cpp` release `prism-b9591-62061f9`
- Tested with `prism-ml/Ternary-Bonsai-27B-gguf`
- Text and BF16-projector vision input working
- LM Studio's native embedding libraries remain ABI-matched and isolated from Prism's server libraries
- Linux x86_64, NVIDIA CUDA 12.8, AVX2

LM Studio 0.4.19 matters. Older builds can expose an Engine Protocol setting while compiling the feature itself off, causing the custom runtime to fall back to `LlamaV4` and fail with an ABI error such as:

```text
undefined symbol: mtmd_helper_support_video
```

## Requirements

- Linux x86_64
- AVX2-capable CPU
- NVIDIA GPU with a CUDA 12-compatible driver
- LM Studio 0.4.19 or newer
- LM Studio runtime `llama.cpp-linux-x86_64-nvidia-cuda12-avx2@2.25.0`
- `bash`, `curl`, `tar`, and `sha256sum`
- About 400 MB for the runtime
- About 9 GB for the 27B model and BF16 vision projector

## Quick start

Install and select the custom runtime:

```bash
git clone https://github.com/YOUR_NAME/lmstudio-prism-ternary-runtime.git
cd lmstudio-prism-ternary-runtime
./scripts/install-runtime.sh
./scripts/verify-runtime.sh
```

When upgrading from runtime `0.1.0`, restart LM Studio after installation so it indexes `0.2.1`, then select the new runtime:

```bash
lms runtime select 'prism-ternary-linux-x86_64-nvidia-cuda12-avx2@0.2.1'
```

Download the Ternary-Bonsai 27B model and vision projector to an NVMe-backed directory:

```bash
MODEL_ROOT="$HOME/AI/LMStudio-models" ./scripts/download-model.sh
```

Set LM Studio's Models Directory to the same `MODEL_ROOT`, then restart LM Studio if the model does not appear immediately.

Run a text smoke test:

```bash
./scripts/smoke-test.sh
```

Run text and vision with your own image:

```bash
./scripts/smoke-test.sh /path/to/image.png
```

## What the installer does

1. Finds the official LM Studio CUDA 12 runtime at:

   ```text
   ~/.lmstudio/extensions/backends/llama.cpp-linux-x86_64-nvidia-cuda12-avx2-2.25.0
   ```

2. Downloads Prism's official CUDA 12.8 archive and verifies its pinned SHA-256 checksum.
3. Copies the official runtime into a staging directory. This supplies LM Studio's own bindings without redistributing them.
4. Installs Prism's `llama-server`, GGML, llama, CUDA, and multimodal libraries under `prism/`.
5. Installs a root-level launcher that forwards Engine Protocol requests to the isolated Prism server.
6. Leaves LM Studio's official native libraries at the root for embeddings.
7. Smoke-tests `llama-server` before atomically moving the runtime into place.
8. Selects the custom runtime with `lms runtime select` when LM Studio is running.

Existing custom runtime directories are moved to timestamped backups under `~/.lmstudio/extensions/backups/` rather than deleted. Keeping backups outside `extensions/backends/` prevents LM Studio from indexing duplicate runtime manifests.

## Installed paths

Custom runtime:

```text
~/.lmstudio/extensions/backends/prism-ternary-linux-x86_64-nvidia-cuda12-avx2-0.2.1
```

Default model storage:

```text
~/AI/LMStudio-models/prism-ml/Ternary-Bonsai-27B-gguf/
```

Override paths when needed:

```bash
LMSTUDIO_BACKENDS_DIR=/custom/backends ./scripts/install-runtime.sh
MODEL_ROOT=/mnt/nvme/LMStudio-models ./scripts/download-model.sh
```

## Pinned upstream artifacts

| Artifact | Size | SHA-256 |
|---|---:|---|
| Prism CUDA 12.8 runtime archive | 175,281,586 | `7fd7629dcb41e4270393bacdfac5e3b59f8a4cb1359fbb2df8072ca1c8ed741f` |
| `Ternary-Bonsai-27B-Q2_0.gguf` | 7,165,121,600 | `868c11714cf8fe47f5ec9eeb2be0ab1a337112886f92ee0ede6b855c4fa31757` |
| `Ternary-Bonsai-27B-mmproj-BF16.gguf` | 931,145,760 | `acaf5b55d24ebd38c71fa220dc58c9a36776ec543b17728a4b322fc8d92f1de4` |

If the Hugging Face repository requires authentication, set a read-only token:

```bash
HF_TOKEN=hf_your_token MODEL_ROOT=/mnt/nvme/LMStudio-models ./scripts/download-model.sh
```

## Confirm Engine Protocol is active

The load log must not begin with `LlamaV4::load`. With Engine Protocol active, LM Studio launches the packaged Prism `llama-server` instead of loading Prism libraries into LM Studio's native addon process.

On LM Studio 0.4.19+, Engine Protocol is on by default. Older settings files may contain the legacy key below, while fresh 0.4.19 settings can omit it entirely:

```json
"enableEngineProtocolRuntime": true
```

The verifier accepts the 0.4.19 default when the key is absent and warns if an old file explicitly sets it to `false`. The decisive check is the runtime log: a successful Engine Protocol load starts Prism's standalone `llama-server` and does not contain `LlamaV4::load`.

## Roll back

Select the official runtime again:

```bash
lms runtime select 'llama.cpp-linux-x86_64-nvidia-cuda12-avx2@2.25.0'
```

Then restart LM Studio. The custom runtime can remain installed without affecting the selected official runtime.

## Why this is needed

Prism's current group-128 `Q2_0` GGUF uses ternary kernels from the Prism `llama.cpp` fork. It is not the same packing as mainline llama.cpp's group-64 `Q2_0`. CUDA support for this format is currently fork-only, so LM Studio's stock llama.cpp runtime cannot execute these files correctly.

Engine Protocol provides the clean boundary: LM Studio manages chats, models, and APIs while Prism's matching `llama-server` owns inference.

## Embedding compatibility

Runtime `0.2.1` uses a split layout:

```text
runtime root/       LM Studio 2.25 native libraries plus a launcher script
runtime root/prism/ Prism b9591 llama-server and matching ternary/CUDA libraries
```

LM Studio requires the Engine Protocol executable at the runtime root, while its embedding worker loads native libraries from that same root. The launcher satisfies the first requirement without exposing embeddings to Prism's incompatible llama.cpp ABI. Runtime `0.1.0` overlaid Prism at the root, so an embedding model could load and then fail with `Failed to get sequence embeddings`.

## Security and redistribution

- No model weights are committed.
- No LM Studio binaries or bindings are committed.
- No Prism compiled binaries are committed.
- Downloads use HTTPS and pinned SHA-256 checksums.
- Installation is staged and smoke-tested before replacing an existing custom runtime.
- Existing installations are backed up, not deleted.

Review the upstream terms before redistributing downloaded artifacts:

- [PrismML Bonsai demo](https://github.com/PrismML-Eng/Bonsai-demo)
- [PrismML llama.cpp fork](https://github.com/PrismML-Eng/llama.cpp)
- [Ternary-Bonsai models](https://huggingface.co/collections/prism-ml/ternary-bonsai)
- [LM Studio terms](https://lmstudio.ai/terms)

## Development

Validate scripts, JSON, and the installer fixture:

```bash
./tests/test-installer.sh
```

## Acknowledgements

Huge thanks to:

- [PrismML](https://prismml.com) for Bonsai, Ternary-Bonsai, the research behind them, and the forked inference kernels that make these models practical.
- The [llama.cpp](https://github.com/ggml-org/llama.cpp) and GGML contributors for building the local-inference foundation the entire setup runs on.
- [LM Studio](https://lmstudio.ai) for making local models approachable and for Engine Protocol, which gives custom inference runtimes a clean integration boundary.

This is an independent community project and is not affiliated with or endorsed by PrismML, llama.cpp, or LM Studio.

## License

The original scripts and manifests in this repository are MIT licensed. Downloaded upstream projects and model files retain their own licenses and terms.
