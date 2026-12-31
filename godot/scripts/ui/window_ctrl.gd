class_name WindowController
extends RefCounted

var dragging := false
var drag_offset := Vector2i.ZERO
var is_mini := false
var is_tiny := false
const BASE_SIZE := Vector2i(400, 580)
const MIN_SCALE := 0.32
const MAX_SCALE := 1.2
var cur_scale := 1.0
var walk_accum := 0.0
var settings_open := false
var evade_hover_t := 0.0
var evading := false

func walk_step(dir: float, delta: float, speed := 135.0, margin := 24) -> bool:
	if dragging or dir == 0.0:
		return true
	walk_accum += dir * speed * delta
	var step := int(walk_accum)
	if step == 0:
		return true
	walk_accum -= float(step)
	var scr := DisplayServer.screen_get_size(0)
	var win := DisplayServer.window_get_size()
	var pos := DisplayServer.window_get_position()
	var min_x := margin
	var max_x := maxi(min_x, scr.x - win.x - margin)
	var next_x := clampi(pos.x + step, min_x, max_x)
	DisplayServer.window_set_position(Vector2i(next_x, pos.y))
	if dir < 0.0 and next_x <= min_x:
		return false
	if dir > 0.0 and next_x >= max_x:
		return false
	return true

func walk(delta: float, can_walk: bool, speed := 420.0) -> float:
	if not can_walk or settings_open or dragging:
		evade_hover_t = 0.0
		evading = false
		return 0.0
	var m := DisplayServer.mouse_get_position()
	var pos := DisplayServer.window_get_position()
	var win := DisplayServer.window_get_size()
	var scr := DisplayServer.screen_get_size(0)
	var bw := 32 if is_tiny else 44
	var bh := 150 if is_tiny else 200
	var bar_h := 40 if is_tiny else 60
	var head_top := 52 if is_tiny else 96
	var in_buttons := m.x >= pos.x + win.x - bw and m.y <= pos.y + bh
	var in_bar := m.y >= pos.y + win.y - bar_h
	var pad := 24 if evading else 0
	var in_body := not in_buttons and not in_bar and m.x >= pos.x + int(win.x * 0.16) - pad and m.x <= pos.x + int(win.x * 0.84) + pad and m.y >= pos.y + head_top - pad and m.y <= pos.y + win.y - bar_h + pad
	if not in_body:
		evade_hover_t = 0.0
		evading = false
		return 0.0
	evade_hover_t += delta
	if evade_hover_t < 0.08:
		return 0.0
	evading = true
	var dir := 1.0 if float(m.x) < float(pos.x) + float(win.x) * 0.5 else -1.0
	if dir > 0.0 and pos.x >= scr.x - win.x - 10 and pos.x > 16:
		dir = -1.0
	elif dir < 0.0 and pos.x <= 10 and pos.x < scr.x - win.x - 16:
		dir = 1.0
	walk_step(dir, delta, speed, 8)
	return dir

func set_scale(new_scale: float) -> void:
	cur_scale = clampf(new_scale, MIN_SCALE, MAX_SCALE)
	is_tiny = cur_scale <= 0.42
	is_mini = cur_scale <= 0.65
	var old_sz := DisplayServer.window_get_size()
	var new_sz := Vector2i(int(round(BASE_SIZE.x * cur_scale)), int(round(BASE_SIZE.y * cur_scale)))
	if new_sz == old_sz:
		return
	var pos := DisplayServer.window_get_position()
	DisplayServer.window_set_size(new_sz)
	DisplayServer.window_set_position(pos + (old_sz - new_sz))
	update_passthrough(Vector2(new_sz), settings_open)

func toggle_mini() -> bool:
	if cur_scale > 0.65:
		set_scale(0.55)
	elif cur_scale > 0.42:
		set_scale(0.35)
	else:
		set_scale(1.0)
	return is_mini

func position_bottom_right() -> void:
	var scr := DisplayServer.screen_get_size(0)
	var win := DisplayServer.window_get_size()
	DisplayServer.window_set_position(Vector2i(scr.x - win.x - 24, scr.y - win.y - 48))

# Keep bubble & outer margins 100% click-through; only top-right buttons, slim torso, and bottom bar catch clicks.
# When settings panel is open, disable passthrough so dropdowns & sliders are fully clickable.
func update_passthrough(win_size: Vector2, is_settings_open := false) -> void:
	settings_open = is_settings_open
	if settings_open:
		DisplayServer.window_set_mouse_passthrough(PackedVector2Array())
		return
	var w := win_size.x
	var h := win_size.y
	var tiny := w < 175.0
	var bw := 28.0 if tiny else 40.0
	var bh := 142.0 if tiny else 192.0
	var head_top := 56.0 if tiny else 108.0
	var bar_h := 36.0 if tiny else 56.0
	var poly := PackedVector2Array([
		Vector2(w - bw, 4), Vector2(w - 4, 4),
		Vector2(w - 4, bh), Vector2(w * 0.72, bh + 4),
		Vector2(w * 0.72, h - bar_h), Vector2(w - 4, h - bar_h),
		Vector2(w - 4, h - 4), Vector2(4, h - 4),
		Vector2(4, h - bar_h), Vector2(w * 0.28, h - bar_h),
		Vector2(w * 0.28, head_top), Vector2(w * 0.70, head_top),
		Vector2(w - bw, bh)
	])
	if OS.get_name() == "Windows":
		return
	DisplayServer.window_set_mouse_passthrough(poly)

func apply_wm_hints() -> void:
	if OS.get_name() == "Windows":
		return
	WorkerThreadPool.add_task(func():
		OS.execute("bash", PackedStringArray(["-c", "sleep 0.4; wmctrl -r 'Desktop Waifu' -b add,skip_taskbar,skip_pager 2>/dev/null || true"]))
	)

func handle_input(event: InputEvent, viewport: Viewport, on_tap: Callable) -> void:
	if event is InputEventMouseButton and event.pressed and (event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		set_scale(cur_scale + (0.08 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -0.08))
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var vs := viewport.get_visible_rect().size
		var top_pad := 20.0 if is_tiny else 40.0
		var bot_pad := 38.0 if is_tiny else 60.0
		if event.pressed and event.position.y < vs.y - bot_pad and event.position.y > top_pad:
			dragging = true
			drag_offset = Vector2i(event.position)
		elif not event.pressed:
			if dragging and Vector2i(event.position).distance_to(drag_offset) < 6:
				var rel := Vector2(clampf(event.position.x / maxf(vs.x, 1.0), 0.0, 1.0), clampf(event.position.y / maxf(vs.y, 1.0), 0.0, 1.0))
				on_tap.call(rel)
			dragging = false
	elif event is InputEventMouseMotion and dragging:
		DisplayServer.window_set_position(DisplayServer.window_get_position() + Vector2i(event.position) - drag_offset)
