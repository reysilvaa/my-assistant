extends RefCounted

const Arms := preload("res://scripts/avatar/poses/arms.gd")
const Fingers := preload("res://scripts/avatar/poses/fingers.gd")
const Head := preload("res://scripts/avatar/poses/head.gd")
const Body := preload("res://scripts/avatar/poses/body.gd")
const Legs := preload("res://scripts/avatar/poses/legs.gd")
const Eyes := preload("res://scripts/avatar/poses/eyes.gd")
const Mouth := preload("res://scripts/avatar/poses/mouth.gd")
const Brows := preload("res://scripts/avatar/poses/brows.gd")

static func apply_pose(spec: String, t: float, action_t: float, action_dur: float, st: Dictionary) -> void:
	st["rx"] = 0.0; st["ry"] = 0.0; st["rz"] = 0.0; st["ryaw"] = 0.0
	st["spin_active"] = false; st["spin_p"] = 0.0; st["spin_lead"] = 0.0
	st["reach_l"] = ""; st["reach_r"] = ""; st["reach_w"] = 0.0
	st["eyes"] = {}; st["mouth"] = {}; st["brows"] = {}
	var dsl := spec.strip_edges()
	if dsl == "" or dsl == "idle":
		return
	var stages := dsl.split(">", false)
	var stage_dur := clampf(action_dur / float(stages.size()), 0.35, 2.2)
	var stage_idx := int(action_t / stage_dur) % stages.size()
	var local_t := fmod(action_t, stage_dur)
	var fade_w := minf(0.45, stage_dur * 0.35)
	var fade_in := smoothstep(0.0, fade_w, local_t)
	var fade_out := smoothstep(0.0, fade_w, stage_dur - local_t)
	var ramp := 0.1 + 0.9 * minf(fade_in, fade_out)

	var kv := {}
	for tok in stages[stage_idx].split(",", false):
		var eq := tok.find("=")
		if eq > 0:
			kv[tok.substr(0, eq).strip_edges().to_lower()] = tok.substr(eq + 1).strip_edges().to_lower()

	var rms: float = float(st.get("audio_rms", 0.0))
	var bass: float = float(st.get("audio_bass", 0.0))
	var beat: float = float(st.get("audio_beat", 0.0))
	var dt: float = float(st.get("dt", 0.0))
	var spd_target := clampf(float(kv.get("speed", "1.0")), 0.85, 1.20)
	var spd := lerpf(float(st.get("speed_cur", spd_target)), spd_target, minf(1.0, dt * 1.8))
	st["speed_cur"] = spd
	st["phase"] = float(st.get("phase", t)) + dt * spd
	var tt: float = st["phase"]
	var amp := clampf(float(kv.get("amp", "1.0")) * (0.75 + rms * 0.85 if rms > 0.03 else 1.0), 0.3, 1.75)
	st["stage_p"] = clampf(local_t / stage_dur, 0.0, 1.0)
	st["stage_dur"] = stage_dur
	Body.apply(kv, tt, amp, ramp, st)
	var kick := clampf(maxf(beat * 0.95, maxf(0.0, bass - 0.10) * 1.15), 0.0, 1.0)
	if kick > 0.04:
		var side_sign := 1.0 if sin(tt * 4.4) >= 0.0 else -1.0
		st["hip_pitch"] = clampf(float(st["hip_pitch"]) + kick * 0.16, -0.25, 0.28)
		st["hip_roll"] = clampf(float(st["hip_roll"]) + side_sign * kick * 0.12, -0.28, 0.28)
		st["c_pitch"] = clampf(float(st["c_pitch"]) - kick * 0.10, -0.25, 0.55)
		st["c_roll"] = clampf(float(st["c_roll"]) - side_sign * kick * 0.08, -0.25, 0.25)
		st["h_pitch"] = float(st["h_pitch"]) + kick * 0.14
		st["sh_l"] = clampf(float(st["sh_l"]) + kick * 0.14, -0.15, 0.35)
		st["sh_r"] = clampf(float(st["sh_r"]) + kick * 0.14, -0.15, 0.35)
		st["ry"] = float(st["ry"]) - kick * 0.042
	Head.apply(kv, tt, amp, ramp, st)
	Arms.apply(kv, tt, amp, ramp, local_t, stage_dur, st)
	if kick > 0.05:
		for key in ["la", "ra"]:
			var arm: Array = st[key]
			arm[0] = clampf(float(arm[0]) - kick * 0.16, -0.45, 1.35)
	if bool(st["spin_active"]):
		var flare := sin(PI * float(st["spin_p"]))
		for key in ["la", "ra"]:
			var arm: Array = st[key]
			if float(arm[0]) > 0.6:
				arm[0] = maxf(0.6, float(arm[0]) - 0.3 * flare)
	st["reach_l"] = str(kv.get("lreach", "scalp_l" if str(kv.get("la", kv.get("arms", ""))) == "scratch" else ""))
	st["reach_r"] = str(kv.get("rreach", "scalp_r" if str(kv.get("ra", kv.get("arms", ""))) == "scratch" else ""))
	st["reach_w"] = ramp
	Legs.apply(kv, tt, amp, ramp, st)
	Eyes.apply(kv, st)
	Mouth.apply(kv, st)
	Brows.apply(kv, st)

	if str(kv.get("mir", "")) == "1":
		var tmp_arm = st["la"]; st["la"] = st["ra"]; st["ra"] = tmp_arm
		var rl: String = st["reach_l"]
		st["reach_l"] = _mir_lm(str(st["reach_r"])); st["reach_r"] = _mir_lm(rl)
		st["h_tilt"] = -float(st["h_tilt"]); st["h_yaw_off"] = -float(st["h_yaw_off"])
		st["hip_roll"] = -float(st["hip_roll"]); st["c_roll"] = -float(st["c_roll"]); st["rx"] = -float(st["rx"])

	var sfx_kind: String = str(kv.get("sfx", ""))
	var stg: int = st["sfx_stage"]
	if sfx_kind == "knock":
		if stg == 0 and action_t >= 0.22: st["sfx_stage"] = 1; st["sfx"] = "knock"
		elif stg == 1 and action_t >= 0.67: st["sfx_stage"] = 2; st["sfx"] = "knock"
		elif stg == 2 and action_t >= 1.12: st["sfx_stage"] = 3; st["sfx"] = "knock"
	elif sfx_kind == "clap":
		var p := clampf(action_t / maxf(action_dur, 0.01), 0.0, 1.0)
		if stg == 0 and p >= 0.27: st["sfx_stage"] = 1; st["sfx"] = "clap"
		elif stg == 1 and p >= 0.56: st["sfx_stage"] = 2; st["sfx"] = "clap"

static func _mir_lm(n: String) -> String:
	if n.ends_with("_l"):
		return n.trim_suffix("_l") + "_r"
	if n.ends_with("_r"):
		return n.trim_suffix("_r") + "_l"
	return n
