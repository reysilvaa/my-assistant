extends RefCounted

static func apply(name: String, t: float, action_t: float, action_dur: float, st: Dictionary) -> bool:
	match name:
		"music_sway":
			var sw := sin(t * 2.4)
			var b2 := absf(sin(t * 4.8))
			st["hip_roll"] = sw * 0.065
			st["c_roll"] = sw * 0.055
			st["h_tilt"] = sw * 0.11
			st["h_pitch"] = b2 * 0.05
			st["la"] = [0.85 + sw * 0.20, 0.26, 0.25, 0.72 + b2 * 0.22, -0.05, "open"]
			st["ra"] = [0.85 - sw * 0.20, 0.26, 0.25, 0.72 + b2 * 0.22, -0.05, "open"]
		"dance":
			var b1 := sin(t * 3.2)
			var b2 := sin(t * 6.4)
			var step := maxf(0.0, b2)
			st["hip_roll"] = b1 * 0.11
			st["hip_yaw"] = b1 * 0.14
			st["c_roll"] = -b1 * 0.07
			st["c_pitch"] = 0.04 + absf(b2) * 0.03
			st["h_tilt"] = b1 * 0.16
			st["h_pitch"] = absf(b2) * 0.07 - 0.03
			st["la"] = [0.20 + b1 * 0.48, 0.36, 0.65, 0.85 + b2 * 0.35, -0.10 + b2 * 0.18, "peace"]
			st["ra"] = [0.20 - b1 * 0.48, 0.36, 0.65, 0.85 - b2 * 0.35, -0.10 - b2 * 0.18, "open"]
			st["legs"] = [step * 0.22, (1.0 - step) * 0.22, step * 0.35, (1.0 - step) * 0.35, 0.0, 0.0]
		"jump_cheer":
			var jp := maxf(0.0, sin(t * 7.8))
			st["c_pitch"] = -0.05
			st["h_pitch"] = -0.06
			st["h_tilt"] = sin(t * 3.9) * 0.10
			st["la"] = [-0.45 + jp * 0.15, 0.22, 0.85, 0.45, -0.05, "open"]
			st["ra"] = [-0.45 + jp * 0.15, 0.22, 0.85, 0.45, -0.05, "open"]
			st["legs"] = [jp * 0.24, jp * 0.24, jp * 0.42, jp * 0.42, 0.0, 0.0]
		"touch_glass":
			st["c_pitch"] = 0.09
			st["h_pitch"] = -0.04
			st["h_tilt"] = sin(t * 1.6) * 0.12
			st["la"] = [0.45, 0.92, 0.40, 0.42, -0.25, "open"]
			st["ra"] = [0.45, 0.92, 0.40, 0.42, -0.25, "open"]
		"knock_glass":
			var kn := sin(t * 14.0) * 0.22
			var sfx_stage: int = st["sfx_stage"]
			if sfx_stage == 0 and action_t >= 0.22:
				st["sfx_stage"] = 1; st["sfx"] = "knock"
			elif sfx_stage == 1 and action_t >= 0.67:
				st["sfx_stage"] = 2; st["sfx"] = "knock"
			elif sfx_stage == 2 and action_t >= 1.12:
				st["sfx_stage"] = 3; st["sfx"] = "knock"
			st["c_pitch"] = 0.08
			st["h_pitch"] = -0.04
			st["h_tilt"] = 0.10
			st["la"] = [1.08, 0.14, 0.08, 0.36, 0.04, "relaxed"]
			st["ra"] = [0.42, 0.95 + kn, 0.55, 0.75 - kn * 1.4, 0.10, "fist"]
		"clap_summon":
			var p := clampf(action_t / maxf(action_dur, 0.01), 0.0, 1.0)
			var sfx_stage: int = st["sfx_stage"]
			if sfx_stage == 0 and p >= 0.27:
				st["sfx_stage"] = 1; st["sfx"] = "clap"
			elif sfx_stage == 1 and p >= 0.56:
				st["sfx_stage"] = 2; st["sfx"] = "clap"
			var c1 := sin(clampf((p - 0.14) / 0.28, 0.0, 1.0) * PI)
			var c2 := sin(clampf((p - 0.43) / 0.28, 0.0, 1.0) * PI)
			var clap := pow(maxf(c1, c2), 0.75)
			var reveal := smoothstep(0.72, 0.92, p)
			st["hip_roll"] = (c1 - c2) * 0.035
			st["c_pitch"] = 0.04 * clap - 0.04 * reveal
			st["h_pitch"] = 0.04 * clap - 0.05 * reveal
			st["h_tilt"] = (c1 - c2) * 0.07 + reveal * 0.10
			if p < 0.72:
				var arm_down := lerpf(0.96, 1.00, clap)
				var arm_fwd := lerpf(0.72, 1.16, clap)
				var arm_elb := lerpf(0.92, 1.62, clap)
				var arm_wr := lerpf(0.05, -0.18, clap)
				st["la"] = [arm_down, arm_fwd, -0.06, arm_elb, arm_wr, "open"]
				st["ra"] = [arm_down, arm_fwd, -0.06, arm_elb, arm_wr, "open"]
			else:
				var arm_down := lerpf(0.96, 0.50, reveal)
				var arm_fwd := lerpf(0.72, 0.22, reveal)
				var arm_tw := lerpf(-0.06, 0.72, reveal)
				var arm_elb := lerpf(0.92, 0.52, reveal)
				st["la"] = [arm_down, arm_fwd, arm_tw, arm_elb, -0.08, "open"]
				st["ra"] = [arm_down, arm_fwd, arm_tw, arm_elb, -0.08, "open"]
		"walk_side":
			var w := sin(t * 8.5)
			st["hip_roll"] = w * 0.05
			st["c_pitch"] = 0.03
			st["h_tilt"] = w * 0.04
			st["la"] = [1.08, w * 0.32, 0.08, 0.35 + maxf(0.0, w) * 0.25, 0.04, "relaxed"]
			st["ra"] = [1.08, -w * 0.32, 0.08, 0.35 + maxf(0.0, -w) * 0.25, 0.04, "relaxed"]
			st["legs"] = [w * 0.30, -w * 0.30, maxf(0.0, w) * 0.45, maxf(0.0, -w) * 0.45, 0.0, 0.0]
		_:
			return false
	return true
