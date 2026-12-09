class_name WindowController
extends RefCounted

var dragging := false
var drag_offset := Vector2i.ZERO

func position_bottom_right() -> void:
	var scr := DisplayServer.screen_get_size(0)
	var win := DisplayServer.window_get_size()
	DisplayServer.window_set_position(Vector2i(scr.x - win.x - 24, scr.y - win.y - 48))

# Keep bubble & outer margins 100% click-through; only top-right buttons, slim torso, and bottom bar catch clicks.
func update_passthrough(win_size: Vector2) -> void:
	var w := win_size.x
	var h := win_size.y
	var poly := PackedVector2Array([
		Vector2(w - 40, 6), Vector2(w - 6, 6),
		Vector2(w - 6, 70), Vector2(w * 0.72, 95),
		Vector2(w * 0.72, h - 56), Vector2(w - 8, h - 56),
		Vector2(w - 8, h - 6), Vector2(8, h - 6),
		Vector2(8, h - 56), Vector2(w * 0.28, h - 56),
		Vector2(w * 0.28, 95), Vector2(w * 0.70, 95),
		Vector2(w - 40, 70)
	])
	DisplayServer.window_set_mouse_passthrough(poly)

func apply_wm_hints() -> void:
	WorkerThreadPool.add_task(func():
		OS.execute("bash", PackedStringArray(["-c", "sleep 0.4; wmctrl -r 'Desktop Waifu' -b add,skip_taskbar,skip_pager 2>/dev/null || true"]))
	)

func handle_input(event: InputEvent, viewport: Viewport, on_tap: Callable) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var vs := viewport.get_visible_rect().size
		if event.pressed and event.position.y < vs.y - 60 and event.position.y > 40:
			dragging = true
			drag_offset = Vector2i(event.position)
		elif not event.pressed:
			if dragging and Vector2i(event.position).distance_to(drag_offset) < 6:
				on_tap.call()
			dragging = false
	elif event is InputEventMouseMotion and dragging:
		DisplayServer.window_set_position(DisplayServer.window_get_position() + Vector2i(event.position) - drag_offset)
