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
		var out := []
		var args := PackedStringArray(["-sS", "--max-time", "2", "-X", "POST", "-H", "Content-Type: application/json", "-d", body]) + _auth_args() + PackedStringArray([_base_url() + "/memory/save"])
		OS.execute("curl", args, out)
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
	var out := []
	var args := PackedStringArray(["-sS", "--max-time", "20", "-X", "POST", "-H", "Content-Type: application/json", "-d", body]) + _auth_args() + PackedStringArray([_base_url() + "/mcp/call"])
	var code := OS.execute("curl", args, out)
	var raw := ("".join(out)).strip_edges()
	return {"ok": code == 0, "code": code, "output": raw.left(2400)}
