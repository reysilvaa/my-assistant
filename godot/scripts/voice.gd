class_name Voice
extends RefCounted

const DAEMON_URL := "http://127.0.0.1:5055/tts"
var recording := false
var rec_pid := -1
var rec_wav := "/tmp/waifu_rec.wav"

func start_daemon() -> void:
	var home := OS.get_environment("HOME")
	var py := home + "/.local/share/pipx/venvs/piper-tts/bin/python"
	var daemon_script := ProjectSettings.globalize_path("res://scripts/piper_daemon.py")
	var cmd := "ss -tln | grep -q ':5055 ' || nohup %s %s </dev/null >/dev/null 2>&1 &" % [_sh_quote(py), _sh_quote(daemon_script)]
	OS.create_process("bash", PackedStringArray(["-c", cmd]))

func synthesize_async(tts_text: String, on_done: Callable) -> void:
	if tts_text.strip_edges() == "":
		on_done.call("")
		return
	WorkerThreadPool.add_task(func():
		var out := []
		var code := OS.execute("curl", PackedStringArray(["-fsS", "--max-time", "8", "-X", "POST", "--data-binary", tts_text, DAEMON_URL]), out)
		var wav_path := ("".join(out)).strip_edges()
		if code != 0 or wav_path == "" or not FileAccess.file_exists(wav_path):
			# Fallback to direct piper CLI if daemon still warming up
			wav_path = "/tmp/waifu_tts.wav"
			var home := OS.get_environment("HOME")
			var piper_bin := home + "/.local/bin/piper"
			var model_path := home + "/.local/share/piper-voices/ja_JP-hi_fi_captain-medium.onnx"
			var cmd := "printf '%s' %s | %s --model %s --length-scale 1.08 --noise-scale 0.8 --sentence-silence 0.15 -f %s" % [
				"%s", _sh_quote(tts_text), _sh_quote(piper_bin), _sh_quote(model_path), _sh_quote(wav_path)
			]
			OS.execute("bash", PackedStringArray(["-c", cmd]))
		on_done.call_deferred(wav_path)
	)

func start_record() -> bool:
	rec_pid = OS.create_process("arecord", PackedStringArray(["-q", "-f", "S16_LE", "-r", "16000", "-c", "1", rec_wav]))
	recording = rec_pid != -1
	return recording

func stop_and_transcribe_async(on_done: Callable) -> void:
	recording = false
	if rec_pid != -1:
		OS.execute("kill", PackedStringArray(["-INT", str(rec_pid)]))
		rec_pid = -1
	WorkerThreadPool.add_task(func():
		OS.delay_msec(200)
		var home := OS.get_environment("HOME")
		var whisper_bin := home + "/.local/bin/whisper-cli"
		var model_path := home + "/.local/share/whisper.cpp/models/ggml-base.bin"
		var out := []
		OS.execute(whisper_bin, PackedStringArray(["-m", model_path, "-l", "auto", "-t", "8", "-bo", "1", "-bs", "1", "-np", "--prompt", "Bahasa Indonesia, 日本語", "-nt", "-f", rec_wav]), out)
		var txt := ("".join(out)).strip_edges()
		if txt.contains("[BLANK_AUDIO]"):
			txt = ""
		on_done.call_deferred(txt)
	)

static func _sh_quote(s: String) -> String:
	return "'" + s.replace("'", "'\\''") + "'"
