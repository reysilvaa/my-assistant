#!/usr/bin/env python3
import hashlib
import io
import os
import wave

os.environ.setdefault("OMP_NUM_THREADS", "2")
os.environ.setdefault("OPENBLAS_NUM_THREADS", "2")

from http.server import BaseHTTPRequestHandler, HTTPServer
from piper import PiperVoice, SynthesisConfig

HOME = os.path.expanduser("~")
MODEL = os.environ.get("PIPER_MODEL", f"{HOME}/.local/share/piper-voices/ja_JP-hi_fi_captain-medium.onnx")
CACHE_DIR = "/tmp/waifu_tts_cache"
os.makedirs(CACHE_DIR, exist_ok=True)

voice = PiperVoice.load(MODEL)
syn_cfg = SynthesisConfig(length_scale=1.08, noise_scale=0.8, sentence_silence=0.15)


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        n = min(int(self.headers.get("Content-Length", "0")), 4096)
        text = self.rfile.read(n).decode("utf-8", errors="ignore").strip()
        if not text:
            self.send_response(400)
            self.end_headers()
            return
        h = hashlib.md5(text.encode("utf-8")).hexdigest()
        wav_path = f"{CACHE_DIR}/{h}.wav"
        try:
            if not os.path.exists(wav_path):
                # Cap cache to 50 WAV files
                files = sorted(
                    (os.path.join(CACHE_DIR, f) for f in os.listdir(CACHE_DIR)),
                    key=os.path.getmtime,
                )
                for old in files[:-49]:
                    try:
                        os.remove(old)
                    except OSError:
                        pass
                buf = io.BytesIO()
                with wave.open(buf, "wb") as wf:
                    voice.synthesize_wav(text, wf, syn_config=syn_cfg)
                with open(wav_path, "wb") as f:
                    f.write(buf.getvalue())
        except Exception:
            self.send_response(500)
            self.end_headers()
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.end_headers()
        self.wfile.write(wav_path.encode("utf-8"))

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    HTTPServer(("127.0.0.1", 5055), Handler).serve_forever()
