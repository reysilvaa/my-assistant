extends RefCounted

static func apply(name: String, t: float, st: Dictionary) -> bool:
	match name:
		"headpat":
			st["c_pitch"] = 0.04
			st["h_pitch"] = -0.08 + sin(t * 4.0) * 0.03
			st["h_tilt"] = 0.14 + sin(t * 2.5) * 0.05
			st["la"] = [1.02, 0.24, 0.18, 0.75, 0.08, "soft_cup"]
			st["ra"] = [1.02, 0.24, 0.18, 0.75, 0.08, "soft_cup"]
		"cheek_poke":
			st["c_pitch"] = 0.04
			st["h_tilt"] = -0.16
			st["h_yaw_off"] = 0.10
			st["la"] = [0.68, 0.42, 0.55, 1.32, 0.10, "open"]
			st["ra"] = [1.10, 0.16, 0.10, 0.40, 0.05, "relaxed"]
		"tickle":
			var sq := sin(t * 11.0)
			st["hip_roll"] = sq * 0.09
			st["c_roll"] = -sq * 0.08
			st["h_tilt"] = sq * 0.14
			st["la"] = [0.75, 0.45, 0.35, 1.15 + sq * 0.20, 0.08, "open"]
			st["ra"] = [0.75, 0.45, 0.35, 1.15 - sq * 0.20, 0.08, "open"]
		"shy_cover":
			st["c_pitch"] = 0.08
			st["h_pitch"] = 0.10
			st["h_tilt"] = -0.10
			st["h_yaw_off"] = 0.10
			st["la"] = [0.75, 0.70, 0.20, 1.55, 0.25, "open"]
			st["ra"] = [1.25, 0.45, -0.15, 0.95, 0.10, "open"]
		"selfie_peace":
			st["c_pitch"] = 0.05
			st["h_pitch"] = -0.05
			st["h_tilt"] = 0.15
			st["la"] = [1.08, 0.18, 0.10, 0.45, 0.04, "relaxed"]
			st["ra"] = [0.48, 0.52, 0.72, 1.48, -0.10, "peace"]
		"selfie_double_peace":
			st["c_pitch"] = 0.04
			st["h_pitch"] = -0.06
			st["h_tilt"] = -0.12
			st["la"] = [0.46, 0.50, 0.70, 1.46, -0.10, "peace"]
			st["ra"] = [0.46, 0.50, 0.70, 1.46, -0.10, "peace"]
		"selfie_cheek":
			st["c_pitch"] = 0.06
			st["h_pitch"] = -0.04
			st["h_tilt"] = 0.14
			st["la"] = [0.64, 0.48, 0.55, 1.42, 0.08, "soft_cup"]
			st["ra"] = [0.64, 0.48, 0.55, 1.42, 0.08, "soft_cup"]
		"selfie_wink_wave":
			st["c_pitch"] = 0.04
			st["h_pitch"] = -0.05
			st["h_tilt"] = -0.14
			st["la"] = [0.95, 0.25, 0.20, 0.65, 0.04, "soft_cup"]
			st["ra"] = [0.32, 0.38, 0.92, 1.15 + sin(t * 4.0) * 0.08, -0.08, "open"]
		_:
			return false
	return true
