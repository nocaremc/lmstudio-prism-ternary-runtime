#!/usr/bin/env bash
set -Eeuo pipefail

MODEL_ROOT="${MODEL_ROOT:-$HOME/AI/LMStudio-models}"
MODEL_REPO_DIR="$MODEL_ROOT/prism-ml/Ternary-Bonsai-27B-gguf"
HF_REPO="prism-ml/Ternary-Bonsai-27B-gguf"

MODEL_FILE="Ternary-Bonsai-27B-Q2_0.gguf"
MODEL_SIZE="7165121600"
MODEL_SHA256="868c11714cf8fe47f5ec9eeb2be0ab1a337112886f92ee0ede6b855c4fa31757"

PROJECTOR_FILE="Ternary-Bonsai-27B-mmproj-BF16.gguf"
PROJECTOR_SIZE="931145760"
PROJECTOR_SHA256="acaf5b55d24ebd38c71fa220dc58c9a36776ec543b17728a4b322fc8d92f1de4"

info() { printf '[info] %s\n' "$*"; }
warn() { printf '[warn] %s\n' "$*" >&2; }
die() { printf '[error] %s\n' "$*" >&2; exit 1; }

command -v curl >/dev/null 2>&1 || die "Required command not found: curl"
command -v sha256sum >/dev/null 2>&1 || die "Required command not found: sha256sum"
mkdir -p -- "$MODEL_REPO_DIR"

download_file() {
  local filename="$1"
  local expected_size="$2"
  local expected_sha="$3"
  local destination="$MODEL_REPO_DIR/$filename"
  local partial="${destination}.part"
  local url="https://huggingface.co/${HF_REPO}/resolve/main/${filename}"
  local auth_args=()

  if [[ -n "${HF_TOKEN:-}" ]]; then
    auth_args=(-H "Authorization: Bearer ${HF_TOKEN}")
  fi

  if [[ -f "$destination" ]]; then
    local current_size
    current_size="$(stat -c '%s' "$destination")"
    if [[ "$current_size" == "$expected_size" ]] \
      && [[ "$(sha256sum "$destination" | awk '{print $1}')" == "$expected_sha" ]]; then
      info "$filename is already present and verified."
      return
    fi
    local invalid_path="${destination}.invalid.$(date +%Y%m%d-%H%M%S)"
    warn "Existing file failed verification; moving it to $invalid_path"
    mv -- "$destination" "$invalid_path"
  fi

  info "Downloading $filename"
  curl --fail --location --retry 3 --continue-at - --progress-bar \
    "${auth_args[@]}" --output "$partial" "$url"

  local actual_size actual_sha
  actual_size="$(stat -c '%s' "$partial")"
  [[ "$actual_size" == "$expected_size" ]] || die "$filename size mismatch: expected $expected_size, got $actual_size"
  actual_sha="$(sha256sum "$partial" | awk '{print $1}')"
  [[ "$actual_sha" == "$expected_sha" ]] || die "$filename checksum mismatch: expected $expected_sha, got $actual_sha"
  mv -- "$partial" "$destination"
  info "Verified $filename"
}

available_kib="$(df -Pk "$MODEL_ROOT" | awk 'NR==2 {print $4}')"
required_kib=$(( (MODEL_SIZE + PROJECTOR_SIZE) / 1024 + 1048576 ))
if (( available_kib < required_kib )); then
  die "At least 9 GiB of free space is required under $MODEL_ROOT"
fi

download_file "$MODEL_FILE" "$MODEL_SIZE" "$MODEL_SHA256"
download_file "$PROJECTOR_FILE" "$PROJECTOR_SIZE" "$PROJECTOR_SHA256"

info "Model and vision projector are ready in $MODEL_REPO_DIR"
info "Configure LM Studio's Models Directory as $MODEL_ROOT if it is not already indexed."
