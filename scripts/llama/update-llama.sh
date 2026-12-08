#!/usr/bin/env bash
set -euo pipefail

# GMKtec Evo-X2 llama.cpp build and router manager.
# Vulkan is the default. HIP source builds require a separate ROCm 10 SDK.

# --- 1. Default Configuration and Constants ---

# Use explicit presets so split model and MTP settings are applied.
DEFAULT_MODE="scan-ini"

# System directories
LLAMA_CONFIG_DIR="/etc/llama"
LLAMA_DIR="/opt/llama.cpp"
REPO_URL="https://github.com/ggml-org/llama.cpp.git"

# Configuration file paths
ENV_FILE="${LLAMA_CONFIG_DIR}/router.env"
INI_FILE="${LLAMA_CONFIG_DIR}/models.ini"
UNIT_NAME="llama-router.service"

# Model and cache paths
MODELS_DIR="/mnt/ai-models/llm"
LLAMA_CACHE_DIR="/mnt/ai-models/cache/llama.cpp"
HF_CACHE_DIR="/mnt/ai-models/cache/hf"

# Build settings for Radeon 8060S (gfx1151).
ROCM_PATH="${ROCM_PATH:-/opt/rocm-10.0.0}"
HIP_PATH="${HIP_PATH:-${ROCM_PATH}}"

CMAKE_BUILD_TYPE="Release"
LLAMA_BACKEND="${LLAMA_BACKEND:-vulkan}"
LLAMA_VULKAN_SDK="${LLAMA_VULKAN_SDK:-/opt/llama-vulkan-sdk/1.4.363.1/x86_64}"
BUILD_DIR=""
BUILD_LABEL=""

# Pin the default to a reproducible upstream release.
DEFAULT_LLAMA_VERSION="b13056"

# Internal flags
SKIP_BUILD=0
BUILD_ONLY=0
INSTALL_DEPS=1
TARGET_VERSION="${DEFAULT_LLAMA_VERSION}"
RUN_MODE="${DEFAULT_MODE}"
CHECK_ONLY=0

# Status variables for final report
STATUS_DEPS="Skipped"
STATUS_REPO_UPDATE="Skipped"
STATUS_BUILD="Skipped"
STATUS_INI="Existing (Preserved)"
STATUS_ENV="Existing (Preserved)"
STATUS_UNIT="Updated"
CURRENT_MODE=""

# -----------------------------------------------------------------------------
# Helper functions
# -----------------------------------------------------------------------------

log() { printf '\033[1;34m[%s]\033[0m %s\n' "$(date -Is)" "$*" >&2; }
success() { printf '\033[1;32m[%s] SUCCESS: %s\033[0m\n' "$(date -Is)" "$*" >&2; }
warn() { printf '\033[1;33m[%s] WARN: %s\033[0m\n' "$(date -Is)" "$*" >&2; }
die() { printf '\033[1;31m[%s] ERROR: %s\033[0m\n' "$(date -Is)" "$*" >&2; exit 1; }

require_root() {
  [[ "${EUID}" -eq 0 ]] || die "This script must be run as root."
}

need_cmd() {
    command -v "$1" >/dev/null 2>&1 || die "Missing critical command: $1"
}

set_backend_defaults() {
  case "${LLAMA_BACKEND}" in
    hip)
      BUILD_DIR="build-hip"
      BUILD_LABEL="HIP/ROCm"
      ;;
    vulkan)
      BUILD_DIR="build-vulkan"
      BUILD_LABEL="Vulkan"
      ;;
    *)
      die "Unsupported LLAMA_BACKEND='${LLAMA_BACKEND}'. Use 'hip' or 'vulkan'."
      ;;
  esac
}

