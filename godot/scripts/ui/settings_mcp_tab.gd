extends RefCounted

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const EnvStore := preload("res://scripts/core/env_store.gd")
const SysdAPI := preload("res://scripts/core/sysd_api.gd")

const _DEFAULT_MCPS := [
	"media", "screen", "apps", "input", "telegram",
	"clipboard", "notify", "volume", "shell",
	"browsermcp", "filesystem", "memory", "desktop-commander",
]

var _mcp_list: VBoxContainer
var _mcp_status: Label
var _default_open := false
var _custom_open := true

func build(parent: VBoxContainer) -> void:
	var mcp_btns := HBoxContainer.new()
	mcp_btns.add_theme_constant_override("separation", 6)
	parent.add_child(mcp_btns)

	var paste_btn := UITheme.btn("+ Paste JSON", true)
	paste_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	paste_btn.tooltip_text = "Paste konfigurasi mcpServers JSON dari clipboard"
	paste_btn.pressed.connect(_on_mcp_paste)
	mcp_btns.add_child(paste_btn)

	var test_btn := UITheme.btn("Cek")
	test_btn.pressed.connect(_on_mcp_test)
	mcp_btns.add_child(test_btn)

	var open_btn := UITheme.btn("JSON")
	open_btn.tooltip_text = "Buka mcp.json di editor"
	open_btn.pressed.connect(func():
		if not FileAccess.file_exists(_mcp_path()):
			_save_mcp_cfg(_default_mcp_dict())
		OS.shell_open(_mcp_path())
	)
	mcp_btns.add_child(open_btn)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 155)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(scroll)

	_mcp_list = VBoxContainer.new()
	_mcp_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mcp_list.add_theme_constant_override("separation", 4)
	scroll.add_child(_mcp_list)

	_mcp_status = Label.new()
	_mcp_status.text = ""
	_mcp_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mcp_status.add_theme_color_override("font_color", UITheme.MUTED)
	_mcp_status.add_theme_font_size_override("font_size", 11)
	parent.add_child(_mcp_status)

	refresh()

func refresh() -> void:
	if _mcp_list == null:
		return
	for c in _mcp_list.get_children():
		c.queue_free()
	var servers: Dictionary = _load_mcp_cfg().get("mcpServers", {})
	var default_keys: Array[String] = []
	var custom_keys: Array[String] = []
	for k in servers.keys():
		var sname := str(k)
		if sname in _DEFAULT_MCPS:
			default_keys.append(sname)
		else:
			custom_keys.append(sname)
	_add_group_header("Bawaan (%d)" % default_keys.size(), _default_open, func():
		_default_open = not _default_open
		refresh()
	)
	if _default_open:
		for sname in default_keys:
			var sc: Dictionary = servers[sname] if typeof(servers[sname]) == TYPE_DICTIONARY else {}
			_add_row(sname, sc, false)
	_add_group_header("Custom (%d)" % custom_keys.size(), _custom_open, func():
		_custom_open = not _custom_open
		refresh()
	)
	if _custom_open:
		if custom_keys.is_empty():
			var empty := Label.new()
			empty.text = "Belum ada MCP custom. Copy JSON lalu klik + Paste JSON."
			empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			empty.add_theme_color_override("font_color", UITheme.MUTED)
			empty.add_theme_font_size_override("font_size", 11)
			_mcp_list.add_child(empty)
		else:
			for sname in custom_keys:
				var sc: Dictionary = servers[sname] if typeof(servers[sname]) == TYPE_DICTIONARY else {}
				_add_row(sname, sc, true)

static func _default_mcp_dict() -> Dictionary:
	var is_win := OS.get_name() == "Windows"
	var sysd := ProjectSettings.globalize_path("res://scripts/system/sysd.exe" if is_win else "res://scripts/system/sysd")
	var npx := "npx.cmd" if is_win else "npx"
	var home := OS.get_environment("USERPROFILE" if is_win else "HOME")
	var servers := {
		"browsermcp": {"command": npx, "args": ["-y", "@browsermcp/mcp@latest"]},
		"filesystem": {"command": npx, "args": ["-y", "@modelcontextprotocol/server-filesystem", home]},
		"memory": {"command": npx, "args": ["-y", "@modelcontextprotocol/server-memory"]},
		"desktop-commander": {"command": npx, "args": ["-y", "@wonderwhy-er/desktop-commander"]},
	}
	for name in _DEFAULT_MCPS:
		if not servers.has(name):
			servers[name] = {"command": sysd, "args": ["mcp", name]}
	return {"mcpServers": servers}

