#!/usr/bin/env python3
import glob
import hashlib
import io
import os
import subprocess
import urllib.parse
import wave
from http.server import BaseHTTPRequestHandler, HTTPServer

os.environ.setdefault("OMP_NUM_THREADS", "2")
os.environ.setdefault("OPENBLAS_NUM_THREADS", "2")

HOME = os.path.expanduser("~")
CACHE_DIR = "/tmp/waifu_tts_cache"
os.makedirs(CACHE_DIR, exist_ok=True)

DEFAULT_STYLE = int(os.environ.get("VOICEVOX_STYLE", "0"))  # 0=Metan Sweet, 2=Normal, 6=Tsun, 4=Sexy
VV_SPEED = float(os.environ.get("VOICEVOX_SPEED", "0.94"))
VV_PITCH = float(os.environ.get("VOICEVOX_PITCH", "0.0"))
VV_INTONATION = float(os.environ.get("VOICEVOX_INTONATION", "1.60"))
# Shift pitch (~+2.6st) & formants (+16%) via asetrate only (no atempo WSOLA echo/double-voice);
# VV_SPEED=0.94 * 1.16 = 1.09x net lively pace + crisp 3.5kHz sparkle.
PAIMON_AF = "asetrate=24000*1.16,aresample=24000,highpass=f=140,treble=g=3.5:f=3500"
VV_ASSETS = os.environ.get("VOICEVOX_ASSETS", f"{HOME}/.local/share/voicevox_core/assets")

BACKEND = "piper"
vv_syn = None
piper_voice = None
piper_cfg = None

try:
    from voicevox_core.blocking import Onnxruntime, OpenJtalk, Synthesizer, VoiceModelFile

    ort_libs = glob.glob(f"{VV_ASSETS}/onnxruntime/lib/libvoicevox_onnxruntime.so*")
    dict_dir = f"{VV_ASSETS}/dict/open_jtalk_dic_utf_8-1.11"
    vvm_path = f"{VV_ASSETS}/models/vvms/0.vvm"
    if ort_libs and os.path.isdir(dict_dir) and os.path.isfile(vvm_path):
        ort = Onnxruntime.load_once(filename=ort_libs[0])
        ojt = OpenJtalk(dict_dir)
        vv_syn = Synthesizer(ort, ojt, cpu_num_threads=2)
        with VoiceModelFile.open(vvm_path) as m:
            vv_syn.load_voice_model(m)
        BACKEND = "voicevox"
except Exception:
    BACKEND = "piper"

if BACKEND == "piper":
    from piper import PiperVoice, SynthesisConfig

    MODEL = os.environ.get("PIPER_MODEL", f"{HOME}/.local/share/piper-voices/ja_JP-hi_fi_captain-medium.onnx")
    piper_voice = PiperVoice.load(MODEL)
    piper_cfg = SynthesisConfig(length_scale=1.08, noise_scale=0.8, sentence_silence=0.15)


def synthesize_bytes(text: str, style_id: int) -> bytes:
    if BACKEND == "voicevox" and vv_syn is not None:
        q = vv_syn.create_audio_query(text, style_id)
        q.speed_scale = VV_SPEED
        q.pitch_scale = VV_PITCH
        q.intonation_scale = VV_INTONATION
        raw_wav = vv_syn.synthesis(q, style_id)
        try:
            proc = subprocess.run(
                ["ffmpeg", "-y", "-f", "wav", "-i", "pipe:0", "-af", PAIMON_AF, "-f", "wav", "pipe:1"],
                input=raw_wav,
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                timeout=6,
                check=True,
            )
            if proc.stdout:
                return proc.stdout
        except Exception:
            pass
        return raw_wav
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wf:
        piper_voice.synthesize_wav(text, wf, syn_config=piper_cfg)
    return buf.getvalue()


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        n = min(int(self.headers.get("Content-Length", "0")), 4096)
        text = self.rfile.read(n).decode("utf-8", errors="ignore").strip()
        if not text:
            self.send_response(400)
            self.end_headers()
            return
        qs = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
        try:
            style_id = int(qs.get("style", [str(DEFAULT_STYLE)])[0])
        except ValueError:
            style_id = DEFAULT_STYLE
        key = f"{BACKEND}:paimon_v3:{style_id}:{VV_SPEED}:{VV_PITCH}:{VV_INTONATION}:{text}"
        h = hashlib.md5(key.encode("utf-8")).hexdigest()
        wav_path = f"{CACHE_DIR}/{h}.wav"
        try:
            if not os.path.exists(wav_path):
                files = sorted(
                    (os.path.join(CACHE_DIR, f) for f in os.listdir(CACHE_DIR)),
                    key=os.path.getmtime,
                )
                for old in files[:-49]:
                    try:
                        os.remove(old)
                    except OSError:
                        pass
                wav_bytes = synthesize_bytes(text, style_id)
                with open(wav_path, "wb") as f:
                    f.write(wav_bytes)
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
