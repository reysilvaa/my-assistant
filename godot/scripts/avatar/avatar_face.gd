extends RefCounted

const BLEND_ALIASES := [
	["blink", ["blink", "Blink", "Fcl_EYE_Close"]],
	["blink_l", ["blinkLeft", "Blink_L", "Fcl_EYE_Close_L"]],
	["blink_r", ["blinkRight", "Blink_R", "Fcl_EYE_Close_R"]],
	["joy_l", ["Fcl_EYE_Joy_L"]],
	["joy_r", ["Fcl_EYE_Joy_R"]],
	["happy", ["happy", "joy", "Joy", "Fun", "Fcl_ALL_Joy"]],
	["sad", ["sad", "Sorrow", "Fcl_ALL_Sorrow"]],
	["angry", ["angry", "Angry", "Fcl_ALL_Angry"]],
	["surprised", ["Surprised", "surprised", "Fcl_ALL_Surprised"]],
	["relaxed", ["relaxed", "Fun", "Fcl_ALL_Fun"]],
	["mouth", ["aa", "A", "Fcl_MTH_A"]],
	["mth_i", ["ih", "I", "Fcl_MTH_I"]],
	["mth_u", ["ou", "U", "Fcl_MTH_U"]],
	["mth_e", ["ee", "E", "Fcl_MTH_E"]],
	["mth_o", ["oh", "O", "Fcl_MTH_O"]],
	["mth_fun", ["Fcl_MTH_Fun"]],
	["mth_down", ["Fcl_MTH_Down"]],
	["mth_up", ["Fcl_MTH_Up"]],
	["fang", ["Fcl_HA_Fung1", "Fcl_MTH_SkinFung"]],
	["brw_angry", ["Fcl_BRW_Angry"]],
]

var blend_targets := {}
var last_blend := {}
var blink_t := 0.0
var next_blink := 3.2
var micro_expr := ""
var micro_t := 0.0
var micro_dur := 0.0
var next_micro := 6.5

func _init() -> void:
	reset()

func reset() -> void:
	for entry in BLEND_ALIASES:
		blend_targets[entry[0]] = []
		last_blend[entry[0]] = 0.0

func has_mood(mood: String) -> bool:
	return blend_targets.has(mood)

func register_mesh(m: MeshInstance3D) -> void:
	for entry in BLEND_ALIASES:
		for n in entry[1]:
			var idx := m.find_blend_shape_by_name(n)
			if idx != -1:
				blend_targets[entry[0]].append([m, idx])

func trigger_micro(kind: String, dur: float) -> void:
	micro_expr = kind
	micro_t = 0.0
	micro_dur = dur

