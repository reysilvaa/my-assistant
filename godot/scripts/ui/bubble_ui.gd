extends RefCounted

const AppLogger := preload("res://scripts/core/logger.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")

var bubble_panel: PanelContainer
var bubble_label: Label
var input_box: LineEdit
var mic_btn: Button
var bottom_bar: HBoxContainer
var bubble_timer := 6.0
var slide_timer := 0.0
var _pages: Array[String] = []
var _page_idx := 0
var _audio_synced := false
var _chunk_end_page := 0
var _chunk_step_dur := 0.0
var _dots_base := ""
var _dots_timer := 0.0
var _dots_phase := 0
var _dots_only := false
var _tail: Polygon2D
var _confirm_row: Control
var _confirm_cb: Callable

func setup(p_panel: PanelContainer, p_label: Label, p_input: LineEdit, p_mic: Button, p_bar: HBoxContainer) -> void:
	bubble_panel = p_panel
	bubble_label = p_label
	input_box = p_input
	mic_btn = p_mic
	bottom_bar = p_bar
	_style()

func _style() -> void:
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.04, 0.05, 0.09, 0.56)
	bg.set_corner_radius_all(12)
	bg.content_margin_left = 12
	bg.content_margin_right = 12
	bg.content_margin_top = 6
	bg.content_margin_bottom = 8
	bubble_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bubble_panel.add_theme_stylebox_override("panel", bg)
	bubble_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bubble_label.add_theme_color_override("font_color", Color(1.0, 0.98, 0.94, 1.0))
	bubble_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.88))
	bubble_label.add_theme_constant_override("outline_size", 4)
	bubble_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.65))
	bubble_label.add_theme_constant_override("shadow_offset_x", 0)
	bubble_label.add_theme_constant_override("shadow_offset_y", 2)
	UITheme.style_input(input_box, 0)
	UITheme.style_btn(mic_btn, true, 0)
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="#141724" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 2a3 3 0 0 0-3 3v7a3 3 0 0 0 6 0V5a3 3 0 0 0-3-3Z"/><path d="M19 10v2a7 7 0 0 1-14 0v-2"/><line x1="12" y1="19" x2="12" y2="22"/></svg>'
	var img := Image.new()
	if img.load_svg_from_string(svg) == OK:
		mic_btn.icon = ImageTexture.create_from_image(img)
		mic_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		mic_btn.text = ""
	var parent_box := bubble_label.get_parent()
	if parent_box is PanelContainer and parent_box.get_node_or_null("SpeakerVBox") == null:
		var vbox := VBoxContainer.new()
		vbox.name = "SpeakerVBox"
		vbox.add_theme_constant_override("separation", 3)
		parent_box.remove_child(bubble_label)
		parent_box.add_child(vbox)
		var name_lbl := Label.new()
		name_lbl.name = "SpeakerName"
		name_lbl.text = "Chelsea"
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_lbl.add_theme_color_override("font_color", Color(0.96, 0.73, 0.26, 1.0))
		name_lbl.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
		name_lbl.add_theme_constant_override("outline_size", 4)
		name_lbl.add_theme_font_size_override("font_size", 14)
		vbox.add_child(name_lbl)
		var sep := ColorRect.new()
		sep.name = "SpeakerLine"
		sep.color = Color(0.96, 0.73, 0.26, 0.65)
		sep.custom_minimum_size = Vector2(0, 1)
		sep.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		vbox.add_child(sep)
		vbox.add_child(bubble_label)
	if _tail != null:
		_tail.visible = false

func show(msg: String, duration := 8.0) -> void:
	if not (_confirm_row is VBoxContainer):
		_clear_confirm()
	_pages = _split_pages(msg)
	_page_idx = 0
	_audio_synced = false
	var was_vis := bubble_panel.visible
	_render_page()
	if not was_vis:
		UITheme.pop_in(bubble_panel)
	else:
		bubble_panel.visible = true
	var total_dur := duration
	if _pages.size() > 1:
		var est := 0.0
		for pg in _pages:
			est += _page_duration(pg)
		total_dur = maxf(duration, est + 1.5)
	bubble_timer = total_dur
	AppLogger.write("BUBBLE", "visible=true dur=%.1f pages=%d text=%s" % [total_dur, _pages.size(), msg.replace("\n", "\\n")])

