class_name LLMClient
extends RefCounted

signal models_updated(models: Array)

const AppLogger := preload("res://scripts/core/logger.gd")
const EnvStore := preload("res://scripts/core/env_store.gd")
const SysdAPI := preload("res://scripts/core/sysd_api.gd")
const LLMParser := preload("res://scripts/core/llm_parser.gd")
const LLMTasks := preload("res://scripts/core/llm_tasks.gd")
const LLMModelStats := preload("res://scripts/core/llm_model_stats.gd")
const LLMMemorySync := preload("res://scripts/core/llm_memory_sync.gd")

const FALLBACK_PROMPT := "You are a desktop anime assistant. Reply in 1 line: CASUAL_INDONESIAN | NATURAL_JAPANESE"

const SOURCES := [
	{"base": "https://api.rdhx.tech/v1", "key_env": "RDHX_API_KEY", "fallback": []},
]

# Skip non-chat model types only; broken chat models auto-cooldown via _model_cooldown
const SKIP_MODEL_TOKENS := ["embed", "whisper", "tts", "dall-e", "flux", "rerank", "moderation", "audio", "transcribe", "imagen", "agnes"]

var san_http: HTTPRequest
var _san_pending_text := ""
var _san_pending_model := ""
var _san_pending_prov := ""
var _crypto := Crypto.new()
var memory: MemoryStore
var providers: Array[Dictionary] = []
var _discovering := false
var _pending_send := false
var model_idx := 0
var sticky_idx := 0
var _attempts := 0
var pending_prompt := ""
var retry_hint := ""
var pending_image_b64 := ""
var _req_seq := 0
var _req_effort := ""
var cmd_retry_done := false
var _fallback_reply := {}
var _mstats := LLMModelStats.new()
var _probe_timer: Timer
var on_reply: Callable
var on_stream_text: Callable
var _key_rot := {}
var _mcp_cache: Array = []
var _mcp_cache_ms := 0
var _profile_cache := ""
var _profile_cache_ms := 0

func setup(parent_node: Node, mem: MemoryStore, callback: Callable) -> void:
	memory = mem
	on_reply = callback
	san_http = HTTPRequest.new()
	san_http.timeout = 3.0
	parent_node.add_child(san_http)
	san_http.request_completed.connect(_on_sanitize_done)
	_probe_timer = Timer.new()
	_probe_timer.wait_time = 180.0
	_probe_timer.autostart = true
	_probe_timer.timeout.connect(_probe_skipped_models)
	parent_node.add_child(_probe_timer)
	_mstats.load_disk()
	discover_models_async()

func discover_models_async() -> void:
	if _discovering:
		return
	_discovering = true
	var specs: Array[Dictionary] = []
	var c_url := _load_env("LLM_BASE_URL").strip_edges().trim_suffix("/")
	var c_key := _load_env("LLM_API_KEY").strip_edges()
	var c_type := _load_env("LLM_PROVIDER_TYPE").strip_edges().to_lower()
	if c_url != "" or c_key != "":
		var base := c_url if c_url != "" else ("https://api.anthropic.com/v1" if c_type == "anthropic" else SOURCES[0]["base"])
		var k := c_key if c_key != "" else _pick_key(SOURCES[0]["key_env"])
		var fb := ["claude-sonnet-4-20250514", "claude-3-5-haiku-latest"] if c_type == "anthropic" else ([_load_env("LLM_MODEL").strip_edges()] if _load_env("LLM_MODEL").strip_edges() != "" else [])
		if k != "":
			specs.append({"base": base, "key_env": "LLM_API_KEY" if c_key != "" else SOURCES[0]["key_env"], "key": k, "fallback": fb, "ptype": c_type})
	if specs.is_empty():
		for s in SOURCES:
			var k := _pick_key(s["key_env"])
			if k != "":
				specs.append({"base": s["base"], "key_env": s["key_env"], "key": k, "fallback": s.get("fallback", []), "ptype": c_type})
	WorkerThreadPool.add_task(func():
		var buckets: Array = []
		for sp in specs:
			var ptype: String = str(sp.get("ptype", "openai"))
			var ep_suffix := "/messages" if ptype == "anthropic" else "/chat/completions"
			var chat_url: String = sp["base"] if (sp["base"].ends_with("/chat/completions") or sp["base"].ends_with("/messages")) else (sp["base"] + ep_suffix)
			var res := _http_request(HTTPClient.METHOD_GET, sp["base"] + "/models", sp["key"], "", -1, 8000, ptype)
			var fast: Array[String] = []
			var rest: Array[String] = []
			if int(res["code"]) == 200:
				var parsed = JSON.parse_string(str(res["body"]))
				if typeof(parsed) == TYPE_DICTIONARY and parsed.has("data") and typeof(parsed["data"]) == TYPE_ARRAY:
					for m in parsed["data"]:
						if typeof(m) != TYPE_DICTIONARY or not m.has("id"):
							continue
						var mid := str(m["id"]).strip_edges()
						var low := mid.to_lower()
						var skip := mid == ""
						for bad in SKIP_MODEL_TOKENS:
							if low.contains(bad):
								skip = true
								break
						if skip:
							continue
						if low.contains("flash") or low.contains("free") or low.contains("haiku"):
							fast.append(mid)
						else:
							rest.append(mid)
			var b: Array[Dictionary] = []
			for mid in fast:
				b.append({"url": chat_url, "key_env": sp["key_env"], "model": mid, "fast": true, "ptype": ptype})
			for mid in rest:
				b.append({"url": chat_url, "key_env": sp["key_env"], "model": mid, "fast": false, "ptype": ptype})
			if b.is_empty():
				for fb in sp["fallback"]:
					if str(fb) != "":
						b.append({"url": chat_url, "key_env": sp["key_env"], "model": str(fb), "fast": true, "ptype": ptype})
			if not b.is_empty():
				buckets.append(b)
		# Interleave across providers so failover hits a different host immediately
		var found: Array[Dictionary] = []
		var max_len := 0
		for b in buckets:
			max_len = maxi(max_len, b.size())
		for i in max_len:
			for b in buckets:
				if i < b.size():
					found.append(b[i])
		call_deferred("_on_models_discovered", found)
	)