show_help() {
  cat << EOF
Usage: $(basename "$0") [OPTIONS] [VERSION]

Manages llama.cpp installation, compilation, dependencies, and systemd service.

Arguments:
  VERSION                    Tag, branch, or commit hash (default: ${DEFAULT_LLAMA_VERSION}).
                             (Ignored if using --switch-to-* flags).

Update & Build Options:
  --scan-folder              Perform FULL BUILD and set mode to directory scanning.
  --scan-ini                 Perform FULL BUILD and set mode to INI preset.
                             This is the default mode.
  --no-deps                  Skip system dependency installation (apt-get).
  --build-only               Compile without changing configuration or systemd.

Fast Switch Options (No Recompile):
  --switch-to-scan-folder    Quickly reconfigure service to Folder Mode WITHOUT compiling.
                             Fails if the binary does not exist.
  --switch-to-scan-ini       Quickly reconfigure service to INI Mode WITHOUT compiling.
                             Fails if the binary does not exist.

General Options:
  --check-only              Print status only (no changes).
  -h, --help                 Show this help message.

Backend selection:
  Default backend is '${LLAMA_BACKEND}'.
  To force ROCm/HIP for a run:
    ROCM_PATH=/opt/rocm-10.0.0 LLAMA_BACKEND=hip $(basename "$0") --scan-ini
  Dedicated Vulkan wrapper:
    ./update-llama-vulkan.sh --scan-ini
  Build tuning: LLAMA_VULKAN_SDK, LLAMA_BUILD_JOBS

Configuration file behavior:
  The script CHECKS for the existence of /etc/llama/models.ini and router.env.
  Existing models.ini and non-managed router.env settings are preserved.
  If files are missing, they will be created from default templates.
  --check-only never modifies files or systemd state.

Examples:
  $(basename "$0")                          # Full update to ${DEFAULT_LLAMA_VERSION} + build + INI mode
  $(basename "$0") --scan-ini               # Full update to ${DEFAULT_LLAMA_VERSION} + build + INI mode
  LLAMA_BACKEND=hip $(basename "$0") --scan-ini
                                            # Full update using HIP/ROCm
  $(basename "$0") b4450                    # Full downgrade to b4450 + build
  $(basename "$0") --switch-to-scan-ini     # FAST switch to INI mode (no build)
  $(basename "$0") --check-only             # Print status and exit
EOF
}

ensure_dirs() {
  log "Verifying directory structure..."
  mkdir -p "${LLAMA_CONFIG_DIR}"
  mkdir -p "${LLAMA_CACHE_DIR}"
  mkdir -p "${HF_CACHE_DIR}"

  if [[ ! -d "${MODELS_DIR}" ]]; then
     die "Models directory ${MODELS_DIR} does not exist. Check ZFS/Bind mounts."
  fi
}

# -----------------------------------------------------------------------------
# Dependency Management (Restored from old version)
# -----------------------------------------------------------------------------

install_dependencies() {
  if [[ "${INSTALL_DEPS}" -eq 0 ]]; then
    log "Skipping dependency installation (--no-deps)."
    STATUS_DEPS="Skipped (User Request)"
    return 0
  fi

  log "Checking and installing build dependencies..."

  # Ensure apt-get exists (Debian/Ubuntu based)
  if ! command -v apt-get &> /dev/null; then
    warn "apt-get not found. Skipping dependency installation (non-Debian system?)."
    STATUS_DEPS="Skipped (Not Debian)"
    return 0
  fi

  export DEBIAN_FRONTEND=noninteractive

  # Updating package lists
  apt-get update -y

# Installing required packages:
  # - build tools (git, cmake, gcc, pkg-config)
  # - libraries (curl, ssl)
  # - python (for scripts)
  # - ffmpeg (video input for multimodal models)
  local backend_packages=()
  if [[ "${LLAMA_BACKEND}" == vulkan ]]; then
    backend_packages=(libvulkan1 libvulkan-dev mesa-vulkan-drivers vulkan-tools glslc spirv-headers)
  fi
  apt-get install -y \
    git ca-certificates curl \
    cmake build-essential pkg-config \
    libcurl4-openssl-dev libssl-dev \
    python3 python3-venv python3-pip \
    ffmpeg \
    "${backend_packages[@]}"

  STATUS_DEPS="Installed/Verified"
  success "Dependencies verified."
}

# -----------------------------------------------------------------------------
# Argument Parsing
# -----------------------------------------------------------------------------

