import sys
from faster_whisper import WhisperModel

if len(sys.argv) < 2:
    sys.exit(1)

wav_path = sys.argv[1]
model = WhisperModel("base", device="cpu", compute_type="int8")
segments, _ = model.transcribe(wav_path, language="id", initial_prompt="Bahasa Indonesia santai")
print(" ".join(s.text.strip() for s in segments).strip())