func _on_models_discovered(found: Array[Dictionary]) -> void:
	_discovering = false
	if not found.is_empty():
		providers = found
		_sort_providers()
		sticky_idx = 0
		AppLogger.write("MODELS", "discovered=%d first=%s" % [providers.size(), providers[0]["model"]])
		var names: Array = []
		for p in providers:
			names.append(str(p["model"]))
		models_updated.emit(names)
	if _pending_send:
		_pending_send = false
		if providers.is_empty():
			on_reply.call({"ok": false, "display": "Gagal mengambil daftar model API.", "tts": "", "cmd": ""})
		else:
			_send()

func _pinned_model_idx() -> int:
	var pinned := _load_env("LLM_MODEL").strip_edges()
	if pinned == "":
		return -1
	for i in providers.size():
		if str(providers[i].get("model", "")) == pinned:
			return i
	return -1

func _pick_start_idx(effort: String) -> int:
	var pinned := _pinned_model_idx()
	if pinned != -1:
		return pinned
	if effort in ["medium", "high"]:
		for i in providers.size():
			if not providers[i].get("fast", false):
				return i
	return sticky_idx

func ask(prompt: String, effort := "") -> void:
	var ov := EnvStore.get_var("LLM_THINKING", "").strip_edges().to_lower()
	if ov != "":
		effort = ov
	pending_prompt = prompt
	retry_hint = ""
	pending_image_b64 = ""
	_req_effort = effort
	cmd_retry_done = false
	_fallback_reply = {}
	model_idx = _pick_start_idx(effort)
	_attempts = 0
	_send()

func ask_with_image(prompt: String, img_path: String, effort := "") -> void:
	var ov := EnvStore.get_var("LLM_THINKING", "").strip_edges().to_lower()
	if ov != "":
		effort = ov
	pending_prompt = prompt
	retry_hint = ""
	pending_image_b64 = ""
	_req_effort = effort
	cmd_retry_done = false
	_fallback_reply = {}
	if img_path != "" and FileAccess.file_exists(img_path):
		var img := Image.load_from_file(img_path)
		if img and not img.is_empty():
			if img.get_width() > 640:
				var h := int(round(img.get_height() * (640.0 / float(img.get_width()))))
				img.resize(640, h, Image.INTERPOLATE_BILINEAR)
			var jpg := img.save_jpg_to_buffer(0.65)
			if jpg.size() > 0:
				pending_image_b64 = Marshalls.raw_to_base64(jpg)
	model_idx = _pick_start_idx(effort)
	_attempts = 0
	_send()

func plan_job(user_prompt: String, callback: Callable) -> void:
	var targets: Array[Dictionary] = []
	for i in providers.size():
		var prov: Dictionary = providers[(sticky_idx + i) % providers.size()]
		var key := _pick_key(prov["key_env"])
		if key != "":
			targets.append({"url": prov["url"], "model": prov["model"], "key": key})
	LLMTasks.plan_job(user_prompt, targets, func(plan: Dictionary):
		if callback.is_valid():
			callback.call(plan)
	)

var _prompt_cache := {}

func _read_prompt_part(rel_path: String) -> String:
	var full := AppLogger.root_dir().path_join(rel_path)
	if not FileAccess.file_exists(full):
		return ""
	var mtime := FileAccess.get_modified_time(full)
	if _prompt_cache.has(rel_path) and _prompt_cache[rel_path]["mtime"] == mtime:
		return _prompt_cache[rel_path]["text"]
	var f := FileAccess.open(full, FileAccess.READ)
	if not f:
		return ""
	var s := f.get_as_text().strip_edges()
	f.close()
	if s == "":
		return ""
	var scripts_dir := ProjectSettings.globalize_path("res://scripts/system").trim_suffix("/")
	var os_label := "Windows (PowerShell)" if OS.get_name() == "Windows" else "Linux (bash)"
	s = s.replace("{{SCRIPTS_DIR}}", scripts_dir).replace("{{OS}}", os_label)
	_prompt_cache[rel_path] = {"mtime": mtime, "text": s}
	return s

