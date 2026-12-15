extends RefCounted

const AppLogger := preload("res://scripts/core/logger.gd")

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

func setup(p_panel: PanelContainer, p_label: Label, p_input: LineEdit, p_mic: Button, p_bar: HBoxContainer) -> void:
	bubble_panel = p_panel
	bubble_label = p_label
	input_box = p_input
	mic_btn = p_mic
	bottom_bar = p_bar
	_style()

func _style() -> void:
	var card := StyleBoxFlat.new()
	card.bg_color = Color(1, 1, 1, 0.92)
	card.border_color = Color(0.86, 0.85, 0.94, 1)
	card.set_border_width_all(2)
	card.set_corner_radius_all(14)
	card.set_content_margin_all(10)
	bubble_panel.add_theme_stylebox_override("panel", card)
	bubble_label.add_theme_color_override("font_color", Color(0.11, 0.10, 0.29))

	var inp := StyleBoxFlat.new()
	inp.bg_color = Color(1, 1, 1, 0.95)
	inp.border_color = Color(0.11, 0.10, 0.29)
	inp.set_border_width_all(2)
	inp.set_corner_radius_all(12)
	inp.content_margin_left = 10
	inp.content_margin_right = 10
	input_box.add_theme_stylebox_override("normal", inp)
	input_box.add_theme_stylebox_override("focus", inp)
	input_box.add_theme_color_override("font_color", Color(0.11, 0.10, 0.29))
	input_box.add_theme_color_override("font_placeholder_color", Color(0.52, 0.50, 0.69))

	var btn := StyleBoxFlat.new()
	btn.bg_color = Color(0.11, 0.10, 0.29)
	btn.set_corner_radius_all(12)
	mic_btn.add_theme_stylebox_override("normal", btn)
	mic_btn.add_theme_color_override("font_color", Color.WHITE)

func show(msg: String, duration := 8.0) -> void:
	_pages = _split_pages(msg)
	_page_idx = 0
	_audio_synced = false
	_render_page()
	bubble_panel.visible = true
	var total_dur := duration
	if _pages.size() > 1:
		var est := 0.0
		for pg in _pages:
			est += _page_duration(pg)
		total_dur = maxf(duration, est + 1.5)
	bubble_timer = total_dur
	AppLogger.write("BUBBLE", "visible=true dur=%.1f pages=%d text=%s" % [total_dur, _pages.size(), msg.replace("\n", "\\n")])

func _page_duration(pg: String) -> float:
	return clampf(1.8 + float(pg.length()) * 0.042, 2.6, 5.2)

func _render_page() -> void:
	if _pages.is_empty():
		bubble_label.text = ""
		return
	var txt := _pages[_page_idx]
	if _pages.size() > 1:
		txt += " (%d/%d)" % [_page_idx + 1, _pages.size()]
	bubble_label.text = txt
	bubble_label.lines_skipped = 0
	slide_timer = _page_duration(_pages[_page_idx])
	bubble_panel.offset_bottom = bubble_panel.offset_top + 28.0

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

func hide(reason := "manual") -> void:
	if bubble_panel.visible:
		bubble_panel.visible = false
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

	if bubble_panel.visible and can_hide:
		bubble_timer -= delta
		if bubble_timer <= 0.0:
			hide("timeout")

func update_mic(recording: bool, tiny: bool) -> void:
	var btn := mic_btn.get_theme_stylebox("normal") as StyleBoxFlat
	if recording:
		mic_btn.text = "..." if tiny else "Stop"
		if btn:
			btn.bg_color = Color(0.78, 0.18, 0.24)
	else:
		mic_btn.text = "M" if tiny else "Mic"
		if btn:
			btn.bg_color = Color(0.11, 0.10, 0.29)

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

	bubble_panel.offset_left = 4.0 if tiny else 12.0
	bubble_panel.offset_top = 4.0 if tiny else 8.0
	bubble_panel.offset_right = -28.0 if tiny else -44.0
	bubble_panel.offset_bottom = bubble_panel.offset_top + 28.0
	if settings_panel:
		settings_panel.offset_left = 4.0 if tiny else 12.0
		settings_panel.offset_top = 4.0 if tiny else 8.0
		settings_panel.offset_right = -28.0 if tiny else -44.0

	var bsz := 20.0 if tiny else 26.0
	var bpad := 4.0 if tiny else 10.0
	var bgap := 22.0 if tiny else 30.0
	for i in btns.size():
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
