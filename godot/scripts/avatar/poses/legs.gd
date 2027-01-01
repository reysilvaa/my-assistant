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
	var body_mode: String = str(kv.get("body", ""))
	var beat_dip := 0.0
	if body_mode in ["bounce", "excited"]:
		beat_dip = absf(sin(tt * 6.4)) * 0.44 * k
	elif body_mode == "dance":
		beat_dip = absf(sin(tt * 8.4)) * 0.42 * k
	elif body_mode == "sway":
		beat_dip = absf(sin(tt * 2.4)) * 0.16 * k
	var lg: Array = [
		-0.04 - wl * 0.10 - beat_dip * 0.55, -0.04 - wr * 0.10 - beat_dip * 0.55,
		0.08 + wl * 0.24 + beat_dip, 0.08 + wr * 0.24 + beat_dip,
		0.0, 0.0,
		0.04, -0.04,
		0.06, -0.06,
	]
	var airborne := false
	var l_lift := 0.0
	var r_lift := 0.0
	var leg_mode: String = str(kv.get("legs", ""))
	if leg_mode == "" and bool(st.get("root_moving", false)):
		leg_mode = "walk"
	elif leg_mode == "" and body_mode in ["close", "peek", "selfie"]:
		leg_mode = "step"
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
			r_lift = 1.0
			var sw := sin(tt * 2.4 - 0.6) * 0.10 * k
			lg = [-0.06, -0.72 * k, 0.14, 1.18 * k, 0.0, 0.30 * k + sw, 0.04, -0.10 * k, 0.05, -0.12 * k]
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
			lg = [-0.10 * k, -0.10 * k, 0.18 * k + beat_dip * 0.5, 0.18 * k + beat_dip * 0.5, 0.32 * k, 0.32 * k, 0.05, -0.05, 0.06, -0.06]
		"kick":
			var kc := maxf(0.0, sin(tt * 4.2)) * k
			var lag := maxf(0.0, sin(tt * 4.2 - 0.55)) * k
			r_lift = clampf(kc * 2.0, 0.0, 1.0)
			lg = [-0.12, -0.46 * kc, 0.24, 0.68 * (1.0 - kc * 0.75), 0.0, 0.26 * lag, 0.05, -0.08 * kc, 0.06, -0.10 * kc]
		"hop":
			airborne = true
			var jp := maxf(0.0, sin(tt * 7.8)) * k
			var lag := maxf(0.0, sin(tt * 7.8 - 0.45)) * k
			lg = [-0.14 - jp * 0.18, -0.14 - jp * 0.18, 0.26 + jp * 0.42, 0.26 + jp * 0.42, 0.24 * lag, 0.24 * lag, 0.07, -0.07, 0.08, -0.08]
		"step":
			var ph := sin(tt * 6.8)
			var sp := maxf(0.0, ph) * k
			var sp2 := maxf(0.0, -ph) * k
			l_lift = clampf(sp * 0.35, 0.0, 0.35)
			r_lift = clampf(sp2 * 0.35, 0.0, 0.35)
			var stance_bend := 0.16 + beat_dip * 0.45
			lg = [
				-0.22 * sp - 0.06,
				-0.22 * sp2 - 0.06,
				0.38 * sp + stance_bend,
				0.38 * sp2 + stance_bend,
				0.0,
				0.0,
				0.06 + 0.08 * sp, -0.06 - 0.08 * sp2, 0.08, -0.08,
			]
		"walk":
			var w := sin(tt * 8.5) * k
			var wc := cos(tt * 8.5) * k
			var lk := maxf(0.0, wc) * 0.75 + maxf(0.0, w) * 0.18 + 0.08
			var rk := maxf(0.0, -wc) * 0.75 + maxf(0.0, -w) * 0.18 + 0.08
			l_lift = clampf(maxf(0.0, wc) * 1.6, 0.0, 1.0)
			r_lift = clampf(maxf(0.0, -wc) * 1.6, 0.0, 1.0)
			lg = [-w * 0.36 - 0.06, w * 0.36 - 0.06, lk, rk, -lk * 0.35, -rk * 0.35, 0.04, -0.04, 0.05, -0.05]

	if bool(st.get("spin_active", false)) and not airborne:
		var env := sin(PI * float(st["spin_p"])) * k
		var step_s := sin(float(st["spin_p"]) * TAU * 1.5)
		var pvl := maxf(0.0, step_s) * env
		var pvr := maxf(0.0, -step_s) * env
		lg[0] = float(lg[0]) - 0.18 * pvl
		lg[1] = float(lg[1]) - 0.18 * pvr
		lg[2] = float(lg[2]) + 0.32 * pvl
		lg[3] = float(lg[3]) + 0.32 * pvr
		lg[8] = float(lg[8]) + (pvl - pvr) * 0.15
		lg[9] = float(lg[9]) + (pvl - pvr) * 0.15
		l_lift = maxf(l_lift, pvl * 0.85)
		r_lift = maxf(r_lift, pvr * 0.85)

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

	# Gravity-aligned hip-to-leg isolation: legs stay grounded under gravity instead of swinging like a pendulum with Hips
	var lg_w := 0.0 if airborne else (1.0 - l_lift)
	var rg_w := 0.0 if airborne else (1.0 - r_lift)
	st["l_ground"] = lg_w
	st["r_ground"] = rg_w
	var has_foot := kv.has("feet") or kv.has("lfoot") or kv.has("rfoot")
	st["ik_lock"] = not airborne and leg_mode != "walk"
	st["ik_flat_sole"] = leg_mode != "tiptoe" and not has_foot
	st["ik_use_fk_xz"] = leg_mode in ["cross", "curtsy", "lunge"]
	var iso_active := not airborne or leg_mode == "hop"
	if iso_active:
		var iso_l := 1.0
		var iso_r := 1.0
		lg[0] = clampf(float(lg[0]) - hp * iso_l, -1.40, 0.70)
		lg[6] = clampf(float(lg[6]) - hr * iso_l, -0.35, 0.40)
		lg[8] = clampf(float(lg[8]) - hy * iso_l, -0.35, 0.35)
		lg[1] = clampf(float(lg[1]) - hp * iso_r, -1.40, 0.70)
		lg[7] = clampf(float(lg[7]) - hr * iso_r, -0.40, 0.35)
		lg[9] = clampf(float(lg[9]) - hy * iso_r, -0.35, 0.35)

	# Smooth grounded foot planting: blend toward flat floor pitch
	if not has_foot and not airborne:
		var flat_l := clampf(-(hp + float(lg[0]) + float(lg[2])), -0.65, 0.65)
		var flat_r := clampf(-(hp + float(lg[1]) + float(lg[3])), -0.65, 0.65)
		lg[4] = lerpf(float(lg[4]), flat_l, lg_w)
		lg[5] = lerpf(float(lg[5]), flat_r, rg_w)
	st["airborne"] = airborne or (body_mode in ["sit", "float", "jump", "selfie"])

	var fb: String = str(kv.get("feet", ""))
	if fb != "":
		var fv := _val(fb, FOOT_MAP, -0.45, 0.55)
		lg[4] = fv; lg[5] = fv
	if kv.has("lfoot"): lg[4] = _val(kv["lfoot"], FOOT_MAP, -0.45, 0.55)
	if kv.has("rfoot"): lg[5] = _val(kv["rfoot"], FOOT_MAP, -0.45, 0.55)

	# Smooth ankle roll & toe yaw with subtle organic follow-through lag
	var ank_lag_l := sin(tt * 3.1 - 0.55) * 0.045 * k * l_lift
	var ank_lag_r := sin(tt * 3.1 + 2.59) * 0.045 * k * r_lift
	var lfr := lerpf(-float(lg[6]) * 0.4 + ank_lag_l, clampf(-(hr + float(lg[6])), -0.35, 0.35), lg_w)
	var rfr := lerpf(-float(lg[7]) * 0.4 + ank_lag_r, clampf(-(hr + float(lg[7])), -0.35, 0.35), rg_w)
	var lfy := lerpf(float(lg[8]) * 0.35 + ank_lag_l * 0.7, clampf(-(hy + float(lg[8])) * 0.6, -0.35, 0.35), lg_w)
	var rfy := lerpf(float(lg[9]) * 0.35 + ank_lag_r * 0.7, clampf(-(hy + float(lg[9])) * 0.6, -0.35, 0.35), rg_w)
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