func _load_system_prompt() -> String:
	var base := _read_prompt_part("prompts/base.txt")
	if base == "":
		var legacy := _read_prompt_part("prompt.txt")
		return legacy if legacy != "" else FALLBACK_PROMPT
	var low := pending_prompt.to_lower()
	var parts: Array[String] = [base]
	var tools := _read_prompt_part("prompts/tools.txt")
	if tools != "":
		parts.append(tools)
	var need_pose := low.contains("pose") or low.contains("joget") or low.contains("dance") or low.contains("gaya") or low.contains("tari") or low.contains("stecu") or low.contains("pargoy") or low.contains("selfie")
	if need_pose:
		var pose := _read_prompt_part("prompts/pose.txt")
		if pose != "":
			parts.append(pose)
	return "\n\n".join(parts)

func _send() -> void:
	var rel_block := LLMMemorySync.build_relevant_block(pending_prompt)
	var msgs: Array[Dictionary] = [{"role": "system", "content": _load_system_prompt() + memory.facts_prompt() + rel_block}]
	if not (pending_prompt.begins_with("[SYSTEM:") and not pending_prompt.begins_with("[SYSTEM: Goal:")):
		var hist_start := maxi(0, memory.history.size() - 6)
		for i in range(hist_start, memory.history.size()):
			msgs.append(memory.history[i])
	var user_text := pending_prompt + (("\n" + retry_hint) if retry_hint != "" else "")
	if pending_image_b64 != "":
		msgs.append({"role": "user", "content": [
			{"type": "text", "text": user_text},
			{"type": "image_url", "image_url": {"url": "data:image/jpeg;base64," + pending_image_b64}},
		]})
	else:
		msgs.append({"role": "user", "content": user_text})

	if providers.is_empty():
		_pending_send = true
		if not _discovering:
			discover_models_async()
		return

	var pinned := _pinned_model_idx()
	if pinned != -1:
		model_idx = pinned
		if _load_env(providers[model_idx]["key_env"]) == "":
			on_reply.call({"ok": false, "display": "API key belum diset di .env.", "tts": "", "cmd": ""})
			return
	else:
		var now_ms := Time.get_ticks_msec()
		while _attempts < providers.size():
			var cand: Dictionary = providers[model_idx % providers.size()]
			var has_key := _load_env(cand["key_env"]) != ""
			var cooling := int(_mstats.cooldown.get(cand["model"], 0)) > now_ms
			if has_key and not cooling:
				break
			model_idx = (model_idx + 1) % providers.size()
			_attempts += 1
		if _attempts >= providers.size():
			# All models cooling down -> clear cooldown once and retry from first
			if not _mstats.cooldown.is_empty():
				_mstats.cooldown.clear()
				_attempts = 0
				model_idx = 0
			else:
				on_reply.call({"ok": false, "display": "API key belum diset di .env.", "tts": "", "cmd": ""})
				return

	model_idx = model_idx % providers.size()
	var prov: Dictionary = providers[model_idx]
	_attempts += 1
	var max_tok := 1000 if _req_effort == "none" else (1800 if _req_effort == "low" else (3200 if _req_effort == "high" else 2400))
	var tools_arr: Array = [{
		"type": "function",
		"function": {
			"name": "mcp_call",
			"description": "Call an MCP server tool (browser, desktop, shell, or custom servers from mcp.json).",
			"parameters": {
				"type": "object",
				"properties": {
					"server": {"type": "string", "description": "MCP server name (e.g. browser, desktop, shell)"},
					"tool": {"type": "string", "description": "MCP tool name"},
					"args": {"type": "object", "description": "Tool arguments"},
					"say": {"type": "string", "description": "Short Indonesian line to tell the user"},
				},
				"required": ["server", "tool"],
			},
		},
	}]
	var req_dict := {
		"model": prov["model"],
		"messages": msgs,
		"max_tokens": max_tok,
		"stream": true,
		"tools": tools_arr,
	}
	if _req_effort == "" or _req_effort == "none":
		req_dict["reasoning_effort"] = "none"
		req_dict["thinking"] = {"type": "disabled"}
	else:
		req_dict["reasoning_effort"] = _req_effort
	var key := _pick_key(prov["key_env"])
	var req_url: String = prov["url"]
	var q_prompt := pending_prompt
	_req_seq += 1
	var my_seq := _req_seq
	WorkerThreadPool.add_task(func():
		var t_now := Time.get_ticks_msec()
		if _mcp_cache_ms == 0 or t_now - _mcp_cache_ms > 60000:
			_mcp_cache = SysdAPI.mcp_tools()
			_mcp_cache_ms = t_now
		var mcp_list := _mcp_cache
		var skip_mem := q_prompt.begins_with("[TOOL_RESULT") or q_prompt.begins_with("[SYSTEM:")
		var recalled := [] if skip_mem else SysdAPI.memory_search(q_prompt)
		var extra_ctx := ""
		if _profile_cache_ms == 0 or t_now - _profile_cache_ms > 60000:
			var plines := PackedStringArray()
			for kind in ["fact", "lesson"]:
				for h in SysdAPI.memory_search("", 6 if kind == "fact" else 4, kind):
					if typeof(h) == TYPE_DICTIONARY and str(h.get("text", "")) != "":
						plines.append("- [%s] %s" % [kind, str(h["text"])])
			_profile_cache = ("\n[USER_PROFILE]\n" + "\n".join(plines)) if not plines.is_empty() else ""
			_profile_cache_ms = t_now
		if _profile_cache != "":
			extra_ctx += _profile_cache
		if not recalled.is_empty():
			var mem_lines := PackedStringArray()
			for h in recalled:
				if typeof(h) == TYPE_DICTIONARY and str(h.get("text", "")) != "":
					mem_lines.append("- [%s] %s" % [str(h.get("kind", "fact")), str(h.get("text", ""))])
			if not mem_lines.is_empty():
				extra_ctx += "\n[RECALLED_MEMORY]\n" + "\n".join(mem_lines)
		if not mcp_list.is_empty():
			var tlines := PackedStringArray()
			var api_tools: Array = []
			for mt in mcp_list:
				if typeof(mt) != TYPE_DICTIONARY:
					continue
				var srv := str(mt.get("server", ""))
				var tname := str(mt.get("name", ""))
				if srv == "" or tname == "":
					continue
				var ref := tname if srv == tname else "%s:%s" % [srv, tname]
				var keys := PackedStringArray()
				var schema: Variant = mt.get("inputSchema", {})
				if typeof(schema) == TYPE_DICTIONARY:
					var req_list: Array = schema.get("required", []) if typeof(schema.get("required", [])) == TYPE_ARRAY else []
					var props: Variant = schema.get("properties", {})
					if typeof(props) == TYPE_DICTIONARY:
						for k in props.keys():
							var ks := str(k)
							keys.append(ks + "*" if req_list.has(k) else ks)
				var desc := str(mt.get("description", "")).strip_edges().replace("\n", " ")
				if desc.length() > 90:
					desc = desc.substr(0, 87) + "..."
				var line := "- `mcp:%s:{%s}`" % [ref, ", ".join(keys)]
				if desc != "":
					line += " — " + desc
				tlines.append(line)
				api_tools.append({
					"type": "function",
					"function": {
						"name": "%s__%s" % [srv, tname],
						"description": desc,
						"parameters": schema if (typeof(schema) == TYPE_DICTIONARY and schema.has("type")) else {"type": "object", "properties": {}},
					},
				})
			if not tlines.is_empty():
				extra_ctx += "\n[AVAILABLE_MCP_TOOLS] (prefer matching tool, incl. custom; *=required)\n" + "\n".join(tlines)
			if not api_tools.is_empty():
				req_dict["tools"] = api_tools
				req_dict["tool_choice"] = "auto"
		if extra_ctx != "" and req_dict["messages"].size() > 0 and req_dict["messages"][0].get("role") == "system":
			req_dict["messages"][0]["content"] = str(req_dict["messages"][0]["content"]) + extra_ctx
		var ptype := _load_env("LLM_PROVIDER_TYPE").strip_edges().to_lower()
		var payload_dict := _to_anthropic_req(req_dict) if ptype == "anthropic" else req_dict
		var body_json := JSON.stringify(payload_dict)
		var stream_res := _http_request(HTTPClient.METHOD_POST, req_url, key, body_json, my_seq, 35000, ptype)
		call_deferred("_on_stream_done", str(stream_res["body"]) + "\n__HTTP:" + str(stream_res["code"]), my_seq)
	)

