class_name ScreenObserver
extends RefCounted

var timer := 0.0
var last_context := ""
var interval := 30.0
var last_mouse := Vector2.ZERO
var cursor_dist := 0.0
var cursor_vec := Vector2.ZERO
var sample_t := 0.0
var recent_flow: Array[String] = []
var last_active_label := ""
var active_since_sec := 0
var idle_ticks := 0
var _last_alert_ms := 0
var last_error_ctx := ""
var _last_snap := ""
var _last_snap_ms := 0

func _record_flow(base_ctx: String) -> String:
	var m_start := base_ctx.find("Active=")
	var label := ""
	if m_start != -1:
		label = base_ctx.substr(m_start + 7).split("||")[0].split("|")[0].strip_edges().left(40)
	var now_sec := int(Time.get_unix_time_from_system())
	if label != "" and label != last_active_label:
		last_active_label = label
		active_since_sec = now_sec
		var stamp := Time.get_time_string_from_system().left(5)
		recent_flow.append("%s %s" % [stamp, label])
		if recent_flow.size() > 5:
			recent_flow = recent_flow.slice(recent_flow.size() - 5)
	var dur_min := int((now_sec - active_since_sec) / 60) if active_since_sec > 0 else 0
	if recent_flow.is_empty():
		return ""
	return "Flow=%s (fokus %dm)" % [" -> ".join(recent_flow), dur_min]

func track_cursor(delta: float) -> void:
	sample_t += delta
	if sample_t < 0.25:
		return
	sample_t = 0.0
	var cur := Vector2(DisplayServer.mouse_get_position())
	if last_mouse != Vector2.ZERO:
		var d := cur - last_mouse
		var len_d := d.length()
		if len_d > 2.0:
			cursor_dist += len_d
			cursor_vec += d
	last_mouse = cur

func _consume_cursor_summary() -> Dictionary:
	var dist := cursor_dist
	var vec := cursor_vec
	cursor_dist = 0.0
	cursor_vec = Vector2.ZERO

	var scr := Vector2(DisplayServer.screen_get_size(0))
	var cur := Vector2(DisplayServer.mouse_get_position())
	var win_pos := Vector2(DisplayServer.window_get_position())
	var win_sz := Vector2(DisplayServer.window_get_size())

	var zone := "tengah"
	if cur.x >= win_pos.x - 40 and cur.x <= win_pos.x + win_sz.x + 40 and cur.y >= win_pos.y - 40 and cur.y <= win_pos.y + win_sz.y + 40:
		zone = "dekat avatar"
	else:
		var hx := "kiri" if cur.x < scr.x * 0.35 else ("kanan" if cur.x > scr.x * 0.65 else "tengah")
		var vy := "atas" if cur.y < scr.y * 0.35 else ("bawah" if cur.y > scr.y * 0.65 else "tengah")
		zone = hx if hx == vy else "%s-%s" % [hx, vy]

	var dir := "diam"
	if dist > 40.0:
		var dirs := PackedStringArray()
		if vec.x < -60.0:
			dirs.append("kiri")
		elif vec.x > 60.0:
			dirs.append("kanan")
		if vec.y < -60.0:
			dirs.append("atas")
		elif vec.y > 60.0:
			dirs.append("bawah")
		dir = "bolak-balik" if dirs.is_empty() else "ke " + "-".join(dirs)

	var pace := "diam" if dist < 40.0 else ("santai" if dist < 700.0 else "aktif/cepat")
	return {"moved": dist > 80.0, "text": "arah=%s (%s, %dpx) zona=%s" % [dir, pace, int(dist), zone]}

func tick(delta: float, active: bool, on_context: Callable) -> void:
	track_cursor(delta)
	if not active:
		timer = 0.0
		return
	timer += delta
	if timer < interval:
		return
	timer = 0.0
	var cur_info := _consume_cursor_summary()
	var cur_text: String = cur_info["text"]
	var cur_moved: bool = cur_info["moved"]
	WorkerThreadPool.add_task(func():
		var out := []
		if Executor.observe(PackedStringArray(), out) == -1:
			return
		var base_ctx := ("".join(out)).strip_edges()
		if base_ctx != "":
			call_deferred("_finish_tick", base_ctx, cur_text, cur_moved, on_context)
	)

func _finish_tick(base_ctx: String, cur_text: String, cur_moved: bool, on_context: Callable) -> void:
	var typing_active := not base_ctx.contains("Ketikan: tidak mengetik")
	var flow := _record_flow(base_ctx)
	var vibe := ""
	if not cur_moved and not typing_active:
		idle_ticks += 1
		if idle_ticks >= 2:
			vibe = " || Status: user diam/bengong ~%ds" % int(idle_ticks * interval)
	else:
		idle_ticks = 0
	var alert := ""
	var low_ctx := base_ctx.to_lower()
	var now_ms := Time.get_ticks_msec()
	if now_ms - _last_alert_ms > 60000:
		if low_ctx.contains("build failed") or low_ctx.contains("compilation failed") or low_ctx.contains("traceback") or low_ctx.contains("panic:") or low_ctx.contains("fatal error"):
			alert = " || Alert: terdeteksi error/crash di layar, tawarkan bantuan singkat"
			last_error_ctx = base_ctx.left(600)
			_last_alert_ms = now_ms
		elif low_ctx.contains("build succeeded") or low_ctx.contains("build complete"):
			alert = " || Alert: build selesai sukses"
			_last_alert_ms = now_ms
	var full_ctx := "%s || Kursor: %s%s%s%s" % [base_ctx, cur_text, (" || " + flow) if flow != "" else "", vibe, alert]
	if cur_moved or typing_active or base_ctx != last_context or idle_ticks == 3 or alert != "":
		if idle_ticks == 3:
			idle_ticks = 0
		last_context = base_ctx
		on_context.call(full_ctx)

# Fast live context snapshot injected into every user prompt so she's always aware.
func snapshot_async(on_done: Callable) -> void:
	var now_ms := Time.get_ticks_msec()
	if _last_snap != "" and now_ms - _last_snap_ms < 5000:
		on_done.call(_last_snap)
		return
	WorkerThreadPool.add_task(func():
		var out := []
		if Executor.observe(PackedStringArray(["--snapshot"]), out) == -1:
			call_deferred("_finish_snapshot", "", on_done)
			return
		var snap := ("".join(out)).strip_edges()
		call_deferred("_finish_snapshot", snap, on_done)
	)

func _finish_snapshot(snap: String, on_done: Callable) -> void:
	var flow := _record_flow(snap)
	if flow != "":
		snap += " | " + flow
	_last_snap = snap
	_last_snap_ms = Time.get_ticks_msec()
	on_done.call(snap)
