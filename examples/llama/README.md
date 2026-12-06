# llama.cpp model setup

The example uses `Qwen4-35B-A3B-UD-Q6_K_XL` in INI preset mode.
Download both GGUF shards from the
[Unsloth model directory](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/tree/main/UD-Q6_K_XL)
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
)
```

Keep the filenames ending in `-00001-of-00002.gguf` and
`-00002-of-00002.gguf`. Point the preset at the first shard. llama.cpp
finds the second shard by filename.

- [models.ini.example](models.ini.example) uses the tested 524,288-token
  context, two request slots and built-in MTP. It configures idle recycling
  after 1,200 seconds.
- [router.env.example](router.env.example) shows the default Vulkan binary,
  cache paths and a limit of two loaded models.

On a new deployment, the [update script](../../scripts/llama/update-llama.sh)
generates both files under `/etc/llama`. On an existing deployment, back up
`/etc/llama/models.ini` and merge the Qwen4 preset, or replace it with
`models.ini.example` if you want Qwen4 to be the only configured model. If the
current `router.env` sets `LLAMA_ARG_MMAP=0`, remove that global override to use
the preset's mmap loading mode. Adjust the model path if you downloaded to a
different directory.

See [the backend guide](../../docs/llama-backend.md) for the Vulkan build,
isolated ROCm 10 setup and throughput measurements.