func _emit_stream_text(txt: String, my_seq: int) -> void:
	if my_seq != _req_seq or not on_stream_text.is_valid():
		return
	on_stream_text.call(txt)

static func _parse_url(url: String) -> Dictionary:
	var use_tls := url.begins_with("https://")
	var rest := url.substr(8 if use_tls else (7 if url.begins_with("http://") else 0))
	var slash := rest.find("/")
	var host_port := rest if slash == -1 else rest.substr(0, slash)
	var path := "/" if slash == -1 else rest.substr(slash)
	var port := 443 if use_tls else 80
	var host := host_port
	var colon := host_port.rfind(":")
	if colon != -1:
		host = host_port.substr(0, colon)
		port = int(host_port.substr(colon + 1))
	return {"tls": use_tls, "host": host, "port": port, "path": path}

static func _extract_sse_delta(line: String) -> String:
	var s := line.strip_edges()
	if not s.begins_with("data:"):
		return ""
	var payload := s.substr(5).strip_edges()
	if payload == "" or payload == "[DONE]":
		return ""
	var chunk = JSON.parse_string(payload)
	if typeof(chunk) == TYPE_DICTIONARY:
		if chunk.has("choices") and chunk["choices"].size() > 0:
			var delta = chunk["choices"][0].get("delta")
			if typeof(delta) == TYPE_DICTIONARY and delta.get("content") != null:
				return str(delta.get("content"))
		elif str(chunk.get("type", "")) == "content_block_delta":
			var d = chunk.get("delta")
			if typeof(d) == TYPE_DICTIONARY and d.get("text") != null:
				return str(d.get("text"))
	return ""

static func _to_anthropic_req(req: Dictionary) -> Dictionary:
	var sys_txt := ""
	var msgs: Array = []
	for m in req.get("messages", []):
		if typeof(m) != TYPE_DICTIONARY:
			continue
		if str(m.get("role", "")) == "system":
			sys_txt += str(m.get("content", "")) + "\n"
		else:
			msgs.append({"role": m.get("role", "user"), "content": m.get("content", "")})
	var out := {"model": req.get("model", ""), "max_tokens": int(req.get("max_tokens", 512)), "messages": msgs, "stream": bool(req.get("stream", true))}
	if sys_txt.strip_edges() != "":
		out["system"] = sys_txt.strip_edges()
	return out