func ask_confirm(msg: String, on_decide: Callable) -> void:
	_clear_confirm()
	_confirm_cb = on_decide
	_pages = [msg]
	_page_idx = 0
	_dots_base = ""
	bubble_label.text = msg
	bubble_label.max_lines_visible = 4
	bubble_timer = 60.0
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var allow_btn := Button.new()
	allow_btn.text = "Allow"
	allow_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	allow_btn.custom_minimum_size = Vector2(0, 30)
	UITheme.style_btn(allow_btn, true, 30)
	allow_btn.pressed.connect(func(): _resolve_confirm(true))
	row.add_child(allow_btn)
	var deny_btn := Button.new()
	deny_btn.text = "Deny"
	deny_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deny_btn.custom_minimum_size = Vector2(0, 30)
	UITheme.style_btn(deny_btn, false, 30)
	deny_btn.pressed.connect(func(): _resolve_confirm(false))
	row.add_child(deny_btn)
	_confirm_row = row
	bubble_panel.get_parent().add_child(row)
	row.anchor_left = bubble_panel.anchor_left
	row.anchor_right = bubble_panel.anchor_right
	row.offset_left = bubble_panel.offset_left
	row.offset_right = bubble_panel.offset_right
	row.z_index = bubble_panel.z_index + 1
	UITheme.pop_in(bubble_panel)
	_update_confirm_pos()
	call_deferred("_update_confirm_pos")

func is_confirming() -> bool:
	return _confirm_row != null and is_instance_valid(_confirm_row)

func show_choices(choices: Array[String], on_pick: Callable) -> void:
	_clear_confirm()
	if choices.is_empty():
		return
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for c in choices:
		var lbl_txt := str(c).strip_edges()
		if lbl_txt == "":
			continue
		var btn := Button.new()
		btn.text = "• " + lbl_txt
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size = Vector2(0, 30)
		UITheme.style_btn(btn, false, 30)
		btn.pressed.connect(func():
			_clear_confirm()
			if on_pick.is_valid():
				on_pick.call(lbl_txt)
		)
		col.add_child(btn)
	_confirm_row = col
	bubble_panel.get_node("SpeakerVBox").add_child(col)
	bubble_timer = maxf(bubble_timer, 120.0)

func _update_confirm_pos() -> void:
	if not is_confirming() or not (_confirm_row is HBoxContainer):
		return
	var top := bubble_panel.position.y + bubble_panel.size.y + 6.0
	_confirm_row.offset_top = top
	_confirm_row.offset_bottom = top + 32.0

func _resolve_confirm(allowed: bool) -> void:
	var cb := _confirm_cb
	_clear_confirm()
	if cb.is_valid():
		cb.call(allowed)

func _clear_confirm() -> void:
	_confirm_cb = Callable()
	if _confirm_row and is_instance_valid(_confirm_row):
		_confirm_row.queue_free()
	_confirm_row = null

func _page_duration(pg: String) -> float:
	return clampf(1.8 + float(pg.length()) * 0.042, 2.6, 5.2)

func _render_page() -> void:
	if _pages.is_empty():
		bubble_label.text = ""
		return
	var txt := _pages[_page_idx]
	if _pages.size() > 1:
		txt += " (%d/%d)" % [_page_idx + 1, _pages.size()]
	_dots_only = (txt == "...")
	_dots_base = "" if _dots_only else (txt.trim_suffix("...") if (txt.ends_with("...") and _pages.size() == 1 and txt.length() <= 32) else "")
	_dots_timer = 0.0
	_dots_phase = 0
	bubble_label.text = "." if _dots_only else txt
	bubble_label.lines_skipped = 0
	slide_timer = _page_duration(_pages[_page_idx])
	bubble_panel.offset_top = bubble_panel.offset_bottom - 28.0
	_update_tail()

