extends RefCounted

const EnvStore := preload("res://scripts/core/env_store.gd")

static func _base_url() -> String:
	var addr := EnvStore.get_var("SYSD_ADDR", "127.0.0.1:5056")
	return "http://" + addr

static func auth_args() -> PackedStringArray:
	var args := PackedStringArray()
	var tok := EnvStore.get_var("SYSD_TOKEN", "")
	if tok != "":
		args.append("-H")
		args.append("Authorization: Bearer " + tok)
	return args

static func _get_json(path: String, timeout_s := "1.5") -> Variant:
	var out := []
	var args := PackedStringArray(["-sS", "--max-time", timeout_s]) + auth_args() + PackedStringArray([_base_url() + path])
	return JSON.parse_string("".join(out)) if OS.execute("curl", args, out) == 0 else null

static func _post_json(path: String, payload: Dictionary, timeout_s := "20") -> Dictionary:
	var tmp := ProjectSettings.globalize_path("user://sysd_req_%d.json" % Time.get_ticks_usec())
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "code": -1, "output": "failed to write temp request"}
	f.store_string(JSON.stringify(payload))
	f.close()
	var out := []
	var args := PackedStringArray(["-sS", "--max-time", timeout_s, "-w", "\n__HTTP:%{http_code}", "-X", "POST", "-H", "Content-Type: application/json", "--data-binary", "@" + tmp]) + auth_args() + PackedStringArray([_base_url() + path])
	var code := OS.execute("curl", args, out)
	DirAccess.remove_absolute(tmp)
	var raw := "".join(out)
	var http_code := 0
	var marker := raw.rfind("\n__HTTP:")
	if marker != -1:
		http_code = int(raw.substr(marker + 8).strip_edges())
		raw = raw.substr(0, marker)
	var ok := code == 0 and http_code >= 200 and http_code < 300
	return {"ok": ok, "code": http_code if http_code > 0 else code, "output": raw.strip_edges().left(12000)}

static func memory_search(query: String, limit := 8, kind := "") -> Array:
	var url := "/memory/search?q=%s&limit=%d" % [query.strip_edges().uri_encode(), limit]
	if kind != "":
		url += "&kind=" + kind.uri_encode()
	var parsed = _get_json(url)
	return parsed["hits"] if typeof(parsed) == TYPE_DICTIONARY and typeof(parsed.get("hits")) == TYPE_ARRAY else []

static func memory_save_async(kind: String, text: String, tags := "") -> void:
	var clean := text.strip_edges()
	if clean == "":
		return
	WorkerThreadPool.add_task(func(): _post_json("/memory/save", {"kind": kind, "text": clean, "tags": tags}, "2"))

static func memory_delete(text: String) -> bool:
	var clean := text.strip_edges()
	if clean == "":
		return false
	return bool(_post_json("/memory/delete", {"text": clean}, "2").get("ok", false))

static func mcp_tools() -> Array:
	var parsed = _get_json("/mcp/tools")
	return parsed["tools"] if typeof(parsed) == TYPE_DICTIONARY and typeof(parsed.get("tools")) == TYPE_ARRAY else []

static func mcp_call(server: String, tool: String, tool_args: Dictionary, timeout_s := "20") -> Dictionary:
	var r := _post_json("/mcp/call", {"server": server, "tool": tool, "args": tool_args}, timeout_s)
	var raw := str(r.get("output", ""))
	var parsed = JSON.parse_string(raw)
	if typeof(parsed) == TYPE_DICTIONARY and typeof(parsed.get("content")) == TYPE_ARRAY:
		var parts := PackedStringArray()
		for item in parsed["content"]:
			if typeof(item) == TYPE_DICTIONARY and item.has("text"):
				parts.append(str(item["text"]))
		if not parts.is_empty():
			r["output"] = "\n".join(parts).strip_edges().left(4000)
		if bool(parsed.get("isError", false)):
			r["ok"] = false
	return r