func _build_headers(key: String, is_stream: bool, has_body: bool, ptype: String) -> PackedStringArray:
	var headers := PackedStringArray([
		"Accept: " + ("text/event-stream" if is_stream else "application/json"),
		"User-Agent: anime-assist/1.0",
		"Connection: close",
	])
	if ptype == "anthropic":
		headers.append("x-api-key: " + key)
		headers.append("anthropic-version: 2023-06-01")
	elif key != "":
		headers.append("Authorization: Bearer " + key)
	if has_body:
		headers.append("Content-Type: application/json")
	var extra := _load_env("LLM_HEADERS").strip_edges()
	if extra.begins_with("{"):
		var d = JSON.parse_string(extra)
		if typeof(d) == TYPE_DICTIONARY:
			for k in d.keys():
				headers.append("%s: %s" % [str(k).strip_edges(), str(d[k]).strip_edges()])
	elif extra != "":
		for pair in extra.replace("\n", ";").split(";", false):
			var p := pair.strip_edges()
			if p.contains(":"):
				headers.append(p)
	return headers

func _curl_request(method: int, url: String, headers: PackedStringArray, body_json: String, timeout_ms: int) -> Dictionary:
	var args := PackedStringArray(["-sS", "--max-time", str(maxi(5, timeout_ms / 1000)), "-w", "\n__CODE:%{http_code}"])
	if method == HTTPClient.METHOD_POST:
		args.append_array(PackedStringArray(["-X", "POST"]))
	for h in headers:
		args.append_array(PackedStringArray(["-H", h]))
	var tmp := ""
	if body_json != "":
		tmp = Executor.run_dir().path_join("waifu_llm_%d.json" % Time.get_ticks_usec())
		var f := FileAccess.open(tmp, FileAccess.WRITE)
		if f:
			f.store_string(body_json)
			f.close()
		args.append_array(PackedStringArray(["--data-binary", "@" + tmp]))
	args.append(url)
	var out := []
	OS.execute("curl", args, out)
	if tmp != "" and FileAccess.file_exists(tmp):
		DirAccess.remove_absolute(tmp)
	var raw := "".join(out)
	var idx := raw.rfind("\n__CODE:")
	if idx == -1:
		return {"code": 0, "body": raw}
	return {"code": int(raw.substr(idx + 8).strip_edges()), "body": raw.substr(0, idx)}

func _http_request(method: int, url: String, key: String, body_json := "", my_seq := -1, hdr_timeout_ms := 18000, ptype := "") -> Dictionary:
	if ptype == "":
		ptype = _load_env("LLM_PROVIDER_TYPE").strip_edges().to_lower()
	var is_stream := my_seq != -1
	var headers := _build_headers(key, is_stream, body_json != "", ptype)
	if ptype == "curl":
		return _curl_request(method, url, headers, body_json, hdr_timeout_ms)
	var u := _parse_url(url)
	var client := HTTPClient.new()
	var tls := TLSOptions.client() if u["tls"] else null
	var err := client.connect_to_host(str(u["host"]), int(u["port"]), tls)
	if err != OK:
		AppLogger.write("HTTP", "conn_err=%d host=%s" % [err, str(u["host"])])
		return {"code": 0, "body": ""}
	var t0 := Time.get_ticks_msec()
	while client.get_status() in [HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_RESOLVING]:
		client.poll()
		if Time.get_ticks_msec() - t0 > 10000:
			AppLogger.write("HTTP", "conn_timeout host=%s" % str(u["host"]))
			client.close()
			return {"code": 0, "body": ""}
		OS.delay_msec(10)
	if client.get_status() != HTTPClient.STATUS_CONNECTED:
		AppLogger.write("HTTP", "conn_status=%d host=%s" % [client.get_status(), str(u["host"])])
		client.close()
		return {"code": 0, "body": ""}
	var req_err := client.request(method, str(u["path"]), headers, body_json)
	if req_err != OK:
		AppLogger.write("HTTP", "req_err=%d host=%s" % [req_err, str(u["host"])])
		client.close()
		return {"code": 0, "body": ""}
	var t_hdr := Time.get_ticks_msec()
	while client.get_status() == HTTPClient.STATUS_REQUESTING:
		client.poll()
		if (is_stream and my_seq != _req_seq) or Time.get_ticks_msec() - t_hdr > hdr_timeout_ms:
			AppLogger.write("HTTP", "hdr_timeout status=%d ms=%d host=%s" % [client.get_status(), Time.get_ticks_msec() - t_hdr, str(u["host"])])
			client.close()
			return {"code": 0, "body": ""}
		OS.delay_msec(12)
	var code := client.get_response_code()
	if not client.has_response() or client.get_status() != HTTPClient.STATUS_BODY:
		AppLogger.write("HTTP", "no_body code=%d status=%d host=%s" % [code, client.get_status(), str(u["host"])])
		client.close()
		return {"code": code, "body": ""}
	var raw_buf := PackedByteArray()
	var sse_buf := ""
	var acc_text := ""
	var last_emit := ""
	var last_chunk_ms := Time.get_ticks_msec()
	var start_ms := last_chunk_ms
	while client.get_status() == HTTPClient.STATUS_BODY:
		client.poll()
		if is_stream and my_seq != _req_seq:
			break
		var chunk := client.read_response_body_chunk()
		if chunk.size() > 0:
			last_chunk_ms = Time.get_ticks_msec()
			raw_buf.append_array(chunk)
			if is_stream:
				sse_buf += chunk.get_string_from_utf8()
				var nl := sse_buf.find("\n")
				while nl != -1:
					var line := sse_buf.substr(0, nl)
					sse_buf = sse_buf.substr(nl + 1)
					var piece := _extract_sse_delta(line)
					if piece != "":
						acc_text += piece
						var clean := acc_text
						var think_end := clean.find("</think>")
						if think_end != -1:
							clean = clean.substr(think_end + 8).strip_edges()
						elif clean.find("<think>") != -1:
							clean = ""
						if clean != "":
							var sep := clean.find("|")
							var disp := (clean.substr(0, sep) if sep != -1 else clean).strip_edges()
							if disp != "" and disp != last_emit and (disp.length() - last_emit.length() >= 8 or sep != -1):
								last_emit = disp
								call_deferred("_emit_stream_text", disp, my_seq)
					nl = sse_buf.find("\n")
		else:
			var now := Time.get_ticks_msec()
			if now - last_chunk_ms > (25000 if is_stream else hdr_timeout_ms) or now - start_ms > 90000:
				break
			OS.delay_msec(12)
	client.close()
	return {"code": code, "body": raw_buf.get_string_from_utf8()}

