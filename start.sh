#!/usr/bin/env bash
set -euo pipefail

# ============================
# Configuration
# ============================

COMFYUI_DIR="${COMFYUI_DIR:-/opt/ComfyUI}"
PORT="${PORT:-8000}"

# Minimum acceptable file size (50MB)
MIN_BYTES="${MIN_BYTES:-50000000}"

# ============================
# Qwen Image Edit + ControlNet Union models
# ============================

FILE_NAMES=(
  "qwen_image_edit_2509_fp8_e4m3fn.safetensors"
  "qwen_image_vae.safetensors"
  "qwen_2.5_vl_7b_fp8_scaled.safetensors"
  "Qwen-Image-Edit-Lightning-4steps-V1.0.safetensors"
  "Qwen-Image-InstantX-ControlNet-Union.safetensors"
)

FILE_URLS=(
  "https://huggingface.co/Comfy-Org/Qwen-Image-Edit_ComfyUI/resolve/main/split_files/diffusion_models/qwen_image_edit_2509_fp8_e4m3fn.safetensors?download=true"
  "https://huggingface.co/Comfy-Org/Qwen-Image_ComfyUI/resolve/main/split_files/vae/qwen_image_vae.safetensors?download=true"
  "https://huggingface.co/Comfy-Org/Qwen-Image_ComfyUI/resolve/main/split_files/text_encoders/qwen_2.5_vl_7b_fp8_scaled.safetensors?download=true"
  "https://huggingface.co/lightx2v/Qwen-Image-Lightning/resolve/main/Qwen-Image-Edit-Lightning-4steps-V1.0.safetensors?download=true"
  "https://huggingface.co/Comfy-Org/Qwen-Image-InstantX-ControlNets/resolve/main/split_files/controlnet/Qwen-Image-InstantX-ControlNet-Union.safetensors?download=true"
)

FILE_DIRS=(
  "models/diffusion_models"
  "models/vae"
  "models/text_encoders"
  "models/loras"
  "models/controlnet"
)

# ============================
# Sanity check
# ============================

if [ "${#FILE_NAMES[@]}" -ne "${#FILE_URLS[@]}" ] || \
   [ "${#FILE_NAMES[@]}" -ne "${#FILE_DIRS[@]}" ]; then
  echo "ERROR: model array length mismatch"
  exit 2
fi

mkdir -p "${COMFYUI_DIR}"

# ============================
# Hugging Face auth (optional)
# ============================

AUTH_HEADER=()
if [ -n "${HF_TOKEN:-}" ]; then
  AUTH_HEADER=(-H "Authorization: Bearer ${HF_TOKEN}")
  echo "HF_TOKEN detected — authenticated downloads enabled"
fi

# ============================
# Download helper
# ============================

download_file() {
  local url="$1"
  local out_path="$2"
  local tmp="${out_path}.partial"

  mkdir -p "$(dirname "${out_path}")"

  # Skip if file already exists and is large enough
  if [ -f "${out_path}" ]; then
    local existing_bytes
    existing_bytes=$(stat -c%s "${out_path}" 2>/dev/null || echo 0)
    if [ "${existing_bytes}" -ge "${MIN_BYTES}" ]; then
      echo "✔ ${out_path} already exists (${existing_bytes} bytes)"
      return 0
    else
      echo "⚠ ${out_path} too small — re-downloading"
      rm -f "${out_path}"
    fi
  fi

  echo "⬇ Downloading:"
  echo "   ${url}"

  curl -fL \
    --retry 10 \
    --retry-delay 5 \
    --connect-timeout 30 \
    -H "User-Agent: Mozilla/5.0" \
    -H "Accept: application/octet-stream" \
    "${AUTH_HEADER[@]}" \
    -o "${tmp}" \
    "${url}"

  local bytes
  bytes=$(stat -c%s "${tmp}" 2>/dev/null || echo 0)

  if [ "${bytes}" -lt "${MIN_BYTES}" ]; then
    echo "ERROR: download too small (${bytes} bytes)"
    echo "Likely 403 / 429 / HTML error page"
    head -c 300 "${tmp}" || true
    rm -f "${tmp}"
    return 1
  fi

  mv "${tmp}" "${out_path}"
  echo "✔ Saved ${out_path} (${bytes} bytes)"
}

# ============================
# Download all models
# ============================

for i in "${!FILE_NAMES[@]}"; do
  fname="${FILE_NAMES[$i]}"
  furl="${FILE_URLS[$i]}"
  fdir="${FILE_DIRS[$i]}"

  echo "----------------------------------------"
  echo "Preparing ${fname}"

  if ! download_file "${furl}" "${COMFYUI_DIR}/${fdir}/${fname}"; then
    echo "ERROR: failed to download ${fname}"
    exit 3
  fi
done

# ============================
# Start ComfyUI
# ============================

cd "${COMFYUI_DIR}"

exec python3 main.py \
  --listen 0.0.0.0 \
  --port "${PORT}" \
  --disable-auto-launch
