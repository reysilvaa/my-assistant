extends RefCounted

const EnvStore := preload("res://scripts/core/env_store.gd")

static func _base_url() -> String:
	var addr := EnvStore.get_var("SYSD_ADDR", "127.0.0.1:5056")
	return "http://" + addr

static func _auth_args() -> PackedStringArray:
	var args := PackedStringArray()
	var tok := EnvStore.get_var("SYSD_TOKEN", "")
	if tok != "":
		args.append("-H")
		args.append("Authorization: Bearer " + tok)
	return args

static func memory_search(query: String) -> Array:
	var q := query.strip_edges().uri_encode()
	var out := []
	var args := PackedStringArray(["-sS", "--max-time", "1.5"]) + _auth_args() + PackedStringArray([_base_url() + "/memory/search?q=" + q])
	if OS.execute("curl", args, out) != 0:
		return []
	var parsed = JSON.parse_string("".join(out))
	if typeof(parsed) == TYPE_DICTIONARY and typeof(parsed.get("hits")) == TYPE_ARRAY:
		return parsed["hits"]
	return []

static func memory_save_async(kind: String, text: String, tags := "") -> void:
	if text.strip_edges() == "":
		return
	var body := JSON.stringify({"kind": kind, "text": text.strip_edges(), "tags": tags})
	WorkerThreadPool.add_task(func():
		var tmp := ProjectSettings.globalize_path("user://mem_req_%d.json" % Time.get_ticks_usec())
		var f := FileAccess.open(tmp, FileAccess.WRITE)
		if f == null:
			return
		f.store_string(body)
		f.close()
		var out := []
		var args := PackedStringArray(["-sS", "--max-time", "2", "-X", "POST", "-H", "Content-Type: application/json", "--data-binary", "@" + tmp]) + _auth_args() + PackedStringArray([_base_url() + "/memory/save"])
		OS.execute("curl", args, out)
		DirAccess.remove_absolute(tmp)
	)

static func mcp_tools() -> Array:
	var out := []
	var args := PackedStringArray(["-sS", "--max-time", "1.5"]) + _auth_args() + PackedStringArray([_base_url() + "/mcp/tools"])
	if OS.execute("curl", args, out) != 0:
		return []
	var parsed = JSON.parse_string("".join(out))
	if typeof(parsed) == TYPE_DICTIONARY and typeof(parsed.get("tools")) == TYPE_ARRAY:
		return parsed["tools"]
	return []

static func mcp_call(server: String, tool: String, tool_args: Dictionary) -> Dictionary:
	var body := JSON.stringify({"server": server, "tool": tool, "args": tool_args})
	var tmp := ProjectSettings.globalize_path("user://mcp_req_%d.json" % Time.get_ticks_usec())
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "code": -1, "output": "failed to write temp request"}
	f.store_string(body)
	f.close()
	var out := []
	var args := PackedStringArray(["-sS", "--max-time", "20", "-w", "\n__HTTP:%{http_code}", "-X", "POST", "-H", "Content-Type: application/json", "--data-binary", "@" + tmp]) + _auth_args() + PackedStringArray([_base_url() + "/mcp/call"])
	var code := OS.execute("curl", args, out)
	DirAccess.remove_absolute(tmp)
	var raw := "".join(out)
	var http_code := 0
	var marker := raw.rfind("\n__HTTP:")
	if marker != -1:
		http_code = int(raw.substr(marker + 8).strip_edges())
		raw = raw.substr(0, marker)
	raw = raw.strip_edges()
	var ok := code == 0 and http_code >= 200 and http_code < 300
	return {"ok": ok, "code": http_code if http_code > 0 else code, "output": raw.left(2400)}
