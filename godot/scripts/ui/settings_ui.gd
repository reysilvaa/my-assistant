extends RefCounted

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const EnvStore := preload("res://scripts/core/env_store.gd")
const SettingsMcpTab := preload("res://scripts/ui/settings_mcp_tab.gd")

var win: Window
var panel: PanelContainer
var button: Button
var outfit_opt: OptionButton
var _model_opt: OptionButton

var _tab_general: VBoxContainer
var _tab_mcp: VBoxContainer
var _btn_tab_general: Button
var _btn_tab_mcp: Button
var _mcp_tab := SettingsMcpTab.new()

func build(
	root_ui: Control,
	outfits: Dictionary,
	current_outfit: String,
	on_toggle: Callable,
	on_outfit: Callable,
	on_volume: Callable,
	on_pose: Callable,
	on_record: Callable = Callable()
) -> void:
	var vp := root_ui.get_viewport()
	if vp:
		vp.gui_embed_subwindows = false

	button = Button.new()
	button.text = "⚙"
	button.tooltip_text = "Pengaturan"
	button.anchor_left = 1.0
	button.anchor_right = 1.0
	button.z_index = 2
	UITheme.style_icon_btn(button)
	button.pressed.connect(on_toggle)
	root_ui.add_child(button)

	win = Window.new()
	win.title = "Pengaturan"
	win.visible = false
	win.borderless = true
	win.transparent = true
	win.transparent_bg = true
	win.always_on_top = true
	win.size = Vector2i(320, 620)
	win.close_requested.connect(on_toggle)
	root_ui.add_child(win)

	panel = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	UITheme.style_card(panel, 14, 12)
	win.add_child(panel)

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

	_tab_general.add_child(_field_label("Model AI"))
	_model_opt = OptionButton.new()
	_style_input(_model_opt)
	_model_opt.item_selected.connect(func(idx: int):
		_save_env("LLM_MODEL", "" if idx == 0 else _model_opt.get_item_text(idx))
	)
	set_models([])
	_tab_general.add_child(_model_opt)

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
	var sl_bg := _box(UITheme.PILL_BG, Color(0, 0, 0, 0), 4, 0, 0)
	sl_bg.content_margin_top = 3
	sl_bg.content_margin_bottom = 3
	var sl_fill := _box(UITheme.CYAN, Color(0, 0, 0, 0), 4, 0, 0)
	sl_fill.content_margin_top = 3
	sl_fill.content_margin_bottom = 3
	vol.add_theme_stylebox_override("slider", sl_bg)
	vol.add_theme_stylebox_override("grabber_area", sl_fill)
	vol.add_theme_stylebox_override("grabber_area_highlight", sl_fill)
	vol.value_changed.connect(func(v: float):
		vol_val.text = "%d%%" % int(round(v * 100.0))
		on_volume.call(v)
	)
	_tab_general.add_child(vol)

	_tab_general.add_child(_field_label("Thinking Level"))
	var think_opt := OptionButton.new()
	_style_input(think_opt)
	var thinks := [["Auto (default)", ""], ["Off (none)", "none"], ["Low", "low"], ["Medium", "medium"], ["High", "high"]]
	var cur_think := _read_env("LLM_THINKING", "")
	for i in thinks.size():
		think_opt.add_item(thinks[i][0])
		if thinks[i][1] == cur_think:
			think_opt.selected = i
	think_opt.item_selected.connect(func(idx: int):
		_save_env("LLM_THINKING", thinks[idx][1])
	)
	_tab_general.add_child(think_opt)

	_tab_general.add_child(_field_label("Max FPS"))
	var fps_opt := OptionButton.new()
	_style_input(fps_opt)
	var fps_opts := [["Auto (default)", ""], ["30 FPS", "30"], ["60 FPS", "60"], ["90 FPS", "90"], ["120 FPS", "120"]]
	var cur_fps := _read_env("WAIFU_FPS", "")
	for i in fps_opts.size():
		fps_opt.add_item(fps_opts[i][0])
		if fps_opts[i][1] == cur_fps:
			fps_opt.selected = i
	fps_opt.item_selected.connect(func(idx: int):
		_save_env("WAIFU_FPS", fps_opts[idx][1])
	)
	_tab_general.add_child(fps_opt)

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

	if on_record.is_valid():
		var rec_btn := _btn("Rekam")
		rec_btn.pressed.connect(func():
			var is_rec: bool = on_record.call()
			rec_btn.text = "Stop" if is_rec else "Rekam"
			UITheme.style_btn(rec_btn, is_rec, 32)
		)
		act_row.add_child(rec_btn)

	var reset_btn := _btn("Revert to Default")
	reset_btn.pressed.connect(func():
		_save_env("LLM_MODEL", "")
		_save_env("LLM_THINKING", "")
		_save_env("WAIFU_FPS", "")
		_save_env("VOICEVOX_STYLE", "0")
		_save_env("WAIFU_BROWSER", "")
		_model_opt.selected = 0
		think_opt.selected = 0
		fps_opt.selected = 0
		voice_opt.selected = 0
		br_edit.text = ""
		vol.value = 1.0
	)
	_tab_general.add_child(reset_btn)

	# --- Tab 2: MCP ---
	_tab_mcp = VBoxContainer.new()
	_tab_mcp.visible = false
	_tab_mcp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tab_mcp.add_theme_constant_override("separation", 6)
	root_box.add_child(_tab_mcp)
	_mcp_tab.build(_tab_mcp)

	_switch_tab(0)

