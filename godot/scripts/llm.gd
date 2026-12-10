class_name LLMClient
extends RefCounted

const API_URL := "https://api.rdhx.tech/v1/chat/completions"
const FALLBACK_PROMPT := "You are a desktop anime assistant. Reply in 1 line: CASUAL_INDONESIAN | NATURAL_JAPANESE"

static func _root_dir() -> String:
	return ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()

var http: HTTPRequest
var memory: MemoryStore
var models := ["mercury-3", "minimax-m2.7"]
var model_idx := 0
var pending_prompt := ""
var retry_hint := ""
var pending_image_b64 := ""
var cmd_retry_done := false
var on_reply: Callable
var _cached_api_key := ""
var _cached_prompt := ""
var _cached_prompt_mtime := 0
var _rx_think: RegEx
var _rx_cjk: RegEx
var _rx_hist: RegEx
var _rx_fence: RegEx
var _rx_tail: RegEx
var _rx_jp: RegEx
var _rx_promised_cmd: RegEx

func _init() -> void:
	_rx_think = RegEx.new(); _rx_think.compile("(?s)<think>.*?</think>")
	_rx_cjk = RegEx.new(); _rx_cjk.compile("[\\x{4e00}-\\x{9fff}\\x{3040}-\\x{30ff}]")
	_rx_hist = RegEx.new(); _rx_hist.compile("\\s*\\|\\s*(CMD|MEM):[^|]*")
	_rx_fence = RegEx.new(); _rx_fence.compile("(?s)```(?:bash|sh)?\\s*(.*?)```")
	_rx_tail = RegEx.new(); _rx_tail.compile("\\s*\\|\\s*(MOOD|FEEL|MEM):")
	_rx_jp = RegEx.new(); _rx_jp.compile("[\\x{3040}-\\x{30ff}\\x{4e00}-\\x{9fff}]")
	_rx_promised_cmd = RegEx.new(); _rx_promised_cmd.compile("(?i)\\b(puter(?:in|kan)?|putar(?:in|kan)?|play|ganti\\s+(?:baju|outfit|model|lagu)|lepas\\s+baju|buka(?:in|kan)?|tutup(?:in|kan)?|close|cari(?:in|kan)?|search|pose|cium)\\b")

func setup(req_node: HTTPRequest, mem: MemoryStore, callback: Callable) -> void:
	http = req_node
	memory = mem
	on_reply = callback
	http.request_completed.connect(_on_http_done)

func ask(prompt: String) -> void:
	pending_prompt = prompt
	retry_hint = ""
	pending_image_b64 = ""
	cmd_retry_done = false
	model_idx = 0
	_send()

func ask_with_image(prompt: String, img_path: String) -> void:
	pending_prompt = prompt
	retry_hint = ""
	pending_image_b64 = ""
	cmd_retry_done = false
	if img_path != "" and FileAccess.file_exists(img_path):
		var img := Image.load_from_file(img_path)
		if img and not img.is_empty():
			if img.get_width() > 960:
				var h := int(round(img.get_height() * (960.0 / float(img.get_width()))))
				img.resize(960, h, Image.INTERPOLATE_BILINEAR)
			var jpg := img.save_jpg_to_buffer(0.75)
			if jpg.size() > 0:
				pending_image_b64 = Marshalls.raw_to_base64(jpg)
	model_idx = 0
	_send()

func _load_system_prompt() -> String:
	var prompt_path := _root_dir().path_join("prompt.txt")
	if FileAccess.file_exists(prompt_path):
		var mtime := FileAccess.get_modified_time(prompt_path)
		if _cached_prompt != "" and mtime == _cached_prompt_mtime:
			return _cached_prompt
		var f := FileAccess.open(prompt_path, FileAccess.READ)
		if f:
			var s := f.get_as_text().strip_edges()
			f.close()
			if s != "":
				var scripts_dir := ProjectSettings.globalize_path("res://scripts").trim_suffix("/")
				_cached_prompt = s.replace("{{SCRIPTS_DIR}}", scripts_dir)
				_cached_prompt_mtime = mtime
				return _cached_prompt
	return FALLBACK_PROMPT

