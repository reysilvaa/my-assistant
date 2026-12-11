#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="$HOME/.local/bin"
PIPER_DIR="$HOME/.local/share/piper-voices"
WHISPER_DIR="$HOME/.local/share/whisper.cpp"
GODOT_VER="4.4.1-stable"

mkdir -p "$BIN_DIR" "$PIPER_DIR" "$WHISPER_DIR/models"
export PATH="$BIN_DIR:$PATH"

echo "==> [1/6] Install system packages (apt)"
sudo apt-get update -qq
sudo apt-get install -y \
  wmctrl xdotool xinput alsa-utils curl unzip git cmake build-essential \
  python3 python3-dev python3-gi gir1.2-atspi-2.0 gnome-screenshot pipx

echo "==> [2/6] Install Godot $GODOT_VER"
if [ ! -x "$BIN_DIR/godot" ]; then
  TMP_ZIP="/tmp/godot_${GODOT_VER}.zip"
  curl -fSL -o "$TMP_ZIP" \
    "https://github.com/godotengine/godot/releases/download/${GODOT_VER}/Godot_v${GODOT_VER}_linux.x86_64.zip"
  unzip -o -j "$TMP_ZIP" "Godot_v${GODOT_VER}_linux.x86_64" -d "$BIN_DIR"
  mv "$BIN_DIR/Godot_v${GODOT_VER}_linux.x86_64" "$BIN_DIR/godot"
  chmod +x "$BIN_DIR/godot"
  rm -f "$TMP_ZIP"
else
  echo "    godot already installed: $BIN_DIR/godot"
fi

echo "==> [3/6] Install piper-tts (pipx) & voice model"
pipx ensurepath >/dev/null 2>&1 || true
if ! pipx list | grep -q "piper-tts"; then
  pipx install piper-tts
else
  echo "    piper-tts already installed"
fi
pipx inject piper-tts pyopenjtalk >/dev/null 2>&1 || pipx inject piper-tts pyopenjtalk

PIPER_BASE="https://huggingface.co/rhasspy/piper-voices/resolve/main/ja/ja_JP/hi_fi_captain/medium"
if [ ! -f "$PIPER_DIR/ja_JP-hi_fi_captain-medium.onnx" ]; then
  curl -fSL -o "$PIPER_DIR/ja_JP-hi_fi_captain-medium.onnx" \
    "$PIPER_BASE/ja_JP-hi_fi_captain-medium.onnx"
fi
if [ ! -f "$PIPER_DIR/ja_JP-hi_fi_captain-medium.onnx.json" ]; then
  curl -fSL -o "$PIPER_DIR/ja_JP-hi_fi_captain-medium.onnx.json" \
    "$PIPER_BASE/ja_JP-hi_fi_captain-medium.onnx.json"
fi

echo "==> [4/6] Build whisper.cpp (whisper-cli) & download ggml-base.bin"
if [ ! -x "$BIN_DIR/whisper-cli" ]; then
  if [ ! -d "$WHISPER_DIR/src" ]; then
    git clone --depth 1 https://github.com/ggml-org/whisper.cpp.git "$WHISPER_DIR/src"
  fi
  cmake -B "$WHISPER_DIR/src/build" -S "$WHISPER_DIR/src" -DCMAKE_BUILD_TYPE=Release
  cmake --build "$WHISPER_DIR/src/build" --target whisper-cli -j"$(nproc)"
  cp "$WHISPER_DIR/src/build/bin/whisper-cli" "$BIN_DIR/whisper-cli"
  chmod +x "$BIN_DIR/whisper-cli"
else
  echo "    whisper-cli already installed: $BIN_DIR/whisper-cli"
fi

if [ ! -f "$WHISPER_DIR/models/ggml-base.bin" ]; then
  curl -fSL -o "$WHISPER_DIR/models/ggml-base.bin" \
    "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.bin"
fi

echo "==> [5/6] Build sysd & set script permissions"
if command -v go >/dev/null 2>&1; then
  (cd "$ROOT_DIR/godot/scripts/sysd" && go build -o "$ROOT_DIR/godot/scripts/system/sysd" ./cmd/sysd)
fi
chmod +x "$ROOT_DIR/launch-assist" "$ROOT_DIR/toggle-mic" \
  "$ROOT_DIR/godot/scripts/system/observe.sh" "$ROOT_DIR/godot/scripts/system/browse.sh" \
  "$ROOT_DIR/godot/scripts/audio/vad_listen.py"

echo "==> [6/6] Setup .env"
if [ ! -f "$ROOT_DIR/.env" ]; then
  cp "$ROOT_DIR/.env.example" "$ROOT_DIR/.env"
  echo "    Created $ROOT_DIR/.env — isi HOWTOCODE_API_KEY sebelum run!"
else
  echo "    .env already exists"
fi

echo ""
echo "Selesai! Langkah terakhir:"
echo "  1. Edit $ROOT_DIR/.env dan isi HOWTOCODE_API_KEY"
echo "  2. Jalankan: $ROOT_DIR/launch-assist"