# Simple argument parser
while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      show_help
      exit 0
      ;;
    --build-only)
      BUILD_ONLY=1
      shift
      ;;
    --no-deps)
      INSTALL_DEPS=0
      shift
      ;;
    --check-only)
      CHECK_ONLY=1
      INSTALL_DEPS=0
      SKIP_BUILD=1
      shift
      ;;
    --scan-folder)
      RUN_MODE="scan-folder"
      SKIP_BUILD=0
      shift
      ;;
    --scan-ini)
      RUN_MODE="scan-ini"
      SKIP_BUILD=0
      shift
      ;;
    --switch-to-scan-folder)
      RUN_MODE="scan-folder"
      SKIP_BUILD=1
      INSTALL_DEPS=0 # Usually no need to install deps if just switching config
      shift
      ;;
    --switch-to-scan-ini)
      RUN_MODE="scan-ini"
      SKIP_BUILD=1
      INSTALL_DEPS=0
      shift
      ;;
    -*)
      die "Unknown option: $1. Use --help."
      ;;
    *)
      TARGET_VERSION="$1"
      shift
      ;;
  esac
done

set_backend_defaults
CURRENT_MODE="${RUN_MODE}"

# -----------------------------------------------------------------------------
# Service and Build Logic
# -----------------------------------------------------------------------------

stop_service() {
  log "Checking status of service ${UNIT_NAME}..."
  if systemctl is-active --quiet "${UNIT_NAME}"; then
    log "Stopping service ${UNIT_NAME} before update..."
    systemctl stop "${UNIT_NAME}" || die "Failed to stop service."
  else
    log "Service ${UNIT_NAME} is not running, continuing."
  fi
}

check_existing_binary() {
  local BIN_PATH="${LLAMA_DIR}/${BUILD_DIR}/bin/llama-server"
  if [[ ! -x "${BIN_PATH}" ]]; then
    die "Binary not found at ${BIN_PATH}. You cannot switch modes without a build. Run without --switch-to-* first."
  fi
  log "Binary found. Skipping compilation."
  STATUS_REPO_UPDATE="Skipped (Mode Switch)"
  STATUS_BUILD="Skipped (Mode Switch)"
}

prepare_repo() {
  STATUS_REPO_UPDATE="Updated to ${TARGET_VERSION}"
  if [[ ! -d "${LLAMA_DIR}/.git" ]]; then
    log "Cloning repository to ${LLAMA_DIR}..."
    mkdir -p "$(dirname "${LLAMA_DIR}")"
    if [[ "${TARGET_VERSION}" =~ ^b[0-9]+$ ]]; then
      git clone --depth 1 --branch "${TARGET_VERSION}" "${REPO_URL}" "${LLAMA_DIR}"
    else
      git clone "${REPO_URL}" "${LLAMA_DIR}"
    fi
  fi

  cd "${LLAMA_DIR}"

  log "Fetching updates from remote..."
  if [[ "${TARGET_VERSION}" =~ ^b[0-9]+$ ]]; then
    if ! git show-ref --verify --quiet "refs/tags/${TARGET_VERSION}"; then
      git fetch --no-tags --depth=1 origin "refs/tags/${TARGET_VERSION}:refs/tags/${TARGET_VERSION}"
    fi
  else
    if [[ "$(git rev-parse --is-shallow-repository)" == true ]]; then
      git fetch --unshallow --tags origin '+refs/heads/*:refs/remotes/origin/*'
    else
      git fetch --all --tags --force
    fi
  fi

  if [[ -n "$(git status --porcelain)" ]]; then
    warn "Repository has local changes. Executing git stash..."
    git stash
  fi

  log "Switching to version: ${TARGET_VERSION}..."
  if git show-ref --verify --quiet "refs/tags/${TARGET_VERSION}"; then
    git checkout --detach "refs/tags/${TARGET_VERSION}"
  else
    git checkout "${TARGET_VERSION}"
  fi

  if git show-ref --verify --quiet "refs/heads/${TARGET_VERSION}"; then
    git pull --ff-only origin "${TARGET_VERSION}" || die "Git pull failed"
  fi

  git submodule update --init --recursive
  success "Repository ready: $(git rev-parse --short HEAD)"
}

validate_build_tools() {
  case "${LLAMA_BACKEND}" in
    hip)
      [[ -x "${ROCM_PATH}/bin/amdclang++" ]] || die "Set ROCM_PATH to a ROCm 10 SDK with bin/amdclang++."
      ;;
    vulkan)
      if [[ -d "${LLAMA_VULKAN_SDK}" ]]; then
        [[ -x "${LLAMA_VULKAN_SDK}/bin/glslc" && -d "${LLAMA_VULKAN_SDK}/include" ]] ||
          die "Incomplete Vulkan SDK at ${LLAMA_VULKAN_SDK}."
      fi
      ;;
  esac
}

