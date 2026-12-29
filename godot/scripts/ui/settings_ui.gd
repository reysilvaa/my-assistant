extends RefCounted

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const EnvStore := preload("res://scripts/core/env_store.gd")
const SysdAPI := preload("res://scripts/core/sysd_api.gd")

var panel: PanelContainer
var button: Button
var outfit_opt: OptionButton

var _tab_general: VBoxContainer
var _tab_mcp: VBoxContainer
var _btn_tab_general: Button
var _btn_tab_mcp: Button
var _mcp_json: TextEdit
var _mcp_status: Label

const _MCP_TEMPLATE := "{\n  \"mcpServers\": {\n    \"filesystem\": {\n      \"command\": \"npx\",\n      \"args\": [\"-y\", \"@modelcontextprotocol/server-filesystem\", \"/tmp\"]\n    }\n  }\n}"

func build(
	root_ui: Control,
	outfits: Dictionary,
	current_outfit: String,
	on_toggle: Callable,
	on_outfit: Callable,
	on_volume: Callable,
	on_pose: Callable
) -> void:
	var vp := root_ui.get_viewport()
	if vp:
		vp.gui_embed_subwindows = true

	button = Button.new()
	button.text = "⚙"
	button.tooltip_text = "Pengaturan"
	button.anchor_left = 1.0
	button.anchor_right = 1.0
	button.z_index = 2
	UITheme.style_icon_btn(button)
	button.pressed.connect(on_toggle)
	root_ui.add_child(button)

	panel = PanelContainer.new()
	panel.visible = false
	panel.anchor_left = 0.0
	panel.anchor_right = 1.0
	panel.offset_left = 12.0
	panel.offset_top = 8.0
	panel.offset_right = -44.0
	UITheme.style_card(panel, 14, 12)
	root_ui.add_child(panel)

	var root_box := VBoxContainer.new()
	root_box.add_theme_constant_override("separation", 8)
	panel.add_child(root_box)

	# Bold Anime-Game Header Banner
	var hdr_wrap := PanelContainer.new()
	UITheme.style_header(hdr_wrap)
	root_box.add_child(hdr_wrap)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	hdr_wrap.add_child(header)

	var title := Label.new()
	title.text = "Pengaturan"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", UITheme.INK)
	title.add_theme_font_size_override("font_size", 15)
	header.add_child(title)

	var x_btn := Button.new()
	x_btn.text = "✕"
	x_btn.flat = true
	x_btn.custom_minimum_size = Vector2(28, 28)
	UITheme.style_icon_btn(x_btn)
	x_btn.pressed.connect(on_toggle)
	header.add_child(x_btn)

	# Segmented tab bar
	var pill := PanelContainer.new()
	pill.add_theme_stylebox_override("panel", _box(UITheme.PILL_BG, Color(0, 0, 0, 0), 18, 3, 0))
	root_box.add_child(pill)
	var seg := HBoxContainer.new()
	seg.add_theme_constant_override("separation", 4)
	pill.add_child(seg)

	_btn_tab_general = _seg_btn("Umum")
	_btn_tab_general.pressed.connect(func(): _switch_tab(0))
	seg.add_child(_btn_tab_general)

	_btn_tab_mcp = _seg_btn("MCP")
	_btn_tab_mcp.pressed.connect(func(): _switch_tab(1))
	seg.add_child(_btn_tab_mcp)

	# --- Tab 1: Umum ---
	_tab_general = VBoxContainer.new()
	_tab_general.add_theme_constant_override("separation", 7)
	root_box.add_child(_tab_general)

	_tab_general.add_child(_field_label("Model / Outfit"))
	outfit_opt = OptionButton.new()
	_style_input(outfit_opt)
	for k in outfits.keys():
		outfit_opt.add_item(k)
	outfit_opt.selected = outfits.keys().find(current_outfit)
	outfit_opt.item_selected.connect(func(idx: int):
		on_outfit.call(outfit_opt.get_item_text(idx))
	)
	_tab_general.add_child(outfit_opt)

	var vol_row := HBoxContainer.new()
	var lbl_v := _field_label("Volume")
	lbl_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vol_row.add_child(lbl_v)
	var vol_val := Label.new()
	vol_val.text = "100%"
	vol_val.add_theme_color_override("font_color", UITheme.MUTED)
	vol_val.add_theme_font_size_override("font_size", 11)
	vol_row.add_child(vol_val)
	_tab_general.add_child(vol_row)

	var vol := HSlider.new()
	vol.min_value = 0.0
	vol.max_value = 1.0
	vol.step = 0.05
	vol.value = 1.0
	vol.value_changed.connect(func(v: float):
		vol_val.text = "%d%%" % int(round(v * 100.0))
		on_volume.call(v)
	)
	_tab_general.add_child(vol)

	_tab_general.add_child(_field_label("Suara (restart)"))
	var voice_opt := OptionButton.new()
	_style_input(voice_opt)
	var voices := [["Metan (default)", "0"], ["Zundamon Sweet", "1"], ["Tsumugi Normal", "8"]]
	var cur_voice := _read_env("VOICEVOX_STYLE", "0")
	for i in voices.size():
		voice_opt.add_item(voices[i][0])
		if voices[i][1] == cur_voice:
			voice_opt.selected = i
	voice_opt.item_selected.connect(func(idx: int):
		_save_env("VOICEVOX_STYLE", voices[idx][1])
	)
	_tab_general.add_child(voice_opt)

	_tab_general.add_child(_field_label("Browser EXE (opsional)"))
	var br_row := HBoxContainer.new()
	br_row.add_theme_constant_override("separation", 6)
	_tab_general.add_child(br_row)

	var br_edit := LineEdit.new()
	_style_input(br_edit)
	br_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	br_edit.placeholder_text = "Auto (default OS browser)"
	br_edit.text = _read_env("WAIFU_BROWSER", "")
	br_edit.text_submitted.connect(func(t: String):
		_save_env("WAIFU_BROWSER", t.strip_edges())
	)
	br_edit.focus_exited.connect(func():
		_save_env("WAIFU_BROWSER", br_edit.text.strip_edges())
	)
	br_row.add_child(br_edit)

	var br_pick := _btn("...")
	br_pick.tooltip_text = "Pilih file browser"
	br_pick.custom_minimum_size = Vector2(36, 32)
	br_pick.pressed.connect(func():
		_pick_file(root_ui, "Pilih Browser Executable", func(p: String):
			br_edit.text = p
			_save_env("WAIFU_BROWSER", p)
		)
	)
	br_row.add_child(br_pick)

	var act_row := HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 6)
	_tab_general.add_child(act_row)

	var dance_btn := _btn("Joget")
	dance_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dance_btn.pressed.connect(func():
		on_pose.call("body=dance,legs=step,la=wave,ra=up,hl=peace,hr=open", 8.0, "Yey! Liat nih aku joget!")
	)
	act_row.add_child(dance_btn)

	var glass_btn := _btn("Ketuk Layar")
	glass_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	glass_btn.pressed.connect(func():
		on_pose.call("body=close,la=down,ra=knock,hr=fist,head=tilt_r,sfx=knock", 3.0, "Tok tok! Halo di luar sana!")
	)
	act_row.add_child(glass_btn)

	# --- Tab 2: MCP ---
	_tab_mcp = VBoxContainer.new()
	_tab_mcp.visible = false
	_tab_mcp.add_theme_constant_override("separation", 6)
	root_box.add_child(_tab_mcp)

	_tab_mcp.add_child(_field_label("mcp.json (format mcpServers)"))

	_mcp_json = TextEdit.new()
	_mcp_json.custom_minimum_size = Vector2(0, 170)
	_mcp_json.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_mcp_json.add_theme_font_size_override("font_size", 11)
	UITheme.style_input(_mcp_json, 170)
	_tab_mcp.add_child(_mcp_json)

	var mcp_btns := HBoxContainer.new()
	mcp_btns.add_theme_constant_override("separation", 6)
	_tab_mcp.add_child(mcp_btns)

	var save_btn := _btn("Simpan", true)
	save_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_btn.pressed.connect(_on_mcp_save)
	mcp_btns.add_child(save_btn)

	var test_btn := _btn("Cek")
	test_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	test_btn.pressed.connect(_on_mcp_test)
	mcp_btns.add_child(test_btn)

	var open_btn := _btn("File")
	open_btn.tooltip_text = "Buka mcp.json di editor"
	open_btn.pressed.connect(func():
		if not FileAccess.file_exists(_mcp_path()):
			_write_mcp_raw(_MCP_TEMPLATE)
		OS.shell_open(_mcp_path())
	)
	mcp_btns.add_child(open_btn)

	_mcp_status = Label.new()
	_mcp_status.text = ""
	_mcp_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mcp_status.add_theme_color_override("font_color", UITheme.MUTED)
	_mcp_status.add_theme_font_size_override("font_size", 11)
	_tab_mcp.add_child(_mcp_status)

	_switch_tab(0)
	_load_mcp_editor()

