extends RefCounted

const SysdAPI := preload("res://scripts/core/sysd_api.gd")
const AppLogger := preload("res://scripts/core/logger.gd")

static func build_relevant_block(prompt: String, max_hits := 4) -> String:
	var rel_lines: PackedStringArray = []
	for hit in SysdAPI.memory_search(prompt):
		if typeof(hit) == TYPE_DICTIONARY and str(hit.get("kind", "")) != "dance":
			var txt := str(hit.get("text", "")).strip_edges()
			if txt != "":
				rel_lines.append("[%s] %s" % [str(hit.get("kind", "fact")), txt.left(120)])
				if rel_lines.size() >= max_hits:
					break
	return ("\n[Memori relevan: " + "; ".join(rel_lines) + "]") if not rel_lines.is_empty() else ""

static func sync_reply_memory(memory, parsed: Dictionary, pending_prompt: String) -> void:
	if parsed["fact"] != "":
		memory.add_fact(parsed["fact"])
		SysdAPI.memory_save_async("fact", parsed["fact"])
	if parsed["learn"] != "":
		memory.add_lesson(parsed["learn"])
		SysdAPI.memory_save_async("lesson", parsed["learn"])
		AppLogger.write("LEARN", parsed["learn"])
	else:
		var u_low := pending_prompt.to_lower()
		var u_i := u_low.find("\nuser: ")
		var u_clean := pending_prompt.substr(u_i + 7).strip_edges() if u_i != -1 else pending_prompt.strip_edges()
		var ul := u_clean.to_lower()
		if not ul.begins_with("[") and (ul.contains("jangan ") or ul.contains("bukan ") or ul.contains("salah") or ul.contains("panggil aku ") or ul.contains("panggil gua ")):
			var auto_l := ("User koreksi: " + u_clean).left(120)
			memory.add_lesson(auto_l)
			SysdAPI.memory_save_async("lesson", auto_l)
	if parsed["feel"] != "":
		memory.set_user_mood(parsed["feel"])
