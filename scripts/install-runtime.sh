#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"

PRISM_RELEASE="prism-b9591-62061f9"
PRISM_ARCHIVE_NAME="llama-${PRISM_RELEASE}-bin-linux-cuda-12.8-x64.tar.gz"
PRISM_ARCHIVE_URL="https://github.com/PrismML-Eng/llama.cpp/releases/download/${PRISM_RELEASE}/${PRISM_ARCHIVE_NAME}"
PRISM_ARCHIVE_SHA256_DEFAULT="7fd7629dcb41e4270393bacdfac5e3b59f8a4cb1359fbb2df8072ca1c8ed741f"

RUNTIME_NAME="prism-ternary-linux-x86_64-nvidia-cuda12-avx2"
RUNTIME_VERSION="0.2.1"
BASE_RUNTIME_NAME="llama.cpp-linux-x86_64-nvidia-cuda12-avx2"
BASE_RUNTIME_VERSION="2.25.0"

BACKENDS_DIR="${LMSTUDIO_BACKENDS_DIR:-$HOME/.lmstudio/extensions/backends}"
BASE_RUNTIME_DIR="${LMSTUDIO_BASE_RUNTIME_DIR:-$BACKENDS_DIR/${BASE_RUNTIME_NAME}-${BASE_RUNTIME_VERSION}}"
TARGET_DIR="${LMSTUDIO_TARGET_RUNTIME_DIR:-$BACKENDS_DIR/${RUNTIME_NAME}-${RUNTIME_VERSION}}"
BACKUP_ROOT="${LMSTUDIO_BACKUP_DIR:-$(dirname -- "$BACKENDS_DIR")/backups}"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/lmstudio-prism-ternary-runtime"
EXPECTED_SHA256="${PRISM_ARCHIVE_SHA256:-$PRISM_ARCHIVE_SHA256_DEFAULT}"
STAGING_DIR=""

info() { printf '[info] %s\n' "$*"; }
warn() { printf '[warn] %s\n' "$*" >&2; }
die() { printf '[error] %s\n' "$*" >&2; exit 1; }

cleanup() {
  if [[ -n "$STAGING_DIR" && -d "$STAGING_DIR" ]]; then
    rm -rf -- "$STAGING_DIR"
  fi
}
trap cleanup EXIT

require_command() {
  command -v "$1" >/dev/null 2>&1 || die "Required command not found: $1"
}

download_archive() {
  local destination="$1"
  mkdir -p -- "$(dirname -- "$destination")"
  info "Downloading Prism runtime ${PRISM_RELEASE}"
  curl --fail --location --retry 3 --continue-at - --progress-bar \
    --output "$destination" "$PRISM_ARCHIVE_URL"
}

verify_archive() {
  local archive="$1"
  [[ -s "$archive" ]] || die "Runtime archive is empty: $archive"
  if [[ "$EXPECTED_SHA256" == "skip" ]]; then
    warn "Archive checksum verification was explicitly skipped."
    return
  fi
  local actual
  actual="$(sha256sum "$archive" | awk '{print $1}')"
  [[ "$actual" == "$EXPECTED_SHA256" ]] || die "Archive checksum mismatch: expected $EXPECTED_SHA256, got $actual"
}

[[ "$(uname -s)" == "Linux" ]] || die "This package currently supports Linux only."
[[ "$(uname -m)" == "x86_64" ]] || die "This package currently supports x86_64 only."
require_command curl
require_command tar
require_command sha256sum

if ! grep -qw avx2 /proc/cpuinfo; then
  die "AVX2 was not detected on this CPU."
fi
if ! command -v nvidia-smi >/dev/null 2>&1; then
  warn "nvidia-smi was not found. This runtime requires an NVIDIA GPU and CUDA-compatible driver."
fi

mkdir -p -- "$BACKENDS_DIR"

