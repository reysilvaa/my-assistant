class_name Voice
extends RefCounted

const AppLogger := preload("res://scripts/core/logger.gd")

const DAEMON_URL := "http://127.0.0.1:5055/tts"

static func _run_dir() -> String:
	var d := OS.get_environment("XDG_RUNTIME_DIR")
	return d if d != "" else "/tmp"

var ptt_trigger_file := _run_dir().path_join("waifu_ptt_trigger")
var recording := false
var rec_pid := -1
var rec_wav := _run_dir().path_join("waifu_rec.wav")
var _ptt_accum := 0.0

func poll_ptt(delta: float, on_trigger: Callable) -> void:
	_ptt_accum += delta
	if _ptt_accum < 0.12:
		return
	_ptt_accum = 0.0
	if FileAccess.file_exists(ptt_trigger_file):
		DirAccess.remove_absolute(ptt_trigger_file)
		on_trigger.call()

func start_daemon() -> void:
	var home := OS.get_environment("HOME")
	var vv_py := home + "/.local/share/voicevox_core/venv/bin/python"
	var py := vv_py if FileAccess.file_exists(vv_py) else home + "/.local/share/pipx/venvs/piper-tts/bin/python"
	var daemon_script := ProjectSettings.globalize_path("res://scripts/audio/piper_daemon.py")
	var cmd := "pgrep -f '[p]iper_daemon.py' >/dev/null || ss -tln | grep -q ':5055 ' || nohup nice -n 15 %s %s </dev/null >/dev/null 2>&1 &" % [_sh_quote(py), _sh_quote(daemon_script)]
	OS.create_process("bash", PackedStringArray(["-c", cmd]))

func synthesize_async(tts_text: String, on_done: Callable, style_id := 0, speed := 0.94, mood := "happy") -> void:
	if tts_text.strip_edges() == "":
		on_done.call("")
		return
	var t0 := Time.get_ticks_msec()
	AppLogger.write("TTS", "req style=%d speed=%.2f mood=%s text=%s" % [style_id, speed, mood, tts_text.replace("\n", " ")])
	var url := "%s?style=%d&speed=%.2f&mood=%s" % [DAEMON_URL, style_id, speed, mood.uri_encode()]
	WorkerThreadPool.add_task(func():
		var out := []
		var code := OS.execute("curl", PackedStringArray(["-fsS", "--max-time", "20", "-X", "POST", "--data-binary", tts_text, url]), out)
		var wav_path := ("".join(out)).strip_edges()
		if code != 0 or wav_path == "" or not FileAccess.file_exists(wav_path):
			wav_path = ""
		var dt := Time.get_ticks_msec() - t0
		AppLogger.write("TTS", "done ok=%s ms=%d wav=%s" % [str(wav_path != ""), dt, wav_path])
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
		OS.execute(whisper_bin, PackedStringArray(["-m", model_path, "-l", "id", "-t", "4", "-bo", "1", "-bs", "1", "-np", "--prompt", "Bahasa Indonesia santai", "-nt", "-f", wav_path]), out)
		var txt := _clean_transcript("".join(out))
		on_done.call_deferred(txt)
	)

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

static func _sh_quote(s: String) -> String:
	return "'" + s.replace("'", "'\\''") + "'"
