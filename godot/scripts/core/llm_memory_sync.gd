extends RefCounted

const SysdAPI := preload("res://scripts/core/sysd_api.gd")
const AppLogger := preload("res://scripts/core/logger.gd")

static func _time_bucket() -> String:
	var h: int = int(Time.get_datetime_dict_from_system()["hour"])
	if h >= 5 and h < 11: return "pagi"
	if h >= 11 and h < 15: return "siang"
	if h >= 15 and h < 19: return "sore"
	return "malam"

static func build_relevant_block(prompt: String, max_hits := 4) -> String:
	var rel_lines: PackedStringArray = []
	for hit in SysdAPI.memory_search(prompt + " " + _time_bucket()):
		if typeof(hit) == TYPE_DICTIONARY and str(hit.get("kind", "")) != "dance":
			var txt := str(hit.get("text", "")).strip_edges()
			if txt != "":
				rel_lines.append("[%s] %s" % [str(hit.get("kind", "fact")), txt.left(120)])
				if rel_lines.size() >= max_hits:
					break
	return ("\n[Memori relevan: " + "; ".join(rel_lines) + "]") if not rel_lines.is_empty() else ""

static func sync_reply_memory(memory, parsed: Dictionary, pending_prompt: String) -> void:
	var tb := _time_bucket()
	if parsed["fact"] != "":
		memory.add_fact(parsed["fact"])
		SysdAPI.memory_save_async("fact", parsed["fact"], tb)
	if parsed["learn"] != "":
		memory.add_lesson(parsed["learn"])
		SysdAPI.memory_save_async("lesson", parsed["learn"], tb)
		AppLogger.write("LEARN", parsed["learn"])
	else:
		var u_low := pending_prompt.to_lower()
		var u_i := u_low.find("\nuser: ")
		var u_clean := pending_prompt.substr(u_i + 7).strip_edges() if u_i != -1 else pending_prompt.strip_edges()
		var ul := u_clean.to_lower()
		if not ul.begins_with("["):
			if ul.contains("jangan ") or ul.contains("bukan ") or ul.contains("salah") or ul.contains("jelek") or ul.contains("kaku") or ul.contains("panggil aku ") or ul.contains("panggil gua "):
				var auto_l := ("User koreksi: " + u_clean).left(120)
				memory.add_lesson(auto_l)
				SysdAPI.memory_save_async("lesson", auto_l, tb)
			elif (ul.contains("bagus") or ul.contains("lucu") or ul.contains("keren") or ul.contains("mantap") or ul.contains("imut")) and not memory.history.is_empty():
				SysdAPI.memory_save_async("lesson", ("Disukai (%s): %s" % [tb, str(memory.history[memory.history.size() - 1].get("content", "")).left(80)]), tb)
	if parsed["feel"] != "":
		memory.set_user_mood(parsed["feel"])
