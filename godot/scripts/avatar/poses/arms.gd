extends RefCounted

const Fingers := preload("res://scripts/avatar/poses/fingers.gd")

# Semantic arm poses: [down, fwd, twist, elbow, wrist, default_hand]
const ARM_MAP := {
	"down":       [1.18, 0.06, 0.05, 0.22, 0.04, "relaxed"],
	"front":      [1.06, 0.28, 0.16, 0.62, 0.08, "relaxed"],
	"behind":     [1.24, -0.34, -0.22, 0.68, 0.10, "soft_cup"],
	"heart":      [0.96, 0.66, -0.14, 1.48, 0.12, "soft_cup"],
	"praying":    [0.92, 0.82, -0.10, 1.54, -0.12, "open"],
	"hug":        [0.42, 0.62, 0.48, 0.46, -0.10, "open"],
	"up":         [-0.45, 0.22, 0.85, 0.45, -0.05, "open"],
	"stretch":    [-0.58, 0.18, 0.85, 0.20, -0.10, "open"],
	"wide":       [0.18, 0.34, 0.65, 0.85, -0.08, "open"],
	"hip":        [0.76, -0.08, -0.35, 1.38, 0.22, "fist"],
	"chin":       [0.70, 0.56, 0.42, 1.58, 0.12, "soft_cup"],
	"cheek":      [0.64, 0.48, 0.55, 1.42, 0.08, "soft_cup"],
	"hand_mouth": [0.62, 0.66, 0.36, 1.62, 0.14, "soft_cup"],
	"scratch":    [0.18, 0.22, 0.35, 1.78, 0.35, "claw"],
	"cross":      [0.95, 0.74, -0.22, 1.50, 0.10, "fist"],
	"wave":       [0.34, 0.34, 0.92, 1.12, -0.08, "open"],
	"beckon":     [0.52, 0.64, 0.58, 0.92, -0.18, "open"],
	"point":      [0.12, 0.34, 0.86, 0.54, -0.08, "point"],
	"shush":      [0.64, 0.64, 0.44, 1.56, 0.08, "point"],
	"cover":      [0.72, 0.72, 0.22, 1.56, 0.24, "open"],
	"salute":     [0.30, 0.46, 0.68, 1.62, -0.12, "open"],
	"glass":      [0.45, 0.92, 0.40, 0.42, -0.25, "open"],
	"knock":      [0.42, 0.95, 0.55, 0.75, 0.10, "fist"],
	"clap":       [0.74, 0.88, 0.12, 1.35, 0.05, "open"],
	"peace":      [0.46, 0.50, 0.70, 1.46, -0.10, "peace"],
	"fist_up":    [0.76, 0.56, 0.32, 1.30, 0.06, "fist"],
	"fist_bump":  [0.58, 0.96, 0.35, 0.35, 0.04, "fist"],
	"shrug":      [0.58, 0.26, 0.72, 1.12, -0.25, "open"],
	"facepalm":   [0.46, 0.74, 0.32, 1.66, 0.18, "open"],
	"claw":       [0.68, 0.58, 0.42, 1.28, 0.22, "claw"],
	"ears":       [-0.08, 0.24, 0.78, 1.88, 0.34, "fist"],
}

const WRIST_MAP := {"straight": 0.0, "flex": 0.45, "back": -0.45, "droop": 0.55, "up": -0.50}
const PALM_MAP  := {"neutral": 0.0, "front": 0.35, "up": 0.75, "down": -0.45, "in": -0.25}