func _load_json_servers(p: String) -> Dictionary:
	if not FileAccess.file_exists(p):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(p))
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	if typeof(parsed.get("mcpServers")) == TYPE_DICTIONARY:
		return parsed["mcpServers"]
	if typeof(parsed.get("servers")) == TYPE_DICTIONARY:
		return parsed["servers"]
	return {}

func _save_json_servers(p: String, servers: Dictionary) -> void:
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"mcpServers": servers}, "  ") + "\n")
		f.close()

func _load_default_servers() -> Dictionary:
	var defaults := _default_mcp_dict()["mcpServers"] as Dictionary
	var saved := _load_json_servers(_mcp_defaults_path())
	for k in defaults.keys():
		if saved.has(k) and typeof(saved[k]) == TYPE_DICTIONARY and bool(saved[k].get("disabled", false)):
			defaults[k]["disabled"] = true
	_save_json_servers(_mcp_defaults_path(), defaults)
	return defaults

func _load_custom_servers() -> Dictionary:
	var custom := _load_json_servers(_mcp_path())
	var changed := false
	for k in _DEFAULT_MCPS:
		if custom.has(k):
			custom.erase(k)
			changed = true
	if custom.has("desktop"):
		custom.erase("desktop")
		changed = true
	if changed:
		_save_json_servers(_mcp_path(), custom)
	return custom

func _load_mcp_cfg() -> Dictionary:
	var merged := {}
	var defs := _load_default_servers()
	for k in defs.keys():
		merged[k] = defs[k]
	var cust := _load_custom_servers()
	for k in cust.keys():
		merged[k] = cust[k]
	return {"mcpServers": merged}

func _save_mcp_cfg(cfg: Dictionary) -> void:
	var srvs: Dictionary = cfg.get("mcpServers", {})
	var defs := _default_mcp_dict()["mcpServers"] as Dictionary
	var cust := {}
	for k in srvs.keys():
		if k in _DEFAULT_MCPS:
			if typeof(srvs[k]) == TYPE_DICTIONARY and bool(srvs[k].get("disabled", false)):
				defs[k]["disabled"] = true
		else:
			cust[k] = srvs[k]
	_save_json_servers(_mcp_defaults_path(), defs)
	_save_json_servers(_mcp_path(), cust)

func _on_mcp_paste() -> void:
	var raw := DisplayServer.clipboard_get().strip_edges()
	var parsed = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		_set_status("Clipboard bukan JSON valid.", UITheme.DANGER)
		return
	var incoming: Dictionary = {}
	if typeof(parsed.get("mcpServers")) == TYPE_DICTIONARY:
		incoming = parsed["mcpServers"]
	elif typeof(parsed.get("servers")) == TYPE_DICTIONARY:
		incoming = parsed["servers"]
	else:
		for k in parsed.keys():
			if typeof(parsed[k]) == TYPE_DICTIONARY and parsed[k].has("command"):
				incoming[k] = parsed[k]
	if incoming.is_empty():
		_set_status("Format butuh {\"mcpServers\": {\"nama\": {\"command\": ...}}}", UITheme.DANGER)
		return
	var cfg := _load_mcp_cfg()
	var added := 0
	var skipped := 0
	for k in incoming.keys():
		var sname := str(k)
		if sname in _DEFAULT_MCPS:
			skipped += 1
			continue
		cfg["mcpServers"][sname] = incoming[k]
		added += 1
	_save_mcp_cfg(cfg)
	refresh()
	if added == 0 and skipped > 0:
		_set_status("Dilewati: %d server bawaan tidak bisa ditimpa." % skipped, UITheme.MUTED)
	else:
		_set_status("Ditambahkan: %d custom MCP%s." % [added, (" (%d bawaan dilewati)" % skipped) if skipped > 0 else ""], UITheme.INK)