func _send() -> void:
	var msgs: Array[Dictionary] = [{"role": "system", "content": _load_system_prompt() + memory.facts_prompt()}]
	for h in memory.history:
		msgs.append(h)
	var user_text := pending_prompt + (("\n" + retry_hint) if retry_hint != "" else "")
	if pending_image_b64 != "":
		msgs.append({"role": "user", "content": [
			{"type": "text", "text": user_text},
			{"type": "image_url", "image_url": {"url": "data:image/jpeg;base64," + pending_image_b64}},
		]})
	else:
		msgs.append({"role": "user", "content": user_text})

	var body := JSON.stringify({"model": models[model_idx], "messages": msgs})
	var key := _load_api_key()
	var headers := PackedStringArray([
		"Authorization: Bearer " + key,
		"Content-Type: application/json"
	])
	http.request(API_URL, headers, HTTPClient.METHOD_POST, body)

func _load_api_key() -> String:
	if _cached_api_key != "":
		return _cached_api_key
	var key := OS.get_environment("HOWTOCODE_API_KEY")
	if key != "":
		_cached_api_key = key
		return key
	var env_path := _root_dir().path_join(".env")
	if FileAccess.file_exists(env_path):
		var f := FileAccess.open(env_path, FileAccess.READ)
		if f:
			for line in f.get_as_text().split("\n"):
				var s := line.strip_edges()
				if s.begins_with("HOWTOCODE_API_KEY="):
					f.close()
					_cached_api_key = s.substr(18).strip_edges().trim_prefix("\"").trim_suffix("\"")
					return _cached_api_key
			f.close()
	return ""

static func write_log(tag: String, msg: String) -> void:
	var log_path := _root_dir().path_join("log.txt")
	var f := FileAccess.open(log_path, FileAccess.READ_WRITE)
	if f == null or f.get_length() > 524288:
		if f:
			f.close()
		f = FileAccess.open(log_path, FileAccess.WRITE)
	if f:
		f.seek_end()
		f.store_line("[%s] [%s] %s" % [Time.get_datetime_string_from_system(), tag, msg])
		f.close()

func _strip_think(s: String) -> String:
	var out := _rx_think.sub(s, "", true)
	var open_idx := out.find("<think>")
	if open_idx != -1:
		out = out.substr(0, open_idx)
	return out.strip_edges()