func _split_pages(msg: String) -> Array[String]:
	var s := msg.strip_edges()
	var max_chars := 68 if bubble_label.max_lines_visible == 2 else 105
	if s.length() <= max_chars:
		return [s]
	var out: Array[String] = []
	while s != "":
		if s.length() <= max_chars:
			out.append(s)
			break
		var cut := -1
		for sep in [". ", "! ", "? ", "; ", "—", ", "]:
			var idx := s.rfind(sep, max_chars)
			if idx >= int(max_chars * 0.45):
				cut = idx + sep.length()
				break
		if cut == -1:
			var sp := s.rfind(" ", max_chars)
			cut = (sp + 1) if sp >= int(max_chars * 0.4) else max_chars
		out.append(s.substr(0, cut).strip_edges())
		s = s.substr(cut).strip_edges()
	return out

func sync_audio_chunk(chunk_idx: int, total_chunks: int, dur_sec: float) -> void:
	if not bubble_panel.visible or _pages.is_empty():
		return
	if chunk_idx < 0:
		_audio_synced = false
		_chunk_end_page = _pages.size() - 1
		if _page_idx < _pages.size() - 1:
			_page_idx = _pages.size() - 1
			_render_page()
		return
	_audio_synced = true
	if dur_sec <= 0.0:
		# Synthesis started: hold current page until audio actually plays
		_chunk_end_page = _page_idx
		_chunk_step_dur = 0.0
		return
	var tc := maxf(float(total_chunks), 1.0)
	var n := _pages.size()
	var start_p := clampi(int(floor(float(chunk_idx) * float(n) / tc)), 0, n - 1)
	var end_p := clampi(int(ceil(float(chunk_idx + 1) * float(n) / tc)) - 1, start_p, n - 1)
	_page_idx = start_p
	_chunk_end_page = end_p
	var span := maxi(1, end_p - start_p + 1)
	_chunk_step_dur = maxf(0.8, dur_sec / float(span))
	_render_page()
	slide_timer = _chunk_step_dur
	bubble_timer = maxf(bubble_timer, dur_sec + 3.0)

func extend(min_dur: float) -> void:
	bubble_timer = maxf(bubble_timer, min_dur)

func update_stream(txt: String) -> void:
	if txt == "" or is_confirming():
		return
	_dots_only = false
	_dots_base = ""
	if not bubble_panel.visible:
		UITheme.pop_in(bubble_panel)
	bubble_label.text = txt
	bubble_label.lines_skipped = 0
	bubble_timer = maxf(bubble_timer, 8.0)
	_update_tail()

func hide(reason := "manual") -> void:
	if reason != "auto" or not (_confirm_row is VBoxContainer):
		_clear_confirm()
	if bubble_panel.visible:
		bubble_panel.visible = false
		if _tail:
			_tail.visible = false
		_pages.clear()
		_page_idx = 0
		_audio_synced = false
		_chunk_end_page = 0
		AppLogger.write("BUBBLE", "visible=false reason=%s" % reason)

func tick(delta: float, can_hide: bool) -> void:
	if bubble_panel.visible and _pages.size() > 1:
		if _audio_synced:
			if _page_idx < _chunk_end_page and _chunk_step_dur > 0.0:
				slide_timer -= delta
				if slide_timer <= 0.0:
					_page_idx += 1
					_render_page()
					slide_timer = _chunk_step_dur
		elif _page_idx + 1 < _pages.size():
			slide_timer -= delta
			if slide_timer <= 0.0:
				_page_idx += 1
				_render_page()
				bubble_timer = maxf(bubble_timer, slide_timer + 1.5)

	if bubble_panel.visible and (_dots_only or _dots_base != ""):
		_dots_timer += delta
		if _dots_timer >= 0.34:
			_dots_timer = 0.0
			_dots_phase = (_dots_phase + 1) % 3
			var anim_dots := ". ".repeat(_dots_phase + 1).strip_edges() if _dots_only else ".".repeat(_dots_phase + 1)
			bubble_label.text = anim_dots if _dots_only else (_dots_base + anim_dots)
	_update_tail()
	_update_confirm_pos()

	if bubble_panel.visible and can_hide:
		bubble_timer -= delta
		if bubble_timer <= 0.0:
			hide("timeout")