clean_and_build() {
  STATUS_BUILD="Rebuilt (${BUILD_LABEL})"
  cd "${LLAMA_DIR}"

  log "Cleaning build directory (${BUILD_DIR})..."
  rm -rf "${BUILD_DIR}"

  local release_cmake_args=()
  if [[ "${TARGET_VERSION}" =~ ^b([0-9]+)$ ]]; then
    release_cmake_args=("-DLLAMA_BUILD_NUMBER=${BASH_REMATCH[1]}")
  fi

  log "Configuring CMake (${BUILD_LABEL})..."

  case "${LLAMA_BACKEND}" in
    hip)
      unset LLVM_PATH HSA_OVERRIDE_GFX_VERSION
      export ROCM_PATH HIP_PATH
      export PATH="${ROCM_PATH}/bin:${PATH}"
      export LD_LIBRARY_PATH="${ROCM_PATH}/lib"
      cmake -B "${BUILD_DIR}" \
        -DGGML_HIP=ON \
        -DCMAKE_HIP_COMPILER="${ROCM_PATH}/bin/amdclang++" \
        -DAMDGPU_TARGETS="gfx1151" \
        -DCMAKE_BUILD_TYPE="${CMAKE_BUILD_TYPE}" \
        -DCMAKE_PREFIX_PATH="${ROCM_PATH}" \
        "${release_cmake_args[@]}"
      ;;
    vulkan)
      local vulkan_cmake_args=()
      if [[ -d "${LLAMA_VULKAN_SDK}" ]]; then
        log "Using Vulkan build tools from ${LLAMA_VULKAN_SDK}"
        vulkan_cmake_args=(
          "-DVulkan_GLSLC_EXECUTABLE=${LLAMA_VULKAN_SDK}/bin/glslc"
          "-DVulkan_INCLUDE_DIR=${LLAMA_VULKAN_SDK}/include"
          "-DGGML_VULKAN_SPIRV_INCLUDE_DIR=${LLAMA_VULKAN_SDK}/include"
        )
      fi
      cmake -B "${BUILD_DIR}" \
        -DGGML_VULKAN=ON \
        -DCMAKE_BUILD_TYPE="${CMAKE_BUILD_TYPE}" \
        "${release_cmake_args[@]}" "${vulkan_cmake_args[@]}"
      ;;
  esac

  local jobs="${LLAMA_BUILD_JOBS:-$(nproc)}"
  log "Compiling (Jobs: ${jobs})..."
  cmake --build "${BUILD_DIR}" --config Release --target llama-server llama-cli llama-bench -j"${jobs}"

  if [[ ! -x "${LLAMA_DIR}/${BUILD_DIR}/bin/llama-server" ]]; then
    die "Compilation finished, but llama-server binary not found."
  fi
  success "Build finished successfully."
}

# -----------------------------------------------------------------------------
# Configuration Management (Protecting existing files)
# -----------------------------------------------------------------------------

ensure_ini_file() {
  # INI file is required ONLY in --scan-ini mode, but we check/create it
  # only if user requests it or if it doesn't exist but is needed.

  if [[ -f "${INI_FILE}" ]]; then
    log "INI file exists: ${INI_FILE}. NOT modifying it."
    STATUS_INI="Existing (Preserved)"
    return 0
  fi

  # Following the "do not touch" rule, we create it only if missing.
  log "Missing INI file. Creating new template: ${INI_FILE}..."
  STATUS_INI="Created New"

  cat >"${INI_FILE}" <<INIEOF
version = 1

[*]
n-gpu-layers = all
warmup = 0

[Qwen4-35B-A3B-UD-Q6_K_XL]
model = ${MODELS_DIR}/Qwen4-35B-A3B-UD-Q6_K_XL/Qwen4-35B-A3B-UD-Q6_K_XL-00001-of-00002.gguf
mmproj = ${MODELS_DIR}/Qwen4-35B-A3B-UD-Q6_K_XL/mmproj-F16.gguf
ctx-size = 524288
parallel = 4
kv-unified = 1
ubatch-size = 1024
sleep-idle-seconds = 1200
flash-attn = on
load-mode = mmap
lazy-mode = on
override-tensor = per_layer_token_embd=CPU
spec-type = draft-mtp,ngram-mod
spec-draft-n-max = 3
INIEOF
  chmod 0644 "${INI_FILE}"
}

