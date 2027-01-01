extends RefCounted

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const EnvStore := preload("res://scripts/core/env_store.gd")
const SettingsMcpTab := preload("res://scripts/ui/settings_mcp_tab.gd")
const SettingsMemTab := preload("res://scripts/ui/settings_mem_tab.gd")

var win: Window
var nav_win: Window
var panel: PanelContainer
var button: Button
var outfit_opt: OptionButton
var _model_opt: OptionButton
var _breadcrumb: Label
var _section_title: Label
var _nav_btns: Array[Button] = []
var _pages: Array[Control] = []
var _page_names: Array[String] = ["Avatar", "AI & Model", "Audio & Display", "Memory", "System & MCP"]
var _mcp_tab := SettingsMcpTab.new()
var _mem_tab := SettingsMemTab.new()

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

	root_ui.theme = UITheme.app_theme()
	button = Button.new()
	button.tooltip_text = "Settings"
	button.anchor_left = 1.0
	button.anchor_right = 1.0
	button.z_index = 2
	UITheme.style_icon_btn(button)
	UITheme.set_icon(button, "gear", 15)
	button.pressed.connect(on_toggle)
	root_ui.add_child(button)

	# --- Left Window: Ultra-translucent Sidenav ---
	nav_win = Window.new()
	nav_win.theme = UITheme.app_theme()
	nav_win.title = "Settings Nav"
	nav_win.visible = false
	nav_win.borderless = true
	nav_win.transparent = true
	nav_win.transparent_bg = true
	nav_win.always_on_top = true
	nav_win.size = Vector2i(178, 360)
	nav_win.close_requested.connect(on_toggle)
	root_ui.add_child(nav_win)

	var nav_panel := PanelContainer.new()
	nav_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	nav_panel.add_theme_stylebox_override("panel", _box(Color(0.08, 0.10, 0.16, 0.42), Color(0.90, 0.82, 0.64, 0.18), 14, 14, 1))
	nav_win.add_child(nav_panel)

	var nav_col := VBoxContainer.new()
	nav_col.add_theme_constant_override("separation", 6)
	nav_panel.add_child(nav_col)

	var nav_hdr := HBoxContainer.new()
	nav_hdr.add_theme_constant_override("separation", 6)
	nav_col.add_child(nav_hdr)
	nav_hdr.add_child(UITheme.label("⚙", 16, UITheme.GOLD))
	nav_hdr.add_child(UITheme.label("Settings", 14, UITheme.GOLD))

	_nav_btns.clear()
	for i in _page_names.size():
		var nb := Button.new()
		nb.text = "◆  " + _page_names[i]
		nb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		nb.custom_minimum_size = Vector2(0, 36)
		nb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var idx := i
		nb.pressed.connect(func(): _switch_tab(idx))
		UITheme.attach_juice(nb)
		nav_col.add_child(nb)
		_nav_btns.append(nb)

	# --- Right Window: Main Content ---
	win = Window.new()
	win.theme = UITheme.app_theme()
	win.title = "Settings"
	win.visible = false
	win.borderless = true
	win.transparent = true
	win.transparent_bg = true
	win.always_on_top = true
	win.size = Vector2i(460, 420)
	win.close_requested.connect(on_toggle)
	root_ui.add_child(win)

	panel = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_theme_stylebox_override("panel", _box(Color(0.08, 0.10, 0.16, 0.88), UITheme.BORDER, 14, 16, 1))
	win.add_child(panel)

	var root_box := VBoxContainer.new()
	root_box.add_theme_constant_override("separation", 10)
	panel.add_child(root_box)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	root_box.add_child(header)

	_breadcrumb = UITheme.label("Settings / Avatar", 13, UITheme.GOLD)
	_breadcrumb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_breadcrumb)

	var x_btn := Button.new()
	x_btn.custom_minimum_size = Vector2(28, 28)
	UITheme.style_icon_btn(x_btn)
	UITheme.set_icon(x_btn, "close", 14)
	x_btn.pressed.connect(on_toggle)
	header.add_child(x_btn)

	var content_col := VBoxContainer.new()
	content_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_col.add_theme_constant_override("separation", 10)
	root_box.add_child(content_col)

	_section_title = UITheme.label("Avatar", 16, UITheme.INK)
	content_col.add_child(_section_title)

	_pages.clear()

	# Page 0: Avatar
	var p_avatar := _make_page()
	content_col.add_child(p_avatar)
	outfit_opt = _pill_option(p_avatar, "Model / Outfit", outfits.keys(), outfits.keys().find(current_outfit), func(idx: int):
		on_outfit.call(outfit_opt.get_item_text(idx))
	)
	var act_row := HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 8)
	p_avatar.add_child(act_row)
	var dance_btn := _action_btn("Joget")
	dance_btn.pressed.connect(func(): on_pose.call("body=dance,legs=step,la=wave,ra=up,hl=peace,hr=open", 8.0, "Yey! Liat nih aku joget!"))
	act_row.add_child(dance_btn)
	var glass_btn := _action_btn("Ketuk Layar")
	glass_btn.pressed.connect(func(): on_pose.call("body=close,la=down,ra=knock,hr=fist,head=tilt_r,sfx=knock", 3.0, "Tok tok! Halo di luar sana!"))
	act_row.add_child(glass_btn)
	_pages.append(p_avatar)

	# Page 1: AI & Model
	var p_ai := _make_page()
	content_col.add_child(p_ai)
	var ptypes := [["OpenAI (default)", "openai"], ["Anthropic", "anthropic"], ["cURL (OpenAI)", "curl"]]
	var cur_pt := _read_env("LLM_PROVIDER_TYPE", "openai")
	var pt_idx := 0
	for i in ptypes.size():
		if ptypes[i][1] == cur_pt:
			pt_idx = i
	var pt_opt := _pill_option(p_ai, "API Format", ptypes.map(func(x): return x[0]), pt_idx, func(idx: int):
		_save_env("LLM_PROVIDER_TYPE", ptypes[idx][1])
	)
	var url_ed := _pill_text(p_ai, "Provider URL", _read_env("LLM_BASE_URL", ""), "https://api.rdhx.tech/v1", false, func(v: String):
		_save_env("LLM_BASE_URL", v)
	)
	var key_ed := _pill_text(p_ai, "API Key", _read_env("LLM_API_KEY", ""), "sk-... (default .env)", true, func(v: String):
		_save_env("LLM_API_KEY", v)
	)
	var hdr_ed := _pill_text(p_ai, "Headers", _read_env("LLM_HEADERS", ""), "Key: Val; Key2: Val2", false, func(v: String):
		_save_env("LLM_HEADERS", v)
	)
	_model_opt = _pill_option(p_ai, "Model AI", ["Auto (rotate)"], 0, func(idx: int):
		_save_env("LLM_MODEL", "" if idx == 0 else _model_opt.get_item_text(idx))
	)
	set_models([])
	var thinks := [["Auto (default)", ""], ["Off (none)", "none"], ["Low", "low"], ["Medium", "medium"], ["High", "high"]]
	var cur_think := _read_env("LLM_THINKING", "")
	var think_idx := 0
	for i in thinks.size():
		if thinks[i][1] == cur_think:
			think_idx = i
	var think_opt := _pill_option(p_ai, "Thinking Level", thinks.map(func(x): return x[0]), think_idx, func(idx: int):
		_save_env("LLM_THINKING", thinks[idx][1])
	)
	_pages.append(p_ai)

	# Page 2: Audio & Display
	var p_av := _make_page()
	content_col.add_child(p_av)
	var vol: HSlider = _pill_slider(p_av, "Master Volume", 0.0, 1.0, 0.05, 1.0, func(v: float):
		on_volume.call(v)
	)
	var voices := [["Metan (default)", "0"], ["Zundamon Sweet", "1"], ["Tsumugi Normal", "8"]]
	var cur_voice := _read_env("VOICEVOX_STYLE", "0")
	var voice_idx := 0
	for i in voices.size():
		if voices[i][1] == cur_voice:
			voice_idx = i
	var voice_opt := _pill_option(p_av, "Suara (restart)", voices.map(func(x): return x[0]), voice_idx, func(idx: int):
		_save_env("VOICEVOX_STYLE", voices[idx][1])
	)
	var fps_opts := [["Auto (default)", ""], ["30 FPS", "30"], ["60 FPS", "60"], ["90 FPS", "90"], ["120 FPS", "120"]]
	var cur_fps := _read_env("WAIFU_FPS", "")
	var fps_idx := 0
	for i in fps_opts.size():
		if fps_opts[i][1] == cur_fps:
			fps_idx = i
	var fps_opt := _pill_option(p_av, "Max FPS", fps_opts.map(func(x): return x[0]), fps_idx, func(idx: int):
		_save_env("WAIFU_FPS", fps_opts[idx][1])
	)
	_pages.append(p_av)

	# Page 3: Memory Manager
	var p_mem := _make_page()
	p_mem.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_col.add_child(p_mem)
	_mem_tab.build(p_mem, _pill_row, _danger_btn)
	_pages.append(p_mem)

	# Page 4: System & MCP
	var p_sys := _make_page()
	p_sys.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_col.add_child(p_sys)
	var br_edit := _pill_file(p_sys, root_ui, "Browser EXE", _read_env("WAIFU_BROWSER", ""), "Auto (default OS)", func(v: String):
		_save_env("WAIFU_BROWSER", v)
	)
	var reset_btn := _danger_btn("Revert to Default")
	reset_btn.pressed.connect(func():
		_save_env("LLM_PROVIDER_TYPE", "openai")
		_save_env("LLM_BASE_URL", "")
		_save_env("LLM_API_KEY", "")
		_save_env("LLM_HEADERS", "")
		_save_env("LLM_MODEL", "")
		_save_env("LLM_THINKING", "")
		_save_env("WAIFU_FPS", "")
		_save_env("VOICEVOX_STYLE", "0")
		_save_env("WAIFU_BROWSER", "")
		pt_opt.selected = 0
		url_ed.text = ""
		key_ed.text = ""
		hdr_ed.text = ""
		_model_opt.selected = 0
		think_opt.selected = 0
		fps_opt.selected = 0
		voice_opt.selected = 0
		br_edit.text = ""
		vol.value = 1.0
	)
	p_sys.add_child(reset_btn)
	_mcp_tab.build(p_sys)
	_pages.append(p_sys)

	_switch_tab(0)

