extends RefCounted

const SH_MAP := {"drop": -0.10, "relaxed": 0.0, "up": 0.22, "shrug": 0.30}

static func apply(kv: Dictionary, tt: float, amp: float, ramp: float, st: Dictionary) -> void:
	var k := amp * ramp
	st["hip_pitch"] = 0.0; st["sh_l"] = 0.0; st["sh_r"] = 0.0
	match str(kv.get("body", "")):
		"lean_fwd": st["c_pitch"] = 0.08 * k
		"lean_back": st["c_pitch"] = -0.08 * k
		"weight_l": st["hip_roll"] = 0.07 * k; st["c_roll"] = -0.05 * k; st["h_tilt"] = 0.06 * k
		"weight_r": st["hip_roll"] = -0.07 * k; st["c_roll"] = 0.05 * k; st["h_tilt"] = -0.06 * k
		"bow": st["c_pitch"] = 0.34 * k; st["h_pitch"] = 0.24 * k; st["rz"] = 0.05 * k
		"sigh":
			var s := sin(tt * 1.4)
			st["c_pitch"] = (0.06 - s * 0.05) * k; st["h_pitch"] = (0.08 - s * 0.04) * k
		"shy_sway":
			var sw := sin(tt * 1.8) * k
			st["hip_roll"] = sw * 0.06; st["hip_yaw"] = sw * 0.10; st["c_pitch"] = 0.05 * k
		"sway":
			var sw := sin(tt * 2.4) * k
			st["hip_roll"] = sw * 0.065; st["c_roll"] = sw * 0.055; st["h_tilt"] = sw * 0.11
			st["ry"] = -absf(sin(tt * 2.4)) * 0.008 * k; st["ryaw"] = sin(tt * 1.7) * 0.055 * k
		"bounce", "excited":
			var b := absf(sin(tt * 6.4)) * k
			st["c_pitch"] = -0.04 + b * 0.07; st["ry"] = -b * 0.036; st["h_tilt"] = sin(tt * 3.2) * 0.14 * k; st["hip_roll"] = sin(tt * 3.2) * 0.14 * k
		"dance":
			var b1 := sin(tt * 4.4) * k; var b2 := sin(tt * 8.8) * k
			st["hip_roll"] = b1 * 0.25; st["hip_yaw"] = b1 * 0.30; st["hip_pitch"] = b2 * 0.20
			st["c_roll"] = -b1 * 0.16; st["c_pitch"] = -b2 * 0.13
			st["h_tilt"] = b1 * 0.28; st["ry"] = -absf(b2) * 0.04; st["ryaw"] = b1 * 0.22
		"jump":
			var jp := maxf(0.0, sin(tt * 7.8)) * k
			st["c_pitch"] = -0.05 * k; st["ry"] = jp * 0.055; st["ryaw"] = sin(tt * 3.9) * 0.08 * k
		"float":
			var bob := sin(tt * 2.1) * k
			st["hip_roll"] = sin(tt * 1.1) * 0.05 * k; st["c_pitch"] = 0.06 + bob * 0.03
			st["ry"] = 0.07 + bob * 0.025
		"sit":
			st["c_pitch"] = 0.05 * k; st["ry"] = -0.08 * ramp
		"peek":
			st["hip_roll"] = -0.14 * k; st["c_roll"] = -0.16 * k; st["h_tilt"] = -0.22 * k
			st["rx"] = 0.24 * ramp; st["rz"] = 0.22 * ramp
		"close":
			st["c_pitch"] = 0.09 * k; st["rz"] = 0.38 * ramp
		"selfie":
			st["c_pitch"] = 0.05; st["h_pitch"] = -0.05; st["rz"] = 0.72; st["ry"] = -0.15; st["ryaw"] = 0.06
		"walk":
			var w := sin(tt * 8.5) * k
			st["hip_roll"] = w * 0.05; st["c_pitch"] = 0.03; st["ry"] = -absf(w) * 0.012
		"sleepy":
			var nod := pow(maxf(0.0, sin(tt * 0.55)), 4.0)
			st["c_pitch"] = (0.10 + nod * 0.08) * k; st["h_pitch"] = (0.14 + nod * 0.30) * k
			st["h_tilt"] = sin(tt * 0.5) * 0.08 * k; st["hip_roll"] = sin(tt * 0.7) * 0.03 * k
		"tickle":
			var sq := sin(tt * 11.0) * k
			st["hip_roll"] = sq * 0.09; st["c_roll"] = -sq * 0.08; st["h_tilt"] = sq * 0.14

	# Independent hips controls
	match str(kv.get("hips", "")):
		"left": st["hip_roll"] = 0.12 * k
		"right": st["hip_roll"] = -0.12 * k
		"twist_l": st["hip_yaw"] = 0.22 * k
		"twist_r": st["hip_yaw"] = -0.22 * k
		"fwd": st["hip_pitch"] = 0.14 * k
		"back": st["hip_pitch"] = -0.14 * k
		"sway": st["hip_roll"] = sin(tt * 2.6) * 0.11 * k
		"wiggle":
			var wg := sin(tt * 5.8) * k; var wg2 := cos(tt * 5.8) * k
			st["hip_roll"] = wg * 0.19; st["hip_yaw"] = wg2 * 0.24; st["hip_pitch"] = absf(wg) * 0.13
			st["c_roll"] = -wg * 0.11; st["c_pitch"] = -absf(wg) * 0.08
		"pop":
			var pp := sin(tt * 6.4) * k
			st["hip_pitch"] = pp * 0.20; st["c_pitch"] = -pp * 0.13
			st["hip_roll"] = sin(tt * 3.2) * 0.15 * k; st["hip_yaw"] = cos(tt * 3.2) * 0.18 * k
			st["rz"] = maxf(0.0, pp) * 0.045
	if kv.has("hip_roll"): st["hip_roll"] = clampf(float(kv["hip_roll"]), -0.25, 0.25)
	if kv.has("hip_yaw"): st["hip_yaw"] = clampf(float(kv["hip_yaw"]), -0.35, 0.35)
	if kv.has("hip_pitch"): st["hip_pitch"] = clampf(float(kv["hip_pitch"]), -0.25, 0.25)
	if kv.has("c_pitch"): st["c_pitch"] = clampf(float(kv["c_pitch"]), -0.25, 0.55)
	if kv.has("c_roll"): st["c_roll"] = clampf(float(kv["c_roll"]), -0.25, 0.25)

	# Independent shoulder shrug/drop
	var sh_both: String = str(kv.get("shoulders", ""))
	if sh_both != "":
		var sv := _sh(sh_both)
		st["sh_l"] = sv; st["sh_r"] = sv
	if kv.has("sh_l"): st["sh_l"] = _sh(kv["sh_l"])
	if kv.has("sh_r"): st["sh_r"] = _sh(kv["sh_r"])

	if kv.has("x"): st["rx"] = clampf(float(kv["x"]), -0.30, 0.30)
	if kv.has("y"): st["ry"] = clampf(float(kv["y"]), -0.18, 0.15)
	if kv.has("z"): st["rz"] = clampf(float(kv["z"]), 0.0, 0.75)
	if kv.has("yaw"):
		var yv: String = str(kv["yaw"])
		match yv:
			"left", "side_l": st["ryaw"] = 1.57
			"right", "side_r": st["ryaw"] = -1.57
			"back": st["ryaw"] = 3.14
			"spin":
				if float(st.get("stage_dur", 0.0)) >= 1.2:
					var sp: float = float(st.get("stage_p", 0.0))
					var s4 := sp * 4.0
					var si := floorf(s4)
					var sf := smoothstep(0.15, 0.85, s4 - si)
					st["spin_active"] = true; st["spin_p"] = sp
					st["ryaw"] = TAU * (si + sf) * 0.25
			_: st["ryaw"] = clampf(float(yv), -PI, PI)

static func _sh(raw: String) -> float:
	return float(SH_MAP[raw]) if SH_MAP.has(raw) else clampf(float(raw), -0.15, 0.35)
