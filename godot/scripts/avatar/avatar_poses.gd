extends RefCounted

# Per-finger curl shapes: [Index, Middle, Ring, Little, Thumb]
const HAND_SHAPES := {
	"relaxed":  [0.32, 0.44, 0.56, 0.68, 0.30],
	"open":     [0.10, 0.14, 0.20, 0.28, 0.16],
	"soft_cup": [0.36, 0.42, 0.48, 0.54, 0.30],
	"fist":     [0.92, 0.95, 0.95, 0.95, 0.72],
	"peace":    [0.08, 0.08, 0.88, 0.92, 0.70],
}

static func apply_pose(action_name: String, t: float, action_t: float, action_dur: float, st: Dictionary) -> void:
	match action_name:
		"idle":
			pass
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