func _on_mcp_toggle(sname: String, enabled: bool) -> void:
	var cfg := _load_mcp_cfg()
	if cfg["mcpServers"].has(sname):
		var sc: Dictionary = cfg["mcpServers"][sname]
		if enabled:
			sc.erase("disabled")
		else:
			sc["disabled"] = true
		cfg["mcpServers"][sname] = sc
		_save_mcp_cfg(cfg)
		_set_status("%s: %s" % [sname, "ON" if enabled else "OFF"], UITheme.INK if enabled else UITheme.MUTED)

func _on_mcp_remove(sname: String) -> void:
	if sname in _DEFAULT_MCPS:
		return
	var cfg := _load_mcp_cfg()
	cfg["mcpServers"].erase(sname)
	_save_mcp_cfg(cfg)
	refresh()
	_set_status("Dihapus: %s" % sname, UITheme.MUTED)

func _add_group_header(text: String, is_open: bool, on_toggle: Callable) -> void:
	var btn := Button.new()
	btn.text = ("%s %s" % ["▾" if is_open else "▸", text])
	btn.flat = true
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_color_override("font_color", UITheme.INK)
	btn.add_theme_color_override("font_hover_color", UITheme.INK)
	btn.add_theme_color_override("font_focus_color", UITheme.INK)
	btn.add_theme_font_size_override("font_size", 11)
	btn.pressed.connect(on_toggle)
	_mcp_list.add_child(btn)

func _add_row(sname: String, sc: Dictionary, removable: bool) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var tog := CheckButton.new()
	tog.text = sname
	tog.button_pressed = not bool(sc.get("disabled", false))
	tog.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tog.add_theme_color_override("font_color", UITheme.INK)
	tog.add_theme_color_override("font_hover_color", UITheme.INK)
	tog.add_theme_color_override("font_focus_color", UITheme.INK)
	tog.add_theme_color_override("font_pressed_color", UITheme.INK)
	tog.add_theme_color_override("font_hover_pressed_color", UITheme.INK)
	tog.add_theme_stylebox_override("normal", UITheme.box(Color(1, 1, 1, 0.35), UITheme.BORDER, 10, 6, 1))
	tog.add_theme_stylebox_override("hover", UITheme.box(Color(1, 1, 1, 0.65), UITheme.CYAN, 10, 6, 1))
	tog.add_theme_stylebox_override("pressed", UITheme.box(Color(1, 1, 1, 0.55), UITheme.BORDER, 10, 6, 1))
	tog.add_theme_stylebox_override("hover_pressed", UITheme.box(Color(1, 1, 1, 0.78), UITheme.CYAN, 10, 6, 1))
	tog.add_theme_stylebox_override("focus", UITheme.box(Color(1, 1, 1, 0.65), UITheme.CYAN, 10, 6, 1))
	tog.add_theme_font_size_override("font_size", 12)
	tog.toggled.connect(func(on: bool): _on_mcp_toggle(sname, on))
	row.add_child(tog)
	if removable:
		var del := Button.new()
		del.text = "✕"
		del.flat = true
		del.add_theme_color_override("font_color", UITheme.DANGER)
		del.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		del.pressed.connect(func(): _on_mcp_remove(sname))
		row.add_child(del)
	_mcp_list.add_child(row)

func _on_mcp_test() -> void:
	_set_status("Mengecek /mcp/tools...", UITheme.MUTED)
	WorkerThreadPool.add_task(func():
		var tools := SysdAPI.mcp_tools()
		var msg := "Aktif: %d tool MCP terdeteksi." % tools.size() if not tools.is_empty() else "Tidak ada tool aktif atau sysd belum jalan."
		var col := UITheme.INK if not tools.is_empty() else UITheme.MUTED
		call_deferred("_set_status", msg, col)
	)

func _set_status(msg: String, col: Color) -> void:
	if _mcp_status:
		_mcp_status.text = msg
		_mcp_status.add_theme_color_override("font_color", col)

static func _mcp_path() -> String:
	return EnvStore.mcp_path()

static func _mcp_defaults_path() -> String:
	return EnvStore.data_dir().path_join("mcp.defaults.json")