func set_visible(v: bool) -> void:
	if win:
		win.visible = v
	if nav_win:
		nav_win.visible = v

func sync_pos(wpos: Vector2i, wsize: Vector2i, scr: Rect2i) -> void:
	if win:
		if win.mode == Window.MODE_MINIMIZED:
			win.mode = Window.MODE_WINDOWED
		var rx := clampi(wpos.x + wsize.x + 2, scr.position.x, max(scr.position.x, scr.end.x - win.size.x))
		var ry := clampi(wpos.y + 40, scr.position.y, max(scr.position.y, scr.end.y - win.size.y))
		var rp := Vector2i(rx, ry)
		if win.position != rp:
			win.position = rp
	if nav_win:
		if nav_win.mode == Window.MODE_MINIMIZED:
			nav_win.mode = Window.MODE_WINDOWED
		var lx := clampi(wpos.x - nav_win.size.x + int(wsize.x * 0.24), scr.position.x, max(scr.position.x, scr.end.x - nav_win.size.x))
		var ly := clampi(wpos.y + 40, scr.position.y, max(scr.position.y, scr.end.y - nav_win.size.y))
		var lp := Vector2i(lx, ly)
		if nav_win.position != lp:
			nav_win.position = lp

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
	_breadcrumb.text = "Settings / " + _page_names[idx]
	_section_title.text = _page_names[idx]
	if _page_names[idx] == "Memory":
		_mem_tab.refresh()
	for i in _pages.size():
		_pages[i].visible = (i == idx)
	UITheme.pop_in(_pages[idx])
	for i in _nav_btns.size():
		var b := _nav_btns[i]
		var active := (i == idx)
		var bg := _box(Color(1, 1, 1, 0.14) if active else Color(0, 0, 0, 0), Color(0, 0, 0, 0), 8, 8, 0)
		var hov := _box(Color(1, 1, 1, 0.10), Color(0, 0, 0, 0), 8, 8, 0)
		b.add_theme_stylebox_override("normal", bg)
		b.add_theme_stylebox_override("hover", hov)
		b.add_theme_stylebox_override("pressed", bg)
		b.add_theme_stylebox_override("focus", bg)
		b.add_theme_color_override("font_color", UITheme.INK if active else UITheme.MUTED)
		b.add_theme_color_override("font_hover_color", UITheme.INK)
		b.add_theme_font_size_override("font_size", 14 if active else 13)