func update(delta: float, t: float, active_mood: String, action_name: String, react_timer: float, is_playing: bool, rng: RandomNumberGenerator) -> void:
	if micro_dur > 0.0:
		micro_t += delta
		if micro_t >= micro_dur:
			micro_expr = ""
			micro_dur = 0.0
	else:
		next_micro -= delta
		if next_micro <= 0.0:
			next_micro = rng.randf_range(6.5, 13.0)
			if active_mood == "angry":
				trigger_micro("pout", rng.randf_range(1.6, 2.6))
			elif active_mood in ["happy", "relaxed", "surprised"]:
				var m_pool := ["wink_l", "wink_r", "cheeky"]
				trigger_micro(m_pool[rng.randi() % m_pool.size()], rng.randf_range(0.65, 1.25))

	var micro_env := sin(clampf(micro_t / maxf(micro_dur, 0.01), 0.0, 1.0) * PI) if micro_dur > 0.0 else 0.0

	blink_t += delta
	var blink_val := 0.0
	if blink_t >= next_blink:
		var phase := (blink_t - next_blink) / 0.16
		if phase >= 1.0:
			blink_t = 0.0
			next_blink = 2.6 + fmod(t * 1.37, 2.8)
		else:
			blink_val = sin(phase * PI)
	var is_headpat := action_name == "headpat"
	var is_winking := (micro_expr in ["wink_l", "wink_r", "cheeky"] and micro_env > 0.05) or is_headpat
	_set_blend("blink", 0.0 if is_winking else blink_val, delta * 18.0)
	_set_blend("blink_l", micro_env if micro_expr == "wink_l" else 0.0, delta * 16.0)
	_set_blend("blink_r", micro_env if micro_expr == "wink_r" else 0.0, delta * 16.0)
	_set_blend("joy_l", 0.90 if is_headpat else (micro_env * 0.95 if micro_expr == "cheeky" else 0.0), delta * 14.0)
	_set_blend("joy_r", 0.90 if is_headpat else 0.0, delta * 14.0)

	var idle_expr := 0.15
	if active_mood in ["angry", "sad"]:
		idle_expr = 0.55
	elif action_name in ["dance", "jump_cheer", "headpat", "tickle", "clap_summon"]:
		idle_expr = 0.65
	elif action_name == "music_sway":
		idle_expr = 0.42
	elif active_mood == "happy":
		idle_expr = 0.25
	var expr_val := clampf(react_timer / 0.5, idle_expr, 1.0) if react_timer > 0.0 else (maxf(idle_expr, 0.45) if is_playing else idle_expr)
	for mood_key in ["happy", "sad", "angry", "surprised", "relaxed"]:
		var target_m := expr_val if mood_key == active_mood else 0.0
		if is_winking and mood_key == "happy":
			target_m = minf(target_m, 0.30)
		_set_blend(mood_key, target_m, delta * 8.0)

	var talk_vol := clampf(db_to_linear(AudioServer.get_bus_peak_volume_left_db(0, 0)) * 3.5, 0.0, 1.0) if is_playing else 0.0
	var v_a := talk_vol * (0.65 + 0.35 * maxf(0.0, sin(t * 11.0)))
	var v_i := talk_vol * 0.45 * maxf(0.0, sin(t * 9.3 + 1.4))
	var v_u := talk_vol * 0.42 * maxf(0.0, sin(t * 8.1 + 2.7))
	var v_e := talk_vol * 0.48 * maxf(0.0, sin(t * 10.4 + 4.1))
	var v_o := talk_vol * 0.50 * maxf(0.0, sin(t * 7.6 + 5.2))
	var cheeky_w := micro_env if micro_expr == "cheeky" else 0.0
	var wink_w := micro_env if micro_expr in ["wink_l", "wink_r"] else 0.0
	var pout_w := micro_env if micro_expr == "pout" else 0.0

	_set_blend("mouth", maxf(v_a, cheeky_w * 0.45), delta * 18.0)
	_set_blend("mth_i", v_i, delta * 18.0)
	_set_blend("mth_u", maxf(v_u, pout_w * 0.65), delta * 14.0)
	_set_blend("mth_e", maxf(v_e, cheeky_w * 0.60), delta * 16.0)
	_set_blend("mth_o", v_o, delta * 18.0)
	_set_blend("mth_fun", maxf(wink_w * 0.75, cheeky_w * 0.50), delta * 12.0)
	_set_blend("mth_up", cheeky_w * 0.70, delta * 12.0)
	_set_blend("mth_down", pout_w * 0.75, delta * 12.0)
	_set_blend("fang", maxf(cheeky_w * 0.95, wink_w * 0.55), delta * 14.0)
	_set_blend("brw_angry", pout_w * 0.65, delta * 10.0)

func _set_blend(key: String, value: float, speed := 12.0) -> void:
	var next_val := lerpf(last_blend[key], value, minf(1.0, speed))
	if absf(next_val - last_blend[key]) < 0.004 and absf(value - last_blend[key]) < 0.01:
		return
	last_blend[key] = next_val
	for pair in blend_targets[key]:
		(pair[0] as MeshInstance3D).set_blend_shape_value(pair[1], next_val)