func _switch_tab(idx: int) -> void:
	_tab_general.visible = (idx == 0)
	_tab_mcp.visible = (idx == 1)
	UITheme.pop_in(_tab_general if idx == 0 else _tab_mcp)
	for pair in [[_btn_tab_general, idx == 0], [_btn_tab_mcp, idx == 1]]:
		var b: Button = pair[0]
		var active: bool = pair[1]
		if active:
			b.add_theme_stylebox_override("normal", _box(UITheme.INK, Color(0, 0, 0, 0), 15, 5, 0))
			b.add_theme_stylebox_override("hover", _box(UITheme.YELLOW, Color(0, 0, 0, 0), 15, 5, 0))
			b.add_theme_stylebox_override("focus", _box(UITheme.INK, UITheme.BORDER, 15, 5, 1))
			b.add_theme_color_override("font_color", Color.WHITE)
			b.add_theme_color_override("font_hover_color", Color.WHITE)
			b.add_theme_color_override("font_focus_color", Color.WHITE)
		else:
			b.add_theme_stylebox_override("normal", _box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 15, 5, 0))
			b.add_theme_stylebox_override("hover", _box(Color(1, 1, 1, 0.55), Color(0, 0, 0, 0), 15, 5, 0))
			b.add_theme_stylebox_override("focus", _box(Color(0, 0, 0, 0), UITheme.BORDER, 15, 5, 1))
			b.add_theme_color_override("font_color", UITheme.INK)
			b.add_theme_color_override("font_hover_color", UITheme.INK)
			b.add_theme_color_override("font_focus_color", UITheme.INK)

