extends RefCounted

static func apply(kv: Dictionary, tt: float, amp: float, ramp: float, st: Dictionary) -> void:
	var k := amp * ramp
	match str(kv.get("head", "")):
		"tilt_l": st["h_tilt"] = -0.15 * k
		"tilt_r": st["h_tilt"] = 0.15 * k
		"up": st["h_pitch"] = -0.14 * k
		"down": st["h_pitch"] = 0.18 * k
		"left": st["h_yaw_off"] = -0.24 * k
		"right": st["h_yaw_off"] = 0.24 * k
		"away": st["h_yaw_off"] = -0.22 * k; st["h_tilt"] = -0.08 * k
		"curious": st["h_tilt"] = 0.20 * k; st["h_pitch"] = -0.04 * k; st["c_pitch"] += 0.05 * k
		"shy": st["h_pitch"] = 0.14 * k; st["h_tilt"] = -0.12 * k; st["h_yaw_off"] = 0.14 * k
		"proud": st["h_pitch"] = -0.10 * k; st["h_tilt"] = 0.08 * k
		"nod": st["h_pitch"] = sin(tt * 3.8) * 0.09 * k
		"shake": st["h_yaw_off"] = sin(tt * 4.5) * 0.18 * k
		"laugh": st["h_pitch"] = -0.08 * k + sin(tt * 9.5) * 0.05 * k; st["h_tilt"] = sin(tt * 3.2) * 0.08 * k
		"droop":
			var ph := fmod(tt * 0.45, 1.0)
			var dr := smoothstep(0.0, 0.78, ph) * (1.0 - smoothstep(0.82, 0.95, ph))
			st["h_pitch"] = (0.28 * dr - (0.06 if ph > 0.82 else 0.0)) * k
			st["h_tilt"] = 0.10 * dr * k
	if kv.has("h_tilt"): st["h_tilt"] = clampf(float(kv["h_tilt"]), -0.35, 0.35)
	if kv.has("h_pitch"): st["h_pitch"] = clampf(float(kv["h_pitch"]), -0.30, 0.35)
	if kv.has("h_yaw"): st["h_yaw_off"] = clampf(float(kv["h_yaw"]), -0.45, 0.45)
