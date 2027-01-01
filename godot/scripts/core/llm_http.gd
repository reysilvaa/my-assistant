extends RefCounted

const EnvStore := preload("res://scripts/core/env_store.gd")

static func parse_url(url: String) -> Dictionary:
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

static func extract_sse_delta(line: String) -> String:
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

static func to_anthropic_req(req: Dictionary) -> Dictionary:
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

static func build_headers(key: String, is_stream: bool, has_body: bool, ptype: String) -> PackedStringArray:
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
	var extra := EnvStore.get_var("LLM_HEADERS", "").strip_edges()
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

static func curl_request(method: int, url: String, headers: PackedStringArray, body_json: String, timeout_ms: int) -> Dictionary:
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
