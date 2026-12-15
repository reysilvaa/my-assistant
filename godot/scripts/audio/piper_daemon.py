#!/usr/bin/env python3
import glob
import hashlib
import io
import os
import re
import struct
import threading
import time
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
PITCH_RATE_MULT = 1.10  # natural child formant shift without chipmunk shrillness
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


# Shikoku Metan (0.vvm): 0=Sweet, 2=Normal, 4=Sexy, 6=Tsuntsun
# Tuple: (style_id, speed_scale, pitch_scale, intonation_scale, volume_scale)
MOOD_PROSODY = {
    "happy":     (2, 1.04,  0.04, 1.50, 1.10),  # Ceria / Genki
    "cute":      (0, 0.96,  0.05, 1.32, 1.00),  # Manja / Imut (Kawaii)
    "tease":     (2, 0.98,  0.03, 1.45, 1.05),  # Sombong / Mengejek (Mesugaki)
    "shy":       (0, 1.02,  0.03, 1.38, 1.00),  # Malu-malu (Tsundere / Dere)
    "plead":     (0, 0.86,  0.03, 1.20, 0.88),  # Merengek / Memohon
    "angry":     (6, 1.12,  0.04, 1.50, 1.28),  # Meledak / Membentak
    "surprised": (6, 1.14,  0.06, 1.65, 1.18),  # Kaget / Panik
    "sad":       (0, 0.80, -0.03, 0.62, 0.84),  # Murung / Kecewa / Menahan Tangis
    "scared":    (0, 0.88,  0.02, 0.90, 0.84),  # Takut / Cemas
    "sleepy":    (0, 0.78, -0.04, 0.50, 0.82),  # Mengantuk / Malas
    "flat":      (2, 0.95, -0.02, 0.25, 0.90),  # Datar / Robotik (Kuudere)
    "serious":   (4, 0.92, -0.05, 0.95, 1.05),  # Serius / Berwibawa
    "whisper":   (4, 0.92,  0.00, 0.60, 0.68),  # Berbisik / Rahasia
    "cynical":   (6, 0.88, -0.01, 0.82, 0.85),  # Sinis / Jijik
    "relaxed":   (0, 0.88, -0.02, 1.15, 0.95),  # Santai / Hangat
}