shopt -s nullglob
LEGACY_BACKUPS=("${TARGET_DIR}.backup."*)
shopt -u nullglob
if (( ${#LEGACY_BACKUPS[@]} > 0 )); then
  mkdir -p -- "$BACKUP_ROOT"
  for LEGACY_BACKUP in "${LEGACY_BACKUPS[@]}"; do
    BACKUP_DESTINATION="$BACKUP_ROOT/$(basename -- "$LEGACY_BACKUP")"
    [[ ! -e "$BACKUP_DESTINATION" ]] \
      || BACKUP_DESTINATION="${BACKUP_DESTINATION}.$RANDOM"
    info "Moving legacy in-tree backup to $BACKUP_DESTINATION"
    mv -- "$LEGACY_BACKUP" "$BACKUP_DESTINATION"
  done
fi

if [[ ! -d "$BASE_RUNTIME_DIR" ]]; then
  if command -v lms >/dev/null 2>&1; then
    info "Installing the official LM Studio CUDA 12 runtime used as the package scaffold"
    lms runtime get "${BASE_RUNTIME_NAME}@${BASE_RUNTIME_VERSION}" --yes || true
  fi
fi
[[ -d "$BASE_RUNTIME_DIR" ]] || die "Official base runtime not found at $BASE_RUNTIME_DIR. In LM Studio, install ${BASE_RUNTIME_NAME}@${BASE_RUNTIME_VERSION}, then retry."
[[ -f "$BASE_RUNTIME_DIR/llm_engine_cuda12.node" ]] || die "Base runtime is missing llm_engine_cuda12.node: $BASE_RUNTIME_DIR"
[[ -f "$BASE_RUNTIME_DIR/liblmstudio_bindings_cuda12.node" ]] || die "Base runtime is missing liblmstudio_bindings_cuda12.node: $BASE_RUNTIME_DIR"

if [[ -f "$TARGET_DIR/.prism-release" ]] \
  && [[ "$(<"$TARGET_DIR/.prism-release")" == "$PRISM_RELEASE" ]] \
  && cmp -s "$REPO_DIR/manifests/backend-manifest.json" "$TARGET_DIR/backend-manifest.json" \
  && cmp -s "$REPO_DIR/runtime/llama-server" "$TARGET_DIR/llama-server" \
  && [[ -x "$TARGET_DIR/prism/llama-server" ]]; then
  info "Runtime is already installed and current: $TARGET_DIR"
else
  if [[ -n "${PRISM_ARCHIVE_PATH:-}" ]]; then
    ARCHIVE_PATH="$PRISM_ARCHIVE_PATH"
  else
    ARCHIVE_PATH="$CACHE_DIR/$PRISM_ARCHIVE_NAME"
    [[ -s "$ARCHIVE_PATH" ]] || download_archive "$ARCHIVE_PATH"
  fi
  verify_archive "$ARCHIVE_PATH"

  STAGING_DIR="$(mktemp -d "$BACKENDS_DIR/.${RUNTIME_NAME}.staging.XXXXXX")"
  info "Cloning the official runtime scaffold into a staging directory"
  cp -a "$BASE_RUNTIME_DIR/." "$STAGING_DIR/"

  info "Installing Prism's CUDA 12.8 llama.cpp build under prism/"
  mkdir -p "$STAGING_DIR/prism"
  tar -xzf "$ARCHIVE_PATH" -C "$STAGING_DIR/prism" --strip-components=1
  install -m 0755 "$REPO_DIR/runtime/llama-server" "$STAGING_DIR/llama-server"
  cp "$REPO_DIR/manifests/backend-manifest.json" "$STAGING_DIR/backend-manifest.json"
  cp "$REPO_DIR/manifests/display-data.json" "$STAGING_DIR/display-data.json"
  cp "$REPO_DIR/manifests/engine-protocol-server-artifacts.json" "$STAGING_DIR/engine-protocol-server-artifacts.json"
  printf '%s\n' "$PRISM_RELEASE" > "$STAGING_DIR/.prism-release"
  chmod +x "$STAGING_DIR/prism/llama-server"

  LD_LIBRARY_PATH="$STAGING_DIR/prism${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
    "$STAGING_DIR/llama-server" --version >/dev/null

  if [[ -e "$TARGET_DIR" ]]; then
    mkdir -p -- "$BACKUP_ROOT"
    BACKUP_DIR="$BACKUP_ROOT/$(basename -- "$TARGET_DIR").backup.$(date +%Y%m%d-%H%M%S)"
    info "Moving the existing custom runtime to $BACKUP_DIR"
    mv -- "$TARGET_DIR" "$BACKUP_DIR"
  fi
  mv -- "$STAGING_DIR" "$TARGET_DIR"
  STAGING_DIR=""
  info "Installed runtime to $TARGET_DIR"
fi

if command -v lms >/dev/null 2>&1; then
  if lms runtime select "${RUNTIME_NAME}@${RUNTIME_VERSION}" >/dev/null 2>&1; then
    info "Selected ${RUNTIME_NAME}@${RUNTIME_VERSION} for GGUF models."
  else
    warn "The runtime was installed but is not indexed yet."
    warn "Restart LM Studio 0.4.19+, then run: lms runtime select '${RUNTIME_NAME}@${RUNTIME_VERSION}'"
  fi
fi

info "Done. Run ./scripts/verify-runtime.sh next."