func set_models(models: Array) -> void:
	if _model_opt == null:
		return
	var saved := _read_env("LLM_MODEL", "").strip_edges()
	_model_opt.clear()
	_model_opt.add_item("Auto (rotate)")
	var sel := 0
	for m in models:
		var s := str(m)
		_model_opt.add_item(s)
		if s == saved:
			sel = _model_opt.item_count - 1
	if saved != "" and sel == 0:
		_model_opt.add_item(saved)
		sel = _model_opt.item_count - 1
	_model_opt.selected = sel

func _switch_tab(idx: int) -> void:
	_tab_general.visible = (idx == 0)
	_tab_mcp.visible = (idx == 1)
	UITheme.pop_in(_tab_general if idx == 0 else _tab_mcp)
	for pair in [[_btn_tab_general, idx == 0], [_btn_tab_mcp, idx == 1]]:
		var b: Button = pair[0]
		var active: bool = pair[1]
		if active:
			var dark_txt := Color(0.08, 0.09, 0.14, 1.0)
			var act_box := _box(UITheme.CYAN, Color(0, 0, 0, 0), 15, 5, 0)
			b.add_theme_stylebox_override("normal", act_box)
			b.add_theme_stylebox_override("hover", _box(UITheme.YELLOW, Color(0, 0, 0, 0), 15, 5, 0))
			b.add_theme_stylebox_override("focus", act_box)
			b.add_theme_stylebox_override("pressed", act_box)
			b.add_theme_color_override("font_color", dark_txt)
			b.add_theme_color_override("font_hover_color", dark_txt)
			b.add_theme_color_override("font_focus_color", dark_txt)
			b.add_theme_color_override("font_pressed_color", dark_txt)
		else:
			var idle_box := _box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 15, 5, 0)
			var hov_box := _box(Color(0.16, 0.19, 0.28, 0.65), Color(0, 0, 0, 0), 15, 5, 0)
			b.add_theme_stylebox_override("normal", idle_box)
			b.add_theme_stylebox_override("hover", hov_box)
			b.add_theme_stylebox_override("focus", idle_box)
			b.add_theme_stylebox_override("pressed", hov_box)
			b.add_theme_color_override("font_color", UITheme.INK)
			b.add_theme_color_override("font_hover_color", UITheme.INK)
			b.add_theme_color_override("font_focus_color", UITheme.INK)
			b.add_theme_color_override("font_pressed_color", UITheme.INK)

func _seg_btn(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 28)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", 12)
	return b

func _field_label(text: String) -> Label:
	return UITheme.label(text)

func _style_input(ctrl: Control) -> void:
	UITheme.style_input(ctrl, 32)

func _btn(text: String, primary := false) -> Button:
	return UITheme.btn(text, primary)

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

static func _read_env(key: String, fallback: String) -> String:
	return EnvStore.get_var(key, fallback)

static func _save_env(key: String, value: String) -> void:
	EnvStore.set_var(key, value)
