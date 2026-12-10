class_name AvatarController
extends RefCounted

var root: Node3D
var skeleton: Skeleton3D
var head_bone := -1
var bone_ids := {}
var bone_rest := {}
var bone_inv_rest := {}
var finger_groups := {"L": {}, "R": {}}
var blend_targets := {
	"blink": [], "blink_l": [], "blink_r": [], "joy_l": [], "joy_r": [],
	"happy": [], "sad": [], "angry": [], "surprised": [], "relaxed": [],
	"mouth": [], "mth_i": [], "mth_u": [], "mth_e": [], "mth_o": [],
	"mth_fun": [], "mth_down": [], "mth_up": [], "fang": [], "brw_angry": [],
}
var last_blend := {
	"blink": 0.0, "blink_l": 0.0, "blink_r": 0.0, "joy_l": 0.0, "joy_r": 0.0,
	"happy": 0.0, "sad": 0.0, "angry": 0.0, "surprised": 0.0, "relaxed": 0.0,
	"mouth": 0.0, "mth_i": 0.0, "mth_u": 0.0, "mth_e": 0.0, "mth_o": 0.0,
	"mth_fun": 0.0, "mth_down": 0.0, "mth_up": 0.0, "fang": 0.0, "brw_angry": 0.0,
}
var model_height := 1.6
var base_x := 0.0
var base_y := 0.0
var t := 0.0
var react_timer := 0.0
var active_mood := "happy"
var blink_t := 0.0
var next_blink := 3.2
var micro_expr := ""
var micro_t := 0.0
var micro_dur := 0.0
var next_micro := 6.5
var action_name := "look_closer"
var action_t := 0.0
var action_dur := 4.0
var walk_dir := 0.0
var wander_phase := 0
var wander_t := 0.0
var music_playing := false
var rng := RandomNumberGenerator.new()

# Per-finger curl shapes: [Index, Middle, Ring, Little, Thumb]
const HAND_SHAPES := {
	"relaxed":  [0.35, 0.48, 0.62, 0.78, 0.35],
	"open":     [0.10, 0.14, 0.20, 0.28, 0.16],
	"fist":     [1.15, 1.25, 1.32, 1.38, 0.85],
	"point":    [0.06, 1.15, 1.25, 1.32, 0.75],
	"peace":    [0.06, 0.08, 1.25, 1.32, 0.80],
	"scratch":  [0.72, 0.82, 0.88, 0.94, 0.45],
	"soft_cup": [0.38, 0.44, 0.48, 0.54, 0.32],
}

func _pick_action(talking: bool) -> void:
	action_t = 0.0
	var hour: int = int(Time.get_time_dict_from_system().get("hour", 12))
	var late_night: bool = hour >= 22 or hour <= 5
	var pool: Array[String] = []

	if active_mood == "angry":
		pool = ["arms_crossed", "hands_hips", "point_idea"] if talking else ["arms_crossed", "hands_hips"]
	elif active_mood == "sad":
		pool = ["chest_empathy", "shy_fidget", "chin_think"]
	elif active_mood == "surprised":
		pool = ["point_idea", "scratch_head", "wave_greet", "explain_hands"]
	elif talking:
		pool = ["explain_hands", "wave_greet", "point_idea", "peace_pose", "chin_think", "hands_hips", "scratch_cheek", "chest_empathy"]
	else:
		if music_playing and active_mood not in ["angry", "sad"]:
			pool = [
				"dance_groove", "dance_groove", "dance_wave", "dance_wave",
				"dance_bounce", "dance_bounce", "happy_spin", "hop_jump", "walk_patrol",
			]
		else:
			pool = [
				"look_closer", "chin_think", "scratch_cheek", "scratch_head",
				"shy_fidget", "hands_hips", "wave_greet", "peace_pose",
				"walk_patrol", "walk_patrol", "hop_jump", "happy_spin",
				"sit_chill", "sit_chill", "wander_away",
			]
			if late_night or active_mood == "relaxed":
				pool.append_array(["yawn", "stretch", "sit_chill"])
			elif active_mood == "happy":
				pool.append_array(["hop_jump", "happy_spin", "walk_patrol"])

	var next_act := pool[rng.randi() % pool.size()]
	if next_act == action_name and pool.size() > 1:
		next_act = pool[(pool.find(next_act) + 1) % pool.size()]
	action_name = next_act
	wander_phase = 0
	wander_t = 0.0
	if action_name == "walk_patrol":
		var scr := DisplayServer.screen_get_size(0)
		var win := DisplayServer.window_get_size()
		var pos := DisplayServer.window_get_position()
		var center_ratio := (float(pos.x) + win.x * 0.5) / maxf(float(scr.x), 1.0)
		if center_ratio > 0.65:
			walk_dir = -1.0
		elif center_ratio < 0.35:
			walk_dir = 1.0
		else:
			walk_dir = -1.0 if rng.randi() % 2 == 0 else 1.0
	elif action_name == "wander_away":
		var scr := DisplayServer.screen_get_size(0)
		var win := DisplayServer.window_get_size()
		var pos := DisplayServer.window_get_position()
		walk_dir = 1.0 if (pos.x + win.x * 0.5) >= scr.x * 0.5 else -1.0
	else:
		walk_dir = 0.0

	match action_name:
		"yawn": action_dur = 3.2
		"stretch": action_dur = 3.6
		"scratch_head", "scratch_cheek": action_dur = 2.8
		"wave_greet", "peace_pose": action_dur = 2.6
		"happy_spin": action_dur = 2.2
		"dance_groove", "dance_wave", "dance_bounce": action_dur = rng.randf_range(5.0, 8.0)
		"walk_patrol": action_dur = rng.randf_range(6.0, 12.0)
		"hop_jump": action_dur = rng.randf_range(2.6, 3.5)
		"sit_chill": action_dur = rng.randf_range(7.0, 11.0)
		"wander_away": action_dur = 30.0 # driven by wander_phase
		_: action_dur = rng.randf_range(2.6, 4.2) if talking else rng.randf_range(4.0, 6.5)

