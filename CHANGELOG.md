# Changelog

## 2026-12-08

- Pin the llama.cpp manager to b13056.
- Update the Qwen4 preset to four slots, MTP depth 3 and `ngram-mod` speculation; add an optional `UD-Q4_K_XL` preset.
- Limit the router to one loaded model.
- Add [Qwen4 benchmarks](docs/qwen4-benchmarks.md) covering settings, quantizations (Unsloth Q6/Q5/Q4, AtomicChat MTP-v2) and engine comparisons, plus the chat benchmark script.

## 2026-12-06

- Pin the llama.cpp manager to b13026 with Vulkan and INI preset mode by default.
- Replace legacy model examples with the tested Qwen4-35B-A3B UD-Q6_K_XL preset.
- Document the isolated ROCm 10.0.0 runtime for gfx1151 and publish Qwen4 results for both backends.
- Add the Qwen4 `mmproj-F16.gguf` vision projector to the preset and install `ffmpeg` for image and video input; add an FAQ entry on missing `ffmpeg` for video.

## 2026-04-08

### llama.cpp refresh

- refreshed the public `llama.cpp` management workflow
- updated the default public-safe backend to `Vulkan`
- kept `HIP/ROCm` available as an explicit fallback path via `LLAMA_BACKEND=hip`
- added `scripts/llama/update-llama-vulkan.sh` as a small wrapper for the current known-good path
- preserved the older HIP/ROCm-first public script under `obsolete/scripts/llama/update-llama-legacy-hip-rocm.sh`

### documentation refresh

- updated `README.md`, `docs/README.md`, and `docs/llama-backend.md`
- documented the currently isolated `ROCm/HSA` tensor-loading crash pattern seen in the refreshed reference environment
- clarified that the current Vulkan default is a practical snapshot, not a universal AMD recommendation
- updated the public `router.env.example` to reflect the current working path

### practical performance snapshot

- added an informal Vulkan throughput snapshot for several currently used models
- documented that the more important user-facing problem for larger "thinking" models is often time to first output token, not just steady-state `tok/s`
- noted that `gemma` A4B and `Nemotron` A3B style models have felt especially good in practice in the refreshed setup

### publication hygiene

- moved older public-safe files into `obsolete/` instead of deleting them
- rechecked the repository for accidental private infrastructure leftovers
- kept placeholder paths and example domains only where they are clearly documented as placeholders
