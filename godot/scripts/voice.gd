class_name Voice
extends RefCounted

const DAEMON_URL := "http://127.0.0.1:5055/tts"
const VAD_PAUSE_FLAG := "/tmp/waifu_vad_pause"
const VAD_SPEAKING_FLAG := "/tmp/waifu_vad_speaking"
const VAD_READY_WAV := "/tmp/waifu_vad_ready.wav"
const VAD_WORK_WAV := "/tmp/waifu_vad_work.wav"

var recording := false
var auto_listen := false
var vad_speaking := false
var vad_paused := false
var vad_pid := -1
var rec_pid := -1
var rec_wav := "/tmp/waifu_rec.wav"

func start_daemon() -> void:
	var home := OS.get_environment("HOME")
	var vv_py := home + "/.local/share/voicevox_core/venv/bin/python"
	var py := vv_py if FileAccess.file_exists(vv_py) else home + "/.local/share/pipx/venvs/piper-tts/bin/python"
	var daemon_script := ProjectSettings.globalize_path("res://scripts/piper_daemon.py")
	var cmd := "ss -tln | grep -q ':5055 ' || nohup %s %s </dev/null >/dev/null 2>&1 &" % [_sh_quote(py), _sh_quote(daemon_script)]
	OS.create_process("bash", PackedStringArray(["-c", cmd]))

func synthesize_async(tts_text: String, on_done: Callable, style_id := 2) -> void:
	if tts_text.strip_edges() == "":
		on_done.call("")
		return
	var url := "%s?style=%d" % [DAEMON_URL, style_id]
	WorkerThreadPool.add_task(func():
		var out := []
		var code := OS.execute("curl", PackedStringArray(["-fsS", "--max-time", "20", "-X", "POST", "--data-binary", tts_text, url]), out)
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
	transcribe_async(rec_wav, on_done, 200)

func transcribe_async(wav_path: String, on_done: Callable, delay_ms := 0) -> void:
	WorkerThreadPool.add_task(func():
		if delay_ms > 0:
			OS.delay_msec(delay_ms)
		var home := OS.get_environment("HOME")
		var whisper_bin := home + "/.local/bin/whisper-cli"
		var model_path := home + "/.local/share/whisper.cpp/models/ggml-base.bin"
		var out := []
		OS.execute(whisper_bin, PackedStringArray(["-m", model_path, "-l", "auto", "-t", "4", "-bo", "1", "-bs", "1", "-np", "--prompt", "Bahasa Indonesia, 日本語", "-nt", "-f", wav_path]), out)
		var txt := _clean_transcript("".join(out))
		on_done.call_deferred(txt)
	)

func start_auto_listen() -> bool:
	if auto_listen and vad_pid != -1:
		return true
	_rm(VAD_READY_WAV)
	_rm(VAD_SPEAKING_FLAG)
	_rm(VAD_PAUSE_FLAG)
	vad_paused = false
	vad_speaking = false
	var script_path := ProjectSettings.globalize_path("res://scripts/vad_listen.py")
	vad_pid = OS.create_process("python3", PackedStringArray([script_path]))
	auto_listen = vad_pid != -1
	return auto_listen

func stop_auto_listen() -> void:
	auto_listen = false
	vad_speaking = false
	recording = false
	if vad_pid != -1:
		OS.execute("kill", PackedStringArray(["-TERM", str(vad_pid)]))
		vad_pid = -1
	_rm(VAD_PAUSE_FLAG)
	_rm(VAD_SPEAKING_FLAG)
	_rm(VAD_READY_WAV)
	vad_paused = false

func set_vad_paused(paused: bool) -> void:
	if not auto_listen or paused == vad_paused:
		return
	vad_paused = paused
	if paused:
		var f := FileAccess.open(VAD_PAUSE_FLAG, FileAccess.WRITE)
		if f:
			f.close()
		vad_speaking = false
		recording = false
	else:
		_rm(VAD_PAUSE_FLAG)

func poll_vad(on_wav_ready: Callable) -> void:
	if not auto_listen:
		return
	vad_speaking = not vad_paused and FileAccess.file_exists(VAD_SPEAKING_FLAG)
	recording = vad_speaking
	if not vad_paused and FileAccess.file_exists(VAD_READY_WAV):
		_rm(VAD_WORK_WAV)
		if DirAccess.rename_absolute(VAD_READY_WAV, VAD_WORK_WAV) == OK:
			vad_speaking = false
			recording = false
			on_wav_ready.call(VAD_WORK_WAV)

static var _tag_rx: RegEx
static var _alpha_rx: RegEx

static func _clean_transcript(raw: String) -> String:
	var txt := raw.strip_edges()
	if txt == "" or txt.contains("[BLANK_AUDIO]"):
		return ""
	if _tag_rx == null:
		_tag_rx = RegEx.new()
		_tag_rx.compile("^(\\s*[\\[\\(][^\\]\\)]+[\\]\\)]\\s*)+$")
		_alpha_rx = RegEx.new()
		_alpha_rx.compile("[\\p{L}\\p{N}]")
	if _tag_rx.search(txt) != null:
		return ""
	if _alpha_rx.search_all(txt).size() < 2:
		return ""
	return txt

static func _rm(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)

static func _sh_quote(s: String) -> String:
	return "'" + s.replace("'", "'\\''") + "'"
