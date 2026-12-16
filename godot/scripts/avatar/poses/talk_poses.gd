extends RefCounted

static func apply(name: String, t: float, st: Dictionary) -> bool:
	match name:
		"talk_nod":
			st["h_pitch"] = sin(t * 3.0) * 0.035
			st["la"] = [1.14, 0.12, 0.08, 0.34, 0.05, "relaxed"]
			st["ra"] = [1.14, 0.12, 0.08, 0.34, 0.05, "relaxed"]
		"talk_gentle":
			var g1 := sin(t * 2.2) * 0.05
			st["h_tilt"] = g1
			st["la"] = [1.10, 0.16, 0.10, 0.38, 0.05, "relaxed"]
			st["ra"] = [0.96 + g1, 0.30, 0.35, 0.72 + g1 * 1.5, -0.06, "open"]
		"wave_greet":
			var wav := sin(t * 4.5) * 0.14
			st["h_tilt"] = 0.08
			st["la"] = [1.14, 0.08, 0.05, 0.26, 0.04, "relaxed"]
			st["ra"] = [0.35, 0.32, 0.95, 1.10 + wav * 0.4, -0.08 + wav * 0.6, "open"]
		"think":
			st["c_pitch"] = 0.03
			st["h_pitch"] = -0.07
			st["h_tilt"] = 0.14 + sin(t * 1.1) * 0.03
			st["la"] = [1.08, 0.26, 0.14, 0.82, 0.06, "relaxed"]
			st["ra"] = [0.70, 0.56, 0.42, 1.58, 0.12, "soft_cup"]
		"salute":
			st["c_pitch"] = -0.03
			st["h_pitch"] = -0.03
			st["h_tilt"] = -0.05
			st["la"] = [1.20, 0.06, 0.04, 0.22, 0.04, "relaxed"]
			st["ra"] = [0.30, 0.46, 0.68, 1.62, -0.12, "open"]
		"point_up":
			st["c_pitch"] = -0.03
			st["h_pitch"] = -0.06
			st["h_tilt"] = 0.10
			st["la"] = [1.08, 0.18, 0.10, 0.48, 0.05, "relaxed"]
			st["ra"] = [0.10, 0.32, 0.88, 0.52 + sin(t * 3.5) * 0.06, -0.08, "point"]
		"arms_cross":
			st["c_pitch"] = 0.02
			st["h_yaw_off"] = -0.22
			st["h_tilt"] = -0.08
			st["la"] = [0.98, 0.72, -0.22, 1.48, 0.10, "fist"]
			st["ra"] = [0.92, 0.76, -0.22, 1.52, 0.10, "fist"]
		"bow_sorry":
			st["c_pitch"] = 0.34
			st["h_pitch"] = 0.24
			st["la"] = [1.14, 0.22, 0.10, 0.36, 0.04, "open"]
			st["ra"] = [1.14, 0.22, 0.10, 0.36, 0.04, "open"]
		_:
			return false
	return true