func is_moving() -> bool:
	return action_name in ["walk_patrol", "hop_jump", "happy_spin", "wander_away"] or action_name.begins_with("dance_")

func set_music_playing(playing: bool) -> void:
	if playing == music_playing:
		return
	music_playing = playing
	if music_playing and active_mood not in ["angry", "sad"] and react_timer <= 0.0:
		if action_name not in ["wander_away", "walk_patrol"] and not action_name.begins_with("dance_"):
			_pick_action(false)
	elif not music_playing and action_name.begins_with("dance_"):
		_pick_action(false)

func needs_window_walk() -> bool:
	return action_name == "walk_patrol" or (action_name == "wander_away" and wander_phase == 1)

func stop_walking() -> void:
	if needs_window_walk():
		action_name = "look_closer"
		action_t = 0.0
		action_dur = 3.0
		walk_dir = 0.0
		wander_phase = 0

func notify_at_edge() -> void:
	if action_name == "wander_away" and wander_phase == 1:
		wander_phase = 2
		wander_t = 0.0

func recall_from_wander() -> bool:
	if action_name == "wander_away" and wander_phase in [1, 2, 3]:
		wander_phase = 4
		wander_t = 0.0
		return true
	return false

func trigger_tap_react() -> String:
	var picks := [
		["hop_jump", "happy", "Hehe, kaget tau!", "wink_l"],
		["peace_pose", "happy", "Peace~ aku di sini kok!", "wink_r"],
		["happy_spin", "happy", "Wih, diajak main ya~", "cheeky"],
		["wave_greet", "happy", "Halo! Ada apa nih?", "wink_l"],
		["shy_fidget", "surprised", "Eh, geli tau dicolek!", "cheeky"],
	]
	var c: Array = picks[rng.randi() % picks.size()]
	set_mood(c[1])
	react_timer = 2.2
	action_name = c[0]
	action_t = 0.0
	action_dur = 2.4
	walk_dir = 0.0
	_trigger_micro(c[3], 1.1)
	return c[2]

func _trigger_micro(kind: String, dur: float) -> void:
	micro_expr = kind
	micro_t = 0.0
	micro_dur = dur

func load_model(parent: Node3D, cam: Camera3D, res_path: String) -> bool:
	var packed := ResourceLoader.load(res_path) as PackedScene
	if packed:
		root = packed.instantiate()
	else:
		var gltf := GLTFDocument.new()
		var state := GLTFState.new()
		if res_path.ends_with(".vrm"):
			var ext_script = load("res://addons/vrm/vrm_extension.gd")
			GLTFDocument.register_gltf_document_extension(ext_script.new(), true)
		if gltf.append_from_file(ProjectSettings.globalize_path(res_path), state) != OK:
			return false
		root = gltf.generate_scene(state)

	parent.add_child(root)
	_find_rig(root)
	_cache_bone_rests()
	rng.randomize()
	_pick_action(false)
	parent.call_deferred("_frame_avatar", cam)
	return true

func frame_camera(cam: Camera3D) -> void:
	if root == null:
		return
	var aabb := AABB()
	var first := true
	if skeleton and skeleton.get_bone_count() > 0:
		for i in skeleton.get_bone_count():
			var p: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(i).origin
			aabb = AABB(p, Vector3.ZERO) if first else aabb.expand(p)
			first = false
	if not first and aabb.size.y > 0.001:
		model_height = aabb.size.y
		base_x = root.position.x
		base_y = root.position.y
		var center := aabb.get_center()
		var dist := aabb.size.y * 1.95
		var focus_y := aabb.position.y + aabb.size.y * 0.72
		cam.fov = 30.0
		cam.near = max(0.01, dist * 0.02)
		cam.far = max(100.0, dist * 20.0)
		cam.position = Vector3(center.x, focus_y, center.z + dist)
		cam.look_at(Vector3(center.x, focus_y, center.z))

func set_mood(mood: String) -> void:
	if blend_targets.has(mood):
		active_mood = mood

func trigger_reaction(duration := 1.5, mood := "happy") -> void:
	set_mood(mood)
	react_timer = max(react_timer, duration)
	_pick_action(true)