def _shape_mora_contour(q, mood: str) -> None:
    phrases = getattr(q, "accent_phrases", None)
    if not phrases:
        return
    last_moras = [m for m in phrases[-1].moras if getattr(m, "pitch", 0.0) > 0.0]
    if mood == "angry":
        for ap in phrases:
            moras = [m for m in ap.moras if getattr(m, "pitch", 0.0) > 0.0]
            if len(moras) >= 2:
                moras[0].pitch *= 1.06
                moras[-1].pitch *= 0.88
    elif mood == "sad":
        if hasattr(q, "pause_length_scale"):
            q.pause_length_scale = 1.25
        tail = last_moras[-3:]
        for m, sc in zip(tail, [0.96, 0.91, 0.85][-len(tail):]):
            m.pitch *= sc
        if last_moras and getattr(last_moras[-1], "vowel_length", 0.0) > 0.0:
            last_moras[-1].vowel_length *= 1.30
    elif mood == "plead":
        if len(last_moras) >= 2:
            last_moras[len(last_moras) // 2].pitch *= 0.95
        if last_moras:
            last_moras[-1].pitch *= 1.05
            if getattr(last_moras[-1], "vowel_length", 0.0) > 0.0:
                last_moras[-1].vowel_length *= 1.50
    elif mood == "happy":
        if last_moras:
            last_moras[-1].pitch *= 1.04
    elif mood == "cute":
        if last_moras and getattr(last_moras[-1], "vowel_length", 0.0) > 0.0:
            last_moras[-1].vowel_length *= 1.35
    elif mood == "tease":
        for ap in phrases:
            moras = [m for m in ap.moras if getattr(m, "pitch", 0.0) > 0.0]
            if len(moras) >= 3:
                moras[len(moras) // 2].pitch *= 1.06
    elif mood == "scared":
        if hasattr(q, "pause_length_scale"):
            q.pause_length_scale = 1.20
        if last_moras:
            last_moras[-1].pitch *= 1.03
    elif mood == "sleepy":
        if hasattr(q, "pause_length_scale"):
            q.pause_length_scale = 1.30
        if last_moras:
            last_moras[-1].pitch *= 0.92
            if getattr(last_moras[-1], "vowel_length", 0.0) > 0.0:
                last_moras[-1].vowel_length *= 1.60
    elif mood in ("serious", "cynical"):
        tail = last_moras[-2:]
        for m, sc in zip(tail, [0.93, 0.86][-len(tail):]):
            m.pitch *= sc


def synthesize_bytes(text: str, style_id: int, speed: float = VV_SPEED, mood: str = "happy") -> bytes:
    if BACKEND == "voicevox" and vv_syn is not None:
        text = _clean_tts(text) or text[:60]
        if mood == "angry" and not text.endswith(("！", "!", "？", "?")):
            text += "！"
        m_style, m_speed, m_pitch, m_into, m_vol = MOOD_PROSODY.get(mood, (DEFAULT_STYLE, speed, VV_PITCH, VV_INTONATION, 1.0))
        with SYNTH_LOCK:
            q = vv_syn.create_audio_query(text, m_style)
            q.speed_scale = m_speed / PITCH_RATE_MULT
            q.pitch_scale = m_pitch
            q.intonation_scale = m_into
            q.volume_scale = m_vol
            q.pre_phoneme_length = 0.02
            q.post_phoneme_length = 0.04
            _shape_mora_contour(q, mood)
            raw_wav = vv_syn.synthesis(q, m_style)
        return _shift_wav_rate(raw_wav, PITCH_RATE_MULT)
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wf:
        piper_voice.synthesize_wav(text, wf, syn_config=piper_cfg)
    return buf.getvalue()


CACHE_TTL_SEC = 7 * 86400
CACHE_SIG = hashlib.md5(f"{BACKEND}:{PITCH_RATE_MULT}:{MOOD_PROSODY!r}".encode()).hexdigest()[:10]


def _init_cache() -> None:
    ver_file = os.path.join(CACHE_DIR, ".ver")
    old_ver = ""
    if os.path.isfile(ver_file):
        try:
            with open(ver_file, "r", encoding="utf-8") as f:
                old_ver = f.read().strip()
        except OSError:
            pass
    cutoff = time.time() - CACHE_TTL_SEC
    wipe_all = old_ver != CACHE_SIG
    for p in glob.glob(os.path.join(CACHE_DIR, "*.wav")):
        try:
            if wipe_all or os.path.getmtime(p) < cutoff:
                os.remove(p)
        except OSError:
            pass
    if wipe_all:
        try:
            with open(ver_file, "w", encoding="utf-8") as f:
                f.write(CACHE_SIG)
        except OSError:
            pass


def _cache_path(text: str, speed: float, mood: str = "happy") -> str:
    key = f"{CACHE_SIG}:{mood}:{speed:.2f}:{text}"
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
        mood = qs.get("mood", ["happy"])[0].strip().lower()
        if mood not in MOOD_PROSODY:
            mood = "happy"
        wav_path = _cache_path(text, speed, mood)
        try:
            if not os.path.exists(wav_path):
                wav_bytes = synthesize_bytes(text, style_id, speed, mood)
                with open(wav_path, "wb") as f:
                    f.write(wav_bytes)
                wavs = glob.glob(os.path.join(CACHE_DIR, "*.wav"))
                if len(wavs) > 400:
                    wavs.sort(key=os.path.getmtime)
                    for old in wavs[:-399]:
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
    _init_cache()
    threading.Thread(target=_prewarm, daemon=True).start()
    ThreadingHTTPServer(("127.0.0.1", 5055), Handler).serve_forever()