func _make_page() -> VBoxContainer:
	var vb := VBoxContainer.new()
	vb.visible = false
	vb.add_theme_constant_override("separation", 9)
	return vb

func _pill_row(parent: VBoxContainer, label_text: String) -> HBoxContainer:
	var p := PanelContainer.new()
	var sb := _box(UITheme.PILL_CREAM, Color(0, 0, 0, 0), 18, 0, 0)
	sb.content_margin_left = 16
	sb.content_margin_right = 10
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size = Vector2(0, 38)
	parent.add_child(p)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	p.add_child(row)
	var lbl := UITheme.label(label_text, 13, UITheme.DARK_INK)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	return row

func _pill_option(parent: VBoxContainer, label_text: String, items: Array, sel: int, on_sel: Callable) -> OptionButton:
	var row := _pill_row(parent, label_text)
	var opt := OptionButton.new()
	opt.custom_minimum_size = Vector2(165, 30)
	opt.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var sb := _box(UITheme.PILL_RIGHT, Color(0, 0, 0, 0), 10, 6, 0)
	opt.add_theme_stylebox_override("normal", sb)
	opt.add_theme_stylebox_override("hover", _box(Color(0.94, 0.91, 0.84, 1.0), Color(0, 0, 0, 0), 10, 6, 0))
	opt.add_theme_stylebox_override("pressed", sb)
	opt.add_theme_stylebox_override("focus", sb)
	opt.add_theme_color_override("font_color", UITheme.DARK_INK)
	opt.add_theme_color_override("font_hover_color", UITheme.DARK_INK)
	opt.add_theme_color_override("font_pressed_color", UITheme.DARK_INK)
	opt.add_theme_color_override("font_focus_color", UITheme.DARK_INK)
	opt.add_theme_font_size_override("font_size", 12)
	var pop: PopupMenu = opt.get_popup()
	pop.add_theme_stylebox_override("panel", _box(UITheme.BG_SOLID, UITheme.BORDER, 10, 6, 1))
	pop.add_theme_stylebox_override("hover", _box(UITheme.INPUT_BG, Color(0, 0, 0, 0), 8, 6, 0))
	pop.add_theme_color_override("font_color", UITheme.INK)
	pop.add_theme_color_override("font_hover_color", UITheme.GOLD)
	for it in items:
		opt.add_item(str(it))
	if sel >= 0 and sel < opt.item_count:
		opt.selected = sel
	opt.item_selected.connect(on_sel)
	row.add_child(opt)
	return opt