func _seg_btn(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 28)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", 12)
	return b

func _field_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", UITheme.INK)
	l.add_theme_font_size_override("font_size", 12)
	return l

func _style_input(ctrl: Control) -> void:
	UITheme.style_input(ctrl, 32)

func _btn(text: String, primary := false) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", 12)
	UITheme.style_btn(b, primary, 32)
	return b

func _box(bg: Color, border: Color, radius: int, pad: int, bw: int) -> StyleBoxFlat:
	return UITheme.box(bg, border, radius, pad, bw)

func _pick_file(root_ui: Control, title: String, on_picked: Callable) -> void:
	var fd := FileDialog.new()
	fd.title = title
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.use_native_dialog = true
	fd.file_selected.connect(func(path: String):
		on_picked.call(path)
		fd.queue_free()
	)
	fd.canceled.connect(func(): fd.queue_free())
	root_ui.add_child(fd)
	fd.popup_centered_ratio(0.6)

func _load_mcp_editor() -> void:
	if _mcp_json == null:
		return
	var p := _mcp_path()
	_mcp_json.text = FileAccess.get_file_as_string(p).strip_edges() if FileAccess.file_exists(p) else _MCP_TEMPLATE

func _on_mcp_save() -> void:
	var raw := _mcp_json.text.strip_edges()
	var parsed = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY or (typeof(parsed.get("mcpServers")) != TYPE_DICTIONARY and typeof(parsed.get("servers")) != TYPE_DICTIONARY):
		_set_status("JSON invalid: butuh {\"mcpServers\": {...}}.", UITheme.DANGER)
		return
	var pretty := JSON.stringify(parsed, "  ")
	_write_mcp_raw(pretty)
	_mcp_json.text = pretty
	var count := 0
	if typeof(parsed.get("mcpServers")) == TYPE_DICTIONARY:
		count += parsed["mcpServers"].size()
	if typeof(parsed.get("servers")) == TYPE_DICTIONARY:
		count += parsed["servers"].size()
	_set_status("Tersimpan (%d server)." % count, UITheme.INK)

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

static func _write_mcp_raw(content: String) -> void:
	var f := FileAccess.open(_mcp_path(), FileAccess.WRITE)
	if f:
		f.store_string(content + "\n")
		f.close()

static func _read_env(key: String, fallback: String) -> String:
	return EnvStore.get_var(key, fallback)

static func _save_env(key: String, value: String) -> void:
	EnvStore.set_var(key, value)
