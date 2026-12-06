# GMKtec Evo-X2 Local AI Stack

Reference documentation and public-safe examples for a local AI workstation stack built around the GMKtec Evo-X2.

Before you start building this kind of setup, the first place I recommend visiting is:

- [kyuz0 on GitHub](https://github.com/kyuz0)

That is where you are likely to find fresher and more professionally maintained Strix Halo information than in this repository.

Also review the `Other Useful Repositories` section below before you begin real deployment work.

This repository documents a practical setup based on:

- `GMKtec Evo-X2`
- `AMD Ryzen AI Max+ 395`
- `Radeon 8060S / gfx1151`
- `128 GB RAM`
- `Proxmox VE -> privileged Ubuntu LXC -> Docker`
- hardware modified from the stock storage layout
- original single SSD replaced with `2 x 4 TB NVMe`
- mirrored ZFS used as the reference storage pattern

That storage choice is intentional, but it is not a universal requirement.

This reference setup uses two drives because mirrored ZFS was the desired operating model for this machine.

A builder can probably use a single SSD instead if they do not want a mirrored layout, but that is a different storage trade-off than the one documented here.

It focuses on the parts that are useful to other builders:

- architecture and deployment choices
- `llama.cpp` router-mode operation on AMD hardware
- ComfyUI image and video paths
- manual ComfyUI workflow examples
- MCP servers for practical image-generation workflows
- MCP search integration through a local search backend
- model storage layout
- sanitized configuration examples

## Why This Repo Exists

Many local AI writeups are either too abstract to reproduce or too tied to one private environment to publish safely.

This repository tries to sit in the useful middle:

- concrete enough to copy ideas from
- opinionated enough to be operationally interesting
- sanitized enough to be publishable

It is not trying to be:

- a one-command installer
- a complete dump of a live private environment
- a universal best-practice guide for every homelab

## At a Glance

- hardware reference: `GMKtec Evo-X2`, `Ryzen AI Max+ 395`, `Radeon 8060S`, `128 GB RAM`
- platform shape: `Proxmox -> privileged Ubuntu LXC -> Docker`
- LLM path: `llama.cpp` in router mode, with Vulkan as the default and ROCm 10.0.0 available for gfx1151
- image path: `ComfyUI` with `FLUX.2 klein 9B Q5 GGUF`
- fallback image path: `Juggernaut XL Lightning`
- video path: `LTX 2.3`
- storage shape: `ZFS`, mirrored NVMe, dedicated model and app-data trees

## Architecture

The working design is based on three layers:

1. `Proxmox VE` on bare metal
2. one privileged Ubuntu `LXC` as the main AI runtime
3. `Docker` inside that LXC for user-facing and support services

The practical bias of the stack is:

- keep the Proxmox host lean
- run `llama.cpp` close to the metal inside the LXC
- run web tools and support services in Docker
- keep models and persistent service data on mounted storage
- separate LLM, diffusion, cache, and app-data concerns clearly
- optionally keep agent-style tools such as `Clawbot` or `Hermes` in a separate VM or sibling runtime, calling the local `llama.cpp` backend over the LAN or host bridge

```mermaid
flowchart TD
    A["GMKtec Evo-X2 hardware<br/>CPU + iGPU + RAM + NVMe"]
    B["Proxmox VE host<br/>ZFS + device exposure"]
    C["Privileged Ubuntu LXC<br/>main AI runtime"]
    D["llama.cpp<br/>router mode"]
    E["Docker inside LXC"]
    F["ComfyUI<br/>image and video"]
    G["OpenWebUI and support tools"]
    H["Automation, search,<br/>vector DB, chat tools"]
    L["Optional separate VM or sibling runtime<br/>Clawbot / Hermes / agent tools"]
    I["/mnt/ai-models<br/>llm + sd + cache"]
    J["/mnt/containers<br/>persistent app data"]
    K["/opt/stacks<br/>compose definitions"]

    A --> B
    B --> C
    B --> I
    B --> J
    C --> D
    C --> E
    C --> I
    C --> J
    C --> K
    E --> F
    E --> G
    E --> H
    B --> L
    L --> D
```

One practical extension pattern is to keep a dedicated agent runtime such as `Clawbot` or `Hermes` outside the main AI LXC, for example in a separate VM on the same Proxmox host.

In that pattern, the agent runtime talks to the local `llama.cpp` backend over the network instead of owning the full model runtime itself.

Good candidate models for that kind of setup include:

- `gemma-4-26B-A4B-it-UD-Q5_K_XL` from the current reference model lineup
- a newer `Nemotron-Cascade-2-30B-A3B` GGUF build if you want to test a more modern large-context option

For the full diagram and rationale, see [docs/architecture.md](docs/architecture.md).

## From-Scratch Baseline

The documented reference machine is not treated as a stock Windows mini PC with AI tools added later.

The reference starting point is:

- `GMKtec Evo-X2`
- `AMD Ryzen AI Max+ 395`
- `Radeon 8060S / gfx1151`
- `128 GB RAM`
- original Windows SSD removed
- `2 x 4 TB NVMe` used for mirrored Proxmox ZFS storage

That baseline matters because it explains the rest of the design:

- dedicated AI host
- ZFS-backed persistence
- direct GPU device exposure into LXC
- no Windows GPU passthrough story

For the full setup direction, see [docs/from-scratch.md](docs/from-scratch.md).

## What Is Included

This repository currently includes:

- architecture notes
- hardware and platform notes
- storage and ZFS notes
- `llama.cpp` backend documentation
- public-safe `llama.cpp` management scripts
- public-safe MCP server scripts for ComfyUI
- a public-safe MCP search server example
- a public-safe SearXNG stack example that complements the MCP search server
- simplified workflow diagrams for the published ComfyUI workflow families
- model layout and model tree documentation
- sanitized example configuration files
- example stack environment files for selected services

## Start Here

Recommended reading order:

1. [docs/from-scratch.md](docs/from-scratch.md)
2. [docs/architecture.md](docs/architecture.md)
3. [docs/stack-overview.md](docs/stack-overview.md)
4. [docs/deployment-order.md](docs/deployment-order.md)
5. [docs/service-boundaries.md](docs/service-boundaries.md)
6. [docs/llama-backend.md](docs/llama-backend.md)
7. [docs/memory-recycling.md](docs/memory-recycling.md)
8. [docs/lxc-layout.md](docs/lxc-layout.md)
9. [docs/model-layout.md](docs/model-layout.md)
10. [docs/proxmox-zfs-helper.md](docs/proxmox-zfs-helper.md)

For shorter answers to common deployment and architecture questions, also see [docs/faq.md](docs/faq.md).

If you only care about the local LLM path, go straight to:

1. [docs/llama-backend.md](docs/llama-backend.md)
2. [examples/llama/README.md](examples/llama/README.md)
3. [scripts/llama/update-llama.sh](scripts/llama/update-llama.sh)

If you care about the practical image-generation integration layer, also see:

1. [docs/mcp-comfyui.md](docs/mcp-comfyui.md)
2. [examples/mcp/README.md](examples/mcp/README.md)
3. [scripts/mcp/comfyui_mcp_v2.py](scripts/mcp/comfyui_mcp_v2.py)
4. [examples/comfyui-workflows/README.md](examples/comfyui-workflows/README.md)
5. [docs/comfyui-workflow-diagrams.md](docs/comfyui-workflow-diagrams.md)

If you care about the practical search integration layer, also see:

1. [docs/mcp-search.md](docs/mcp-search.md)
2. [examples/mcp/searxng.env.example](examples/mcp/searxng.env.example)
3. [scripts/mcp/searxng_mcp.py](scripts/mcp/searxng_mcp.py)
4. [examples/stacks/search/README.md](examples/stacks/search/README.md)

If you want to wire these MCP servers into Codex, see:

1. [docs/mcp-codex.md](docs/mcp-codex.md)
2. [examples/mcp/README.md](examples/mcp/README.md)

## What You Must Decide Before Deployment

If you are adapting this repository to a real machine, decide these things first:

- whether your runtime boundary will be `Proxmox -> privileged LXC -> Docker` or something else
- where your persistent storage roots will live
- where your model tree will live
- whether services will talk over loopback, LAN IPs, or a reverse proxy
- which models you actually want to support
- whether your MCP scripts run on the same host as the services they call

In practice, an AI agent trying to deploy this for someone should collect these values before editing configs:

- host OS and hypervisor choice
- container or VM choice
- storage roots such as `/mnt/ai-models` and `/mnt/containers`
- real service URLs and ports
- Python path for MCP servers
- actual model filenames to be used in `models.ini` or MCP environment variables

Without those decisions, the examples are still useful, but they are not yet deployable.

## What You Will Need To Customize

Almost every real deployment will need local edits in these categories:

- IP addresses, hostnames, and base URLs
- storage paths and mount points
- model filenames
- Python interpreter paths
- Docker image tags and exposed ports
- router presets in `models.ini`
- MCP environment variables such as `COMFYUI_BASE_URL` and `SEARXNG_URL`
- exported ComfyUI workflow JSON files, if you copy them into your own UI workflow library

Treat the examples as structurally correct starting points, not as files that should be copied unchanged.

## `llama.cpp` Path

The local LLM serving path is documented in three layers:

- operational overview: [docs/llama-backend.md](docs/llama-backend.md)
- required directories and example config: [examples/llama/README.md](examples/llama/README.md)
- public-safe management script: [scripts/llama/update-llama.sh](scripts/llama/update-llama.sh)
- dedicated Vulkan wrapper: [scripts/llama/update-llama-vulkan.sh](scripts/llama/update-llama-vulkan.sh)

See the [Qwen4 benchmark](docs/llama-backend.md#qwen4-benchmark) for single-request, concurrent and prompt-processing throughput on Vulkan and ROCm 10.0.0.

Important assumption:

- this repository does not include model files
- you must download your own models into the expected directory
- you must adapt `models.ini` to match your own installed models and routing choices

## Network and IP Assumptions

All addresses, hostnames, and service URLs in this repository should be treated as examples.

If you reuse these examples, you must adapt them to your own environment:

- local IP addresses must match your own LAN layout
- loopback addresses such as `127.0.0.1` only make sense when the client and service run on the same machine
- if the service runs on another host, replace loopback addresses with the real host address, for example something in your own LAN such as `192.168.1.x`
- ports and base URLs must match the way you actually expose services in your setup

This matters especially for:

- Codex MCP configuration
- ComfyUI MCP integration
- SearXNG MCP integration
- stack `.env` files and compose examples

Do not assume that an address shown in this repository is meant to be used unchanged.

## Manual ComfyUI Workflows

This repository also includes exported manual workflow JSON files for ComfyUI:

- Flux image generation and editing examples
- basic LTX video examples
- a simple upscale example

See:

- [examples/comfyui-workflows/README.md](examples/comfyui-workflows/README.md)

If you want to use them in the ComfyUI UI, place them in the normal workflow directory:

- `/opt/ComfyUI/user/default/workflows`

If your setup mounts the ComfyUI user directory from the host, place them under the corresponding mounted path instead. In the media stack example from this repository, that means:

- `${COMFYUI_DATA_ROOT}/user/default/workflows`

Treat these workflow JSON files as untested examples.

They may need small fixes, different model names, missing custom-node replacements, or full replacement with better workflows imported from within ComfyUI itself.

## Minimal Validation Checklist

After adapting the examples, a deployment is only meaningfully “working” if at least these checks pass:

- the host sees the AMD GPU devices correctly
- the LXC can access `/dev/dri` and `/dev/kfd`
- the model directories exist and are mounted where the configs expect them
- `llama.cpp` starts and can see the models referenced in `models.ini`
- the selected backend actually loads tensors successfully, not just the router process itself
- ComfyUI starts and can see the required model assets
- MCP servers can reach their target services through the configured base URLs
- generated files land in the expected output paths

If one of those assumptions is false, the examples may still look correct while the deployment itself is broken.

## Current Model and Workflow Direction

The current stack is biased toward:

- `llama.cpp` in router mode for LLM serving
- `FLUX.2 klein 9B Q5 GGUF` as the preferred image path
- `Juggernaut XL Lightning` as a fallback image path
- `LTX 2.3` as the current video path

The models tree is intentionally documented as a public example because the structure itself is useful. It shows:

- flat GGUF storage for standard LLMs
- directory-shaped multimodal models with paired files
- diffusion assets split by role
- symlink-based deduplication patterns
- active versus archived asset organization

See:

- [docs/model-layout.md](docs/model-layout.md)
- [docs/model-tree-snapshot.md](docs/model-tree-snapshot.md)
- [examples/README.md](examples/README.md)

## Other Useful Repositories

If you are building a similar machine or debugging adjacent topics, these repositories are worth reading:

- [kyuz0/amd-strix-halo-toolboxes](https://github.com/kyuz0/amd-strix-halo-toolboxes)
  Useful for Strix Halo-specific Linux and platform work.
- [isc30/ryzen-gpu-passthrough-proxmox](https://github.com/isc30/ryzen-gpu-passthrough-proxmox?tab=readme-ov-file)
  Useful if you are explicitly exploring GPU passthrough on Proxmox, which is related but not the main architecture documented here.
- [Strix Halo Wiki: VM iGPU Passthrough](https://strixhalo.wiki/Guides/VM_iGPU_Passthrough)
  Useful background if you want to explore iGPU passthrough patterns instead of the LXC-first model used in this repository.
- [Level1Techs: Proxmox 9 + Strix Halo GPU passthrough to Ubuntu VM](https://forum.level1techs.com/t/how-to-setup-proxmox-9-with-gpu-passthrough-to-an-ubuntu-25-vm-to-use-ollama-steam-on-strix-halo-max-395/239880)
  Useful as a real-world passthrough discussion if you want a VM-first design for local AI or gaming workloads.
- [lhl/strix-halo-testing](https://github.com/lhl/strix-halo-testing/tree/main)
  Useful for broader Strix Halo testing notes and low-level platform experimentation.
- [treviloan/Comfy-gfx1151](https://github.com/treviloan/Comfy-gfx1151/tree/main)
  Potentially useful for `gfx1151`-specific ComfyUI context, although it may not apply directly to this exact stack shape.

## Repository Layout

```text
GMKtec-Evo-X2-public/
├── README.md
├── CHANGELOG.md
├── SECURITY.md
├── LICENSE.md
├── CONTRIBUTING.md
├── docs/
├── examples/
├── obsolete/
└── scripts/
```

Main areas:

- [docs](docs) for architecture, platform, storage, and operational notes
- [examples](examples) for sanitized example configs
- [obsolete](obsolete) for older reference files kept for comparison
- [scripts](scripts) for public-safe helper scripts worth publishing
- [CHANGELOG.md](CHANGELOG.md) for the publication-facing change summary

## Documentation and Safety

Additional repository guidance is documented in:

- [docs/README.md](docs/README.md)
- [SECURITY.md](SECURITY.md)
- [LICENSE.md](LICENSE.md)

## License and Risk

This repository is provided as free software and free documentation:

- use at your own risk
- no warranty
- documentation and examples may contain mistakes
- some guidance may become outdated over time

See [LICENSE.md](LICENSE.md).
