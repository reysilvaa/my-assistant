#!/usr/bin/env python3
import glob
import hashlib
import os
import re
import struct
import sys
import threading
import time
import traceback
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from prosody import MOOD_PROSODY, shape_mora_contour

_CORES = os.cpu_count() or 4
CPU_THREADS = max(2, min(4, _CORES // 2 if _CORES >= 4 else _CORES))
os.environ.setdefault("OMP_NUM_THREADS", str(CPU_THREADS))
os.environ.setdefault("OPENBLAS_NUM_THREADS", str(CPU_THREADS))

HOME = os.path.expanduser("~")
CACHE_BASE = os.environ.get("XDG_CACHE_HOME") or os.environ.get("LOCALAPPDATA") or os.path.join(HOME, ".cache")
CACHE_DIR = os.path.join(CACHE_BASE, "anime-assist", "tts")
os.makedirs(CACHE_DIR, exist_ok=True)
try:
    _wavs = sorted(glob.glob(os.path.join(CACHE_DIR, "*.wav")), key=os.path.getmtime)
    _sz = sum(os.path.getsize(p) for p in _wavs)
    while _sz > 30 * 1024 * 1024 and _wavs:
        _p = _wavs.pop(0)
        _sz -= os.path.getsize(_p)
        os.remove(_p)
except OSError:
    pass
SYNTH_LOCK = threading.Lock()

DEFAULT_STYLE = int(os.environ.get("VOICEVOX_STYLE", "0"))  # 0=Metan Sweet
VV_SPEED = float(os.environ.get("VOICEVOX_SPEED", "1.06"))
VV_PITCH = float(os.environ.get("VOICEVOX_PITCH", "0.01"))
VV_INTONATION = float(os.environ.get("VOICEVOX_INTONATION", "1.32"))
PITCH_RATE_MULT = 1.05  # mild youthful formant shift without shrillness
DATA_BASE = os.environ.get("XDG_DATA_HOME") or os.environ.get("LOCALAPPDATA") or os.path.join(HOME, ".local", "share")
VV_ASSETS = os.environ.get("VOICEVOX_ASSETS", os.path.join(DATA_BASE, "voicevox_core", "assets"))

PREWARM_PHRASES = [
    "えへへ！",
    "おいおい！",
    "りょうかいだよ！",
    "ちょっと待ってな！",
    "チェルシーにまかせて！",
    "むっ！",
    "すげー！",
    "やったな！",
]

vv_syn = None
try:
    from voicevox_core.blocking import Onnxruntime, OpenJtalk, Synthesizer, VoiceModelFile
    ort_libs = glob.glob(f"{VV_ASSETS}/onnxruntime/lib/voicevox_onnxruntime*.dll") if os.name == "nt" else glob.glob(f"{VV_ASSETS}/onnxruntime/lib/libvoicevox_onnxruntime.so*")
    dict_dir = f"{VV_ASSETS}/dict/open_jtalk_dic_utf_8-1.11"
    vvm_path = f"{VV_ASSETS}/models/vvms/0.vvm"
    if ort_libs and os.path.isdir(dict_dir) and os.path.isfile(vvm_path):
        vv_syn = Synthesizer(Onnxruntime.load_once(filename=ort_libs[0]), OpenJtalk(dict_dir), cpu_num_threads=CPU_THREADS)
        with VoiceModelFile.open(vvm_path) as m:
            vv_syn.load_voice_model(m)
except Exception:
    traceback.print_exc(file=sys.stderr)
    vv_syn = None

if vv_syn is None:
    import asyncio, io, wave, av, edge_tts
    EDGE_VOICE = os.environ.get("EDGE_TTS_VOICE", "ja-JP-NanamiNeural")

    def _edge_tts_wav(text: str) -> bytes:
        async def _gen() -> bytes:
            comm = edge_tts.Communicate(text, EDGE_VOICE, pitch="+6Hz")
            chunks = []
            async for ch in comm.stream():
                if ch["type"] == "audio":
                    chunks.append(ch["data"])
            return b"".join(chunks)
        mp3_bytes = asyncio.run(_gen())
        out_buf = io.BytesIO()
        with av.open(io.BytesIO(mp3_bytes), format="mp3") as container:
            resampler = av.AudioResampler(format="s16", layout="mono", rate=24000)
            pcm = bytearray()
            for frame in container.decode(audio=0):
                for rf in resampler.resample(frame):
                    pcm.extend(rf.to_ndarray().tobytes())
        with wave.open(out_buf, "wb") as wf:
            wf.setnchannels(1)
            wf.setsampwidth(2)
            wf.setframerate(24000)
            wf.writeframes(pcm)
        return out_buf.getvalue()


def _clean_tts(text: str) -> str:
    text = re.sub(r"[（(][^）)]{1,12}[）)]", "", text)
    text = re.sub(r'[「」『』：:;・A-Za-z0-9_"\'`]+', "", text)
    text = re.sub(r"\s+", "", text).strip()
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


def _split_long_tts(text: str, max_len: int = 52) -> list[str]:
    if len(text) <= max_len:
        return [text]
    parts, s = [], text
    while s:
        if len(s) <= max_len:
            parts.append(s)
            break
        cut = -1
        for sep in ("。", "！", "？", "、", " "):
            idx = s.rfind(sep, 12, max_len + 1)
            if idx != -1:
                cut = idx + 1
                break
        if cut == -1:
            cut = max_len
        parts.append(s[:cut].strip())
        s = s[cut:].strip()
    return [p for p in parts if p]


def _concat_wavs(wavs: list[bytes]) -> bytes:
    if len(wavs) == 1:
        return wavs[0]
    hdr = bytearray(wavs[0][:44])
    pcm = b"".join(w[44:] for w in wavs if len(w) > 44)
    struct.pack_into("<I", hdr, 4, 36 + len(pcm))
    struct.pack_into("<I", hdr, 40, len(pcm))
    return bytes(hdr) + pcm


def _synth_one(text: str, m_style: int, m_speed: float, m_pitch: float, m_into: float, m_vol: float, mood: str) -> bytes:
    with SYNTH_LOCK:
        if vv_syn is not None:
            q = vv_syn.create_audio_query(text, m_style)
            q.speed_scale = m_speed / PITCH_RATE_MULT
            q.pitch_scale = m_pitch
            q.intonation_scale = m_into
            q.volume_scale = m_vol
            q.pre_phoneme_length = 0.05
            q.post_phoneme_length = 0.05
            shape_mora_contour(q, mood)
            raw_wav = vv_syn.synthesis(q, m_style)
            return _shift_wav_rate(raw_wav, PITCH_RATE_MULT)
        return _edge_tts_wav(text)


def synthesize_bytes(text: str, speed: float = VV_SPEED, mood: str = "happy") -> bytes:
    text = _clean_tts(text) or text[:60]
    if mood == "angry" and not text.endswith(("！", "!", "？", "?")):
        text += "！"
    m_style, m_speed, m_pitch, m_into, m_vol = MOOD_PROSODY.get(mood, (DEFAULT_STYLE, speed, VV_PITCH, VV_INTONATION, 1.0))
    chunks = _split_long_tts(text)
    wavs = [_synth_one(c, m_style, m_speed, m_pitch, m_into, m_vol, mood) for c in chunks]
    return _concat_wavs(wavs)


CACHE_TTL_SEC = 7 * 86400
CACHE_SIG = hashlib.md5(f"voicevox:{PITCH_RATE_MULT}:{MOOD_PROSODY!r}".encode()).hexdigest()[:10]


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
    if os.environ.get("VOICEVOX_PREWARM") != "1":
        return
    for phrase in PREWARM_PHRASES:
        p = _cache_path(phrase, VV_SPEED)
        if not os.path.exists(p):
            try:
                wav_bytes = synthesize_bytes(phrase, VV_SPEED)
                with open(p, "wb") as f:
                    f.write(wav_bytes)
            except Exception:
                pass


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        if self.headers.get("Origin"):
            self.send_response(403)
            self.end_headers()
            return
        tok = os.environ.get("SYSD_TOKEN", "")
        if tok and self.headers.get("Authorization") != f"Bearer {tok}":
            self.send_response(401)
            self.end_headers()
            return
        try:
            n = max(0, min(int(self.headers.get("Content-Length", "0")), 4096))
        except ValueError:
            n = 0
        text = self.rfile.read(n).decode("utf-8", errors="ignore").strip()
        if not text:
            self.send_response(400)
            self.end_headers()
            return
        qs = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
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
                wav_bytes = synthesize_bytes(text, speed, mood)
                tmp = f"{wav_path}.{threading.get_ident()}.tmp"
                with open(tmp, "wb") as f:
                    f.write(wav_bytes)
                os.replace(tmp, wav_path)
                wavs = glob.glob(os.path.join(CACHE_DIR, "*.wav"))
                if len(wavs) > 400:
                    wavs.sort(key=os.path.getmtime)
                    for old in wavs[:-399]:
                        try:
                            os.remove(old)
                        except OSError:
                            pass
        except Exception:
            traceback.print_exc(file=sys.stderr)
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
    port = int(os.environ.get("TTS_PORT", "5055"))
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