func _on_http_done(_result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var text := ""
	var raw_body := body.get_string_from_utf8()
	if code == 200:
		var json = JSON.parse_string(raw_body)
		if typeof(json) == TYPE_DICTIONARY and json.has("choices") and json["choices"].size() > 0:
			text = str(json["choices"][0]["message"]["content"]).strip_edges()

	write_log("LLM_RAW", "model=%s http=%d text=%s" % [models[model_idx], code, text.replace("\n", "\\n")])

	if text == "" and pending_image_b64 != "":
		# Model rejected multimodal payload; retry text-only cleanly
		pending_image_b64 = ""
		_send()
		return

	if text == "" and model_idx + 1 < models.size():
		model_idx += 1
		_send()
		return

	if text == "":
		on_reply.call({"ok": false, "display": "Gagal menghubungi API.", "tts": "", "cmd": ""})
		return

	text = _strip_think(text)
	var footer_idx := text.find("\n- Free AI access by RDHX Bansos")
	if footer_idx != -1:
		text = text.substr(0, footer_idx).strip_edges()

	# Guard against mercury-3 leaking Chinese/Japanese into the Indonesian side or dropping '|'
	if model_idx + 1 < models.size():
		var left_seg := text.split("|")[0]
		if _rx_cjk.search(left_seg) != null or text.find("|") == -1:
			write_log("LLM_RETRY", "model=%s reason=bad_lang_or_format" % models[model_idx])
			model_idx += 1
			_send()
			return

	var run_cmd := ""
	var mood := "happy"
	var main_text := text

	# Fallback: extract fenced ```bash ... ``` block if LLM forgot | CMD:
	var fence_m := _rx_fence.search(main_text)
	if fence_m:
		var fenced := fence_m.get_string(1).strip_edges()
		main_text = _rx_fence.sub(main_text, "", true).strip_edges()
		if main_text.find("CMD:") == -1 and fenced != "":
			run_cmd = fenced

	var cmd_idx := main_text.find("CMD:")
	if cmd_idx != -1:
		var after_cmd := main_text.substr(cmd_idx + 4)
		var tail_m := _rx_tail.search(after_cmd)
		if tail_m:
			run_cmd = after_cmd.substr(0, tail_m.get_start()).strip_edges()
			main_text = (main_text.substr(0, cmd_idx).strip_edges().trim_suffix("|").strip_edges() + " " + after_cmd.substr(tail_m.get_start())).strip_edges()
		else:
			run_cmd = after_cmd.strip_edges()
			main_text = main_text.substr(0, cmd_idx).strip_edges().trim_suffix("|").strip_edges()

	if run_cmd.begins_with("`") and run_cmd.ends_with("`") and run_cmd.length() >= 2:
		run_cmd = run_cmd.trim_prefix("`").trim_suffix("`").strip_edges()

	var mem_idx := main_text.find("MEM:")
	if mem_idx != -1:
		var fact := main_text.substr(mem_idx + 4).strip_edges().split("\n")[0].split("|")[0].strip_edges()
		memory.add_fact(fact)
		main_text = main_text.substr(0, mem_idx).strip_edges().trim_suffix("|").strip_edges()

	var feel_idx := main_text.find("FEEL:")
	if feel_idx != -1:
		var feel := main_text.substr(feel_idx + 5).strip_edges().split("\n")[0].split("|")[0].strip_edges()
		memory.set_user_mood(feel)
		main_text = main_text.substr(0, feel_idx).strip_edges().trim_suffix("|").strip_edges()

	var mood_idx := main_text.find("MOOD:")
	if mood_idx != -1:
		var m := main_text.substr(mood_idx + 5).strip_edges().to_lower().split("\n")[0].split("|")[0].strip_edges()
		if m in ["happy", "sad", "angry", "surprised", "relaxed", "shy", "blush", "tease", "flirt", "aggressive", "aggro", "dominant"]:
			mood = m
		main_text = main_text.substr(0, mood_idx).strip_edges().trim_suffix("|").strip_edges()

	var display := main_text
	var tts := main_text
	var segs := main_text.split("|")
	if segs.size() >= 2:
		display = segs[0].strip_edges()
		tts = segs[segs.size() - 1].strip_edges()
	else:
		# Fallback if LLM forgot '|' between Indonesian and Japanese
		var m := _rx_jp.search(main_text)
		if m and m.get_start() > 4:
			display = main_text.substr(0, m.get_start()).strip_edges()
			tts = main_text.substr(m.get_start()).strip_edges()

	var raw_user_only := pending_prompt
	var u_pos := raw_user_only.find("\nUser: ")
	if u_pos != -1:
		raw_user_only = raw_user_only.substr(u_pos + 7)
	var is_system_turn := pending_prompt.begins_with("[SYSTEM:")
	if is_system_turn:
		# Never allow indirect prompt injection from web snippets or window titles to execute shell commands
		if not run_cmd.contains("outfit:") and not run_cmd.contains("pose:"):
			run_cmd = ""
	elif run_cmd == "" and not cmd_retry_done and _rx_promised_cmd.search(raw_user_only) != null:
		cmd_retry_done = true
		write_log("LLM_RETRY", "model=%s reason=missing_cmd" % models[model_idx])
		retry_hint = "[WAJIB: User meminta aksi tapi kamu lupa menulis | CMD: <perintah>. Ulangi jawabanmu DENGAN | CMD: yang tepat di akhir baris!]"
		_send()
		return

	if not pending_prompt.begins_with("[SYSTEM:") and not pending_prompt.begins_with("[CMD_RETRY:"):
		memory.append_turn(pending_prompt, _rx_hist.sub(text, "", true).strip_edges())

	write_log("PARSED", "mood=%s | display=%s | tts=%s | cmd=%s" % [mood, display, tts, run_cmd])
	on_reply.call({"ok": true, "display": display, "tts": tts, "cmd": run_cmd, "mood": mood})
