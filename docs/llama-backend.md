# llama.cpp on GMKtec Evo-X2

The reference backend runs inside the Ubuntu 24.04 LXC on a Ryzen AI Max+ 395
with Radeon 8060S (`gfx1151`). The router defaults to Vulkan and INI presets.
The Vulkan router uses [llama.cpp b13056](https://github.com/ggml-org/llama.cpp/releases/tag/b13056).
The ROCm 10 comparison used the official b13026 release binary.

## Vulkan router

Run the following inside the Ubuntu LXC. The reference build used LunarG Vulkan
SDK 1.4.363.1 for shaders and headers and Mesa RADV for the GPU driver. Check
`vulkaninfo --summary` for the Radeon 8060S before serving models.

From the repository root, install the reference SDK build tools:

```bash
sdk_version=1.4.363.1
archive="vulkansdk-linux-x86_64-${sdk_version}.tar.xz"
curl -fLSs --retry 3 -o "$archive" \
  "https://vulkan.lunarg.com/sdk/download/${sdk_version}/linux/${archive}"
printf '%s  %s\n' \
  b7867d8ca658563813af666f34b93db87f1b1c7d9d69d97e924c210c7ba33eb8 "$archive" |
  sha256sum -c &&
  sudo install -d /opt/llama-vulkan-sdk &&
  sudo tar -xJf "$archive" -C /opt/llama-vulkan-sdk \
    "${sdk_version}/x86_64/bin/glslc" "${sdk_version}/x86_64/include"
```

Download both Qwen4 GGUF shards and `mmproj-F16.gguf`, then install the preset
as described in [the model setup](../examples/llama/README.md). The `mmproj`
file enables image and video input; video also needs `ffmpeg` in `PATH`. Then build and start the router:

```bash
sudo ./scripts/llama/update-llama.sh
./scripts/llama/update-llama.sh --check-only
curl -fsS http://127.0.0.1:11434/v1/models
```

The [Vulkan wrapper](../scripts/llama/update-llama-vulkan.sh) selects Vulkan
explicitly. `LLAMA_VULKAN_SDK` overrides the SDK path and `LLAMA_BUILD_JOBS`
limits build parallelism. When the SDK directory is absent, CMake uses system
Vulkan tools and headers.

The manager creates missing presets and a router environment on first use.
Existing `models.ini` stays in place. The manager backs up `router.env` and
the systemd unit before changing their managed settings. For an existing
installation, merge the new preset into your configuration if you want to keep
other local entries.

| Option | Effect |
|---|---|
| `--scan-ini` | Build and configure the router from `/etc/llama/models.ini` (default). |
| `--scan-folder` | Build and configure the router to discover GGUFs under `/mnt/ai-models/llm`. |
| `--switch-to-scan-ini` or `--switch-to-scan-folder` | Change discovery mode using an existing binary. |
| `--build-only` | Build `llama-server`, `llama-cli` and `llama-bench` with the router stopped. |
| `--check-only` | Show binary, configuration and service status. |
| `--no-deps` | Skip installing apt packages. |

Append a tag, branch or commit to override the pinned release. Use the INI
mode for the Qwen4 settings shown below. The router example allows one loaded
model, so a second large model cannot exhaust the shared memory. Qwen4's
`parallel = 4` controls concurrent requests to Qwen4 itself, with all four
slots drawing from the same 524,288-token KV cache.
[Idle memory recycling](memory-recycling.md) describes the model timeout.

## ROCm 10.0.0 on gfx1151

The benchmark used the official llama.cpp ROCm 10 binary with AMD's matching
`gfx1151` runtime in a separate directory. In this LXC, loading the older
system ROCm 7.1.1 libraries caused a HIP crash during GPU stream creation.
Keep the ROCm 10 environment scoped to the ROCm test process.

Install the [AMD ROCm 10 gfx1151 tarball](https://rocm.docs.amd.com/en/docs-10.0.0/install/rocm.html)
and the [b13026 release archive](https://github.com/ggml-org/llama.cpp/releases/tag/b13026)
inside the LXC. Run from a directory where you want the extracted llama.cpp
release:

```bash
rocm_archive=therock-dist-linux-gfx1151-10.0.0.tar.gz
curl -fLSs --retry 3 -o "$rocm_archive" \
  "https://stable.repo.amd.com/rocm/core/tarball/$rocm_archive"
printf '%s  %s\n' \
  4feabd9f2da72352df37f6d714a54847d3fe913c0341fbe2a6542c1164024baf "$rocm_archive" |
  sha256sum -c &&
  sudo install -d /opt/rocm-10.0.0 &&
  sudo tar -xzf "$rocm_archive" -C /opt/rocm-10.0.0

llama_archive=llama-b13026-bin-ubuntu-rocm-10.0-x64.tar.gz
curl -fLSs --retry 3 -o "$llama_archive" \
  "https://github.com/ggml-org/llama.cpp/releases/download/b13026/$llama_archive"
printf '%s  %s\n' \
  7e3ea390fad6eabbc772700c13937a1b38b6b22f0b88fa72d1e71e729b3306ea "$llama_archive" |
  sha256sum -c && tar -xzf "$llama_archive"
```

Verify that `ldd` resolves the HIP and HSA libraries under `/opt/rocm-10.0.0`
and that `--list-devices` shows the Radeon 8060S. This example starts a test
router on loopback port 11435 using the checked-in Qwen4 preset. Set
`preset` to an absolute path if running outside the repository root.

```bash
preset="$PWD/examples/llama/models.ini.example"
(
  unset LLVM_PATH HSA_OVERRIDE_GFX_VERSION
  export ROCM_PATH=/opt/rocm-10.0.0 HIP_PATH=/opt/rocm-10.0.0
  export LD_LIBRARY_PATH="$ROCM_PATH/lib"
  export PATH="$ROCM_PATH/bin:$PATH"

  ldd ./llama-b13026/libggml-hip.so
  ./llama-b13026/llama-server --list-devices
  ./llama-b13026/llama-server --host 127.0.0.1 --port 11435 \
    --models-preset "$preset" --models-max 2 --no-warmup
)
```

For a source build, the manager also supports
`sudo env LLAMA_BACKEND=hip ROCM_PATH=/opt/rocm-10.0.0 ./scripts/llama/update-llama.sh --scan-ini`.
This requires a ROCm SDK with `bin/amdclang++` and targets `gfx1151`.
To return an existing router to Vulkan, run the Vulkan wrapper with
`--switch-to-scan-ini`.

## Qwen4 benchmark: Vulkan and ROCm

The current preset, quantization comparison and tuning results are in
[Qwen4 benchmarks](qwen4-benchmarks.md). This section keeps the earlier
backend comparison.

Measured on 2026-12-06 in the reference LXC using
`Qwen4-35B-A3B-UD-Q6_K_XL`, a 524,288-token shared KV cache, two request
slots, microbatch 1,024, Flash Attention and MTP with up to two draft tokens.
The Vulkan column uses the LunarG SDK build. The ROCm column uses the official
b13026 ROCm 10 release.

| Measurement | Vulkan (default) | ROCm 10.0.0 |
|---|---:|---:|
| Single-request generation | **63.6 tok/s** | 59.6 tok/s |
| Two concurrent requests, combined throughput | 85.3 tok/s | **91.3 tok/s** |
| Prompt processing at 8,140 tokens | 1,117 tok/s | **1,214 tok/s** |

Single-request generation is the median server-reported decode rate over six
requests, each generating 192 tokens. Prompt processing is the median of the
two long-prompt runs. Concurrent throughput is the median of two runs, each
dividing the combined output tokens from two 512-token prompts by wall time,
including prompt processing. Prompt caching was disabled. The long-prompt
measurement used 8,140 input tokens with the server configured for a maximum
context of 524,288.
