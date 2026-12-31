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
	var stages := PackedStringArray()
	for stg in tok.split(">", false):
		var parts := stg.split(",", false)
		var allow_xz := stg.contains("body=peek") or stg.contains("body=close") or stg.contains("body=selfie")
		var kv := PackedStringArray()
		var has_yaw := false
		var has_legs := false
		for part in parts:
			var p := part.strip_edges()
			var pl := p.to_lower()
			if not p.contains("=") or pl == "body=walk" or pl == "legs=walk":
				continue
			if not allow_xz and (pl.begins_with("x=") or pl.begins_with("z=")):
				continue
			has_yaw = has_yaw or pl.begins_with("yaw=")
			has_legs = has_legs or pl.begins_with("legs=")
			if pl.begins_with("speed="):
				p = "speed=%.2f" % clampf(float(p.substr(6)), 0.85, 1.20)
			elif pl.begins_with("amp="):
				p = "amp=%.2f" % clampf(float(p.substr(4)), 0.80, 1.20)
			kv.append(p)
		if has_yaw and not has_legs:
			kv.append("legs=step")
		if not kv.is_empty():
			stages.append(",".join(kv))
	return ">".join(stages)

static func needs_explanation(cmd: String) -> bool:
	for simple in ["mcp:media:", "mcp:telegram:", "mcp:notify:", "mcp:volume:", "mcp:notes:", "--tg-", "--open-file", "--open"]:
		if cmd.contains(simple):
			return false
	return true