func update(delta: float, viewport: Viewport, is_playing: bool) -> void:
	t += delta
	if react_timer > 0.0:
		react_timer = max(0.0, react_timer - delta)
	var talking := is_playing or react_timer > 0.0
	if talking and (action_name in ["walk_patrol", "sit_chill", "wander_away"] or action_name.begins_with("dance_")):
		_pick_action(true)
	action_t += delta
	if action_name != "wander_away" and action_t >= action_dur:
		_pick_action(talking)
	var p_norm := clampf(action_t / max(action_dur, 0.1), 0.0, 1.0)
	var mood_speed := 0.65 if active_mood in ["sad", "relaxed"] else (1.15 if active_mood in ["happy", "surprised"] else 0.9)

	# Determine locomotion phase for walk / jump / spin / sit / wander_away
	var target_x := base_x
	var target_y := base_y + sin(t * 2.0 * mood_speed) * model_height * 0.004
	var target_yaw := sin(t * 0.7 * mood_speed) * (0.045 if talking else 0.025)
	var legs := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0] # [l_hip, r_hip, l_knee, r_knee, l_foot, r_foot]
	var walk_cycle := false
	var walk_phase := t * 7.8

	if action_name == "walk_patrol":
		walk_cycle = true
		target_yaw = walk_dir * 0.92
		target_y = base_y + absf(sin(walk_phase)) * model_height * 0.028
	elif action_name == "hop_jump":
		var hop_u := fmod(action_t * 1.15, 1.0)
		if hop_u < 0.22:
			var sq := sin((hop_u / 0.22) * PI)
			target_y = base_y - sq * model_height * 0.055
			legs = [-0.42 * sq, -0.42 * sq, 0.78 * sq, 0.78 * sq, -0.28 * sq, -0.28 * sq]
		else:
			var air := sin(((hop_u - 0.22) / 0.78) * PI)
			target_y = base_y + air * model_height * 0.145
			legs = [-0.25 * air, -0.35 * air, 0.55 * air, 0.65 * air, 0.35 * air, 0.35 * air]
	elif action_name == "happy_spin":
		target_yaw = p_norm * TAU
		target_y = base_y + sin(p_norm * PI) * model_height * 0.05
	elif action_name == "dance_groove":
		var beat := t * 6.8
		var b_abs := absf(sin(beat))
		target_y = base_y - (1.0 - b_abs) * model_height * 0.04
		target_yaw = sin(beat * 0.5) * 0.24
		legs = [-0.22 * (1.0 - b_abs), -0.22 * (1.0 - b_abs), 0.44 * (1.0 - b_abs), 0.44 * (1.0 - b_abs), -0.14 * (1.0 - b_abs), -0.14 * (1.0 - b_abs)]
	elif action_name == "dance_wave":
		var beat := t * 5.6
		var sw := sin(beat)
		target_x = base_x + sw * model_height * 0.06
		target_y = base_y + absf(cos(beat)) * model_height * 0.025
		target_yaw = sw * 0.28
		legs = [-maxf(0.0, sw) * 0.24, -maxf(0.0, -sw) * 0.24, maxf(0.0, sw) * 0.42, maxf(0.0, -sw) * 0.42, 0.0, 0.0]
	elif action_name == "dance_bounce":
		var beat := t * 7.6
		var pop := maxf(0.0, sin(beat))
		var dip := maxf(0.0, -sin(beat))
		target_y = base_y + pop * model_height * 0.065 - dip * model_height * 0.045
		target_yaw = sin(beat * 0.5) * 0.18
		legs = [-0.30 * dip, -0.30 * dip, 0.58 * dip + 0.15 * pop, 0.58 * dip + 0.15 * pop, -0.15 * dip, -0.15 * dip]
	elif action_name == "sit_chill":
		var swing := sin(t * 2.1) * 0.14
		target_y = base_y - model_height * 0.22
		target_yaw = sin(t * 0.45) * 0.08
		legs = [-1.25, -1.25, 1.35 + swing, 1.35 - swing, 0.25, 0.25]
	elif action_name == "wander_away":
		wander_t += delta
		var off_x := walk_dir * model_height * 1.45
		match wander_phase:
			0: # Wave goodbye briefly
				target_x = base_x
				target_yaw = walk_dir * 0.18
				if wander_t >= 0.9:
					wander_phase = 1
					wander_t = 0.0
			1: # Walk OS window all the way to the chosen monitor edge
				walk_cycle = true
				target_x = base_x
				target_yaw = walk_dir * 1.05
				target_y = base_y + absf(sin(walk_phase)) * model_height * 0.025
				if wander_t >= 12.0:
					wander_phase = 2
					wander_t = 0.0
			2: # Walk out of frame in the same edge direction
				var u := clampf(wander_t / 0.95, 0.0, 1.0)
				walk_cycle = true
				target_x = lerpf(base_x, base_x + off_x, u)
				target_yaw = walk_dir * 1.15
				target_y = base_y + absf(sin(walk_phase)) * model_height * 0.025
				if u >= 1.0:
					wander_phase = 3
					wander_t = 0.0
			3: # Stay off-screen briefly
				target_x = base_x + off_x
				target_yaw = -walk_dir * 1.15
				if wander_t >= 5.0:
					wander_phase = 4
					wander_t = 0.0
			4: # Walk back in from the same edge
				var u := clampf(wander_t / 0.95, 0.0, 1.0)
				walk_cycle = true
				target_x = lerpf(base_x + off_x, base_x, u)
				target_yaw = -walk_dir * 1.15
				target_y = base_y + absf(sin(walk_phase)) * model_height * 0.025
				if u >= 1.0:
					wander_phase = 5
					wander_t = 0.0
			_: # Returned: cheerful wave
				target_x = base_x
				target_yaw = 0.0
				if wander_t >= 1.0:
					_pick_action(false)

	if walk_cycle:
		var sw := sin(walk_phase)
		legs = [
			-sw * 0.46, sw * 0.46,
			maxf(0.08, -sw * 0.58 + 0.20), maxf(0.08, sw * 0.58 + 0.20),
			sw * 0.15, -sw * 0.15,
		]

	if root:
		root.position.x = lerpf(root.position.x, target_x, min(1.0, delta * 8.0))
		root.position.y = lerpf(root.position.y, target_y, min(1.0, delta * 9.0))
		if action_name == "happy_spin":
			root.rotation.y = target_yaw
		else:
			root.rotation.y = lerpf(root.rotation.y, target_yaw, min(1.0, delta * 6.0))

	var yawn_mouth := 0.0
	var force_blink := 0.0

	if skeleton:
		var dt_core: float = min(1.0, delta * 5.2)
		var dt_arm: float = min(1.0, delta * 4.0)
		var dt_head: float = min(1.0, delta * 6.2)
		var g_mouse := Vector2(DisplayServer.mouse_get_position())
		var win_pos := Vector2(DisplayServer.window_get_position())
		var vs := viewport.get_visible_rect().size
		var scr := Vector2(DisplayServer.screen_get_size(0))
		var head_pos := win_pos + Vector2(vs.x * 0.5, vs.y * 0.32)
		var nx := clampf((g_mouse.x - head_pos.x) / max(scr.x * 0.65, 1.0), -1.0, 1.0)
		var ny := clampf((g_mouse.y - head_pos.y) / max(scr.y * 0.65, 1.0), -1.0, 1.0)

		var breath := sin(t * 2.0 * mood_speed) * 0.022 + sin(t * 0.9 * mood_speed + 1.1) * 0.012
		var hip_roll := sin(t * 1.15 * mood_speed) * 0.035 + sin(t * 2.3 * mood_speed) * 0.012
		var hip_yaw := sin(t * 0.85 * mood_speed + 0.7) * 0.045
		var c_pitch := 0.0
		var c_roll := sin(t * 1.15 * mood_speed + 0.5) * 0.03
		var h_pitch := 0.0
		var h_yaw_off := 0.0
		var h_tilt := sin(t * 0.95 + 0.9) * 0.045
		if micro_expr == "wink_l":
			h_tilt += 0.12
		elif micro_expr == "wink_r":
			h_tilt -= 0.12
		elif micro_expr == "cheeky":
			h_tilt += 0.15
			h_pitch -= 0.05

		# Default relaxed arms: [down, fwd, twist, elbow, wrist, hand_shape]
		var la := [1.06, 0.14, 0.15, 0.35, 0.10, "relaxed"]
		var ra := [1.06, 0.14, 0.15, 0.35, 0.10, "relaxed"]
		var w1 := sin(t * 3.2 * mood_speed)
		var w2 := cos(t * 2.5 * mood_speed)

		match action_name:
			"yawn":
				var env := sin(p_norm * PI)
				yawn_mouth = env * 0.72
				force_blink = env * 0.88
				c_pitch = -0.08 * env
				h_pitch = -0.14 * env
				h_tilt = 0.08 * env
				la = [1.04, 0.18, 0.10, 0.45, 0.12, "relaxed"]
				ra = [0.76, 0.72, 1.08, 1.62, 0.22, "soft_cup"]
			"stretch":
				var env := sin(p_norm * PI)
				force_blink = env * 0.75
				c_pitch = -0.12 * env
				h_pitch = -0.10 * env
				la = [-0.22 * env + 0.85 * (1.0 - env), 0.12, 0.70, 0.35, -0.15, "fist"]
				ra = [-0.22 * env + 0.85 * (1.0 - env), 0.12, 0.70, 0.35, -0.15, "fist"]
			"scratch_head":
				var rub := sin(t * 7.5) * 0.14
				h_tilt = 0.16
				h_pitch = 0.06
				c_roll = 0.05
				la = [1.04, 0.12, 0.10, 0.35, 0.10, "relaxed"]
				ra = [0.18, 0.42, 1.25, 1.72 + rub * 0.5, 0.25 + rub, "scratch"]
			"scratch_cheek":
				var rub := sin(t * 6.5) * 0.10
				h_tilt = -0.14
				la = [1.04, 0.16, 0.12, 0.40, 0.10, "relaxed"]
				ra = [0.78, 0.68, 1.15, 1.66 + rub * 0.4, 0.20 + rub, "point"]
			"arms_crossed":
				c_pitch = 0.04
				h_yaw_off = -0.18
				h_tilt = -0.08
				la = [0.92, 0.62, 0.28, 1.52, 0.12, "fist"]
				ra = [0.92, 0.62, 0.28, 1.52, 0.12, "fist"]
			"hands_hips":
				c_pitch = -0.04
				h_tilt = 0.10
				la = [0.86, 0.06, -0.35, 1.38, -0.22, "fist"]
				ra = [0.86, 0.06, -0.35, 1.38, -0.22, "fist"]
			"chin_think":
				c_pitch = 0.05
				h_tilt = 0.14
				la = [0.94, 0.58, 0.22, 1.42, 0.10, "relaxed"]
				ra = [0.80, 0.70, 1.12, 1.66, 0.22, "soft_cup"]
			"wave_greet":
				var wav := sin(t * 6.0) * 0.22
				h_tilt = 0.12
				c_roll = -0.05
				la = [0.95, 0.12, 0.10, 0.42, 0.10, "relaxed"]
				ra = [0.10, 0.35, 1.20, 1.22 + wav * 0.6, -0.15 + wav, "open"]
			"peace_pose":
				h_tilt = 0.14
				c_roll = -0.05
				la = [0.88, 0.08, -0.30, 1.32, -0.20, "fist"]
				ra = [0.58, 0.62, 1.18, 1.55, -0.12, "peace"]
			"explain_hands":
				h_tilt = w1 * 0.07
				la = [0.76 + w2 * 0.06, 0.44 + w1 * 0.10, 0.75, 0.72 + w1 * 0.16, -0.18 + w2 * 0.12, "open"]
				ra = [0.76 + w1 * 0.06, 0.44 + w2 * 0.10, 0.75, 0.72 + w2 * 0.16, -0.18 + w1 * 0.12, "relaxed"]
			"point_idea":
				c_pitch = 0.04
				h_tilt = 0.08
				la = [0.96, 0.20, 0.15, 0.48, 0.10, "relaxed"]
				ra = [0.58, 0.76, 0.92, 0.65 + w1 * 0.08, -0.18, "point"]
			"chest_empathy":
				c_pitch = 0.06
				h_tilt = -0.10
				h_pitch = 0.06
				la = [1.00, 0.30, 0.25, 0.78, 0.15, "relaxed"]
				ra = [0.92, 0.58, 0.58, 1.48, 0.22, "soft_cup"]
			"shy_fidget":
				c_pitch = 0.05
				h_tilt = -0.12
				la = [0.98, 0.46, 0.32, 1.15 + w1 * 0.06, 0.18, "relaxed"]
				ra = [0.98, 0.46, 0.32, 1.15 - w1 * 0.06, 0.18, "relaxed"]
			"look_closer":
				c_pitch = 0.08
				la = [1.08, -0.22, -0.18, 0.85, 0.12, "relaxed"]
				ra = [1.08, -0.22, -0.18, 0.85, 0.12, "relaxed"]
			"walk_patrol":
				var sw := sin(walk_phase)
				c_pitch = 0.05
				c_roll = sw * 0.05
				h_tilt = -sw * 0.04
				la = [1.04, 0.12 + sw * 0.42, 0.10, 0.42 + maxf(0.0, sw) * 0.25, 0.08, "relaxed"]
				ra = [1.04, 0.12 - sw * 0.42, 0.10, 0.42 + maxf(0.0, -sw) * 0.25, 0.08, "relaxed"]
			"hop_jump":
				var hop_u := fmod(action_t * 1.15, 1.0)
				var air := sin(((hop_u - 0.22) / 0.78) * PI) if hop_u >= 0.22 else 0.0
				c_pitch = -0.08 * air
				h_tilt = sin(t * 3.5) * 0.10
				la = [lerpf(1.02, 0.22, air), 0.25 + air * 0.25, 0.65 * air, lerpf(0.45, 0.85, air), -0.12, "open"]
				ra = [lerpf(1.02, 0.22, air), 0.25 + air * 0.25, 0.65 * air, lerpf(0.45, 0.85, air), -0.12, "open"]
			"happy_spin":
				c_pitch = -0.05
				h_tilt = 0.14
				la = [0.42, 0.18, 0.45, 0.55, -0.10, "open"]
				ra = [0.42, 0.18, 0.45, 0.55, -0.10, "open"]
			"dance_groove":
				var b1 := sin(t * 6.8)
				var b2 := cos(t * 3.4)
				c_pitch = 0.04 + absf(b1) * 0.05
				c_roll = b2 * 0.12
				h_tilt = -b2 * 0.14
				h_pitch = b1 * 0.08
				la = [0.68 + b1 * 0.24, 0.52 + b2 * 0.18, 0.85, 1.15 - b1 * 0.35, -0.12 + b1 * 0.15, "fist"]
				ra = [0.68 - b1 * 0.24, 0.52 - b2 * 0.18, 0.85, 1.15 + b1 * 0.35, -0.12 - b1 * 0.15, "fist"]
			"dance_wave":
				var sw := sin(t * 5.6)
				var cw := cos(t * 5.6)
				c_pitch = 0.03
				c_roll = sw * 0.14
				h_tilt = sw * 0.16
				la = [0.45 + sw * 0.38, 0.38 + cw * 0.22, 0.72, 0.88 + cw * 0.32, -0.15 + sw * 0.22, "open"]
				ra = [0.45 - sw * 0.38, 0.38 - cw * 0.22, 0.72, 0.88 - cw * 0.32, -0.15 - sw * 0.22, "open"]
			"dance_bounce":
				var b1 := sin(t * 7.6)
				var alt := sin(t * 3.8)
				c_pitch = -0.04 * maxf(0.0, b1)
				c_roll = alt * 0.10
				h_tilt = alt * 0.18
				h_pitch = -0.06 * maxf(0.0, b1)
				la = [0.24 + maxf(0.0, -alt) * 0.58, 0.36, 0.95, 0.95 + b1 * 0.28, -0.14, "peace" if alt > 0.0 else "open"]
				ra = [0.24 + maxf(0.0, alt) * 0.58, 0.36, 0.95, 0.95 - b1 * 0.28, -0.14, "open" if alt > 0.0 else "peace"]
			"sit_chill":
				c_pitch = 0.04
				h_tilt = sin(t * 0.9) * 0.08
				la = [1.02, 0.34, 0.20, 0.95, 0.15, "relaxed"]
				ra = [1.02, 0.34, 0.20, 0.95, 0.15, "relaxed"]
			"wander_away":
				if wander_phase == 0 or wander_phase >= 5:
					var wav := sin(t * 7.0) * 0.24
					h_tilt = 0.12
					la = [0.98, 0.12, 0.10, 0.40, 0.10, "relaxed"]
					ra = [0.12, 0.35, 1.20, 1.20 + wav * 0.6, -0.15 + wav, "open"]
				else:
					var sw := sin(walk_phase)
					c_pitch = 0.05
					c_roll = sw * 0.05
					la = [1.04, 0.12 + sw * 0.42, 0.10, 0.42, 0.08, "relaxed"]
					ra = [1.04, 0.12 - sw * 0.42, 0.10, 0.42, 0.08, "relaxed"]

		# Layered follow-through: Hips lead -> Spine/UpperChest counter-sway -> Arms & Head follow
		if action_name.begins_with("dance_"):
			hip_roll = sin(t * 6.0) * 0.11
			hip_yaw = cos(t * 3.0) * 0.14
		elif walk_cycle:
			hip_roll = sin(walk_phase) * 0.07
			hip_yaw = -sin(walk_phase) * 0.09
		_look_bone("Hips", hip_yaw, 0.0, hip_roll, dt_core)
		_look_bone("Spine", nx * 0.05 - hip_yaw * 0.35, breath * 0.6, -hip_roll * 0.55 - c_roll * 0.35, dt_core)
		_look_bone("UpperChest", nx * 0.11 - hip_yaw * 0.25, breath + ny * 0.05 + c_pitch, c_roll - hip_roll * 0.25, dt_core)
		_look_bone("Neck", nx * 0.12 + h_yaw_off * 0.4, ny * 0.08 + h_pitch * 0.5, c_roll * 0.45, dt_head)
		_pose_legs(legs, min(1.0, delta * 8.0))

		var micro := 0.055 if talking else 0.028
		_pose_arm("L", 1.0, la, w1 * micro, w2 * micro, dt_arm)
		_pose_arm("R", -1.0, ra, w2 * micro, w1 * micro, dt_arm)

		var head_nod := sin(t * 4.8 * mood_speed) * 0.045 if talking else 0.0
		if head_bone != -1 and bone_rest.has(head_bone):
			_look_bone_idx(head_bone, nx * 0.26 + h_yaw_off, ny * 0.18 + h_pitch + head_nod, h_tilt, dt_head)

	# Spontaneous playful micro-expressions (1-eye wink, cheeky tehepero fang grin, pout)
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
				_trigger_micro("pout", rng.randf_range(1.6, 2.6))
			elif active_mood in ["happy", "relaxed", "surprised"]:
				var m_pool := ["wink_l", "wink_r", "cheeky"]
				_trigger_micro(m_pool[rng.randi() % m_pool.size()], rng.randf_range(0.65, 1.25))

	var micro_env := sin(clampf(micro_t / maxf(micro_dur, 0.01), 0.0, 1.0) * PI) if micro_dur > 0.0 else 0.0

	# Smooth natural blink (suppressed during 1-eye wink so wink stays crisp)
	blink_t += delta
	var blink_val := 0.0
	if blink_t >= next_blink:
		var phase := (blink_t - next_blink) / 0.16
		if phase >= 1.0:
			blink_t = 0.0
			next_blink = 2.6 + fmod(t * 1.37, 2.8)
		else:
			blink_val = sin(phase * PI)
	var is_winking := micro_expr in ["wink_l", "wink_r", "cheeky"] and micro_env > 0.05
	_set_blend("blink", 0.0 if is_winking else maxf(blink_val, force_blink), delta * 18.0)
	_set_blend("blink_l", micro_env if micro_expr == "wink_l" else 0.0, delta * 16.0)
	_set_blend("blink_r", micro_env if micro_expr == "wink_r" else 0.0, delta * 16.0)
	_set_blend("joy_l", micro_env * 0.95 if micro_expr == "cheeky" else 0.0, delta * 14.0)
	_set_blend("joy_r", 0.0, delta * 14.0)

	var idle_expr := 0.15
	if active_mood in ["angry", "sad"]:
		idle_expr = 0.55
	elif action_name.begins_with("dance_"):
		idle_expr = 0.45
	elif active_mood == "happy":
		idle_expr = 0.25
	var expr_val := clampf(react_timer / 0.5, idle_expr, 1.0) if react_timer > 0.0 else (maxf(idle_expr, 0.45) if is_playing else idle_expr)
	for mood_key in ["happy", "sad", "angry", "surprised", "relaxed"]:
		var target_m := expr_val if mood_key == active_mood else 0.0
		if is_winking and mood_key == "happy":
			target_m = minf(target_m, 0.30)
		_set_blend(mood_key, target_m, delta * 8.0)

	# Playful mouth/fang/pout overlays + multi-vowel lip-sync
	var talk_vol := clampf(db_to_linear(AudioServer.get_bus_peak_volume_left_db(0, 0)) * 3.5, 0.0, 1.0) if is_playing else 0.0
	var v_a := talk_vol * (0.65 + 0.35 * maxf(0.0, sin(t * 11.0)))
	var v_i := talk_vol * 0.45 * maxf(0.0, sin(t * 9.3 + 1.4))
	var v_u := talk_vol * 0.42 * maxf(0.0, sin(t * 8.1 + 2.7))
	var v_e := talk_vol * 0.48 * maxf(0.0, sin(t * 10.4 + 4.1))
	var v_o := talk_vol * 0.50 * maxf(0.0, sin(t * 7.6 + 5.2))
	var cheeky_w := micro_env if micro_expr == "cheeky" else 0.0
	var wink_w := micro_env if micro_expr in ["wink_l", "wink_r"] else 0.0
	var pout_w := micro_env if micro_expr == "pout" else 0.0

	_set_blend("mouth", maxf(maxf(v_a, yawn_mouth), cheeky_w * 0.45), delta * 18.0)
	_set_blend("mth_i", v_i, delta * 18.0)
	_set_blend("mth_u", maxf(v_u, pout_w * 0.65), delta * 14.0)
	_set_blend("mth_e", maxf(v_e, cheeky_w * 0.60), delta * 16.0)
	_set_blend("mth_o", v_o, delta * 18.0)
	_set_blend("mth_fun", maxf(wink_w * 0.75, cheeky_w * 0.50), delta * 12.0)
	_set_blend("mth_up", cheeky_w * 0.70, delta * 12.0)
	_set_blend("mth_down", pout_w * 0.75, delta * 12.0)
	_set_blend("fang", maxf(cheeky_w * 0.95, wink_w * 0.55), delta * 14.0)
	_set_blend("brw_angry", pout_w * 0.65, delta * 10.0)

