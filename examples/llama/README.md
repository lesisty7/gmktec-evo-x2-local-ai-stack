# llama.cpp model setup

The example uses `Qwen4-35B-A3B-UD-Q6_K_XL` in INI preset mode.
Download both GGUF shards from the
[Unsloth model directory](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/tree/main/UD-Q6_K_XL)
and the vision projector `mmproj-F16.gguf` from the
[repository root](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/tree/main)
into the same directory inside the Ubuntu LXC:

```bash
(
  set -e
  model=Qwen4-35B-A3B-UD-Q6_K_XL
  model_dir="/mnt/ai-models/llm/$model"
  mkdir -p "$model_dir"
  for shard in 00001 00002; do
    file="$model-$shard-of-00002.gguf"
    wget -c -O "$model_dir/$file" \
      "https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/main/UD-Q6_K_XL/$file"
  done
  wget -c -O "$model_dir/mmproj-F16.gguf" \
    "https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/main/mmproj-F16.gguf"
)
```

Keep the filenames ending in `-00001-of-00002.gguf` and
`-00002-of-00002.gguf`. Point the preset at the first shard. llama.cpp
finds the second shard by filename.

Qwen4 accepts text, image and video input. The GGUF shards hold only the
language model; image and video input need the `mmproj` line in the preset,
pointing at `mmproj-F16.gguf` (about 0.9 GB, F16 suits Vulkan; `BF16` and
`F32` variants also exist). Without it the router reports the model as
text-only. Video input also needs `ffmpeg` and `ffprobe` in the router's
`PATH` (`apt-get install ffmpeg`); `--video-ffmpeg-dir` points llama-server
elsewhere. After loading, `/v1/models` lists
`"input_modalities": ["text", "image", "video"]` for the model.

- [models.ini.example](models.ini.example) uses the tested 524,288-token
  context, four request slots, built-in MTP with three draft tokens and
  `ngram-mod` speculation. It configures idle recycling after 1,200 seconds.
  The optional `UD-Q4_K_XL` preset is faster for long-input or high-volume
  jobs. Download its shards from the
  [UD-Q4_K_XL directory](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/tree/main/UD-Q4_K_XL)
  the same way, or remove the preset. It reuses the Q6 vision projector.
- [router.env.example](router.env.example) shows the default Vulkan binary,
  cache paths and a limit of one loaded model.

On a new deployment, the [update script](../../scripts/llama/update-llama.sh)
generates both files under `/etc/llama`. On an existing deployment, back up
`/etc/llama/models.ini` and merge the Qwen4 preset, or replace it with
`models.ini.example` if you want Qwen4 to be the only configured model. If the
current `router.env` sets `LLAMA_ARG_MMAP=0`, remove that global override to use
the preset's mmap loading mode. Adjust the model path if you downloaded to a
different directory.

See [the backend guide](../../docs/llama-backend.md) for the Vulkan build,
isolated ROCm 10 setup and the earlier backend comparison. See
[Qwen4 benchmarks](../../docs/qwen4-benchmarks.md) for quantization and
settings results.
