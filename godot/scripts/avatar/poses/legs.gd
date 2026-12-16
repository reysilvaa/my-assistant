extends RefCounted

const KNEE_MAP  := {"straight": 0.04, "soft": 0.25, "bend": 0.95, "deep": 1.65}
const LEG_MAP   := {"back": 0.35, "straight": 0.0, "fwd": -0.55, "high": -1.15}
const FOOT_MAP  := {"flat": 0.0, "tiptoe": 0.38, "flex": -0.30, "point": 0.42, "relax": 0.12}
const ANKLE_MAP := {"flat": 0.0, "in": -0.22, "out": 0.22}
const TOE_MAP   := {"straight": 0.0, "in": -0.22, "out": 0.22}

# 14 floats: [l_pitch, r_pitch, l_knee, r_knee, l_foot, r_foot, l_roll, r_roll, l_yaw, r_yaw, lf_roll, rf_roll, lf_yaw, rf_yaw]
static func apply(kv: Dictionary, tt: float, amp: float, ramp: float, st: Dictionary) -> void:
	var k := amp * ramp
	var hr: float = float(st["hip_roll"])
	var hy: float = float(st["hip_yaw"])
	var hp: float = float(st["hip_pitch"])
	var wl := maxf(0.0, -hr * 2.2)
	var wr := maxf(0.0, hr * 2.2)
	var lg: Array = [
		-0.02 - wl * 0.08, -0.02 - wr * 0.08,
		0.04 + wl * 0.20, 0.04 + wr * 0.20,
		0.0, 0.0,
		0.03, -0.03,
		0.05, -0.05,
	]
	var airborne := false
	var l_lifted := false
	var r_lifted := false
	var leg_mode: String = str(kv.get("legs", ""))
	match leg_mode:
		"sit":
			airborne = true
			lg = [-0.88 * ramp, -0.88 * ramp, 0.98 * ramp, 0.98 * ramp, 0.22, 0.22, 0.09, -0.09, 0.08, -0.08]
		"squat":
			lg = [-0.96 * ramp, -0.96 * ramp, 1.58 * ramp, 1.58 * ramp, 0.0, 0.0, 0.18 * ramp, -0.18 * ramp, 0.16 * ramp, -0.16 * ramp]
		"kneel":
			airborne = true
			lg = [-0.22 * ramp, -0.22 * ramp, 1.88 * ramp, 1.88 * ramp, 0.38 * ramp, 0.38 * ramp, 0.10 * ramp, -0.10 * ramp, 0.06, -0.06]
			st["ry"] -= 0.16 * ramp
		"curtsy":
			lg = [-0.36 * k, 0.24 * k, 0.56 * k, 0.68 * k, 0.0, 0.0, -0.06 * k, 0.12 * k, 0.14 * k, -0.16 * k]
		"lunge":
			lg = [-0.72 * k, 0.40 * k, 0.86 * k, 0.46 * k, 0.0, 0.0, 0.08 * k, -0.08 * k, 0.10 * k, -0.08 * k]
		"one_leg":
			r_lifted = true
			var sw := sin(tt * 2.4 - 0.6) * 0.10 * k
			lg = [-0.03, -0.82 * k, 0.08, 1.32 * k, 0.0, 0.34 * k + sw, 0.04, -0.10 * k, 0.05, -0.12 * k]
		"swing":
			airborne = true
			var sw := sin(tt * 3.0) * k
			var lag := sin(tt * 3.0 - 0.65) * k
			lg = [-0.88, -0.88, 0.96 + sw * 0.36, 0.96 - sw * 0.36, 0.26 + lag * 0.18, 0.26 - lag * 0.18, 0.09, -0.09, 0.07, -0.07]
		"hover":
			airborne = true
			var b := sin(tt * 2.1) * k
			var lag := sin(tt * 2.1 - 0.65) * k
			lg = [-0.26 + b * 0.09, -0.48 - b * 0.09, 0.68 + lag * 0.08, 0.94 - lag * 0.08, 0.34 + lag * 0.12, 0.38 - lag * 0.12, 0.08, -0.10, 0.09, -0.11]
		"cross":
			lg = [-0.16 * k, 0.06 * k, 0.28 * k, 0.08 * k, 0.0, 0.0, -0.16 * k, 0.07 * k, -0.14 * k, -0.06 * k]
		"tiptoe":
			airborne = true
			lg = [-0.08 * k, -0.08 * k, 0.16 * k, 0.16 * k, 0.38 * k, 0.38 * k, 0.05, -0.05, 0.06, -0.06]
			st["ry"] += 0.025 * k
		"kick":
			r_lifted = true
			var kc := maxf(0.0, sin(tt * 4.2)) * k
			var lag := maxf(0.0, sin(tt * 4.2 - 0.55)) * k
			lg = [-0.04, -0.44 * kc, 0.10, 0.62 * (1.0 - kc), 0.0, 0.28 * lag, 0.05, -0.08 * kc, 0.06, -0.10 * kc]
		"hop":
			airborne = true
			var jp := maxf(0.0, sin(tt * 7.8)) * k
			var lag := maxf(0.0, sin(tt * 7.8 - 0.45)) * k
			lg = [-0.12 + jp * 0.26, -0.12 + jp * 0.26, 0.22 + jp * 0.44, 0.22 + jp * 0.44, 0.26 * lag, 0.26 * lag, 0.07, -0.07, 0.08, -0.08]
		"step":
			var ph := sin(tt * 6.4)
			var sp := maxf(0.0, ph) * k
			var sp2 := maxf(0.0, -ph) * k
			l_lifted = sp > 0.15
			r_lifted = sp2 > 0.15
			lg = [-0.18 * sp, -0.18 * sp2, 0.36 * sp + 0.06, 0.36 * sp2 + 0.06, 0.22 * sp, 0.22 * sp2, 0.06, -0.06, 0.07, -0.07]
		"walk":
			var w := sin(tt * 8.5) * k
			var w_lag := sin(tt * 8.5 - 0.55) * k
			l_lifted = w > 0.12
			r_lifted = w < -0.12
			lg = [-w * 0.32, w * 0.32, maxf(0.0, w) * 0.52 + 0.06, maxf(0.0, -w) * 0.52 + 0.06, -w_lag * 0.24, w_lag * 0.24, 0.04, -0.04, 0.05, -0.05]

	# Independent thigh / knee / spread / turnout overrides
	if kv.has("lleg"): lg[0] = _val(kv["lleg"], LEG_MAP, -1.40, 0.70)
	if kv.has("rleg"): lg[1] = _val(kv["rleg"], LEG_MAP, -1.40, 0.70)
	var kb: String = str(kv.get("knees", ""))
	if kb != "":
		var v := _val(kb, KNEE_MAP, 0.0, 2.10)
		lg[2] = v; lg[3] = v
	if kv.has("lknee"): lg[2] = _val(kv["lknee"], KNEE_MAP, 0.0, 2.10)
	if kv.has("rknee"): lg[3] = _val(kv["rknee"], KNEE_MAP, 0.0, 2.10)

	var sp_both: String = str(kv.get("spread", ""))
	if sp_both != "":
		var sv := clampf(float(sp_both), -0.20, 0.40)
		lg[6] = sv; lg[7] = -sv
	if kv.has("lspread"): lg[6] = clampf(float(kv["lspread"]), -0.25, 0.40)
	if kv.has("rspread"): lg[7] = clampf(float(kv["rspread"]), -0.40, 0.25)
	if kv.has("lturn"): lg[8] = clampf(float(kv["lturn"]), -0.30, 0.35)
	if kv.has("rturn"): lg[9] = clampf(float(kv["rturn"]), -0.35, 0.30)

	# Grounded hip-to-foot isolation: counter-rotate thighs against Hips so pelvis moves without swinging legs in mid-air
	if not airborne:
		if not l_lifted:
			lg[0] = clampf(float(lg[0]) - hp * 0.85, -1.40, 0.70)
			lg[6] = clampf(float(lg[6]) - hr * 0.90, -0.35, 0.40)
			lg[8] = clampf(float(lg[8]) - hy * 0.85, -0.35, 0.35)
		if not r_lifted:
			lg[1] = clampf(float(lg[1]) - hp * 0.85, -1.40, 0.70)
			lg[7] = clampf(float(lg[7]) - hr * 0.90, -0.40, 0.35)
			lg[9] = clampf(float(lg[9]) - hy * 0.85, -0.35, 0.35)

	# Grounded foot planting: exact 1.0x world pitch & roll counter-rotation so soles stay flat on floor
	var has_foot := kv.has("feet") or kv.has("lfoot") or kv.has("rfoot")
	if not has_foot and not airborne:
		if not l_lifted:
			lg[4] = clampf(-(hp + float(lg[0]) + float(lg[2])), -0.65, 0.65)
		if not r_lifted:
			lg[5] = clampf(-(hp + float(lg[1]) + float(lg[3])), -0.65, 0.65)
		# Drop pelvis proportionally to the planted knee bend so feet stay on the floor
		var body_mode: String = str(kv.get("body", ""))
		if not kv.has("y") and not (body_mode in ["sit", "float", "jump", "selfie"]):
			var planted_knee := float(lg[3]) if l_lifted else (float(lg[2]) if r_lifted else minf(float(lg[2]), float(lg[3])))
			if planted_knee > 0.10:
				st["ry"] -= (1.0 - cos(clampf(planted_knee, 0.0, 1.8) * 0.55)) * 0.34

	var fb: String = str(kv.get("feet", ""))
	if fb != "":
		var fv := _val(fb, FOOT_MAP, -0.45, 0.55)
		lg[4] = fv; lg[5] = fv
	if kv.has("lfoot"): lg[4] = _val(kv["lfoot"], FOOT_MAP, -0.45, 0.55)
	if kv.has("rfoot"): lg[5] = _val(kv["rfoot"], FOOT_MAP, -0.45, 0.55)

	# Ankle roll (exact world roll = 0) & toe yaw (rooted on floor)
	var lfr := clampf(-(hr + float(lg[6])), -0.35, 0.35) if (not airborne and not l_lifted) else -float(lg[6]) * 0.4
	var rfr := clampf(-(hr + float(lg[7])), -0.35, 0.35) if (not airborne and not r_lifted) else -float(lg[7]) * 0.4
	var lfy := clampf(-(hy + float(lg[8])) * 0.6, -0.35, 0.35) if (not airborne and not l_lifted) else float(lg[8]) * 0.35
	var rfy := clampf(-(hy + float(lg[9])) * 0.6, -0.35, 0.35) if (not airborne and not r_lifted) else float(lg[9]) * 0.35
	var ab: String = str(kv.get("ankles", ""))
	if ab != "":
		var av := _val(ab, ANKLE_MAP, -0.35, 0.35)
		lfr = av; rfr = -av
	if kv.has("lankle"): lfr = _val(kv["lankle"], ANKLE_MAP, -0.35, 0.35)
	if kv.has("rankle"): rfr = -_val(kv["rankle"], ANKLE_MAP, -0.35, 0.35)
	var tb: String = str(kv.get("toes", ""))
	if tb != "":
		var tv := _val(tb, TOE_MAP, -0.35, 0.35)
		lfy = tv; rfy = -tv
	if kv.has("ltoe"): lfy = _val(kv["ltoe"], TOE_MAP, -0.35, 0.35)
	if kv.has("rtoe"): rfy = -_val(kv["rtoe"], TOE_MAP, -0.35, 0.35)
	lg.append_array([lfr, rfr, lfy, rfy])
	st["legs"] = lg

static func _val(raw: String, lut: Dictionary, lo: float, hi: float) -> float:
	if lut.has(raw):
		return float(lut[raw])
	return clampf(float(raw), lo, hi)
