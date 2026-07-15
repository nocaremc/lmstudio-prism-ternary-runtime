#!/usr/bin/env bash
set -Eeuo pipefail

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_ROOT="$(mktemp -d)"
trap 'rm -rf -- "$TMP_ROOT"' EXIT

BACKENDS_DIR="$TMP_ROOT/backends"
BASE_DIR="$BACKENDS_DIR/llama.cpp-linux-x86_64-nvidia-cuda12-avx2-2.25.0"
ARCHIVE_ROOT="$TMP_ROOT/archive/llama-prism-b9591-62061f9"
ARCHIVE_PATH="$TMP_ROOT/prism-test.tar.gz"
TARGET_DIR="$BACKENDS_DIR/prism-ternary-linux-x86_64-nvidia-cuda12-avx2-0.2.1"

mkdir -p "$BASE_DIR" "$ARCHIVE_ROOT"
printf 'fixture native addon\n' > "$BASE_DIR/llm_engine_cuda12.node"
printf 'fixture binding\n' > "$BASE_DIR/liblmstudio_bindings_cuda12.node"
cp "$REPO_DIR/manifests/backend-manifest.json" "$BASE_DIR/backend-manifest.json"

cat > "$ARCHIVE_ROOT/llama-server" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
  echo "fixture prism llama-server b9591"
  exit 0
fi
exit 1
EOF
chmod +x "$ARCHIVE_ROOT/llama-server"
printf 'fixture library\n' > "$ARCHIVE_ROOT/libllama.so.0.0.9591"
ln -s libllama.so.0.0.9591 "$ARCHIVE_ROOT/libllama.so.0"
ln -s libllama.so.0 "$ARCHIVE_ROOT/libllama.so"
tar -czf "$ARCHIVE_PATH" -C "$TMP_ROOT/archive" llama-prism-b9591-62061f9
ARCHIVE_SHA="$(sha256sum "$ARCHIVE_PATH" | awk '{print $1}')"

LMSTUDIO_BACKENDS_DIR="$BACKENDS_DIR" \
LMSTUDIO_BASE_RUNTIME_DIR="$BASE_DIR" \
LMSTUDIO_TARGET_RUNTIME_DIR="$TARGET_DIR" \
PRISM_ARCHIVE_PATH="$ARCHIVE_PATH" \
PRISM_ARCHIVE_SHA256="$ARCHIVE_SHA" \
  "$REPO_DIR/scripts/install-runtime.sh"

[[ -x "$TARGET_DIR/llama-server" ]]
[[ -x "$TARGET_DIR/prism/llama-server" ]]
[[ "$(<"$TARGET_DIR/.prism-release")" == "prism-b9591-62061f9" ]]
cmp -s "$REPO_DIR/manifests/backend-manifest.json" "$TARGET_DIR/backend-manifest.json"
grep -q 'RUNTIME_DIR/prism/llama-server' "$TARGET_DIR/llama-server"
grep -q 'LD_LIBRARY_PATH=.*RUNTIME_DIR/prism' "$TARGET_DIR/llama-server"
grep -q 'fixture prism llama-server' "$TARGET_DIR/prism/llama-server"
grep -q 'fixture native addon' "$TARGET_DIR/llm_engine_cuda12.node"
jq -e '.domains == ["llm", "embedding"]' "$TARGET_DIR/backend-manifest.json" >/dev/null

# A second run must be idempotent and keep the installed target in place.
LMSTUDIO_BACKENDS_DIR="$BACKENDS_DIR" \
LMSTUDIO_BASE_RUNTIME_DIR="$BASE_DIR" \
LMSTUDIO_TARGET_RUNTIME_DIR="$TARGET_DIR" \
PRISM_ARCHIVE_PATH="$ARCHIVE_PATH" \
PRISM_ARCHIVE_SHA256="$ARCHIVE_SHA" \
  "$REPO_DIR/scripts/install-runtime.sh"

printf 'Installer fixture passed.\n'
