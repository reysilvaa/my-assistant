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
var pending_image_b64 := ""
var on_reply: Callable

func setup(req_node: HTTPRequest, mem: MemoryStore, callback: Callable) -> void:
	http = req_node
	memory = mem
	on_reply = callback
	http.request_completed.connect(_on_http_done)

func ask(prompt: String) -> void:
	pending_prompt = prompt
	pending_image_b64 = ""
	model_idx = 0
	_send()

func ask_with_image(prompt: String, img_path: String) -> void:
	pending_prompt = prompt
	pending_image_b64 = ""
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
		var f := FileAccess.open(prompt_path, FileAccess.READ)
		if f:
			var s := f.get_as_text().strip_edges()
			f.close()
			if s != "":
				var scripts_dir := ProjectSettings.globalize_path("res://scripts").trim_suffix("/")
				return s.replace("{{SCRIPTS_DIR}}", scripts_dir)
	return FALLBACK_PROMPT

func _send() -> void:
	var msgs: Array[Dictionary] = [{"role": "system", "content": _load_system_prompt() + memory.facts_prompt()}]
	for h in memory.history:
		msgs.append(h)
	if pending_image_b64 != "":
		msgs.append({"role": "user", "content": [
			{"type": "text", "text": pending_prompt},
			{"type": "image_url", "image_url": {"url": "data:image/jpeg;base64," + pending_image_b64}},
		]})
	else:
		msgs.append({"role": "user", "content": pending_prompt})

	var body := JSON.stringify({"model": models[model_idx], "messages": msgs})
	var key := _load_api_key()
	var headers := PackedStringArray([
		"Authorization: Bearer " + key,
		"Content-Type: application/json"
	])
	http.request(API_URL, headers, HTTPClient.METHOD_POST, body)

func _load_api_key() -> String:
	var key := OS.get_environment("HOWTOCODE_API_KEY")
	if key != "":
		return key
	var env_path := _root_dir().path_join(".env")
	if FileAccess.file_exists(env_path):
		var f := FileAccess.open(env_path, FileAccess.READ)
		if f:
			for line in f.get_as_text().split("\n"):
				var s := line.strip_edges()
				if s.begins_with("HOWTOCODE_API_KEY="):
					f.close()
					return s.substr(18).strip_edges().trim_prefix("\"").trim_suffix("\"")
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
	var rx := RegEx.new()
	rx.compile("(?s)<think>.*?</think>")
	var out := rx.sub(s, "", true)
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
		var cjk_rx := RegEx.new()
		cjk_rx.compile("[\\x{4e00}-\\x{9fff}\\x{3040}-\\x{30ff}]")
		if cjk_rx.search(left_seg) != null or text.find("|") == -1:
			write_log("LLM_RETRY", "model=%s reason=bad_lang_or_format" % models[model_idx])
			model_idx += 1
			_send()
			return

	if not pending_prompt.begins_with("[SYSTEM:") and not pending_prompt.begins_with("[CMD_RETRY:"):
		var hist_rx := RegEx.new()
		hist_rx.compile("\\s*\\|\\s*(CMD|MEM):[^|]*")
		memory.append_turn(pending_prompt, hist_rx.sub(text, "", true).strip_edges())

	var run_cmd := ""
	var mood := "happy"
	var main_text := text

	# Fallback: extract fenced ```bash ... ``` block if LLM forgot | CMD:
	var fence_rx := RegEx.new()
	fence_rx.compile("(?s)```(?:bash|sh)?\\s*(.*?)```")
	var fence_m := fence_rx.search(main_text)
	if fence_m:
		var fenced := fence_m.get_string(1).strip_edges()
		main_text = fence_rx.sub(main_text, "", true).strip_edges()
		if main_text.find("CMD:") == -1 and fenced != "":
			run_cmd = fenced

	var cmd_idx := main_text.find("CMD:")
	if cmd_idx != -1:
		var after_cmd := main_text.substr(cmd_idx + 4)
		var tail_rx := RegEx.new()
		tail_rx.compile("\\s*\\|\\s*(MOOD|FEEL|MEM):")
		var tail_m := tail_rx.search(after_cmd)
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
		if m in ["happy", "sad", "angry", "surprised", "relaxed"]:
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
		var jp_rx := RegEx.new()
		jp_rx.compile("[\\x{3040}-\\x{30ff}\\x{4e00}-\\x{9fff}]")
		var m := jp_rx.search(main_text)
		if m and m.get_start() > 4:
			display = main_text.substr(0, m.get_start()).strip_edges()
			tts = main_text.substr(m.get_start()).strip_edges()

	var is_system_turn := pending_prompt.begins_with("[SYSTEM:")
	if is_system_turn:
		run_cmd = "" # Never allow indirect prompt injection from web snippets or window titles to execute commands

	write_log("PARSED", "mood=%s | display=%s | tts=%s | cmd=%s" % [mood, display, tts, run_cmd])
	on_reply.call({"ok": true, "display": display, "tts": tts, "cmd": run_cmd, "mood": mood})
