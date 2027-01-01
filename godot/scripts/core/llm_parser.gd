extends RefCounted

const VALID_MOODS := [
	"happy", "cute", "tease", "shy", "plead", "angry", "surprised", "sad",
	"scared", "sleepy", "flat", "serious", "whisper", "cynical", "relaxed",
]

static var _rx_think: RegEx
static var _rx_cjk: RegEx
static var _rx_fence: RegEx
static var _rx_tail: RegEx
static var _rx_jp: RegEx
static var _rx_promised_cmd: RegEx
static var _rx_dsml_param: RegEx
static var _rx_dsml_invoke: RegEx
static var _rx_promo: RegEx

static func _ensure_rx() -> void:
	if _rx_think != null:
		return
	_rx_think = RegEx.new(); _rx_think.compile("(?s)<think>.*?</think>")
	_rx_cjk = RegEx.new(); _rx_cjk.compile("[\\x{4e00}-\\x{9fff}\\x{3040}-\\x{30ff}]")
	_rx_fence = RegEx.new(); _rx_fence.compile("(?s)```(?:bash|sh)?\\s*(.*?)```")
	_rx_tail = RegEx.new(); _rx_tail.compile("\\s*\\|\\s*(MOOD|FEEL|MEM|LEARN|CHOICES):")
	_rx_jp = RegEx.new(); _rx_jp.compile("[\\x{3040}-\\x{30ff}\\x{4e00}-\\x{9fff}]")
	_rx_promised_cmd = RegEx.new(); _rx_promised_cmd.compile("(?i)\\b(setel(?:in|kan)?|puter(?:in|kan)?|putar(?:in|kan)?|play\\s+\\S+|ganti(?:in|kan)?\\s+(?:baju|outfit|lagu)|buka(?:in|kan)?\\s+\\S+|tutup(?:in|kan)?\\s+\\S+|close\\s+\\S+|cari(?:in|kan)?\\s+\\S+|search\\s+\\S+|cek(?:in)?\\s+\\S+|bener(?:in|kan)?|perbaik(?:i|in)|update\\s+\\S+|install\\s+\\S+|pose:|outfit:|volume\\s+\\S+|jalankan\\s+\\S+)\\b")
	_rx_dsml_param = RegEx.new(); _rx_dsml_param.compile("(?s)<[｜|]DSML[｜|]\\s*parameter[^>]*>(.*?)</[｜|]DSML[｜|]\\s*parameter>")
	_rx_dsml_invoke = RegEx.new(); _rx_dsml_invoke.compile("(?s)<[｜|]DSML[｜|]\\s*invoke[^>]*>(.*?)</[｜|]DSML[｜|]\\s*(?:parameter|invoke)>")
	_rx_promo = RegEx.new(); _rx_promo.compile("(?is)\\s*(?:[-·•]+\\s*)?(?:free\\s+ai\\s+access|seen\\s+this\\s+resold|powered\\s+by\\s+\\S+|report\\s+it\\s+on\\s+discord).*$")

static func recover_dsml_cmd(s: String) -> String:
	_ensure_rx()
	if not s.contains("DSML"):
		return s
	var m := _rx_dsml_param.search(s)
	if m == null:
		m = _rx_dsml_invoke.search(s)
	if m == null:
		return s
	var cmd := m.get_string(1).strip_edges().split("\n")[0].strip_edges()
	if cmd == "" or cmd.begins_with("<"):
		return s
	var before := s.substr(0, s.find("<")).strip_edges()
	if before.contains("|"):
		return before + " | CMD: " + cmd
	return "Lanjut gali data berikutnya ya! | つぎのデータもみるぞ！ | MOOD: serious | CMD: " + cmd

static func strip_think(s: String) -> String:
	_ensure_rx()
	var out := _rx_think.sub(s, "", true)
	var open_idx := out.find("<think>")
	if open_idx != -1:
		out = out.substr(0, open_idx)
	out = _rx_promo.sub(out, "", true)
	return out.strip_edges()

static func strip_cjk(s: String) -> String:
	_ensure_rx()
	return _rx_cjk.sub(s, "", true).strip_edges()

