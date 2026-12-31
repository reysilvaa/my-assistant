extends RefCounted

static func parse_mcp(cmd: String) -> Dictionary:
	if cmd.begins_with("mcp:"):
		var parts := cmd.split(":", false, 3)
		if parts.size() >= 2:
			var srv := parts[1].strip_edges()
			var tname := srv
			var json_str := ""
			if parts.size() >= 3 and parts[2].strip_edges().begins_with("{"):
				json_str = cmd.substr(cmd.find("{"))
			elif parts.size() >= 3:
				tname = parts[2].strip_edges()
				json_str = parts[3] if parts.size() >= 4 else ""
			var targs := {}
			if json_str != "":
				var parsed = JSON.parse_string(json_str)
				if typeof(parsed) == TYPE_DICTIONARY:
					targs = parsed
			return {"server": srv, "tool": tname, "args": targs}
	return {"server": "shell", "tool": "shell", "args": {"cmd": cmd}}

static func sanitize_pose_token(raw: String) -> String:
	var tok := raw.split(" ")[0].strip_edges().trim_suffix(".").trim_suffix(",").trim_suffix("\"").trim_suffix("'")
	var lt := tok.find("<")
	if lt != -1:
		tok = tok.substr(0, lt).strip_edges()
	return tok

static func needs_explanation(cmd: String) -> bool:
	for simple in ["mcp:media:", "mcp:telegram:", "mcp:notify:", "mcp:volume:", "mcp:notes:", "--tg-", "--open-file", "--open"]:
		if cmd.contains(simple):
			return false
	return true
