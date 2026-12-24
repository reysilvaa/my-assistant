extends RefCounted

const MAX_LOG_BYTES := 131072
const NOISY_TAGS := ["ACTIVITY", "POSE", "AUDIO", "BUBBLE"]
static var _mtx := Mutex.new()

static func root_dir() -> String:
	return ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()

static func write(tag: String, msg: String) -> void:
	if tag in NOISY_TAGS:
		return
	_mtx.lock()
	var log_path := root_dir().path_join("app.log")
	var f := FileAccess.open(log_path, FileAccess.READ_WRITE)
	if f == null or f.get_length() > MAX_LOG_BYTES:
		if f:
			f.close()
		f = FileAccess.open(log_path, FileAccess.WRITE)
	if f:
		f.seek_end()
		var ts := Time.get_time_string_from_system()
		var clean := msg.replace("\r", "").replace("\n", " | ").strip_edges()
		if clean.length() > 300:
			clean = clean.left(300) + "..."
		f.store_line("%s  %-10s  %s" % [ts, tag, clean])
		f.close()
	_mtx.unlock()