static func has_bad_lang_or_format(text: String) -> bool:
	_ensure_rx()
	return _rx_cjk.search(text.split("|")[0]) != null or text.find("|") == -1

static func promised_cmd(s: String) -> bool:
	_ensure_rx()
	if s.contains("CHOICES:") or s.contains("?"):
		return false
	return _rx_promised_cmd.search(s) != null

static func parse_reply(text: String) -> Dictionary:
	_ensure_rx()
	var run_cmd := ""
	var mood := "happy"
	var fact := ""
	var feel := ""
	var learn := ""
	var main_text := text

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

	run_cmd = run_cmd.split("\n")[0].strip_edges()
	var extra_pose := ""
	var next_cmd_idx := run_cmd.find("| CMD:")
	if next_cmd_idx != -1:
		var first_cmd := run_cmd.substr(0, next_cmd_idx).strip_edges()
		var second_cmd := run_cmd.substr(next_cmd_idx + 6).strip_edges()
		if first_cmd.begins_with("pose:") and second_cmd != "" and not second_cmd.begins_with("pose:"):
			extra_pose = first_cmd.substr(5).strip_edges()
			run_cmd = second_cmd
		else:
			run_cmd = first_cmd
	if run_cmd.begins_with("`") and run_cmd.ends_with("`") and run_cmd.length() >= 2:
		run_cmd = run_cmd.trim_prefix("`").trim_suffix("`").strip_edges()
	if run_cmd.begins_with("<") and run_cmd.ends_with(">"):
		run_cmd = ""
	if run_cmd.begins_with("mcp:") and run_cmd.rfind("}") != -1:
		run_cmd = run_cmd.substr(0, run_cmd.rfind("}") + 1)

	var ch_res := _pop_tag(main_text, "CHOICES:")
	var choices_raw: String = ch_res[0]; main_text = ch_res[1]
	var learn_res := _pop_tag(main_text, "LEARN:")
	learn = learn_res[0]; main_text = learn_res[1]
	var mem_res := _pop_tag(main_text, "MEM:")
	fact = mem_res[0]; main_text = mem_res[1]
	var feel_res := _pop_tag(main_text, "FEEL:")
	feel = feel_res[0]; main_text = feel_res[1]
	var mood_res := _pop_tag(main_text, "MOOD:")
	var mood_val := str(mood_res[0]).to_lower()
	if mood_val in VALID_MOODS:
		mood = mood_val
	main_text = mood_res[1]

	var display := main_text
	var tts := main_text
	var segs := main_text.split("|")
	if segs.size() >= 3 and run_cmd == "":
		var tail_cmd := segs[segs.size() - 1].strip_edges()
		if tail_cmd.begins_with("/") or tail_cmd.begins_with("pose:") or tail_cmd.begins_with("outfit:") or tail_cmd.begins_with("dc:"):
			run_cmd = tail_cmd
			segs = segs.slice(0, segs.size() - 1)
	if segs.size() >= 2:
		display = segs[0].strip_edges()
		tts = segs[1].strip_edges()
	else:
		var m := _rx_jp.search(main_text)
		if m and m.get_start() > 4:
			display = main_text.substr(0, m.get_start()).strip_edges()
			tts = main_text.substr(m.get_start()).strip_edges()

	display = strip_cjk(display)
	return {"display": display, "tts": tts, "cmd": run_cmd, "pose": extra_pose, "mood": mood, "fact": fact, "feel": feel, "learn": learn, "choices": choices_raw}

static func _pop_tag(text: String, tag: String) -> Array:
	var idx := text.find(tag)
	if idx == -1:
		return ["", text]
	var after := text.substr(idx + tag.length())
	var pipe := after.find("|")
	var nl := after.find("\n")
	var hit_pipe := pipe != -1 and (nl == -1 or pipe < nl)
	var end := pipe if hit_pipe else nl
	var val := (after if end == -1 else after.substr(0, end)).strip_edges()
	var tail := after.substr(end) if hit_pipe else ""
	var before := text.substr(0, idx).strip_edges().trim_suffix("|").strip_edges()
	if before == "":
		tail = tail.trim_prefix("|").strip_edges()
	var rest := (before + (" " + tail if tail != "" else "")).strip_edges()
	return [val, rest]