static func apply(kv: Dictionary, tt: float, amp: float, ramp: float, action_t: float, action_dur: float, st: Dictionary) -> void:
	var arm_both: String = str(kv.get("arms", ""))
	var la_name: String = str(kv.get("la", arm_both))
	var ra_name: String = str(kv.get("ra", arm_both))
	if ARM_MAP.has(la_name): st["la"] = ARM_MAP[la_name].duplicate()
	if ARM_MAP.has(ra_name): st["ra"] = ARM_MAP[ra_name].duplicate()
	while st["la"].size() < 8: st["la"].append(0.0)
	while st["ra"].size() < 8: st["ra"].append(0.0)
	_animate(st["la"], la_name, tt, 1.0, amp * ramp, action_t, action_dur)
	_animate(st["ra"], ra_name, tt + 0.42, -1.0, amp * ramp, action_t, action_dur)

	var body_mode: String = str(kv.get("body", ""))
	if body_mode == "dance":
		var g := sin(tt * 3.2) * amp * ramp
		st["la"][0] += g * 0.28; st["ra"][0] -= g * 0.28
		st["la"][3] += sin(tt * 6.4) * 0.18 * amp * ramp
		st["ra"][3] -= sin(tt * 6.4) * 0.18 * amp * ramp
		st["la"][7] += sin(tt * 6.4 - 0.5) * 0.22 * amp * ramp
		st["ra"][7] -= sin(tt * 6.4 - 0.5) * 0.22 * amp * ramp
	elif body_mode == "walk":
		var w := sin(tt * 8.5) * amp * ramp
		st["la"][1] += w * 0.34; st["ra"][1] -= w * 0.34
		st["la"][3] += maxf(0.0, w) * 0.25 * amp * ramp
		st["ra"][3] += maxf(0.0, -w) * 0.25 * amp * ramp
	elif body_mode == "sway":
		var sw := sin(tt * 2.4) * amp * ramp
		st["la"][0] += sw * 0.14; st["ra"][0] -= sw * 0.14
		st["la"][7] += sin(tt * 2.4 - 0.5) * 0.12 * amp * ramp
		st["ra"][7] -= sin(tt * 2.4 - 0.5) * 0.12 * amp * ramp

	if kv.has("la_up"): st["la"][0] = clampf(float(kv["la_up"]), -0.65, 1.30)
	if kv.has("ra_up"): st["ra"][0] = clampf(float(kv["ra_up"]), -0.65, 1.30)
	if kv.has("la_fwd"): st["la"][1] = clampf(float(kv["la_fwd"]), -0.35, 1.15)
	if kv.has("ra_fwd"): st["ra"][1] = clampf(float(kv["ra_fwd"]), -0.35, 1.15)

	# Independent wrist flexion & palm twist overrides
	var wb: String = str(kv.get("wrists", ""))
	if wb != "":
		var wv := _val(wb, WRIST_MAP, -0.90, 0.90)
		st["la"][4] = wv; st["ra"][4] = wv
	if kv.has("lwrist"): st["la"][4] = _val(kv["lwrist"], WRIST_MAP, -0.90, 0.90)
	if kv.has("rwrist"): st["ra"][4] = _val(kv["rwrist"], WRIST_MAP, -0.90, 0.90)
	if str(kv.get("wrist_flap", "")) == "1":
		var fl := sin(tt * 8.6) * amp * ramp
		st["la"][4] += fl * 0.65; st["ra"][4] += fl * 0.65
		st["la"][7] += fl * 0.45; st["ra"][7] += fl * 0.45
	var pb: String = str(kv.get("palm", ""))
	if pb != "":
		var pv := _val(pb, PALM_MAP, -1.20, 1.20)
		st["la"][6] = pv; st["ra"][6] = pv
	if kv.has("lpalm"): st["la"][6] = _val(kv["lpalm"], PALM_MAP, -1.20, 1.20)
	if kv.has("rpalm"): st["ra"][6] = _val(kv["rpalm"], PALM_MAP, -1.20, 1.20)

	var h_both: String = str(kv.get("hand", kv.get("fingers", "")))
	var hl: String = str(kv.get("hl", kv.get("fl", h_both)))
	var hr: String = str(kv.get("hr", kv.get("fr", h_both)))
	if Fingers.is_valid(hl): st["la"][5] = hl
	if Fingers.is_valid(hr): st["ra"][5] = hr

static func _val(raw: String, lut: Dictionary, lo: float, hi: float) -> float:
	return float(lut[raw]) if lut.has(raw) else clampf(float(raw), lo, hi)

static func _animate(a: Array, name: String, tt: float, side: float, k: float, action_t: float, action_dur: float) -> void:
	# Subtle organic breathing, weight micro-asymmetry & secondary wrist lag
	a[0] += sin(tt * 1.35 + side * 0.5) * 0.018 * k
	a[3] += cos(tt * 1.10 + side * 0.7) * 0.025 * k
	a[4] += sin(tt * 1.35 + side * 0.5 - 0.55) * 0.075 * k
	a[6] += sin(tt * 1.10 + side * 0.8 - 0.40) * 0.060 * k
	a[7] += cos(tt * 1.65 + side * 0.9 - 0.50) * 0.070 * k
	match name:
		"wave":
			var w := sin(tt * 4.5) * 0.16 * k
			a[3] += w * 0.45; a[4] += w * 0.40; a[7] += sin(tt * 4.5 - 0.45) * 0.32 * k
		"beckon":
			var bk := sin(tt * 5.2) * 0.26 * k
			a[3] += bk * 0.4; a[4] += bk; a[6] = 0.45
		"knock":
			var kn := sin(tt * 14.0) * 0.22 * k
			a[1] += kn; a[3] -= kn * 1.4
		"clap":
			var c := 0.5 + 0.5 * sin(tt * 8.0)
			a[0] = 0.74; a[1] = lerpf(0.62, 1.08, c); a[3] = lerpf(0.95, 1.72, c); a[6] = -0.55
		"fist_up", "claw":
			var b := absf(sin(tt * 5.0)) * k
			a[0] -= b * 0.12; a[3] += b * 0.14
		"point":
			a[3] += sin(tt * 3.8) * 0.07 * k
		"scratch":
			a[2] = -0.35 * side
			a[6] = -0.45 * side
			a[3] += sin(tt * 10.0) * 0.05 * k
			a[4] += sin(tt * 14.0) * 0.16 * k
		"stretch":
			var s := (0.5 + 0.5 * sin(tt * 1.4 - 1.57)) * k
			a[0] = lerpf(0.95, -0.58, s); a[2] = 0.85 * s; a[3] = lerpf(0.45, 0.20, s)
		"hug":
			a[1] += sin(tt * 2.2) * 0.08 * k