ensure_env_file() {
  local BIN_PATH="${LLAMA_DIR}/${BUILD_DIR}/bin/llama-server"

  if [[ -f "${ENV_FILE}" ]]; then
    log "ENV file exists: ${ENV_FILE}. NOT modifying it."
    STATUS_ENV="Existing (Preserved)"
    return 0
  fi

  log "Missing ENV file. Creating new: ${ENV_FILE}..."
  STATUS_ENV="Created New"

  cat >"${ENV_FILE}" <<ENVEOF
# Generated by update-llama.sh on $(date -Is)

# Caches
LLAMA_CACHE=${LLAMA_CACHE_DIR}
HF_HOME=${HF_CACHE_DIR}
HUGGINGFACE_HUB_CACHE=${HF_CACHE_DIR}/hub
TRANSFORMERS_CACHE=${HF_CACHE_DIR}/transformers

# Router Configuration
LLAMA_HOST=0.0.0.0
LLAMA_PORT=11434
LLAMA_MODELS_DIR=${MODELS_DIR}
LLAMA_MODELS_MAX=1
LLAMA_CTX=32768
LLAMA_NGL=999

# Binary
LLAMA_SERVER_BIN=${BIN_PATH}
ENVEOF
  chmod 0644 "${ENV_FILE}"
}

sync_env_file() {
  local BIN_PATH="${LLAMA_DIR}/${BUILD_DIR}/bin/llama-server"
  local tmp_env
  tmp_env="$(mktemp)"

  awk -v backend="${LLAMA_BACKEND}" \
      -v target="${TARGET_VERSION}" \
      -v rocm="${ROCM_PATH}" -v hip="${HIP_PATH}" \
      -v bin_path="${BIN_PATH}" '
    BEGIN {
      active_backend = 0
      active_version = 0
      bin = 0
    }
    /^# Active backend:/ {
      print "# Active backend: " backend
      active_backend = 1
      next
    }
    /^# Active llama.cpp version:/ {
      print "# Active llama.cpp version: " target
      active_version = 1
      next
    }
    /^(ROCM_PATH|HIP_PATH|LD_LIBRARY_PATH|HSA_OVERRIDE_GFX_VERSION)=/ && backend == "hip" { next }
    /^LLAMA_SERVER_BIN=/ {
      print "LLAMA_SERVER_BIN=" bin_path
      bin = 1
      next
    }
    { print }
    END {
      if (!active_backend) {
        print "# Active backend: " backend
      }
      if (!active_version) {
        print "# Active llama.cpp version: " target
      }
      if (backend == "hip") {
        print "ROCM_PATH=" rocm
        print "HIP_PATH=" hip
        print "LD_LIBRARY_PATH=" rocm "/lib"
      }
      if (!bin) {
        print "LLAMA_SERVER_BIN=" bin_path
      }
    }
  ' "${ENV_FILE}" > "${tmp_env}"

  cp -p -- "${ENV_FILE}" "${ENV_FILE}.bak.$(date -u +%Y%m%dT%H%M%S%N)"
  mv "${tmp_env}" "${ENV_FILE}"
  chmod 0644 "${ENV_FILE}"
  STATUS_ENV="Updated Runtime Selection"
}

# -----------------------------------------------------------------------------
# Check-only status (no changes)
# -----------------------------------------------------------------------------