func _pill_slider(parent: VBoxContainer, label_text: String, lo: float, hi: float, stp: float, val: float, on_val: Callable) -> HSlider:
	var row := _pill_row(parent, label_text)
	var badge := UITheme.label("%d%%" % int(round(val * 100.0)), 12, UITheme.DARK_INK)
	badge.custom_minimum_size = Vector2(40, 0)
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(badge)
	var sl := HSlider.new()
	sl.custom_minimum_size = Vector2(125, 24)
	sl.min_value = lo
	sl.max_value = hi
	sl.step = stp
	sl.value = val
	var bg := _box(Color(0.28, 0.30, 0.36, 0.45), Color(0, 0, 0, 0), 4, 0, 0)
	bg.content_margin_top = 3; bg.content_margin_bottom = 3
	var fill := _box(UITheme.CYAN, Color(0, 0, 0, 0), 4, 0, 0)
	fill.content_margin_top = 3; fill.content_margin_bottom = 3
	sl.add_theme_stylebox_override("slider", bg)
	sl.add_theme_stylebox_override("grabber_area", fill)
	sl.add_theme_stylebox_override("grabber_area_highlight", fill)
	sl.value_changed.connect(func(v: float):
		badge.text = "%d%%" % int(round(v * 100.0))
		on_val.call(v)
	)
	row.add_child(sl)
	return sl

