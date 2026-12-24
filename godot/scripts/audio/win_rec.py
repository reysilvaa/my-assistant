import sys
import os
import time
import wave
import sounddevice as sd

if len(sys.argv) < 2:
    sys.exit(1)

out_wav = sys.argv[1]
stop_file = out_wav + ".stop"
if os.path.exists(stop_file):
    os.remove(stop_file)

frames = []

def callback(indata, frame_count, time_info, status):
    frames.append(indata.copy())

with sd.InputStream(samplerate=16000, channels=1, dtype="int16", callback=callback):
    while not os.path.exists(stop_file):
        time.sleep(0.05)

with wave.open(out_wav, "wb") as wf:
    wf.setnchannels(1)
    wf.setsampwidth(2)
    wf.setframerate(16000)
    for f in frames:
        wf.writeframes(f.tobytes())

if os.path.exists(stop_file):
    os.remove(stop_file)