check_only_report() {
  local BIN_PATH="${LLAMA_DIR}/${BUILD_DIR}/bin/llama-server"
  local active_backend="${LLAMA_BACKEND}"
  local UNIT_PATH="/etc/systemd/system/${UNIT_NAME}"
  local bin_status="missing"
  local env_status="missing"
  local ini_status="missing"
  local unit_status="missing"
  local service_mode="unknown"
  local active_bin="unknown"
  local service_active="not-installed"
  local service_enabled="not-installed"

  if [[ -x "${BIN_PATH}" ]]; then
    bin_status="present"
  fi
  if [[ -f "${ENV_FILE}" ]]; then
    env_status="present"
    active_bin="$(grep -E '^LLAMA_SERVER_BIN=' "${ENV_FILE}" | tail -n 1 | cut -d= -f2- || true)"
  fi
  if [[ -f "${INI_FILE}" ]]; then
    ini_status="present"
  fi
  if [[ -f "${UNIT_PATH}" ]]; then
    unit_status="present"
    if grep -q -- "--models-preset" "${UNIT_PATH}"; then
      service_mode="scan-ini"
    elif grep -q -- "--models-dir" "${UNIT_PATH}"; then
      service_mode="scan-folder"
    fi
  fi

  if command -v systemctl >/dev/null 2>&1 && [[ "${unit_status}" == "present" ]]; then
    service_active="$(systemctl is-active "${UNIT_NAME}" 2>/dev/null || true)"
    service_enabled="$(systemctl is-enabled "${UNIT_NAME}" 2>/dev/null || true)"
  fi

  echo ""
  echo "========================================================"
  echo "   CHECK ONLY: GMKtec Evo-X2 llama.cpp"
  echo "========================================================"
  echo " Binary       : ${bin_status} (${BIN_PATH})"
  echo " Backend      : ${active_backend}"
  echo " ENV file     : ${env_status} (${ENV_FILE})"
  echo " Active bin   : ${active_bin}"
  echo " INI file     : ${ini_status} (${INI_FILE})"
  echo " Systemd unit : ${unit_status} (${UNIT_PATH})"
  echo " Service mode : ${service_mode}"
  echo " Service      : active=${service_active} enabled=${service_enabled}"
  echo "========================================================"
}

# -----------------------------------------------------------------------------
# Systemd Generation (Dynamic based on mode)
# -----------------------------------------------------------------------------

manage_systemd_unit() {
  local UNIT_PATH="/etc/systemd/system/${UNIT_NAME}"
  local TEMP_UNIT=$(mktemp)
  local EXEC_START_CMD=""
  local runtime_settings=""
  if [[ "${LLAMA_BACKEND}" == hip ]]; then
    runtime_settings="UnsetEnvironment=LLVM_PATH HSA_OVERRIDE_GFX_VERSION"
  fi

  # Building ExecStart command based on mode
  if [[ "${RUN_MODE}" == "scan-ini" ]]; then
    # INI Mode: uses --models-preset
    log "Systemd configuration for mode: INI PRESET"
    EXEC_START_CMD='exec "$LLAMA_SERVER_BIN" \
  --host "$LLAMA_HOST" \
  --port "$LLAMA_PORT" \
  --models-preset /etc/llama/models.ini \
  --models-max "$LLAMA_MODELS_MAX" \
  --no-warmup'
  else
    # Folder Mode: uses --models-dir
    log "Systemd configuration for mode: FOLDER SCAN"
    EXEC_START_CMD='exec "$LLAMA_SERVER_BIN" \
  --host "$LLAMA_HOST" \
  --port "$LLAMA_PORT" \
  --models-dir "$LLAMA_MODELS_DIR" \
  --models-max "$LLAMA_MODELS_MAX" \
  -c "$LLAMA_CTX" \
  -ngl "$LLAMA_NGL" \
  --no-warmup'
  fi

  cat >"${TEMP_UNIT}" <<UNITEOF
[Unit]
Description=llama.cpp llama-server (Mode: ${RUN_MODE} | Ver: ${TARGET_VERSION})
After=network-online.target
Wants=network-online.target
RequiresMountsFor=${MODELS_DIR} ${LLAMA_CACHE_DIR} ${HF_CACHE_DIR}

[Service]
Type=simple
User=root
Group=root
WorkingDirectory=${LLAMA_DIR}
EnvironmentFile=${ENV_FILE}
Environment=HOME=/root
${runtime_settings}

# Pre-flight checks
ExecStartPre=/usr/bin/test -x \${LLAMA_SERVER_BIN}
# Check config file based on mode
$( [[ "${RUN_MODE}" == "scan-ini" ]] && echo "ExecStartPre=/usr/bin/test -f /etc/llama/models.ini" || echo "ExecStartPre=/usr/bin/test -d \${LLAMA_MODELS_DIR}" )

# Router mode execution
# Use a non-login shell so /etc/profile.d does not override values from EnvironmentFile.
ExecStart=/usr/bin/bash -c '${EXEC_START_CMD}'

Restart=on-failure
RestartSec=5
TimeoutStartSec=0

[Install]
WantedBy=multi-user.target
UNITEOF

  if cmp -s "${UNIT_PATH}" "${TEMP_UNIT}"; then
    log "Systemd service file (${UNIT_PATH}) - NO CHANGES."
    STATUS_UNIT="No Change"
    rm "${TEMP_UNIT}"
  else
    if [[ -f "${UNIT_PATH}" ]]; then
      cp -p -- "${UNIT_PATH}" "${UNIT_PATH}.bak.$(date -u +%Y%m%dT%H%M%S%N)"
    fi
    chmod 0644 "${TEMP_UNIT}"
    mv "${TEMP_UNIT}" "${UNIT_PATH}"
    warn "Systemd service file (${UNIT_PATH}) - UPDATED (Mode: ${RUN_MODE})."
    STATUS_UNIT="Updated (Mode: ${RUN_MODE})"
    systemctl daemon-reload
  fi
}