func _update_tail() -> void:
	if _tail == null:
		return
	_tail.visible = bubble_panel.visible and (_confirm_row == null)
	if _tail.visible:
		_tail.color = UITheme.BG
		_tail.position = Vector2(bubble_panel.position.x + bubble_panel.size.x * 0.52, bubble_panel.position.y + bubble_panel.size.y - 1.0)

func update_mic(recording: bool, _tiny: bool) -> void:
	var btn := mic_btn.get_theme_stylebox("normal") as StyleBoxFlat
	mic_btn.text = ""
	if recording:
		if btn:
			btn.bg_color = UITheme.DANGER
	else:
		if btn:
			btn.bg_color = UITheme.CYAN

func apply_resize(w: float, win_ctrl: WindowController, settings_panel: PanelContainer, btns: Array[Button], size_btn: Button, recording: bool) -> void:
	var s := clampf(w / 400.0, 0.32, 1.2)
	var mini := s < 0.75
	var tiny := s <= 0.44
	bubble_label.add_theme_font_size_override("font_size", 10 if tiny else clampi(int(round(14.0 * s)), 11, 15))
	bubble_label.max_lines_visible = 2 if mini else 3
	bubble_label.lines_skipped = 0
	var card := bubble_panel.get_theme_stylebox("panel") as StyleBoxFlat
	if card:
		var pad := 4 if tiny else (5 if mini else 10)
		var rad := 6 if tiny else (8 if mini else 14)
		card.set_content_margin_all(pad)
		card.set_corner_radius_all(rad)

	bubble_panel.anchor_top = 1.0
	bubble_panel.anchor_bottom = 1.0
	bubble_panel.offset_left = 4.0 if tiny else 12.0
	bubble_panel.offset_right = -4.0 if tiny else -12.0
	bubble_panel.offset_bottom = -38.0 if tiny else -58.0
	bubble_panel.offset_top = bubble_panel.offset_bottom - 28.0
	if settings_panel:
		settings_panel.offset_left = 4.0 if tiny else 12.0
		settings_panel.offset_top = 4.0 if tiny else 8.0
		settings_panel.offset_right = -28.0 if tiny else -44.0

	var bsz := 20.0 if tiny else 26.0
	var bpad := 4.0 if tiny else 10.0
	var bgap := 22.0 if tiny else 30.0
	for i in btns.size():
		UITheme.style_icon_btn(btns[i])
		btns[i].offset_left = -(bpad + bsz)
		btns[i].offset_right = -bpad
		btns[i].offset_top = bpad + i * bgap
		btns[i].offset_bottom = bpad + i * bgap + bsz
		btns[i].add_theme_font_size_override("font_size", 10 if tiny else 13)

	bottom_bar.offset_left = 4.0 if tiny else 12.0
	bottom_bar.offset_right = -4.0 if tiny else -12.0
	bottom_bar.offset_top = -32.0 if tiny else -52.0
	bottom_bar.offset_bottom = -4.0 if tiny else -12.0
	bottom_bar.add_theme_constant_override("separation", 4 if tiny else 8)
	mic_btn.custom_minimum_size = Vector2(34.0 if tiny else 68.0, 0.0)
	mic_btn.add_theme_font_size_override("font_size", 10 if tiny else 13)
	update_mic(recording, tiny)
	input_box.add_theme_font_size_override("font_size", 10 if tiny else 13)
	input_box.placeholder_text = "Chat..." if tiny else "Tanya Chelsea... (Enter)"

	if win_ctrl.is_tiny:
		size_btn.text = "+"
	elif win_ctrl.is_mini:
		size_btn.text = "v"
	else:
		size_btn.text = "-"
