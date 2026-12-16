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
	st["eyes"] = {}; st["mouth"] = {}; st["brows"] = {}
	var dsl := spec.strip_edges()
	if dsl == "" or dsl == "idle":
		return
	var stages := dsl.split(">", false)
	var stage_dur := maxf(action_dur / float(stages.size()), 0.25)
	var stage_idx := int(action_t / stage_dur) % stages.size()
	var local_t := fmod(action_t, stage_dur)
	var ramp := smoothstep(0.0, 0.35, local_t)

	var kv := {}
	for tok in stages[stage_idx].split(",", false):
		var eq := tok.find("=")
		if eq > 0:
			kv[tok.substr(0, eq).strip_edges().to_lower()] = tok.substr(eq + 1).strip_edges().to_lower()

	var tt := t * clampf(float(kv.get("speed", "1.0")), 0.4, 3.0)
	var amp := clampf(float(kv.get("amp", "1.0")), 0.3, 2.0)
	Body.apply(kv, tt, amp, ramp, st)
	Head.apply(kv, tt, amp, ramp, st)
	Arms.apply(kv, tt, amp, ramp, local_t, stage_dur, st)
	Legs.apply(kv, tt, amp, ramp, st)
	Eyes.apply(kv, st)
	Mouth.apply(kv, st)
	Brows.apply(kv, st)

	if str(kv.get("mir", "")) == "1":
		var tmp_arm = st["la"]; st["la"] = st["ra"]; st["ra"] = tmp_arm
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