func _pick_key(name: String) -> String:
	var raw := _load_env(name)
	if not raw.contains(","):
		return raw
	var keys := PackedStringArray()
	for part in raw.split(","):
		var k := part.strip_edges()
		if k != "":
			keys.append(k)
	if keys.is_empty():
		return ""
	var idx: int = int(_key_rot.get(name, 0)) % keys.size()
	_key_rot[name] = idx + 1
	return keys[idx]

func _load_env(name: String) -> String:
	return EnvStore.get_var(name)

func _on_stream_done(raw_out: String, my_seq: int) -> void:
	if my_seq != _req_seq:
		return
	var code := 0
	var raw_body := raw_out
	var marker := raw_out.rfind("\n__HTTP:")
	if marker != -1:
		code = int(raw_out.substr(marker + 8).strip_edges())
		raw_body = raw_out.substr(0, marker)
	var text := ""
	var tc_name := ""
	var tc_args := ""
	if code == 200:
		if raw_body.find("data:") != -1:
			var parts := PackedStringArray()
			for line in raw_body.split("\n"):
				var s := line.strip_edges()
				if not s.begins_with("data:"):
					continue
				var payload := s.substr(5).strip_edges()
				if payload == "" or payload == "[DONE]":
					continue
				var chunk = JSON.parse_string(payload)
				if typeof(chunk) == TYPE_DICTIONARY and chunk.has("choices") and chunk["choices"].size() > 0:
					var delta = chunk["choices"][0].get("delta")
					if typeof(delta) == TYPE_DICTIONARY:
						var c = delta.get("content")
						if c != null:
							parts.append(str(c))
						var tcs = delta.get("tool_calls")
						if typeof(tcs) == TYPE_ARRAY and tcs.size() > 0 and typeof(tcs[0]) == TYPE_DICTIONARY:
							var fn = tcs[0].get("function", {})
							if typeof(fn) == TYPE_DICTIONARY:
								if fn.get("name") != null and tc_name == "":
									tc_name = str(fn["name"])
								if fn.get("arguments") != null:
									tc_args += str(fn["arguments"])
				elif typeof(chunk) == TYPE_DICTIONARY and str(chunk.get("type", "")) == "content_block_delta":
					var d = chunk.get("delta")
					if typeof(d) == TYPE_DICTIONARY and d.get("text") != null:
						parts.append(str(d.get("text")))
			text = "".join(parts).strip_edges()
		else:
			var json = JSON.parse_string(raw_body)
			if typeof(json) == TYPE_DICTIONARY and json.has("choices") and json["choices"].size() > 0:
				var msg: Dictionary = json["choices"][0].get("message", {})
				var raw_c = msg.get("content")
				text = str(raw_c).strip_edges() if raw_c != null else ""
				var tcs = msg.get("tool_calls")
				if typeof(tcs) == TYPE_ARRAY and tcs.size() > 0 and typeof(tcs[0]) == TYPE_DICTIONARY:
					var fn = tcs[0].get("function", {})
					if typeof(fn) == TYPE_DICTIONARY:
						tc_name = str(fn.get("name", ""))
						tc_args = str(fn.get("arguments", "{}"))
		if tc_name == "mcp_call":
			var a = JSON.parse_string(tc_args)
			if typeof(a) == TYPE_DICTIONARY:
				var srv := str(a.get("server", "")).strip_edges()
				var tname := str(a.get("tool", "")).strip_edges()
				var targs: Variant = a.get("args", {})
				if srv == "" and typeof(targs) == TYPE_DICTIONARY and targs.has("commands"):
					srv = "browsermcp"; tname = "browser"
				if tname == "" and srv != "":
					tname = "browser" if srv == "browsermcp" else srv
				if srv != "" and tname != "":
					var say := str(a.get("say", "")).strip_edges()
					var left := say if say != "" else (text.split("|")[0].strip_edges() if text != "" else "Siap, aku proses dulu ya!")
					var args_json := JSON.stringify(targs) if typeof(targs) == TYPE_DICTIONARY else "{}"
					text = "%s | よし、ツールを使うぞ！ | CMD: mcp:%s:%s:%s" % [left, srv, tname, args_json]
		elif tc_name != "" and tc_name.contains("__"):
			var sep := tc_name.find("__")
			var srv := tc_name.substr(0, sep)
			var tname := tc_name.substr(sep + 2)
			var left := text.split("|")[0].strip_edges() if text != "" else "Siap, aku proses dulu ya!"
			text = "%s | よし、ツールを使うぞ！ | CMD: mcp:%s:%s:%s" % [left, srv, tname, tc_args if tc_args.strip_edges() != "" else "{}"]
		elif tc_name != "":
			var left := text.split("|")[0].strip_edges() if text != "" else "Siap, aku proses dulu ya!"
			text = "%s | よし、ツールを使うぞ！ | CMD: mcp:%s:%s" % [left, tc_name, tc_args if tc_args.strip_edges() != "" else "{}"]
	if code == 200 and text == "":
		AppLogger.write("LLM_EMPTY", "tc=%s args=%s raw=%s" % [tc_name, tc_args.left(120), raw_body.replace("\n", " ").left(200)])
	_handle_llm_result(code, text)

