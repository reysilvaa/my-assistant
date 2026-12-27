extends RefCounted

const AppLogger := preload("res://scripts/core/logger.gd")

static var _cache := {}
static var _mtime := 0

static func env_path() -> String:
	return AppLogger.root_dir().path_join(".env")

static func data_dir() -> String:
	var dir := ""
	if OS.get_name() == "Windows":
		var la := OS.get_environment("LOCALAPPDATA")
		dir = la.path_join("anime-assist") if la != "" else OS.get_environment("USERPROFILE").path_join("AppData/Local/anime-assist")
	else:
		var xdg := OS.get_environment("XDG_DATA_HOME")
		dir = xdg.path_join("anime-assist") if xdg != "" else OS.get_environment("HOME").path_join(".local/share/anime-assist")
	DirAccess.make_dir_recursive_absolute(dir)
	return dir

static func mcp_path() -> String:
	var custom := get_var("MCP_CONFIG", "")
	return custom if custom != "" else data_dir().path_join("mcp.json")

static func get_var(key: String, fallback := "") -> String:
	var p := env_path()
	if FileAccess.file_exists(p):
		var m := FileAccess.get_modified_time(p)
		if m != _mtime:
			_mtime = m
			_cache.clear()
			var f := FileAccess.open(p, FileAccess.READ)
			if f:
				for line in f.get_as_text().split("\n"):
					var s := line.strip_edges()
					var eq := s.find("=")
					if eq > 0 and not s.begins_with("#"):
						var k := s.substr(0, eq).strip_edges()
						var v := s.substr(eq + 1).strip_edges().trim_prefix("\"").trim_suffix("\"")
						_cache[k] = v
				f.close()
		if _cache.has(key):
			return str(_cache[key])
	var env_v := OS.get_environment(key)
	return env_v if env_v != "" else fallback

static func set_var(key: String, value: String) -> void:
	var p := env_path()
	var lines: PackedStringArray = FileAccess.get_file_as_string(p).split("\n") if FileAccess.file_exists(p) else PackedStringArray()
	var found := false
	for i in lines.size():
		if lines[i].strip_edges().begins_with(key + "="):
			lines[i] = key + "=" + value
			found = true
			break
	if not found:
		lines.append(key + "=" + value)
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f:
		f.store_string("\n".join(lines).strip_edges() + "\n")
		f.close()
	_cache[key] = value
	_mtime = FileAccess.get_modified_time(p)