finish_and_restart() {
  log "Starting service ${UNIT_NAME}..."
  systemctl enable "${UNIT_NAME}" >/dev/null
  systemctl restart "${UNIT_NAME}"

  sleep 2
  if systemctl is-active --quiet "${UNIT_NAME}"; then
    success "Service is running correctly."
    log "Logs: journalctl -u ${UNIT_NAME} -f"
  else
    die "Service failed to start. Check 'systemctl status ${UNIT_NAME}'"
  fi

  # Final summary
  echo ""
  echo "========================================================"
  echo "   UPDATE COMPLETE: GMKtec Evo-X2 AI Stack"
  echo "========================================================"
  echo " Target Version : ${TARGET_VERSION}"
  echo " Backend        : ${LLAMA_BACKEND}"
  echo " Active Mode    : ${CURRENT_MODE}"
  echo "--------------------------------------------------------"
  echo " Dependencies   : ${STATUS_DEPS}"
  echo " Repo Status    : ${STATUS_REPO_UPDATE}"
  echo " Build Status   : ${STATUS_BUILD}"
  echo " INI Config     : ${STATUS_INI} (Path: ${INI_FILE})"
  echo " ENV Config     : ${STATUS_ENV} (Path: ${ENV_FILE})"
  echo " Systemd Unit   : ${STATUS_UNIT}"
  echo "========================================================"
}

# -----------------------------------------------------------------------------
# Main Execution
# -----------------------------------------------------------------------------

main() {
  log ">>> Starting llama.cpp update [Mode: ${RUN_MODE}] <<<"

  if [[ "${CHECK_ONLY}" -eq 1 ]]; then
    if [[ "${EUID}" -ne 0 ]]; then
      warn "Running --check-only without root. Some checks may be incomplete."
    fi
    check_only_report
    return 0
  fi

  if [[ "${SKIP_BUILD}" == 0 ]]; then
    validate_build_tools
  fi

  require_root
  exec 9>/run/lock/update-llama.lock
  flock -n 9 || die "Another llama.cpp update is already running."
  if [[ "${BUILD_ONLY}" == 1 ]]; then
    if command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet "${UNIT_NAME}"; then
      die "Stop ${UNIT_NAME} before rebuilding its binaries with --build-only."
    fi
    [[ "${SKIP_BUILD}" == 0 ]] || die "--build-only and --switch-to-* cannot be combined."
    install_dependencies
    prepare_repo
    clean_and_build
    return 0
  fi

  ensure_dirs

  # Config file logic (ensure everything is present before stopping service)
  ensure_ini_file
  ensure_env_file

  if [[ "${SKIP_BUILD}" == "1" ]]; then
    # FAST SWITCH MODE: Verify binary, skip build/repo
    check_existing_binary
  else
    # Keep the running router available while installing dependencies and fetching source.
    install_dependencies
    prepare_repo
    stop_service
    clean_and_build
  fi

  sync_env_file

  manage_systemd_unit
  finish_and_restart
}

main "$@"
