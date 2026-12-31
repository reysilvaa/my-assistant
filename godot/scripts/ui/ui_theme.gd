extends RefCounted

# Genshin-inspired dark translucent glass + warm gold accent palette
const INK := Color(0.98, 0.96, 0.92, 1.0)         # Crisp warm white text
const MUTED := Color(0.76, 0.74, 0.70, 0.92)      # Muted warm silver
const BG := Color(0.06, 0.07, 0.11, 0.52)         # Dark translucent glass
const BG_SOLID := Color(0.08, 0.09, 0.14, 0.88)   # Dropdown / popup surface
const INPUT_BG := Color(0.06, 0.07, 0.11, 0.42)   # Transparent dark input pill
const PILL_BG := Color(0.10, 0.12, 0.18, 0.36)    # Subtle translucent strip
const BORDER := Color(0.96, 0.73, 0.26, 0.42)     # Soft gold rim
const SHADOW := Color(0.0, 0.0, 0.0, 0.45)        # Deep soft shadow
const CYAN := Color(0.96, 0.73, 0.26, 0.95)       # Gold focus/accent
const YELLOW := Color(0.98, 0.80, 0.36, 0.96)     # Hover bright gold
const DANGER := Color(0.88, 0.32, 0.38, 0.94)     # Recording / delete rose

static func box(bg: Color, border: Color, radius := 18, pad := 10, bw := 1, shadow := 0, _skew_x := 0.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(pad)
	if shadow > 0:
		s.shadow_color = SHADOW
		s.shadow_size = shadow
		s.shadow_offset = Vector2(0, 4)
	return s

static func style_card(panel: PanelContainer, radius := 24, pad := 14) -> void:
	panel.add_theme_stylebox_override("panel", box(BG, BORDER, radius, pad, 1, 14))

static func style_header(panel: PanelContainer) -> void:
	panel.add_theme_stylebox_override("panel", box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 12, 4, 0, 0))

static func style_input(ctrl: Control, min_h := 36) -> void:
	if min_h > 0:
		ctrl.custom_minimum_size = Vector2(0, min_h)
	var rad := 12 if ctrl is TextEdit else 18
	var n := box(INPUT_BG, Color(0.96, 0.73, 0.26, 0.30), rad, 6, 1, 0)
	var f := box(Color(0.10, 0.12, 0.18, 0.78), CYAN, rad, 6, 2, 0)
	n.content_margin_left = 14
	n.content_margin_right = 14
	f.content_margin_left = 14
	f.content_margin_right = 14
	ctrl.add_theme_stylebox_override("normal", n)
	ctrl.add_theme_stylebox_override("hover", f)
	ctrl.add_theme_stylebox_override("focus", f)
	ctrl.add_theme_stylebox_override("pressed", f)
	ctrl.add_theme_color_override("font_color", INK)
	if ctrl is LineEdit or ctrl is TextEdit:
		ctrl.add_theme_color_override("font_placeholder_color", MUTED)
		ctrl.add_theme_color_override("caret_color", INK)
		ctrl.add_theme_color_override("selection_color", Color(CYAN.r, CYAN.g, CYAN.b, 0.38))
		ctrl.add_theme_color_override("font_selected_color", INK)
	elif ctrl is OptionButton:
		ctrl.add_theme_color_override("font_hover_color", INK)
		ctrl.add_theme_color_override("font_focus_color", INK)
		ctrl.add_theme_color_override("font_pressed_color", INK)
		ctrl.add_theme_color_override("font_hover_pressed_color", INK)
		var pop: PopupMenu = ctrl.get_popup()
		pop.add_theme_stylebox_override("panel", box(BG_SOLID, BORDER, 14, 6, 1, 8))
		pop.add_theme_stylebox_override("hover", box(INPUT_BG, Color(0, 0, 0, 0), 10, 6, 0, 0))
		pop.add_theme_color_override("font_color", INK)
		pop.add_theme_color_override("font_hover_color", INK)

