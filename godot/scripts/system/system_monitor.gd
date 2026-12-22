extends RefCounted

const AppLogger := preload("res://scripts/core/logger.gd")

signal timer_done(label: String)
signal music_state_changed(playing: bool, vibe: String)
signal low_battery(cap: int)
signal charging_started()

var active_timers: Array[Dictionary] = []
var music_poll_t := 0.0
var music_polling := false
var bat_poll_t := 0.0
var last_bat_status := ""
var last_bat_cap := 100
var low_bat_warned := false
var _rx_timer: RegEx
var perf_poll_t := 0.0
var base_tier := 1  # 0=low, 1=mid, 2=high
var cur_tier := -1
var active_fps := 24
var idle_fps := 10
var _vp: Viewport

func init_perf(vp: Viewport) -> void:
	_vp = vp
	var cores := maxi(1, OS.get_processor_count())
	var gpu := RenderingServer.get_video_adapter_name().to_lower()
	var is_sw := gpu.contains("llvmpipe") or gpu.contains("swiftshader") or gpu.contains("software")
	var is_dgpu := gpu.contains("nvidia") or gpu.contains("geforce") or gpu.contains("rtx") or gpu.contains("gtx") or gpu.contains("radeon rx")
	if is_sw or cores <= 4:
		base_tier = 0
	elif is_dgpu and cores >= 8:
		base_tier = 2
	elif cores >= 12:
		base_tier = 2
	else:
		base_tier = 1
	_apply_tier(base_tier, "init(cores=%d,gpu=%s)" % [cores, gpu.left(28)])

func _apply_tier(tier: int, reason: String) -> void:
	tier = clampi(tier, 0, 2)
	if tier == cur_tier:
		return
	cur_tier = tier
	match tier:
		0:
			active_fps = 18
			idle_fps = 8
			if _vp:
				_vp.scaling_3d_scale = 0.72
				_vp.msaa_3d = Viewport.MSAA_DISABLED
		1:
			active_fps = 24
			idle_fps = 10
			if _vp:
				_vp.scaling_3d_scale = 0.85
				_vp.msaa_3d = Viewport.MSAA_DISABLED
		2:
			active_fps = 30
			idle_fps = 15
			if _vp:
				_vp.scaling_3d_scale = 1.0
				_vp.msaa_3d = Viewport.MSAA_2X
	AppLogger.write("PERF", "tier=%d fps=%d/%d reason=%s" % [cur_tier, active_fps, idle_fps, reason])

func _check_perf() -> void:
	var line := _read_sysfs_line("/proc/loadavg")
	var load1 := float(line.split(" ")[0]) if line != "" else 0.0
	var ratio := load1 / float(maxi(1, OS.get_processor_count()))
	var on_low_bat := last_bat_status == "Discharging" and last_bat_cap <= 25
	var target := base_tier
	if on_low_bat or ratio >= 0.85:
		target = maxi(0, base_tier - 1)
	elif ratio < 0.50:
		target = base_tier
	else:
		return
	_apply_tier(target, "load=%.2f bat=%d%%" % [ratio, last_bat_cap])

func tick(delta: float, can_poll_music: bool) -> void:
	for i in range(active_timers.size() - 1, -1, -1):
		active_timers[i]["left"] -= delta
		if active_timers[i]["left"] <= 0.0:
			var label: String = active_timers[i]["label"]
			active_timers.remove_at(i)
			timer_done.emit(label)

	music_poll_t += delta
	if music_poll_t >= 8.0 and not music_polling and can_poll_music:
		music_poll_t = 0.0
		music_polling = true
		WorkerThreadPool.add_task(func():
			var out := []
			var is_win := OS.get_name() == "Windows"
			var bin := ProjectSettings.globalize_path("res://scripts/system/sysd.exe" if is_win else "res://scripts/system/observe.sh")
			if not FileAccess.file_exists(bin):
				call_deferred("_emit_music_state", false, "upbeat")
				return
			var args := PackedStringArray(["observe", "--music"]) if is_win else PackedStringArray(["--music"])
			OS.execute(bin, args, out)
			var raw := ("".join(out)).strip_edges()
			var playing := raw.begins_with("1")
			var vibe := raw.substr(2) if raw.begins_with("1|") and raw.length() > 2 else "upbeat"
			call_deferred("_emit_music_state", playing, vibe)
		)

	bat_poll_t += delta
	if bat_poll_t >= 30.0:
		bat_poll_t = 0.0
		_check_battery()

	perf_poll_t += delta
	if perf_poll_t >= 6.0:
		perf_poll_t = 0.0
		_check_perf()

func _emit_music_state(playing: bool, vibe: String) -> void:
	music_polling = false
	music_state_changed.emit(playing, vibe)

func try_parse_timer(text: String) -> String:
	var low := text.to_lower()
	if low.contains("pomodoro"):
		active_timers.append({"left": 1500.0, "label": "Pomodoro 25 menit selesai, waktunya istirahat!"})
		AppLogger.write("TIMER", "set label=Pomodoro secs=1500")
		return " | Event=user baru set timer Pomodoro 25 menit, konfirmasi singkat dengan ceria"
	if _rx_timer == null:
		_rx_timer = RegEx.new()
		_rx_timer.compile("(?i)(?:inget(?:in|kan)|timer|alarm|countdown|bangunin).*?(\\d+)\\s*(detik|dtk|sec|menit|mnt|min|jam|hour)")
	var m := _rx_timer.search(text)
	if m == null:
		return ""
	var n := int(m.get_string(1))
	if n <= 0 or n > 720:
		return ""
	var unit := m.get_string(2).to_lower()
	var mult := 1.0
	if unit.begins_with("j") or unit.begins_with("h"):
		mult = 3600.0
	elif unit.begins_with("m"):
		mult = 60.0
	var secs := float(n) * mult
	var after := text.substr(m.get_end()).strip_edges().trim_prefix("lagi").strip_edges()
	var label := after if after != "" else "Timer %d %s selesai" % [n, unit]
	active_timers.append({"left": secs, "label": label})
	AppLogger.write("TIMER", "set label=%s secs=%.0f" % [label, secs])
	return " | Event=timer diset untuk %d %s (%s), konfirmasi singkat" % [n, unit, label]

func _read_sysfs_line(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var line := f.get_line().strip_edges()
	f.close()
	return line

func _check_battery() -> void:
	var cap := -1
	var st := ""
	for b in ["BAT0", "BAT1"]:
		var cp := "/sys/class/power_supply/%s/capacity" % b
		var sp := "/sys/class/power_supply/%s/status" % b
		if FileAccess.file_exists(cp):
			var cap_s := _read_sysfs_line(cp)
			if cap_s.is_valid_int():
				cap = int(cap_s)
			st = _read_sysfs_line(sp)
			break
	if cap < 0 or st == "":
		return
	last_bat_cap = cap
	if st != last_bat_status:
		AppLogger.write("BATTERY", "status=%s cap=%d%%" % [st, cap])
	if st == "Discharging" and cap <= 20 and not low_bat_warned:
		low_bat_warned = true
		low_battery.emit(cap)
	elif st == "Charging":
		low_bat_warned = false
		if last_bat_status == "Discharging":
			charging_started.emit()
	last_bat_status = st
