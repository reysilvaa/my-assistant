extends RefCounted

const MAX_LOG_BYTES := 524288
static var _mtx := Mutex.new()

static func root_dir() -> String:
	return ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()

static func write(tag: String, msg: String) -> void:
	_mtx.lock()
	var log_path := root_dir().path_join("log.txt")
	var f := FileAccess.open(log_path, FileAccess.READ_WRITE)
	if f == null or f.get_length() > MAX_LOG_BYTES:
		if f:
			f.close()
		f = FileAccess.open(log_path, FileAccess.WRITE)
	if f:
		f.seek_end()
		f.store_line("[%s] [%s] %s" % [Time.get_datetime_string_from_system(), tag, msg])
		f.close()
	_mtx.unlock()
