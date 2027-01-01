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
const GOLD := Color(0.90, 0.82, 0.64, 1.0)        # Warm header gold
const PILL_CREAM := Color(0.88, 0.85, 0.78, 0.96) # Setting row cream
const PILL_RIGHT := Color(0.82, 0.78, 0.69, 0.96) # Inline control tint
const DARK_INK := Color(0.20, 0.23, 0.30, 1.0)    # Text on cream pill

const ICONS := {
	"close":    '<path d="M18 6 6 18"/><path d="m6 6 12 12"/>',
	"bell":     '<path d="M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9"/><path d="M10.3 21a1.94 1.94 0 0 0 3.4 0"/>',
	"bell_off": '<path d="M8.7 3A6 6 0 0 1 18 8a21.3 21.3 0 0 0 .6 5"/><path d="M17 17H3s3-2 3-9a4.67 4.67 0 0 1 .3-1.7"/><path d="M10.3 21a1.94 1.94 0 0 0 3.4 0"/><line x1="2" y1="2" x2="22" y2="22"/>',
	"size":     '<path d="M15 3h6v6M9 21H3v-6M21 3l-7 7M3 21l7-7"/>',
	"gear":     '<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9c.26.6.85 1 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1Z"/>',
	"rec":      '<circle cx="12" cy="12" r="7" fill="#E05261" stroke="#FAF5EB"/>',
	"stop":     '<rect x="6" y="6" width="12" height="12" rx="2" fill="#FAF5EB"/>',
	"pause":    '<rect x="6" y="4" width="4" height="16"/><rect x="14" y="4" width="4" height="16"/>',
	"next":     '<polygon points="5 4 15 12 5 20 5 4"/><line x1="19" y1="5" x2="19" y2="19"/>',
	"mic":      '<path d="M12 2a3 3 0 0 0-3 3v7a3 3 0 0 0 6 0V5a3 3 0 0 0-3-3Z"/><path d="M19 10v2a7 7 0 0 1-14 0v-2"/><line x1="12" y1="19" x2="12" y2="22"/>',
	"chev_u":   '<path d="m18 15-6-6-6 6"/>',
	"chev_d":   '<path d="m6 9 6 6 6-6"/>',
}

static var _theme: Theme
static var _icon_cache := {}

static func app_theme() -> Theme:
	if _theme == null:
		_theme = Theme.new()
		var sf := SystemFont.new()
		sf.font_names = PackedStringArray(["Plus Jakarta Sans", "Nunito", "Segoe UI", "Inter", "Noto Sans"])
		sf.font_weight = 600
		sf.antialiasing = TextServer.FONT_ANTIALIASING_LCD
		_theme.default_font = sf
		_theme.default_font_size = 13
	return _theme

static func set_icon(b: Button, key: String, sz := 15, color := "#FAF5EB") -> void:
	var ck := "%s_%d_%s" % [key, sz, color]
	if not _icon_cache.has(ck):
		var d: String = ICONS.get(key, "")
		if d == "":
			return
		var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 24 24" fill="none" stroke="%s" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">%s</svg>' % [sz, sz, color, d]
		var img := Image.new()
		if img.load_svg_from_string(svg) != OK:
			return
		_icon_cache[ck] = ImageTexture.create_from_image(img)
	b.icon = _icon_cache[ck]
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.text = ""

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
	var norm := box(BG_SOLID, BORDER, 99, 2, 1, 3)
	b.add_theme_stylebox_override("normal", norm)
	b.add_theme_stylebox_override("focus", norm)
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
