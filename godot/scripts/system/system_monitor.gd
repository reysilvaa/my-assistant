extends RefCounted

const AppLogger := preload("res://scripts/core/logger.gd")

var active_timers: Array[Dictionary] = []
var music_poll_t := 0.0
var music_polling := false
var bat_poll_t := 0.0
var last_bat_status := ""
var low_bat_warned := false
var _rx_timer: RegEx

func tick(delta: float, can_poll_music: bool, on_timer_done: Callable, on_music: Callable, on_low_bat: Callable, on_charging: Callable) -> void:
	for i in range(active_timers.size() - 1, -1, -1):
		active_timers[i]["left"] -= delta
		if active_timers[i]["left"] <= 0.0:
			var label: String = active_timers[i]["label"]
			active_timers.remove_at(i)
			on_timer_done.call(label)

	music_poll_t += delta
	if music_poll_t >= 8.0 and not music_polling and can_poll_music:
		music_poll_t = 0.0
		music_polling = true
		WorkerThreadPool.add_task(func():
			var out := []
			OS.execute(ProjectSettings.globalize_path("res://scripts/system/observe.sh"), PackedStringArray(["--music"]), out)
			var playing := ("".join(out)).strip_edges() == "1"
			on_music.call_deferred(playing)
		)

	bat_poll_t += delta
	if bat_poll_t >= 30.0:
		bat_poll_t = 0.0
		_check_battery(on_low_bat, on_charging)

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

func _check_battery(on_low_bat: Callable, on_charging: Callable) -> void:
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
	if st != last_bat_status:
		AppLogger.write("BATTERY", "status=%s cap=%d%%" % [st, cap])
	if st == "Discharging" and cap <= 20 and not low_bat_warned:
		low_bat_warned = true
		on_low_bat.call(cap)
	elif st == "Charging":
		low_bat_warned = false
		if last_bat_status == "Discharging":
			on_charging.call()
	last_bat_status = st