func _find_rig(node: Node) -> void:
	if node is Skeleton3D and skeleton == null:
		skeleton = node as Skeleton3D
		for bname in ["Head", "head", "J_Bip_C_Head"]:
			var idx := skeleton.find_bone(bname)
			if idx != -1:
				head_bone = idx
				break
	if node is MeshInstance3D and node.get_blend_shape_count() > 0:
		var m := node as MeshInstance3D
		for key in [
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
		]:
			for n in key[1]:
				var idx := m.find_blend_shape_by_name(n)
				if idx != -1:
					blend_targets[key[0]].append([m, idx])
	for c in node.get_children():
		_find_rig(c)

func _relax_arms() -> void:
	if skeleton == null:
		return
	for bname in ["LeftUpperArm", "RightUpperArm", "J_Bip_L_UpperArm", "J_Bip_R_UpperArm"]:
		var idx := skeleton.find_bone(bname)
		if idx != -1:
			var rest := skeleton.get_bone_global_rest(idx)
			var dir_sign := -1.0 if rest.origin.x >= 0.0 else 1.0
			var local_z := (rest.basis.inverse() * Vector3(0, 0, 1)).normalized()
			skeleton.set_bone_pose_rotation(idx, skeleton.get_bone_pose_rotation(idx) * Quaternion(local_z, dir_sign * 1.22))
	for pair in [["LeftLowerArm", 0.25], ["RightLowerArm", -0.25]]:
		var idx := skeleton.find_bone(pair[0])
		if idx != -1:
			var rest := skeleton.get_bone_global_rest(idx)
			var local_y := (rest.basis.inverse() * Vector3(0, 1, 0)).normalized()
			skeleton.set_bone_pose_rotation(idx, skeleton.get_bone_pose_rotation(idx) * Quaternion(local_y, pair[1]))

