extends RefCounted

static func apply(name: String, t: float, st: Dictionary) -> bool:
	match name:
		"idle":
			return true
		"idle_sway":
			st["hip_roll"] = sin(t * 0.85) * 0.022
			st["c_roll"] = -st["hip_roll"] * 0.6
		"head_tilt":
			st["h_tilt"] = 0.11
			st["c_pitch"] = 0.02
		"hands_front":
			st["c_pitch"] = 0.02
			st["la"] = [1.08, 0.28, 0.16, 0.62, 0.08, "relaxed"]
			st["ra"] = [1.08, 0.28, 0.16, 0.62, 0.08, "relaxed"]
		"idle_pout":
			st["h_yaw_off"] = -0.14
			st["h_tilt"] = -0.06
			st["c_pitch"] = 0.03
		"idle_shy":
			st["c_pitch"] = 0.04
			st["h_pitch"] = 0.05
			st["h_tilt"] = -0.07
			st["la"] = [1.10, 0.24, 0.14, 0.54, 0.08, "relaxed"]
			st["ra"] = [1.10, 0.24, 0.14, 0.54, 0.08, "relaxed"]
		"stretch":
			var s := 0.5 + 0.5 * sin(t * 1.4 - 1.57)
			st["c_pitch"] = -0.10 * s
			st["h_pitch"] = -0.12 * s
			st["la"] = [lerpf(0.95, -0.58, s), 0.18, 0.85 * s, lerpf(0.45, 0.20, s), -0.10, "open"]
			st["ra"] = [lerpf(0.95, -0.58, s), 0.18, 0.85 * s, lerpf(0.45, 0.20, s), -0.10, "open"]
		"sleepy_nod":
			var ph := fmod(t * 0.45, 1.0)
			var droop := smoothstep(0.0, 0.78, ph) * (1.0 - smoothstep(0.82, 0.95, ph))
			st["c_pitch"] = 0.06 * droop
			st["h_pitch"] = 0.28 * droop - (0.06 if ph > 0.82 else 0.0)
			st["h_tilt"] = 0.10 * droop
			st["la"] = [1.20, 0.08, 0.04, 0.25, 0.04, "relaxed"]
			st["ra"] = [1.20, 0.08, 0.04, 0.25, 0.04, "relaxed"]
		"sit_swing":
			var sw := sin(t * 3.0)
			st["hip_roll"] = sw * 0.03
			st["c_pitch"] = 0.05
			st["h_tilt"] = sw * 0.07
			st["la"] = [1.05, 0.20, 0.12, 0.55, 0.06, "soft_cup"]
			st["ra"] = [1.05, 0.20, 0.12, 0.55, 0.06, "soft_cup"]
			st["legs"] = [-0.85, -0.85, 0.95 + sw * 0.35, 0.95 - sw * 0.35, 0.15, 0.15]
		_:
			return false
	return true
