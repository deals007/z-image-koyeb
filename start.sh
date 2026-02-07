#!/usr/bin/env bash
set -euo pipefail

COMFYUI_DIR="${COMFYUI_DIR:-/opt/ComfyUI}"
PORT="${PORT:-8000}"
MIN_BYTES=${MIN_BYTES:-50000000}   # minimum acceptable size in bytes (50MB)

# List of files to ensure are present.
# File names, their download URLs, and the target directory (relative to COMFYUI_DIR)
FILE_NAMES=(
  "qwen_3_4b.safetensors"
  "z_image_turbo_bf16.safetensors"
  "ae.safetensors"
  "Z-Image-Turbo-Fun-Controlnet-Union.safetensors"
)

FILE_URLS=(
  "https://huggingface.co/Comfy-Org/z_image_turbo/resolve/main/split_files/text_encoders/qwen_3_4b.safetensors?download=true"
  "https://huggingface.co/Comfy-Org/z_image_turbo/resolve/main/split_files/diffusion_models/z_image_turbo_bf16.safetensors?download=true"
  "https://huggingface.co/Comfy-Org/z_image_turbo/resolve/main/split_files/vae/ae.safetensors?download=true"
  "https://huggingface.co/alibaba-pai/Z-Image-Turbo-Fun-Controlnet-Union/resolve/main/Z-Image-Turbo-Fun-Controlnet-Union.safetensors?download=true"
)

# directories relative to ${COMFYUI_DIR}
FILE_DIRS=(
  "models/text_encoders"
  "models/diffusion_models"
  "models/vae"
  "models/model_patches"
)

if [ "${#FILE_NAMES[@]}" -ne "${#FILE_URLS[@]}" ] || [ "${#FILE_NAMES[@]}" -ne "${#FILE_DIRS[@]}" ]; then
  echo "Internal error: file arrays length mismatch"
  exit 2
fi

mkdir -p "${COMFYUI_DIR}"

# prepare Authorization header if HF_TOKEN is set
AUTH_HEADER=()
if [ -n "${HF_TOKEN:-}" ]; then
  AUTH_HEADER=(-H "Authorization: Bearer ${HF_TOKEN}")
  echo "HF_TOKEN detected: using Authorization header when downloading from Hugging Face."
fi

download_file() {
  local url="$1"
  local out_path="$2"
  local tmp="${out_path}.partial"

  # create parent folder
  mkdir -p "$(dirname "${out_path}")"

  # If file exists and looks large enough, skip
  if [ -f "${out_path}" ]; then
    local existing_bytes
    existing_bytes=$(stat -c%s "${out_path}" 2>/dev/null || echo 0)
    if [ "${existing_bytes}" -ge "${MIN_BYTES}" ]; then
      echo "Found existing ${out_path} (${existing_bytes} bytes) — skipping download."
      return 0
    else
      echo "Existing file ${out_path} too small (${existing_bytes} bytes). Removing and re-downloading."
      rm -f "${out_path}"
    fi
  fi

  echo "Downloading ${url} -> ${out_path}"
  echo "Remote headers (top 40 lines):"
  curl -sSLI "${AUTH_HEADER[@]}" "${url}" | head -n 40 || true

  curl -fL \
    --retry 10 --retry-delay 5 --connect-timeout 30 \
    -H "User-Agent: Mozilla/5.0" \
    -H "Accept: application/octet-stream" \
    "${AUTH_HEADER[@]}" \
    -o "${tmp}" \
    "${url}"

  local bytes
  bytes=$(stat -c%s "${tmp}" 2>/dev/null || echo 0)
  echo "Downloaded ${bytes} bytes for ${tmp}"

  if [ "${bytes}" -lt "${MIN_BYTES}" ]; then
    echo "ERROR: downloaded file is too small (< ${MIN_BYTES} bytes). This likely indicates an error page, 403/429, or truncated download."
    echo "First 300 bytes of the response for debugging:"
    head -c 300 "${tmp}" || true
    rm -f "${tmp}"
    return 1
  fi

  mv "${tmp}" "${out_path}"
  echo "Saved: ${out_path}"
  return 0
}

# iterate and download files
for i in "${!FILE_NAMES[@]}"; do
  fname="${FILE_NAMES[$i]}"
  furl="${FILE_URLS[$i]}"
  fdir_rel="${FILE_DIRS[$i]}"
  outdir="${COMFYUI_DIR}/${fdir_rel}"
  outpath="${outdir}/${fname}"

  echo "---"
  echo "Preparing ${fname} in ${outdir}"

  mkdir -p "${outdir}"
  if ! download_file "${furl}" "${outpath}"; then
    echo "Download failed for ${fname}. Exiting."
    exit 3
  fi
done

cd "${COMFYUI_DIR}"

# Start ComfyUI
exec python3 main.py \
  --listen 0.0.0.0 \
  --port "${PORT}" \
  --disable-auto-launch