func _cache_bone_rests() -> void:
	if skeleton == null:
		return
	for bname in [
		"Hips", "UpperChest", "Spine", "Neck",
		"LeftShoulder", "RightShoulder", "LeftUpperArm", "RightUpperArm",
		"LeftLowerArm", "RightLowerArm", "LeftHand", "RightHand",
		"LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg",
		"LeftFoot", "RightFoot",
	]:
		var idx := skeleton.find_bone(bname)
		if idx != -1:
			bone_ids[bname] = idx
	finger_groups = {
		"L": {"Index": [], "Middle": [], "Ring": [], "Little": [], "Thumb": []},
		"R": {"Index": [], "Middle": [], "Ring": [], "Little": [], "Thumb": []},
	}
	for i in skeleton.get_bone_count():
		bone_rest[i] = skeleton.get_bone_pose_rotation(i)
		bone_inv_rest[i] = skeleton.get_bone_global_rest(i).basis.inverse()
		var n := skeleton.get_bone_name(i)
		for side in [["L", "Left"], ["R", "Right"]]:
			if n.begins_with(side[1]):
				for fname in ["Index", "Middle", "Ring", "Little", "Thumb"]:
					if n.contains(fname):
						finger_groups[side[0]][fname].append(i)
						break

func _pose_arm(side_key: String, s: float, p: Array, wa: float, wb: float, weight: float) -> void:
	var prefix := "Left" if side_key == "L" else "Right"
	var down: float = p[0] + wb
	var fwd: float = p[1] + wa
	var twist: float = p[2]
	var elbow: float = maxf(0.15, p[3] + wa * 1.2)
	var wrist: float = p[4] + wb * 1.5
	var shape_name: String = p[5]

	if bone_ids.has(prefix + "Shoulder"):
		var sh_idx: int = bone_ids[prefix + "Shoulder"]
		var inv: Basis = bone_inv_rest[sh_idx]
		var sh_lift := clampf((0.7 - down) * 0.22, -0.05, 0.24)
		var q_sh: Quaternion = bone_rest[sh_idx] * Quaternion((inv * Vector3.BACK).normalized(), s * sh_lift)
		skeleton.set_bone_pose_rotation(sh_idx, skeleton.get_bone_pose_rotation(sh_idx).slerp(q_sh, weight))

	if bone_ids.has(prefix + "UpperArm"):
		var u_idx: int = bone_ids[prefix + "UpperArm"]
		var inv: Basis = bone_inv_rest[u_idx]
		var q_u: Quaternion = bone_rest[u_idx] \
			* Quaternion((inv * Vector3.BACK).normalized(), -s * down) \
			* Quaternion((inv * Vector3.UP).normalized(), -s * fwd) \
			* Quaternion((inv * Vector3.RIGHT).normalized(), s * twist)
		skeleton.set_bone_pose_rotation(u_idx, skeleton.get_bone_pose_rotation(u_idx).slerp(q_u, weight))

	if bone_ids.has(prefix + "LowerArm"):
		var l_idx: int = bone_ids[prefix + "LowerArm"]
		var inv: Basis = bone_inv_rest[l_idx]
		var q_l: Quaternion = bone_rest[l_idx] * Quaternion((inv * Vector3.UP).normalized(), -s * elbow)
		skeleton.set_bone_pose_rotation(l_idx, skeleton.get_bone_pose_rotation(l_idx).slerp(q_l, weight))

	if bone_ids.has(prefix + "Hand"):
		var h_idx: int = bone_ids[prefix + "Hand"]
		var inv: Basis = bone_inv_rest[h_idx]
		var q_h: Quaternion = bone_rest[h_idx] \
			* Quaternion((inv * Vector3.BACK).normalized(), -s * wrist) \
			* Quaternion((inv * Vector3.UP).normalized(), -s * wa)
		skeleton.set_bone_pose_rotation(h_idx, skeleton.get_bone_pose_rotation(h_idx).slerp(q_h, weight))

	# Per-finger hand shapes (relaxed, open, fist, point, peace, scratch, soft_cup)
	var curls: Array = HAND_SHAPES.get(shape_name, HAND_SHAPES["relaxed"])
	var fnames := ["Index", "Middle", "Ring", "Little", "Thumb"]
	for fi in fnames.size():
		var c: float = curls[fi] + wa * 0.4
		var axis := Vector3.UP if fi == 4 else Vector3.BACK
		var scale := 0.55 if fi == 4 else 1.0
		for b_idx in finger_groups[side_key][fnames[fi]]:
			var inv: Basis = bone_inv_rest[b_idx]
			var q_f: Quaternion = bone_rest[b_idx] * Quaternion((inv * axis).normalized(), -s * c * scale)
			skeleton.set_bone_pose_rotation(b_idx, skeleton.get_bone_pose_rotation(b_idx).slerp(q_f, weight))

