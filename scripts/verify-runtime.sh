#!/usr/bin/env bash
set -Eeuo pipefail

RUNTIME_NAME="prism-ternary-linux-x86_64-nvidia-cuda12-avx2"
RUNTIME_VERSION="0.2.1"
BACKENDS_DIR="${LMSTUDIO_BACKENDS_DIR:-$HOME/.lmstudio/extensions/backends}"
RUNTIME_DIR="${LMSTUDIO_TARGET_RUNTIME_DIR:-$BACKENDS_DIR/${RUNTIME_NAME}-${RUNTIME_VERSION}}"
SETTINGS_FILE="${LMSTUDIO_SETTINGS_FILE:-$HOME/.lmstudio/settings.json}"
MODEL_ROOT="${MODEL_ROOT:-$HOME/AI/LMStudio-models}"
MODEL_DIR="$MODEL_ROOT/prism-ml/Ternary-Bonsai-27B-gguf"

pass() { printf '[pass] %s\n' "$*"; }
warn() { printf '[warn] %s\n' "$*" >&2; }
fail() { printf '[fail] %s\n' "$*" >&2; exit 1; }

[[ -d "$RUNTIME_DIR" ]] || fail "Runtime directory not found: $RUNTIME_DIR"
[[ -x "$RUNTIME_DIR/llama-server" ]] || fail "llama-server is missing or not executable."
[[ -x "$RUNTIME_DIR/prism/llama-server" ]] || fail "Prism llama-server is missing or not executable."
[[ -f "$RUNTIME_DIR/.prism-release" ]] || fail "Missing Prism release marker."
[[ "$(<"$RUNTIME_DIR/.prism-release")" == "prism-b9591-62061f9" ]] || fail "Unexpected Prism runtime release."
pass "Prism runtime release marker"

if ldd "$RUNTIME_DIR/prism/llama-server" | grep -q 'not found'; then
  ldd "$RUNTIME_DIR/prism/llama-server" | grep 'not found' >&2
  fail "llama-server has unresolved shared libraries."
fi
pass "Runtime shared libraries"

LD_LIBRARY_PATH="$RUNTIME_DIR/prism${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
  "$RUNTIME_DIR/llama-server" --version >/dev/null
pass "Prism llama-server starts"

jq -e '.domains == ["llm", "embedding"]' "$RUNTIME_DIR/backend-manifest.json" >/dev/null \
  || fail "Runtime must advertise the llm and embedding domains."
if ldd "$RUNTIME_DIR/libllm_engine.so" | grep -Fq "$RUNTIME_DIR/prism/"; then
  fail "LM Studio's native engine resolves Prism libraries; embeddings will be unstable."
fi
pass "Native embedding libraries are isolated from Prism"

if [[ -f "$SETTINGS_FILE" ]]; then
  if command -v jq >/dev/null 2>&1; then
    engine_protocol_setting="$(jq -r 'if has("enableEngineProtocolRuntime") then (.enableEngineProtocolRuntime | tostring) else "default" end' "$SETTINGS_FILE")"
    case "$engine_protocol_setting" in
      true) pass "LM Studio Engine Protocol setting" ;;
      default) pass "LM Studio 0.4.19+ default Engine Protocol setting" ;;
      false) warn "The legacy Engine Protocol override is false in $SETTINGS_FILE. LM Studio 0.4.19+ defaults Engine Protocol on; confirm the load log does not contain LlamaV4::load." ;;
    esac
  else
    warn "jq is unavailable, skipping the Engine Protocol settings check."
  fi
fi

if [[ -n "${LMSTUDIO_BACKENDS_DIR:-}" && "$LMSTUDIO_BACKENDS_DIR" != "$HOME/.lmstudio/extensions/backends" ]]; then
  warn "Using an isolated backend directory, skipping the live LM Studio runtime index check."
elif command -v lms >/dev/null 2>&1 && lms runtime ls >/dev/null 2>&1; then
  lms runtime ls | grep -Fq "${RUNTIME_NAME}@${RUNTIME_VERSION}" \
    || fail "LM Studio does not list the custom runtime."
  pass "LM Studio runtime index"
else
  warn "LM Studio is not running, skipping live runtime index verification."
fi

if [[ -f "$MODEL_DIR/Ternary-Bonsai-27B-Q2_0.gguf" ]] \
  && [[ -f "$MODEL_DIR/Ternary-Bonsai-27B-mmproj-BF16.gguf" ]]; then
  pass "Ternary-Bonsai 27B model and BF16 vision projector"
else
  warn "Model pair not found under $MODEL_DIR. Run ./scripts/download-model.sh if needed."
fi

printf '\nRuntime verification completed successfully.\n'
