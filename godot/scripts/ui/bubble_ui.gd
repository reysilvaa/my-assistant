extends RefCounted

const AppLogger := preload("res://scripts/core/logger.gd")
const SLIDE_INTERVAL := 2.4

var bubble_panel: PanelContainer
var bubble_label: Label
var input_box: LineEdit
var mic_btn: Button
var bottom_bar: HBoxContainer
var bubble_timer := 6.0
var slide_timer := 0.0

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
	bubble_label.text = msg
	bubble_label.lines_skipped = 0
	slide_timer = SLIDE_INTERVAL
	bubble_panel.offset_bottom = bubble_panel.offset_top + 28.0
	bubble_panel.visible = true
	bubble_timer = duration
	AppLogger.write("BUBBLE", "visible=true dur=%.1f text=%s" % [duration, msg.replace("\n", "\\n")])
	if bubble_label.max_lines_visible > 0:
		call_deferred("_fit_slide_duration")

func extend(min_dur: float) -> void:
	bubble_timer = maxf(bubble_timer, min_dur)

func hide(reason := "manual") -> void:
	if bubble_panel.visible:
		bubble_panel.visible = false
		AppLogger.write("BUBBLE", "visible=false reason=%s" % reason)

func _fit_slide_duration() -> void:
	var page := bubble_label.max_lines_visible
	if page <= 0:
		return
	var total := bubble_label.get_line_count()
	if total > page:
		var slides := ceilf(float(total) / float(page))
		bubble_timer = maxf(bubble_timer, slides * SLIDE_INTERVAL + 1.0)

func tick(delta: float, can_hide: bool) -> void:
	if bubble_panel.visible and bubble_label.max_lines_visible > 0:
		var total_lines := bubble_label.get_line_count()
		var page := bubble_label.max_lines_visible
		if total_lines > page:
			slide_timer -= delta
			if slide_timer <= 0.0:
				slide_timer = SLIDE_INTERVAL
				var next_skip := bubble_label.lines_skipped + page
				if next_skip < total_lines:
					bubble_label.lines_skipped = next_skip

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
	bubble_label.max_lines_visible = 2 if mini else -1
	if not mini:
		bubble_label.lines_skipped = 0
	else:
		slide_timer = SLIDE_INTERVAL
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
	input_box.placeholder_text = "Chat..." if tiny else "Tanya waifu... (Enter)"

	if win_ctrl.is_tiny:
		size_btn.text = "+"
	elif win_ctrl.is_mini:
		size_btn.text = "v"
	else:
		size_btn.text = "-"