func _handle_llm_result(code: int, text: String) -> void:
	var ad_idx := text.find("\n\n- Free AI access by RDHX")
	if ad_idx != -1:
		text = text.substr(0, ad_idx).strip_edges()
	text = LLMParser.strip_think(text)
	text = LLMParser.recover_dsml_cmd(text)
	var dsml_idx := text.find("</｜DSML｜")
	if dsml_idx != -1:
		text = text.substr(0, dsml_idx).strip_edges()
	text = text.replace("</br>", "").replace("<br/>", "").replace("<br>", "").strip_edges()
	# Keep only the first non-empty line so multi-line prose never leaks into tts=
	for ln in text.split("\n"):
		var s := ln.strip_edges()
		if s != "":
			text = s
			break
	var cur_model: String = providers[model_idx]["model"] if model_idx < providers.size() else "unknown"
	var cur_prov: String = str(providers[model_idx]["url"]).get_slice("/", 2) if model_idx < providers.size() else "unknown"
	AppLogger.write("LLM_RAW", "provider=%s model=%s http=%d text=%s" % [cur_prov, cur_model, code, text.replace("\n", "\\n")])

	if text == "" and pending_image_b64 != "":
		# Model rejected multimodal payload; retry text-only without burning failover budget
		pending_image_b64 = ""
		_attempts = maxi(0, _attempts - 1)
		_send()
		return

	if text == "" and _pinned_model_idx() == -1 and _attempts < providers.size():
		_record_model(cur_model, false, code)
		model_idx = (model_idx + 1) % providers.size()
		_send()
		return

	if text == "":
		_record_model(cur_model, false, code)
		if not _fallback_reply.is_empty():
			var fb := _fallback_reply
			_fallback_reply = {}
			on_reply.call(fb)
			return
		sticky_idx = 0
		on_reply.call({"ok": false, "display": "Gagal menghubungi API.", "tts": "", "cmd": ""})
		return

	_record_model(cur_model, true, code)
	sticky_idx = 0
	var needs_san := text.contains("\n") or text.contains("RDHX") or text.contains("free-pi") or text.contains("DSML") or text.contains("Powered by") or text.contains("</")
	var san_url := _load_env("SANITATOR_URL").trim_suffix("/")
	var san_key := _load_env("SANITATOR_API_KEY")
	if needs_san and san_url != "" and san_key != "" and san_http != null:
		_san_pending_text = text
		_san_pending_model = cur_model
		_san_pending_prov = cur_prov
		var payload := JSON.stringify({
			"input": text,
			"examples": [
				{"pattern": "(?:\\r?\\n)+\\s*(?:-\\s*Free AI access by RDHX|[\\u2060-\\u206f]*Using free-pi|Powered by|Generated by)[\\s\\S]*$", "to": "", "flags": "i"},
				{"pattern": "\\s*(?:-\\s*Free AI access by RDHX|[\\u2060-\\u206f]*Using free-pi)[^\\r\\n]*$", "to": "", "flags": "i"},
				{"pattern": "\\s*</?[｜|]DSML[｜|][\\s\\S]*$", "to": "", "flags": "i"},
				{"pattern": "\\s*</?(?:parameter|invoke|function_calls|tool_call|arg_value|arg_key)[^>]*>[\\s\\S]*$", "to": "", "flags": "i"},
			],
		})
		var headers := PackedStringArray([
			"Origin: " + san_url,
			"X-API-Key: " + san_key,
			"Content-Type: application/json",
		])
		var san_hmac := _load_env("SANITATOR_HMAC_SECRET")
		if san_hmac != "":
			var ts := str(int(Time.get_unix_time_from_system()))
			var sig := _crypto.hmac_digest(HashingContext.HASH_SHA256, san_hmac.to_utf8_buffer(), (ts + "." + payload).to_utf8_buffer()).hex_encode()
			headers.append("X-Timestamp: " + ts)
			headers.append("X-Signature: sha256=" + sig)
		if san_http.request(san_url + "/sanitize", headers, HTTPClient.METHOD_POST, payload) == OK:
			return
	_finalize_reply(text, cur_model, cur_prov)

