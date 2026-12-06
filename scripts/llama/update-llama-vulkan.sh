#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Select Vulkan explicitly, even when LLAMA_BACKEND is set by the caller.
export LLAMA_BACKEND="vulkan"

exec "${SCRIPT_DIR}/update-llama.sh" "$@"
