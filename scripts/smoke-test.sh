#!/usr/bin/env bash
set -Eeuo pipefail

MODEL_KEY="${MODEL_KEY:-ternary-bonsai-27b}"
MODEL_ID="${MODEL_ID:-ternary-bonsai-27b-q2-vision}"
CONTEXT_LENGTH="${CONTEXT_LENGTH:-8192}"
API_BASE="${LMSTUDIO_API_BASE:-http://localhost:1234}"
IMAGE_PATH="${1:-}"

command -v lms >/dev/null 2>&1 || { echo "lms is required" >&2; exit 1; }
command -v curl >/dev/null 2>&1 || { echo "curl is required" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "jq is required" >&2; exit 1; }

lms server start >/dev/null 2>&1 || true
existing_id="$(lms ps --json 2>/dev/null | jq -r --arg key "$MODEL_KEY" '.[] | select(.type == "llm" and .modelKey == $key) | .identifier' | head -n1)"
if [[ -n "$existing_id" ]]; then
  MODEL_ID="$existing_id"
  printf 'Using already-loaded model: %s\n' "$MODEL_ID"
else
  lms load "$MODEL_KEY" --gpu max --context-length "$CONTEXT_LENGTH" \
    --parallel 1 --identifier "$MODEL_ID" --yes
fi

text_payload="$(jq -n --arg model "$MODEL_ID" '{
  model: $model,
  messages: [{role: "user", content: "Reply with exactly: ternary runtime works"}],
  reasoning_effort: "none",
  temperature: 0,
  max_tokens: 512,
  stream: false
}')"
text_response="$(curl --fail --silent --show-error \
  -H 'Content-Type: application/json' \
  -d "$text_payload" "$API_BASE/v1/chat/completions")"
text_output="$(jq -r '
  if ((.choices[0].message.content // "") | length) > 0 then .choices[0].message.content
  elif ((.choices[0].message.reasoning_content // "") | length) > 0 then .choices[0].message.reasoning_content
  else .error.message // empty
  end
' <<<"$text_response")"
[[ -n "$text_output" ]] || { echo "The API returned no text or reasoning output." >&2; exit 1; }
printf 'Text response:\n%s\n' "$text_output"

if [[ -n "$IMAGE_PATH" ]]; then
  [[ -f "$IMAGE_PATH" ]] || { echo "Image not found: $IMAGE_PATH" >&2; exit 1; }
  mime_type="$(file --brief --mime-type "$IMAGE_PATH")"
  vision_response="$(
    base64 -w0 "$IMAGE_PATH" \
      | jq -Rs --arg model "$MODEL_ID" --arg mime "$mime_type" '{
          model: $model,
          messages: [{
            role: "user",
            content: [
              {type: "text", text: "Describe this image briefly."},
              {type: "image_url", image_url: {url: ("data:" + $mime + ";base64," + .)}}
            ]
          }],
          reasoning_effort: "none",
          temperature: 0.2,
          max_tokens: 512,
          stream: false
        }' \
      | curl --fail --silent --show-error \
          -H 'Content-Type: application/json' \
          --data-binary @- "$API_BASE/v1/chat/completions"
  )"
  vision_output="$(jq -r '
    if ((.choices[0].message.content // "") | length) > 0 then .choices[0].message.content
    elif ((.choices[0].message.reasoning_content // "") | length) > 0 then .choices[0].message.reasoning_content
    else .error.message // empty
    end
  ' <<<"$vision_response")"
  [[ -n "$vision_output" ]] || { echo "The API returned no vision text or reasoning output." >&2; exit 1; }
  printf '\nVision response:\n%s\n' "$vision_output"
fi