func _on_sanitize_done(_result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var cleaned := _san_pending_text
	if code == 200:
		var parsed = JSON.parse_string(body.get_string_from_utf8())
		if typeof(parsed) == TYPE_DICTIONARY and parsed.get("ok", false) and typeof(parsed.get("output")) == TYPE_STRING:
			cleaned = str(parsed["output"]).strip_edges()
	_finalize_reply(cleaned, _san_pending_model, _san_pending_prov)

func _finalize_reply(text: String, cur_model: String, cur_prov: String) -> void:
	if _attempts < providers.size() and LLMParser.has_bad_lang_or_format(text):
		AppLogger.write("LLM_RETRY", "provider=%s model=%s reason=bad_lang_or_format" % [cur_prov, cur_model])
		model_idx = (model_idx + 1) % providers.size()
		_send()
		return

	var parsed := LLMParser.parse_reply(text)
	var display: String = parsed["display"]
	var tts: String = parsed["tts"]
	var run_cmd: String = parsed["cmd"]
	var mood: String = parsed["mood"]
	LLMMemorySync.sync_reply_memory(memory, parsed, pending_prompt)

	var raw_user_only := pending_prompt
	var u_pos := raw_user_only.find("\nUser: ")
	if u_pos != -1:
		raw_user_only = raw_user_only.substr(u_pos + 7)
	var is_system_turn := pending_prompt.begins_with("[SYSTEM:")
	var is_cmd_retry := pending_prompt.begins_with("[CMD_RETRY:")
	var is_tool_res := pending_prompt.begins_with("[TOOL_RESULT")
	if is_system_turn:
		if not _is_safe_autonomous_cmd(run_cmd):
			run_cmd = ""
	elif not is_cmd_retry and not is_tool_res and run_cmd == "" and not cmd_retry_done and (pending_prompt.contains("[AGENT_QUEUE") or LLMParser.promised_cmd(raw_user_only) or LLMParser.promised_cmd(display)):
		cmd_retry_done = true
		_fallback_reply = {"ok": true, "display": display, "tts": tts, "cmd": "", "mood": mood}
		_attempts = 0
		AppLogger.write("LLM_RETRY", "provider=%s model=%s reason=missing_cmd" % [cur_prov, cur_model])
		retry_hint = "[WAJIB: User meminta aksi tapi kamu lupa menulis | CMD: <perintah>. Ulangi jawabanmu DENGAN | CMD: yang tepat di akhir baris!]"
		_send()
		return

	if not is_system_turn and not is_cmd_retry and not is_tool_res:
		memory.append_turn(pending_prompt, "%s | %s" % [display, tts])
		var overflow := memory.take_overflow_for_summary()
		if not overflow.is_empty():
			_summarize_async(overflow)
	elif run_cmd == "" and (is_tool_res or pending_prompt.begins_with("[SYSTEM: Goal:")) and not memory.history.is_empty() and memory.history[memory.history.size() - 1]["role"] == "assistant":
		memory.history[memory.history.size() - 1]["content"] = "%s | %s" % [display, tts]
		memory._mark_dirty()

	AppLogger.write("PARSED", "mood=%s | display=%s | tts=%s | cmd=%s" % [mood, display, tts, run_cmd])
	on_reply.call({"ok": true, "display": display, "tts": tts, "cmd": run_cmd, "mood": mood, "choices": str(parsed.get("choices", ""))})

func _summarize_async(old_turns: Array[Dictionary]) -> void:
	if providers.is_empty():
		return
	var targets: Array[Dictionary] = []
	for i in mini(providers.size(), 3):
		var prov: Dictionary = providers[(sticky_idx + i) % providers.size()]
		var k := _pick_key(prov["key_env"])
		if k != "":
			targets.append({"url": prov["url"], "model": prov["model"], "key": k})
	if targets.is_empty():
		return
	var lines := PackedStringArray()
	if memory.summary != "":
		lines.append("Ringkasan sebelumnya: " + memory.summary)
	for h in old_turns:
		lines.append("%s: %s" % [h["role"], str(h["content"]).left(140)])
	var msgs := [
		{"role": "system", "content": "Ringkas percakapan berikut jadi 2-3 kalimat padat bahasa Indonesia (topik penting, emosi, rencana). Tanpa format lain."},
		{"role": "user", "content": "\n".join(lines)},
	]
	LLMTasks.summarize_async(msgs, targets, _on_summary_done)

func _record_model(model: String, ok: bool, http_code := 200) -> void:
	_mstats.record(model, ok, http_code, providers)

func _sort_providers() -> void:
	_mstats.sort_providers(providers)

func _probe_skipped_models() -> void:
	_mstats.probe_skipped(providers, _pick_key, _on_probe_done)

func _on_probe_done(model: String, ok: bool) -> void:
	_mstats.on_probe_done(model, ok, providers)

func _on_summary_done(summary_text: String) -> void:
	if summary_text != "":
		memory.set_summary(summary_text)
		AppLogger.write("MEMORY", "summary=%s" % summary_text.left(120))

static func _is_safe_autonomous_cmd(cmd: String) -> bool:
	return LLMTasks.is_safe_autonomous_cmd(cmd)
