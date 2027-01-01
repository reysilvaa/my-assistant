extends RefCounted

const AppLogger := preload("res://scripts/core/logger.gd")
const LLMParser := preload("res://scripts/core/llm_parser.gd")

static func write_curl_auth(key: String) -> String:
	var p := ProjectSettings.globalize_path("user://curl_auth_%d.cfg" % Time.get_ticks_usec())
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f:
		f.store_string("header = \"Authorization: Bearer %s\"\n" % key.replace("\"", ""))
		f.close()
	return p

static func plan_job(user_prompt: String, targets: Array[Dictionary], callback: Callable) -> void:
	var low := user_prompt.to_lower()
	var needs_plan := user_prompt.length() > 90
	if not needs_plan:
		for kw in ["bandingkan", "compare", "audit", "analisa", "analisis", "research", "riset", "debug", "investigas", "review", "codebase", "repo"]:
			if low.contains(kw):
				needs_plan = true
				break
	if not needs_plan or targets.is_empty():
		callback.call({"difficulty": "simple", "effort": "none", "max_steps": 1, "jobs": []})
		return
	var sys_p := "Classify the user request for an autonomous desktop/dev assistant with MCP tools (media, browser, screen, apps, input, telegram, clipboard, notify, volume, files, notes, shell). Output ONLY compact valid JSON (no markdown, no prose): {\"difficulty\":\"simple|medium|hard\",\"effort\":\"none|low|medium|high\",\"max_steps\":1,\"jobs\":[]}. Rules: simple (chat, greeting, single action like play music/pose/open app/selfie/quick check) -> effort=\"none\", max_steps=1, jobs=[]; medium (check 1-2 sources, quick lookup, simple debug) -> effort=\"low\" or \"medium\", max_steps=2..4, jobs=[2-4 concise steps]; hard (deep research, repo/codebase comparison, multi-file audit, investigation) -> effort=\"high\", max_steps=5..8, jobs=[3-6 ordered steps from discovery to deep code/content inspection]."
	var req_prompt := user_prompt.left(400)
	WorkerThreadPool.add_task(func():
		var plan := {}
		for t in targets:
			var body := JSON.stringify({
				"model": t["model"],
				"max_tokens": 600,
				"reasoning_effort": "none",
				"thinking": {"type": "disabled"},
				"messages": [
					{"role": "system", "content": sys_p},
					{"role": "user", "content": req_prompt},
				],
			})
			var out := []
			var cfg := write_curl_auth(str(t["key"]))
			var code := OS.execute("curl", PackedStringArray([
				"-fsS", "--max-time", "8", "-X", "POST",
				"-K", cfg,
				"-H", "Content-Type: application/json",
				"-d", body, str(t["url"]),
			]), out)
			DirAccess.remove_absolute(cfg)
			if code != 0:
				continue
			var parsed = JSON.parse_string("".join(out))
			if typeof(parsed) == TYPE_DICTIONARY and parsed.has("choices") and parsed["choices"].size() > 0:
				var raw_c = parsed["choices"][0]["message"].get("content")
				if raw_c != null:
					var s := LLMParser.strip_think(str(raw_c))
					var l := s.find("{")
					var r := s.rfind("}")
					if l != -1 and r > l:
						var jp = JSON.parse_string(s.substr(l, r - l + 1))
						if typeof(jp) == TYPE_DICTIONARY:
							plan = jp
							break
		callback.call_deferred(plan)
	)

static func summarize_async(msgs: Array, targets: Array[Dictionary], on_done: Callable) -> void:
	WorkerThreadPool.add_task(func():
		for t in targets:
			var body := JSON.stringify({"model": t["model"], "max_tokens": 160, "messages": msgs})
			var out := []
			var cfg := write_curl_auth(str(t["key"]))
			var code := OS.execute("curl", PackedStringArray([
				"-fsS", "--max-time", "12", "-X", "POST",
				"-K", cfg,
				"-H", "Content-Type: application/json",
				"-d", body, str(t["url"]),
			]), out)
			DirAccess.remove_absolute(cfg)
			if code != 0:
				continue
			var parsed = JSON.parse_string("".join(out))
			if typeof(parsed) == TYPE_DICTIONARY and parsed.has("choices") and parsed["choices"].size() > 0:
				var raw_c = parsed["choices"][0]["message"].get("content")
				if raw_c != null:
					on_done.call_deferred(LLMParser.strip_think(str(raw_c)))
					return
	)

static func probe_model_async(target: Dictionary, on_done: Callable) -> void:
	WorkerThreadPool.add_task(func():
		var cfg := write_curl_auth(str(target["key"]))
		var body := JSON.stringify({"model": target["model"], "max_tokens": 1, "messages": [{"role": "user", "content": "hi"}]})
		var out := []
		OS.execute("curl", PackedStringArray([
			"-sS", "--max-time", "8", "-o", "NUL" if OS.get_name() == "Windows" else "/dev/null",
			"-w", "%{http_code}", "-X", "POST", "-K", cfg,
			"-H", "Content-Type: application/json", "-d", body, str(target["url"]),
		]), out)
		DirAccess.remove_absolute(cfg)
		var ok := ("".join(out)).strip_edges() == "200"
		on_done.call_deferred(str(target["model"]), ok)
	)

static func _mcp_tool_name(cmd: String) -> String:
	var mp := cmd.split(":", false, 3)
	if mp.size() < 2:
		return ""
	if mp.size() >= 3 and mp[2].strip_edges().begins_with("{"):
		return mp[1].strip_edges()
	return mp[2].strip_edges() if mp.size() >= 3 else mp[1].strip_edges()

static func classify_risk(tool_name: String, cmd: String = "") -> String:
	var t := tool_name.strip_edges().to_lower()
	if t == "pose" or t == "outfit" or t == "memory_search" or t == "memory_save":
		return "auto"
	if t == "shell" or t == "run_cmd":
		var c := cmd.strip_edges()
		if Executor.is_dangerous(c):
			return "block"
		if is_safe_autonomous_cmd(c):
			return "auto"
		return "confirm"
	if t == "mcp_call":
		if _mcp_tool_name(cmd) in ["media", "screen", "notify", "volume", "notes", "files"]:
			return "auto"
		return "confirm"
	return "auto"

static func is_safe_autonomous_cmd(cmd: String) -> bool:
	var c := cmd.strip_edges()
	if c == "":
		return false
	if c.begins_with("outfit:") or c.begins_with("pose:") or c.begins_with("dc:"):
		return not c.contains("\n")
	if c.begins_with("mcp:"):
		if c.contains("\n"):
			return false
		return _mcp_tool_name(c) in ["media", "browser", "screen", "notify", "volume", "notes", "files"]
	for bad in [";", "&&", "||", "|", "`", "$(", ">", "<", "\n", "#"]:
		if c.contains(bad):
			return false
	var first_tok := c.split(" ", false, 1)[0]
	if c.begins_with("pactl set-sink-") or c.begins_with("notify-send "):
		return true
	for ro in ["free -h", "df -h", "uptime", "sensors", "acpi", "Get-Date", "systeminfo", "gh repo list", "gh pr list", "gh issue list", "gh search ", "git status", "git diff", "git log", "git branch", "git show"]:
		if c == ro or c.begins_with(ro + " ") or (ro.ends_with(" ") and c.begins_with(ro)):
			return true
	return false
