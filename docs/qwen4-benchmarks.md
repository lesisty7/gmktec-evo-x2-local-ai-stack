# Qwen4-35B-A3B benchmarks

Measured from 2026-12-06 to 2026-12-08 on the reference machine: GMKtec Evo-X2,
Ryzen AI Max+ 395, Radeon 8060S (`gfx1151`), 128 GB unified memory, Proxmox VE
with the privileged Ubuntu LXC described in this repository. llama.cpp ran in
router mode. The results compare GGUF quantizations and llama.cpp settings
for an agent workload with long contexts and several concurrent users.

## Summary

- **Production choice:** Unsloth `UD-Q6_K_XL` on llama.cpp
  [b13056](https://github.com/ggml-org/llama.cpp/releases/tag/b13056) with Vulkan,
  a 524,288-token shared context, four slots, MTP draft depth 3 and `ngram-mod`
  speculation. The preset is in
  [models.ini.example](../examples/llama/models.ini.example).
- **Expected speed with that preset:** 55–65 tok/s for one chat, about 170 tok/s
  when the answer repeats its input (code edits and rewrites), about 630 tok/s
  prompt processing for an 8k-token chat request, and about 64 tok/s combined
  for four concurrent requests.
- **`UD-Q4_K_XL`** was faster on every measurement: 11% for chat, 32% for
  prompt processing and 17% for four concurrent requests. It fits bulk work
  that tolerates lower precision.
- **`UD-Q5_K_XL`** gained only a few percent over Q6 and was not kept.
- **AtomicChat `AD-Q6/Q5-Quality` MTP-v2** builds were 25–46% slower on Vulkan.
  They carry heavier tensors (see below). Their MTP acceptance matched Unsloth.
- The tests measured speed only. Answer quality was not benchmarked.

## Test harnesses

Two scripts talked to the live router on the LXC. Each request used
temperature 0, seed 42 and disabled prompt caching. Reported values are
medians of two rounds.

**Synthetic `/completion` benchmark.** Each request generated 256 tokens with
`ignore_eos` from prompts of about 0.5k and 9.2k tokens. The four-request run
measured combined output tokens divided by wall time. The prompts repeat filler
text, which inflates n-gram speculation, so the table below uses this harness
only for MTP and batch settings.

**Chat benchmark.** [bench-qwen4-chat.py](../scripts/llama/bench-qwen4-chat.py)
calls `/v1/chat/completions` with thinking disabled:

| Task | Input | Output |
|---|---:|---:|
| Chat: technical answers in Polish and English | ~50 tokens | 400 tokens |
| Code edit: rename an identifier and return the full C++ file | 3,410 tokens | 1,200 tokens |
| Summary: llama.cpp build documentation in Polish | 8,069 tokens | 600 tokens |
| Four concurrent chats | ~50 tokens each | 400 tokens each |

## llama.cpp settings

Synthetic benchmark, `UD-Q6_K_XL`, four slots, Vulkan. Values are tok/s.

| Variant | Generation, 0.5k prompt | Generation, 9k prompt | 4 concurrent, combined | Notes |
|---|---:|---:|---:|---|
| b13026, MTP depth 2 | 61.3 | 66.9 | 61.8 | Previous production |
| b13056, MTP depth 2 | 62.2 | 71.5 | 65.2 | Dec 7 Qwen MTP weights |
| **b13056, MTP depth 3** | **65.0** | **75.3** | **66.3** | Kept |
| b13056, MTP depth 4 | 62.7 | 79.4 | 65.6 | Lower draft acceptance |
| Separate Q8_0 MTP draft model, depth 3 | 64.4 | 75.2 | 63.5 | Same drafts as built-in head, +2 GB |
| MTP depth 3, `spec-draft-p-min 0.5` | 54.2 | 75.5 | 60.6 | |
| MTP depth 3, batch 4096 | 65.0 | 75.3 | 64.1 | |
| MTP depth 3, ubatch 2048 | 64.5 | 75.9 | 59.0 | |
| No MTP | 44.5 | 43.7 | **76.4** | Best only under heavy concurrency |

Prompt processing stayed between 1,085 and 1,190 tok/s at 9.2k tokens for all
variants.

Chat benchmark, `UD-Q6_K_XL`, MTP depth 3. Values are tok/s.

| Variant | Chat | Code edit | Summary | Prompt, 8k | 4 concurrent, combined |
|---|---:|---:|---:|---:|---:|
| MTP | 52.5 | 76.3 | 57.0 | 628 | 67.5 |
| **MTP + `ngram-mod`** | 54.3 | **167.6** | 61.6 | 629 | 64.9 |
| MTP + KV cache `q8_0` | 55.6 | 76.4 | 57.4 | 620 | 63.2 |
| MTP + `ngram-mod` + KV `q8_0` | 57.0 | 165.9 | 57.1 | 627 | 66.5 |

`spec-type = draft-mtp,ngram-mod` more than doubled code-edit speed and cost
nothing elsewhere. A `q8_0` KV cache gave no consistent gain and stayed off.

## Quantizations

Chat benchmark, same preset for every file. Sizes include both shards.
Values are tok/s.

| GGUF | Size | Chat | Code edit | Summary | Prompt, 8k | 4 concurrent, combined | MTP acceptance, chat |
|---|---:|---:|---:|---:|---:|---:|---:|
| **Unsloth `UD-Q6_K_XL`** | 52.2 GB | 55.3 | 170.7 | 62.1 | 628 | 63.6 | 0.52 |
| Unsloth `UD-Q5_K_XL` | 43.2 GB | 58.2 | 161.9 | 59.7 | 662 | 45.5¹ | 0.60 |
| Unsloth `UD-Q4_K_XL` | 36.2 GB | **61.2** | **176.4** | **66.1** | **832** | **74.5** | 0.57 |
| AtomicChat `AD-Q6-Quality` MTP-v2 | 51.3 GB | 41.2 | 92.9 | 45.7 | 506 | 45.1 | 0.56 |
| AtomicChat `AD-Q5-Quality` MTP-v2 | 42.8 GB | 42.5 | 90.9 | 47.7 | 546 | 43.6 | 0.53 |

¹ Live traffic hit the router during this run, and with one loaded model it
swapped models. Treat that value as invalid.

The AtomicChat Q6 shard with the model weights is 36 GB, compared with
30.5 GB for Unsloth. Half of its expert tensors are `Q8_0` and its attention
tensors are `BF16`; Unsloth uses `Q6_K` experts and `Q8_0` attention.
Decoding is memory-bandwidth bound and `BF16` is slow on this Vulkan backend,
so the larger file loses speed, and both AtomicChat builds were equally slow.
AtomicChat publishes lower KL divergence against BF16 for these builds. This
benchmark does not test that claim.

## Engines and backends

- **Vulkan against ROCm 10.0.0** (b13026, two slots, MTP depth 2): Vulkan
  generated 63.6 tok/s against 59.6 for one request. ROCm had higher throughput
  for two concurrent requests (91.3 against 85.3 tok/s) and faster prompt
  processing (1,214 against 1,117 tok/s at 8k). Details are in the
  [backend guide](llama-backend.md#qwen4-benchmark-vulkan-and-rocm). Vulkan
  stayed the default because it is the stable path for the router.
- **llama.cpp against [Strata](https://github.com/Niko1221/Strata) v0.2.28**
  (HIP, same GGUF and MTP): Strata generated faster in a single chat (50.5
  against 38.5 tok/s in the first run). llama.cpp processed fresh prompts faster
  (8k-token first token in 8.0 s against 11.6 s) and served concurrent users
  better (three concurrent 8k requests: 20.7 s against 40.8 s to first token).
  llama.cpp stayed in production.

## Memory and context

`UD-Q6_K_XL` with a 524,288-token context and four slots used 50.9 GiB VRAM
and 2.2 GiB GTT after loading. A 1,048,576-token context with YaRN factor 4
loaded at 61.2 GiB VRAM, but the Vulkan backend logged pinned-memory warnings.
The longest prompt tested was about 23k tokens. Retrieval quality near the
context limit was not tested.

`LLAMA_MODELS_MAX=1` keeps a second large model from loading next to Qwen4.
Two Qwen4-sized models loaded together can exhaust the 128 GB of shared memory.
Switching presets then costs a reload of 20–30 s.

## Conclusion

Use `UD-Q6_K_XL` with MTP depth 3 and `ngram-mod` as the default, and add
`UD-Q4_K_XL` as a second preset for long-input or high-volume jobs where
speed matters more than the last bit of precision. Larger "quality" quants
with `Q8_0` or `BF16` tensors cost more speed on Vulkan than they promise in
accuracy for this workload. Disabling MTP only pays off when four or more
requests run all the time.
