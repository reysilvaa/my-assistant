#!/usr/bin/env python3
import array
import collections
import ctypes
import math
import os
import shutil
import signal
import subprocess
import sys
import threading
import time
import wave

RATE = 16000
CHUNK_MS = 50
CHUNK_SAMPLES = RATE * CHUNK_MS // 1000
CHUNK_BYTES = CHUNK_SAMPLES * 2

PRE_ROLL_CHUNKS = 6       # 300ms pre-roll
START_CHUNKS = 3          # 150ms sustained voice to start
END_SILENCE_CHUNKS = 22   # 1.1s silence to finish utterance
MIN_SPEECH_CHUNKS = 9     # 0.45s minimum utterance
MAX_SPEECH_CHUNKS = 300   # 15s max utterance

MIN_THRESH = float(os.environ.get("WAIFU_VAD_THRESHOLD", "650"))
IGNORE_SPEAKER = os.environ.get("WAIFU_VAD_IGNORE_SPEAKER", "1") != "0"
SPK_ACTIVE_THRESH = float(os.environ.get("WAIFU_VAD_SPK_THRESH", "150"))
SPK_HOLD_SEC = 0.45

PAUSE_FLAG = "/tmp/waifu_vad_pause"
SPEAKING_FLAG = "/tmp/waifu_vad_speaking"
READY_WAV = "/tmp/waifu_vad_ready.wav"
TMP_WAV = "/tmp/waifu_vad_tmp.wav"

running = True
rec_proc = None
mon_proc = None
last_spk_time = 0.0


def set_pdeathsig() -> None:
    try:
        ctypes.CDLL("libc.so.6").prctl(1, signal.SIGTERM)
    except Exception:
        pass


def cleanup(*_args) -> None:
    global running, rec_proc, mon_proc
    running = False
    for proc in (rec_proc, mon_proc):
        if proc is not None and proc.poll() is None:
            try:
                proc.terminate()
                proc.wait(timeout=1.0)
            except Exception:
                try:
                    proc.kill()
                except Exception:
                    pass
    for p in (SPEAKING_FLAG, TMP_WAV):
        try:
            os.remove(p)
        except OSError:
            pass


def monitor_speaker_loop() -> None:
    global mon_proc, last_spk_time
    cmd = [
        "parec", "-d", "@DEFAULT_MONITOR@", "--latency-msec=50",
        "--raw", "--format=s16le", f"--rate={RATE}", "--channels=1",
    ]
    while running:
        try:
            mon_proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        except OSError:
            return
        assert mon_proc.stdout is not None
        while running:
            data = read_exact(mon_proc.stdout, CHUNK_BYTES)
            if len(data) < CHUNK_BYTES:
                break
            if chunk_rms(data) >= SPK_ACTIVE_THRESH:
                last_spk_time = time.monotonic()
        if mon_proc.poll() is None:
            mon_proc.terminate()
            try:
                mon_proc.wait(timeout=1.0)
            except Exception:
                mon_proc.kill()
        if running:
            time.sleep(1.0)


def set_speaking(active: bool) -> None:
    if active:
        try:
            open(SPEAKING_FLAG, "wb").close()
        except OSError:
            pass
    else:
        try:
            os.remove(SPEAKING_FLAG)
        except OSError:
            pass


def chunk_rms(data: bytes) -> float:
    samples = array.array("h")
    samples.frombytes(data)
    if sys.byteorder != "little":
        samples.byteswap()
    n = len(samples)
    if n == 0:
        return 0.0
    total = 0.0
    for s in samples:
        total += s * s
    return math.sqrt(total / n)


def save_wav(chunks: list[bytes]) -> None:
    with wave.open(TMP_WAV, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(RATE)
        wf.writeframes(b"".join(chunks))
    os.replace(TMP_WAV, READY_WAV)


def read_exact(stream, n: int) -> bytes:
    buf = bytearray()
    while len(buf) < n and running:
        part = stream.read(n - len(buf))
        if not part:
            return b""
        buf.extend(part)
    return bytes(buf)


def main() -> None:
    global rec_proc
    set_pdeathsig()
    signal.signal(signal.SIGTERM, cleanup)
    signal.signal(signal.SIGINT, cleanup)
    set_speaking(False)

    has_parec = shutil.which("parec") is not None
    if IGNORE_SPEAKER and has_parec:
        threading.Thread(target=monitor_speaker_loop, daemon=True).start()

    mic_cmd = (
        [
            "parec", "-d", "@DEFAULT_SOURCE@", "--latency-msec=50",
            "--raw", "--format=s16le", f"--rate={RATE}", "--channels=1",
        ]
        if has_parec
        else ["arecord", "-q", "-t", "raw", "-f", "S16_LE", "-r", str(RATE), "-c", "1"]
    )

    noise_floor = 250.0
    pre_roll: collections.deque[bytes] = collections.deque(maxlen=PRE_ROLL_CHUNKS)
    frames: list[bytes] = []
    speaking = False
    above_cnt = 0
    silence_cnt = 0

    while running:
        rec_proc = subprocess.Popen(
            mic_cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
        )
        assert rec_proc.stdout is not None

        while running:
            data = read_exact(rec_proc.stdout, CHUNK_BYTES)
            if len(data) < CHUNK_BYTES:
                break

            spk_busy = IGNORE_SPEAKER and (time.monotonic() - last_spk_time) < SPK_HOLD_SEC
            if spk_busy or os.path.exists(PAUSE_FLAG):
                if speaking:
                    speaking = False
                    set_speaking(False)
                frames.clear()
                pre_roll.clear()
                above_cnt = 0
                silence_cnt = 0
                continue

            rms = chunk_rms(data)
            start_th = max(MIN_THRESH, noise_floor * 2.8)
            keep_th = max(MIN_THRESH * 0.7, noise_floor * 1.8)

            if not speaking:
                pre_roll.append(data)
                if rms >= start_th:
                    above_cnt += 1
                    if above_cnt >= START_CHUNKS:
                        speaking = True
                        set_speaking(True)
                        frames = list(pre_roll)
                        silence_cnt = 0
                else:
                    above_cnt = 0
                    noise_floor = max(80.0, min(2000.0, noise_floor * 0.95 + rms * 0.05))
            else:
                frames.append(data)
                if rms >= keep_th:
                    silence_cnt = 0
                else:
                    silence_cnt += 1

                if silence_cnt >= END_SILENCE_CHUNKS or len(frames) >= MAX_SPEECH_CHUNKS:
                    speaking = False
                    set_speaking(False)
                    # Trim trailing silence except a tiny 200ms tail
                    trim = max(0, silence_cnt - 4)
                    speech_frames = frames[:-trim] if trim > 0 and trim < len(frames) else frames
                    if len(speech_frames) >= MIN_SPEECH_CHUNKS:
                        save_wav(speech_frames)
                    frames = []
                    pre_roll.clear()
                    above_cnt = 0
                    silence_cnt = 0

        if rec_proc.poll() is None:
            rec_proc.terminate()
            try:
                rec_proc.wait(timeout=1.0)
            except Exception:
                rec_proc.kill()
        if running:
            time.sleep(1.0)

    cleanup()


if __name__ == "__main__":
    main()
