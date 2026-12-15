#!/usr/bin/env python3
import glob
import hashlib
import io
import os
import re
import struct
import threading
import urllib.parse
import wave
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

_CORES = os.cpu_count() or 4
CPU_THREADS = 2 if _CORES <= 4 else (3 if _CORES <= 8 else 4)
os.environ.setdefault("OMP_NUM_THREADS", str(CPU_THREADS))
os.environ.setdefault("OPENBLAS_NUM_THREADS", str(CPU_THREADS))
try:
    os.nice(10)
except OSError:
    pass

HOME = os.path.expanduser("~")
CACHE_DIR = os.path.join(HOME, ".cache", "anime-assist", "tts")
os.makedirs(CACHE_DIR, exist_ok=True)
SYNTH_LOCK = threading.Lock()

DEFAULT_STYLE = int(os.environ.get("VOICEVOX_STYLE", "0"))  # 0=Metan Sweet
VV_SPEED = float(os.environ.get("VOICEVOX_SPEED", "0.94"))
VV_PITCH = float(os.environ.get("VOICEVOX_PITCH", "0.0"))
VV_INTONATION = float(os.environ.get("VOICEVOX_INTONATION", "1.60"))
PITCH_RATE_MULT = 1.16  # +2.6st & +16% formants via zero-cost WAV header rate shift
VV_ASSETS = os.environ.get("VOICEVOX_ASSETS", f"{HOME}/.local/share/voicevox_core/assets")

PREWARM_PHRASES = [
    "えへへ！",
    "おいおい！",
    "了解だぞ！",
    "ちょっと待ってな！",
    "オイラに任せろ！",
    "むっ！",
    "すげー！",
    "やったな！",
]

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
        vv_syn = Synthesizer(ort, ojt, cpu_num_threads=CPU_THREADS)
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


def _clean_tts(text: str) -> str:
    text = re.sub(r"[（(][^）)]{1,12}[）)]", "", text)
    text = re.sub(r'[「」『』：:;・A-Za-z0-9_"\'`]+', " ", text)
    text = re.sub(r"\s+", " ", text).strip()
    return text[:180]


def _shift_wav_rate(raw_wav: bytes, mult: float) -> bytes:
    if len(raw_wav) < 44 or raw_wav[:4] != b"RIFF" or raw_wav[8:12] != b"WAVE":
        return raw_wav
    buf = bytearray(raw_wav)
    channels = struct.unpack_from("<H", buf, 22)[0]
    sr = struct.unpack_from("<I", buf, 24)[0]
    bits = struct.unpack_from("<H", buf, 34)[0]
    new_sr = int(round(sr * mult))
    byte_rate = new_sr * channels * (bits // 8)
    struct.pack_into("<I", buf, 24, new_sr)
    struct.pack_into("<I", buf, 28, byte_rate)
    return bytes(buf)


def synthesize_bytes(text: str, style_id: int, speed: float = VV_SPEED) -> bytes:
    if BACKEND == "voicevox" and vv_syn is not None:
        text = _clean_tts(text) or text[:60]
        with SYNTH_LOCK:
            q = vv_syn.create_audio_query(text, DEFAULT_STYLE)
            q.speed_scale = speed
            q.pitch_scale = VV_PITCH
            q.intonation_scale = VV_INTONATION
            q.pre_phoneme_length = 0.02
            q.post_phoneme_length = 0.04
            raw_wav = vv_syn.synthesis(q, DEFAULT_STYLE)
        return _shift_wav_rate(raw_wav, PITCH_RATE_MULT)
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wf:
        piper_voice.synthesize_wav(text, wf, syn_config=piper_cfg)
    return buf.getvalue()


def _cache_path(text: str, speed: float) -> str:
    key = f"{BACKEND}:paimon_v4:{DEFAULT_STYLE}:{speed:.2f}:{VV_PITCH}:{VV_INTONATION}:{text}"
    h = hashlib.md5(key.encode("utf-8")).hexdigest()
    return os.path.join(CACHE_DIR, f"{h}.wav")


def _prewarm() -> None:
    if BACKEND != "voicevox" or vv_syn is None or os.environ.get("VOICEVOX_PREWARM") != "1":
        return
    for phrase in PREWARM_PHRASES:
        p = _cache_path(phrase, VV_SPEED)
        if not os.path.exists(p):
            try:
                wav_bytes = synthesize_bytes(phrase, DEFAULT_STYLE, VV_SPEED)
                with open(p, "wb") as f:
                    f.write(wav_bytes)
            except Exception:
                pass


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        n = min(int(self.headers.get("Content-Length", "0")), 4096)
        text = self.rfile.read(n).decode("utf-8", errors="ignore").strip()
        if not text:
            self.send_response(400)
            self.end_headers()
            return
        qs = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
        style_id = DEFAULT_STYLE
        try:
            speed = max(0.7, min(1.5, float(qs.get("speed", [str(VV_SPEED)])[0])))
        except ValueError:
            speed = VV_SPEED
        wav_path = _cache_path(text, speed)
        try:
            if not os.path.exists(wav_path):
                wav_bytes = synthesize_bytes(text, style_id, speed)
                with open(wav_path, "wb") as f:
                    f.write(wav_bytes)
                entries = os.listdir(CACHE_DIR)
                if len(entries) > 400:
                    files = sorted((os.path.join(CACHE_DIR, f) for f in entries), key=os.path.getmtime)
                    for old in files[:-399]:
                        try:
                            os.remove(old)
                        except OSError:
                            pass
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
    threading.Thread(target=_prewarm, daemon=True).start()
    ThreadingHTTPServer(("127.0.0.1", 5055), Handler).serve_forever()