func _pill_text(parent: VBoxContainer, label_text: String, init_val: String, ph: String, is_secret: bool, on_save: Callable) -> LineEdit:
	var row := _pill_row(parent, label_text)
	var ed := LineEdit.new()
	ed.custom_minimum_size = Vector2(185, 28)
	ed.placeholder_text = ph
	ed.text = init_val
	ed.secret = is_secret
	var sb := _box(UITheme.PILL_RIGHT, Color(0, 0, 0, 0), 10, 6, 0)
	ed.add_theme_stylebox_override("normal", sb)
	ed.add_theme_stylebox_override("focus", sb)
	ed.add_theme_color_override("font_color", UITheme.DARK_INK)
	ed.add_theme_color_override("font_placeholder_color", Color(0.45, 0.46, 0.50, 1.0))
	ed.add_theme_font_size_override("font_size", 12)
	ed.text_submitted.connect(func(t: String): on_save.call(t.strip_edges()))
	ed.focus_exited.connect(func(): on_save.call(ed.text.strip_edges()))
	row.add_child(ed)
	return ed

func _pill_file(parent: VBoxContainer, root_ui: Control, label_text: String, init_val: String, ph: String, on_save: Callable) -> LineEdit:
	var row := _pill_row(parent, label_text)
	var ed := LineEdit.new()
	ed.custom_minimum_size = Vector2(145, 28)
	ed.placeholder_text = ph
	ed.text = init_val
	var sb := _box(UITheme.PILL_RIGHT, Color(0, 0, 0, 0), 10, 6, 0)
	ed.add_theme_stylebox_override("normal", sb)
	ed.add_theme_stylebox_override("focus", sb)
	ed.add_theme_color_override("font_color", UITheme.DARK_INK)
	ed.add_theme_color_override("font_placeholder_color", Color(0.45, 0.46, 0.50, 1.0))
	ed.add_theme_font_size_override("font_size", 12)
	ed.text_submitted.connect(func(t: String): on_save.call(t.strip_edges()))
	ed.focus_exited.connect(func(): on_save.call(ed.text.strip_edges()))
	row.add_child(ed)
	var pk := _action_btn("...")
	pk.custom_minimum_size = Vector2(34, 28)
	pk.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	pk.pressed.connect(func():
		var fd := FileDialog.new()
		fd.title = label_text
		fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		fd.access = FileDialog.ACCESS_FILESYSTEM
		fd.use_native_dialog = true
		fd.file_selected.connect(func(path: String):
			ed.text = path
			on_save.call(path)
			fd.queue_free()
		)
		fd.canceled.connect(func(): fd.queue_free())
		root_ui.add_child(fd)
		fd.popup_centered_ratio(0.6)
	)
	row.add_child(pk)
	return ed

func _action_btn(text: String) -> Button:
	var b := UITheme.btn(text, false, Callable(), 34, 12)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return b

func _danger_btn(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 32)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var sb := _box(Color(0.88, 0.32, 0.38, 0.14), UITheme.DANGER, 10, 6, 1)
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", _box(Color(0.88, 0.32, 0.38, 0.28), UITheme.DANGER, 10, 6, 1))
	b.add_theme_stylebox_override("pressed", sb)
	b.add_theme_stylebox_override("focus", sb)
	b.add_theme_color_override("font_color", UITheme.DANGER)
	b.add_theme_color_override("font_hover_color", UITheme.INK)
	b.add_theme_font_size_override("font_size", 12)
	UITheme.attach_juice(b)
	return b

func _box(bg: Color, border: Color, radius: int, pad: int, bw: int) -> StyleBoxFlat:
	return UITheme.box(bg, border, radius, pad, bw)

static func _read_env(key: String, fallback: String) -> String:
	return EnvStore.get_var(key, fallback)

static func _save_env(key: String, value: String) -> void:
	EnvStore.set_var(key, value)
