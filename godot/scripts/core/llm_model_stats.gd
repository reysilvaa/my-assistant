extends RefCounted

const AppLogger := preload("res://scripts/core/logger.gd")
const LLMTasks := preload("res://scripts/core/llm_tasks.gd")

const STATS_PATH := "user://model_stats.json"

var stats: Dictionary = {}
var cooldown: Dictionary = {}

func load_disk() -> void:
	if not FileAccess.file_exists(STATS_PATH):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(STATS_PATH))
	if typeof(parsed) == TYPE_DICTIONARY:
		if typeof(parsed.get("stats")) == TYPE_DICTIONARY:
			stats = parsed["stats"]
		if typeof(parsed.get("cooldown")) == TYPE_DICTIONARY:
			cooldown = parsed["cooldown"]

func save_disk() -> void:
	var f := FileAccess.open(STATS_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"stats": stats, "cooldown": cooldown}))
		f.close()

func record(model: String, ok: bool, http_code: int, providers: Array) -> void:
	var st: Dictionary = stats.get(model, {"ok": 0, "fail": 0, "streak_fail": 0})
	if ok:
		st["ok"] = int(st["ok"]) + 1
		st["streak_fail"] = 0
		cooldown.erase(model)
	else:
		st["fail"] = int(st["fail"]) + 1
		st["streak_fail"] = int(st["streak_fail"]) + 1
		if int(st["streak_fail"]) >= 2 or http_code == 0 or http_code == 429 or http_code >= 500:
			cooldown[model] = int(Time.get_unix_time_from_system()) + 300
	stats[model] = st
	sort_providers(providers)
	save_disk()

func sort_providers(providers: Array) -> void:
	providers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa: Dictionary = stats.get(a["model"], {"ok": 0, "fail": 0})
		var sb: Dictionary = stats.get(b["model"], {"ok": 0, "fail": 0})
		var score_a := int(sa["ok"]) * 2 - int(sa["fail"]) * 3 + (1 if a.get("fast", false) else 0)
		var score_b := int(sb["ok"]) * 2 - int(sb["fail"]) * 3 + (1 if b.get("fast", false) else 0)
		return score_a > score_b
	)

func probe_skipped(providers: Array, pick_key: Callable, on_done: Callable) -> void:
	if cooldown.is_empty() or providers.is_empty():
		return
	var target: Dictionary = {}
	for p in providers:
		if cooldown.has(p["model"]):
			var key: String = pick_key.call(p["key_env"])
			if key != "":
				target = {"url": p["url"], "model": p["model"], "key": key}
				break
	if target.is_empty():
		return
	LLMTasks.probe_model_async(target, on_done)

func on_probe_done(model: String, ok: bool, providers: Array) -> void:
	if ok:
		cooldown.erase(model)
		var st: Dictionary = stats.get(model, {"ok": 0, "fail": 0, "streak_fail": 0})
		st["streak_fail"] = 0
		stats[model] = st
		sort_providers(providers)
		AppLogger.write("MODEL_PROBE", "recovered=%s" % model)
	else:
		cooldown[model] = int(Time.get_unix_time_from_system()) + 300
	save_disk()