func _pose_legs(p: Array, weight: float) -> void:
	_look_bone("LeftUpperLeg", 0.0, p[0], 0.0, weight)
	_look_bone("RightUpperLeg", 0.0, p[1], 0.0, weight)
	_look_bone("LeftLowerLeg", 0.0, p[2], 0.0, weight)
	_look_bone("RightLowerLeg", 0.0, p[3], 0.0, weight)
	_look_bone("LeftFoot", 0.0, p[4], 0.0, weight)
	_look_bone("RightFoot", 0.0, p[5], 0.0, weight)

func _look_bone(bname: String, yaw: float, pitch: float, roll: float, weight := 1.0) -> void:
	if skeleton == null or not bone_ids.has(bname):
		return
	_look_bone_idx(bone_ids[bname], yaw, pitch, roll, weight)

func _look_bone_idx(idx: int, yaw: float, pitch: float, roll: float, weight := 1.0) -> void:
	var inv: Basis = bone_inv_rest[idx]
	var q_yaw := Quaternion((inv * Vector3.UP).normalized(), yaw)
	var q_pitch := Quaternion((inv * Vector3.RIGHT).normalized(), pitch)
	var q_roll := Quaternion((inv * Vector3.BACK).normalized(), roll)
	var target_q: Quaternion = bone_rest[idx] * q_yaw * q_pitch * q_roll
	skeleton.set_bone_pose_rotation(idx, skeleton.get_bone_pose_rotation(idx).slerp(target_q, weight))

func _rot_bone(bname: String, euler: Vector3, weight := 1.0) -> void:
	if skeleton == null or not bone_ids.has(bname):
		return
	var idx: int = bone_ids[bname]
	var rest: Quaternion = bone_rest[idx]
	skeleton.set_bone_pose_rotation(idx, skeleton.get_bone_pose_rotation(idx).slerp(rest * Quaternion.from_euler(euler), weight))

func _set_blend(key: String, value: float, speed := 12.0) -> void:
	var next_val := lerpf(last_blend[key], value, minf(1.0, speed))
	if absf(next_val - last_blend[key]) < 0.004 and absf(value - last_blend[key]) < 0.01:
		return
	last_blend[key] = next_val
	for pair in blend_targets[key]:
		(pair[0] as MeshInstance3D).set_blend_shape_value(pair[1], next_val)