static func style_btn(b: Button, primary := false, min_h := 36) -> void:
	if min_h > 0:
		b.custom_minimum_size = Vector2(0, min_h)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_constant_override("outline_size", 0)
	if primary:
		var dark_txt := Color(0.08, 0.09, 0.14, 1.0)
		b.add_theme_stylebox_override("normal", box(CYAN, Color(0, 0, 0, 0), 18, 8, 1, 0))
		b.add_theme_stylebox_override("hover", box(YELLOW, Color(1, 1, 1, 0.45), 18, 8, 1, 0))
		b.add_theme_stylebox_override("focus", box(CYAN, Color(1, 1, 1, 0.45), 18, 8, 1, 0))
		b.add_theme_stylebox_override("pressed", box(Color(0.80, 0.58, 0.18, 1.0), Color(0, 0, 0, 0), 18, 8, 1, 0))
		b.add_theme_stylebox_override("disabled", box(PILL_BG, Color(0, 0, 0, 0), 18, 8, 1, 0))
		b.add_theme_color_override("font_color", dark_txt)
		b.add_theme_color_override("font_hover_color", dark_txt)
		b.add_theme_color_override("font_focus_color", dark_txt)
		b.add_theme_color_override("font_pressed_color", dark_txt)
		b.add_theme_color_override("font_disabled_color", MUTED)
	else:
		b.add_theme_stylebox_override("normal", box(Color(0.10, 0.12, 0.18, 0.50), BORDER, 18, 8, 1, 0))
		b.add_theme_stylebox_override("hover", box(Color(0.16, 0.19, 0.28, 0.72), CYAN, 18, 8, 1, 0))
		b.add_theme_stylebox_override("focus", box(Color(0.16, 0.19, 0.28, 0.72), CYAN, 18, 8, 1, 0))
		b.add_theme_stylebox_override("pressed", box(INPUT_BG, CYAN, 18, 8, 1, 0))
		b.add_theme_stylebox_override("disabled", box(PILL_BG, Color(0, 0, 0, 0), 18, 8, 1, 0))
		b.add_theme_color_override("font_color", INK)
		b.add_theme_color_override("font_hover_color", INK)
		b.add_theme_color_override("font_focus_color", INK)
		b.add_theme_color_override("font_pressed_color", INK)
		b.add_theme_color_override("font_disabled_color", MUTED)
	attach_juice(b)

static func style_icon_btn(b: Button) -> void:
	var dark_txt := Color(0.08, 0.09, 0.14, 1.0)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_stylebox_override("normal", box(BG_SOLID, BORDER, 99, 2, 1, 3))
	b.add_theme_stylebox_override("hover", box(YELLOW, CYAN, 99, 2, 1, 5))
	b.add_theme_stylebox_override("pressed", box(CYAN, Color(0, 0, 0, 0), 99, 2, 0, 0))
	b.add_theme_color_override("font_color", INK)
	b.add_theme_color_override("font_hover_color", dark_txt)
	b.add_theme_color_override("font_pressed_color", dark_txt)
	attach_juice(b)

static func _fresh_tween(ctrl: Control) -> Tween:
	if ctrl.has_meta("_tw"):
		var prev = ctrl.get_meta("_tw")
		if prev is Tween and prev.is_valid():
			prev.kill()
	var tw := ctrl.create_tween()
	ctrl.set_meta("_tw", tw)
	return tw

static func attach_juice(b: Button) -> void:
	if b.has_meta("_juiced"):
		return
	b.set_meta("_juiced", true)
	b.button_down.connect(func():
		b.pivot_offset = b.size * 0.5
		var tw := _fresh_tween(b).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(b, "scale", Vector2(0.97, 0.97), 0.06)
	)
	b.button_up.connect(func():
		b.pivot_offset = b.size * 0.5
		var tw := _fresh_tween(b).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(b, "scale", Vector2.ONE, 0.10)
	)

static func pop_in(ctrl: Control) -> void:
	ctrl.visible = true
	ctrl.pivot_offset = ctrl.size * 0.5
	ctrl.scale = Vector2(0.96, 0.96)
	ctrl.modulate.a = 0.0
	var tw := _fresh_tween(ctrl).set_parallel(true).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(ctrl, "scale", Vector2.ONE, 0.18)
	tw.tween_property(ctrl, "modulate:a", 1.0, 0.16)

static func btn(text: String, primary := false, cb := Callable(), height := 32, font_size := 12) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", font_size)
	style_btn(b, primary, height)
	if cb.is_valid():
		b.pressed.connect(cb)
	return b

static func label(text: String, font_size := 12, color := INK) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", font_size)
	return l
