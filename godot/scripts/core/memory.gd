class_name MemoryStore
extends RefCounted

const AppLogger := preload("res://scripts/core/logger.gd")

static func _store_path() -> String:
	return AppLogger.root_dir().path_join("memory.json")

var facts: Array[String] = []
var lessons: Array[String] = []
var history: Array[Dictionary] = []
var summary := ""
var daily_memories: Array[Dictionary] = []
var user_mood := ""
var bot_mood := "happy"
var affection := 60
var ignored_count := 0
var _dirty := false
var _last_save_ms := 0

func load_disk() -> void:
	var path := _store_path()
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	facts.clear()
	for x in parsed.get("facts", []):
		facts.append(str(x))
	lessons.clear()
	for l in parsed.get("lessons", []):
		lessons.append(str(l))
	history.clear()
	for h in parsed.get("history", []):
		if typeof(h) == TYPE_DICTIONARY and h.has("role") and h.has("content"):
			history.append({"role": str(h["role"]), "content": str(h["content"])})
	summary = str(parsed.get("summary", ""))
	daily_memories.clear()
	for dm in parsed.get("daily_memories", []):
		if typeof(dm) == TYPE_DICTIONARY and dm.has("date") and dm.has("text"):
			daily_memories.append({"date": str(dm["date"]), "text": str(dm["text"])})
	user_mood = str(parsed.get("user_mood", ""))
	bot_mood = str(parsed.get("bot_mood", "happy"))
	affection = clampi(int(parsed.get("affection", 60)), 0, 100)

func save_disk() -> void:
	var path := _store_path()
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"facts": facts,
		"lessons": lessons,
		"history": history,
		"summary": summary,
		"daily_memories": daily_memories,
		"user_mood": user_mood,
		"bot_mood": bot_mood,
		"affection": affection,
	}, "  "))
	f.close()
	if DirAccess.rename_absolute(tmp, path) == OK:
		_dirty = false
		_last_save_ms = Time.get_ticks_msec()
	else:
		DirAccess.remove_absolute(tmp)

func _mark_dirty() -> void:
	_dirty = true

func tick_save() -> void:
	if _dirty and Time.get_ticks_msec() - _last_save_ms >= 3000:
		save_disk()

func flush_disk() -> void:
	if _dirty:
		save_disk()

func update_bot_state(aff_delta: int, new_mood := "") -> void:
	var next_aff := clampi(affection + aff_delta, 0, 100)
	var next_mood := new_mood if new_mood != "" else bot_mood
	if next_aff == affection and next_mood == bot_mood:
		return
	affection = next_aff
	bot_mood = next_mood
	_mark_dirty()

func set_user_mood(mood: String) -> void:
	var clean := mood.strip_edges().left(80)
	if clean != "" and clean != user_mood:
		user_mood = clean
		_mark_dirty()

func add_fact(fact: String) -> void:
	var clean := fact.strip_edges().replace("\n", " ")
	if clean == "":
		return
	var eq := clean.find("=")
	if eq > 0 and not clean.substr(0, eq).strip_edges().contains(" "):
		var k := clean.substr(0, eq).strip_edges().to_lower() + "="
		var v := clean.substr(eq + 1).strip_edges()
		for i in facts.size():
			if facts[i].to_lower().begins_with(k):
				if v == "":
					facts.remove_at(i)
				elif facts[i] == k + v:
					return
				else:
					facts[i] = k + v
				_mark_dirty()
				return
		if v == "":
			return
		clean = k + v
	else:
		var low := clean.to_lower()
		for i in facts.size():
			var cur := facts[i].to_lower()
			if cur == low or cur.contains(low):
				return
			if low.contains(cur) or (not cur.contains("=") and _jaccard(cur, low) >= 0.6):
				facts[i] = clean
				_mark_dirty()
				return
	facts.append(clean)
	if facts.size() > 30:
		facts = facts.slice(facts.size() - 30)
	_mark_dirty()

static func _jaccard(a: String, b: String) -> float:
	var wa := {}
	var wb := {}
	for t in a.split(" ", false):
		if t.length() > 2: wa[t] = true
	for t in b.split(" ", false):
		if t.length() > 2: wb[t] = true
	if wa.is_empty() or wb.is_empty():
		return 0.0
	var hit := 0
	for k in wa:
		if wb.has(k): hit += 1
	return float(hit) / float(wa.size() + wb.size() - hit)

func add_lesson(lesson: String) -> void:
	var clean := lesson.strip_edges().replace("\n", " ").left(120)
	if clean == "":
		return
	var low := clean.to_lower()
	for cur in lessons:
		if cur.to_lower() == low or cur.to_lower().contains(low):
			return
	lessons.append(clean)
	if lessons.size() > 15:
		lessons = lessons.slice(lessons.size() - 15)
	_mark_dirty()

func append_turn(user_msg: String, assistant_msg: String) -> void:
	var clean_user := user_msg
	var u_idx := clean_user.find("\nUser: ")
	if clean_user.begins_with("[LIVE_CTX:") and u_idx != -1:
		clean_user = clean_user.substr(u_idx + 7).strip_edges()
	history.append({"role": "user", "content": clean_user})
	history.append({"role": "assistant", "content": assistant_msg})
	_mark_dirty()

func take_overflow_for_summary() -> Array[Dictionary]:
	if history.size() <= 24:
		return []
	var old: Array[Dictionary] = history.slice(0, 12)
	history = history.slice(12)
	_mark_dirty()
	return old

func set_summary(text: String) -> void:
	var clean := text.strip_edges().replace("\n", " ").left(450)
	if clean != "":
		summary = clean
		var today := Time.get_date_string_from_system()
		var updated := false
		for i in daily_memories.size():
			if daily_memories[i]["date"] == today:
				daily_memories[i]["text"] = clean
				updated = true
				break
		if not updated:
			daily_memories.append({"date": today, "text": clean})
		if daily_memories.size() > 30:
			daily_memories = daily_memories.slice(daily_memories.size() - 30)
		_mark_dirty()

func recall_relevant(query: String, limit := 2) -> Array[String]:
	var q := query.to_lower()
	var scored: Array = []
	for dm in daily_memories:
		var t := str(dm["text"])
		var s := _jaccard(q, t.to_lower())
		if s > 0.0:
			scored.append({"score": s, "line": "%s: %s" % [dm["date"], t]})
	scored.sort_custom(func(a, b): return a["score"] > b["score"])
	var out: Array[String] = []
	for i in mini(limit, scored.size()):
		out.append(scored[i]["line"])
	return out

func facts_prompt() -> String:
	var out := ""
	if summary != "":
		out += "\n[Ringkasan obrolan lalu: " + summary + "]"
	if daily_memories.size() > 1:
		var prev: Dictionary = daily_memories[daily_memories.size() - 2]
		out += "\n[Catatan hari sebelumnya (%s): %s]" % [prev["date"], prev["text"]]
	if not facts.is_empty():
		out += "\n[Memori tentang user: " + "; ".join(facts) + "]"
	if not lessons.is_empty():
		out += "\n[Pelajaran dari kesalahan lalu — JANGAN ULANGI: " + "; ".join(lessons) + "]"
	if user_mood != "":
		out += "\n[Perasaan user saat ini: " + user_mood + "]"
	out += "\n[Mood kamu saat ini: %s | Kedekatan: %d/100 | Diabaikan berturut-turut: %dx]" % [bot_mood, affection, ignored_count]
	return out
