extends RefCounted

const EyesPose := preload("res://scripts/avatar/poses/eyes.gd")
const MouthPose := preload("res://scripts/avatar/poses/mouth.gd")
const BrowsPose := preload("res://scripts/avatar/poses/brows.gd")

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
	["brw_sad", ["Fcl_BRW_Sorrow"]],
	["brw_up", ["Fcl_BRW_Surprised"]],
	["brw_fun", ["Fcl_BRW_Fun"]],
	["blush", ["blush", "Blush", "Fcl_MTH_Blush", "Fcl_EYE_Blush"]],
]

var blend_targets := {}
var last_blend := {}
var blink_t := 0.0
var next_blink := 3.2
var micro_expr := ""
var micro_t := 0.0
var micro_dur := 0.0
var next_micro := 6.5
var _spec: AudioEffectSpectrumAnalyzerInstance

func _init() -> void:
	reset()
	_ensure_spectrum()

func _ensure_spectrum() -> void:
	for i in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0, i) is AudioEffectSpectrumAnalyzer:
			_spec = AudioServer.get_bus_effect_instance(0, i)
			return
	var fx := AudioEffectSpectrumAnalyzer.new()
	fx.fft_size = AudioEffectSpectrumAnalyzer.FFT_SIZE_512
	AudioServer.add_bus_effect(0, fx)
	_spec = AudioServer.get_bus_effect_instance(0, AudioServer.get_bus_effect_count(0) - 1)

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

func update(delta: float, t: float, active_mood: String, action_name: String, react_timer: float, is_playing: bool, rng: RandomNumberGenerator, eyes_ov: Dictionary = {}, mouth_ov: Dictionary = {}, brows_ov: Dictionary = {}) -> void:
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
	var eb := EyesPose.blend(eyes_ov, blink_val, micro_expr, micro_env, false)
	var is_winking: bool = eb["is_wink"]
	_set_blend("blink", eb["blink"], delta * 18.0)
	_set_blend("blink_l", eb["blink_l"], delta * 16.0)
	_set_blend("blink_r", eb["blink_r"], delta * 16.0)
	_set_blend("joy_l", eb["joy_l"], delta * 14.0)
	_set_blend("joy_r", eb["joy_r"], delta * 14.0)

	var idle_expr := 0.15
	if active_mood in ["angry", "sad"]:
		idle_expr = 0.55
	elif action_name.contains("body=dance") or action_name.contains("body=jump") or action_name.contains("body=tickle") or action_name.contains("sfx=clap"):
		idle_expr = 0.65
	elif action_name.contains("body=sway"):
		idle_expr = 0.42
	elif active_mood == "happy":
		idle_expr = 0.25
	var expr_val := clampf(react_timer / 0.5, idle_expr, 1.0) if react_timer > 0.0 else (maxf(idle_expr, 0.45) if is_playing else idle_expr)
	for mood_key in ["happy", "sad", "angry", "surprised", "relaxed"]:
		var target_m := expr_val if mood_key == active_mood else 0.0
		if is_winking and mood_key == "happy":
			target_m = minf(target_m, 0.30)
		if float(eb["wide"]) > 0.0 and mood_key == "surprised":
			target_m = maxf(target_m, float(eb["wide"]))
		_set_blend(mood_key, target_m, delta * 8.0)

	var talk_vol := clampf(db_to_linear(AudioServer.get_bus_peak_volume_left_db(0, 0)) * 3.5, 0.0, 1.0) if is_playing else 0.0
	var vowels := {"a": 0.0, "i": 0.0, "u": 0.0, "e": 0.0, "o": 0.0}
	if talk_vol > 0.02 and _spec != null:
		var b_u := _spec.get_magnitude_for_frequency_range(250.0, 550.0).length()
		var b_o := _spec.get_magnitude_for_frequency_range(550.0, 850.0).length()
		var b_a := _spec.get_magnitude_for_frequency_range(850.0, 1350.0).length()
		var b_e := _spec.get_magnitude_for_frequency_range(1350.0, 2300.0).length()
		var b_i := _spec.get_magnitude_for_frequency_range(2300.0, 3600.0).length()
		var tot := maxf(0.0001, b_u + b_o + b_a + b_e + b_i)
		vowels = {
			"a": clampf(talk_vol * (b_a / tot) * 2.4, 0.0, 1.0),
			"i": clampf(talk_vol * (b_i / tot) * 2.2, 0.0, 1.0),
			"u": clampf(talk_vol * (b_u / tot) * 1.9, 0.0, 1.0),
			"e": clampf(talk_vol * (b_e / tot) * 2.2, 0.0, 1.0),
			"o": clampf(talk_vol * (b_o / tot) * 2.1, 0.0, 1.0),
		}
	var cheeky_w := micro_env if micro_expr == "cheeky" else 0.0
	var wink_w := micro_env if micro_expr in ["wink_l", "wink_r"] else 0.0
	var pout_w := micro_env if micro_expr == "pout" else 0.0

	var mb := MouthPose.blend(mouth_ov, vowels, cheeky_w, wink_w, pout_w)
	for mk in mb:
		_set_blend(mk, mb[mk], delta * 16.0)
	var bb := BrowsPose.blend(brows_ov, pout_w)
	for bk in bb:
		_set_blend(bk, bb[bk], delta * 10.0)

func _set_blend(key: String, value: float, speed := 12.0) -> void:
	var next_val := lerpf(last_blend[key], value, minf(1.0, speed))
	if absf(next_val - last_blend[key]) < 0.004 and absf(value - last_blend[key]) < 0.01:
		return
	last_blend[key] = next_val
	for pair in blend_targets[key]:
		(pair[0] as MeshInstance3D).set_blend_shape_value(pair[1], next_val)
