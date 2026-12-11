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
var action_name := "idle"
var action_t := 0.0
var action_dur := 10.0
var pose_locked := false
var walk_dir := 0.0
var _sfx_stage := 0
var _pending_sfx := ""
var music_playing := false
var cover_mode := false
var tease_mode := false
var swap_state := ""
var swap_t := 0.0
var pending_model_path := ""
var _parent: Node3D
var _cam: Camera3D
var rng := RandomNumberGenerator.new()

# Per-finger curl shapes: [Index, Middle, Ring, Little, Thumb]
const HAND_SHAPES := {
	"relaxed":  [0.32, 0.44, 0.56, 0.68, 0.30],
	"open":     [0.10, 0.14, 0.20, 0.28, 0.16],
	"soft_cup": [0.36, 0.42, 0.48, 0.54, 0.30],
	"fist":     [0.92, 0.95, 0.95, 0.95, 0.72],
	"peace":    [0.08, 0.08, 0.88, 0.92, 0.70],
}

func pop_sfx() -> String:
	var s := _pending_sfx
	_pending_sfx = ""
	return s

func _pick_action(talking: bool) -> void:
	action_t = 0.0
	pose_locked = false
	_sfx_stage = 0
	var pool: Array[String] = []

	if cover_mode:
		pool = ["shy_cover"]
	elif active_mood == "angry":
		pool = ["idle_pout", "knock_glass", "idle"]
	elif active_mood == "shy":
		pool = ["shy_cover", "idle_shy"]
	elif active_mood == "sad":
		pool = ["idle_shy", "touch_glass", "idle"]
	elif talking:
		pool = ["talk_nod", "talk_nod", "talk_gentle", "hands_front", "wave_greet", "jump_cheer"]
	elif music_playing:
		pool = ["dance", "dance", "music_sway", "jump_cheer"]
	else:
		pool = ["idle", "idle", "idle", "hands_front", "head_tilt", "idle_sway", "touch_glass", "walk_side"]

	var next_act := pool[rng.randi() % pool.size()]
	if next_act == action_name and next_act != "idle" and pool.size() > 1:
		next_act = "idle"
	action_name = next_act
	walk_dir = 0.0
	if action_name == "walk_side":
		walk_dir = -1.0 if rng.randf() < 0.5 else 1.0

	match action_name:
		"idle": action_dur = rng.randf_range(7.0, 12.0)
		"wave_greet": action_dur = 2.4
		"dance": action_dur = rng.randf_range(7.0, 12.0)
		"music_sway": action_dur = rng.randf_range(6.0, 10.0)
		"jump_cheer": action_dur = 2.6
		"touch_glass": action_dur = rng.randf_range(3.5, 5.5)
		"knock_glass": action_dur = 2.6
		"clap_summon": action_dur = 2.4
		"walk_side": action_dur = rng.randf_range(2.2, 4.0)
		"talk_gentle", "talk_nod": action_dur = rng.randf_range(3.5, 5.5)
		_: action_dur = rng.randf_range(4.5, 7.5)

func is_moving() -> bool:
	return swap_state != "" or action_name in [
		"wave_greet", "music_sway", "dance", "jump_cheer", "talk_gentle",
		"touch_glass", "knock_glass", "clap_summon", "walk_side", "headpat", "cheek_poke", "tickle"
	]

func set_music_playing(playing: bool) -> void:
	if playing == music_playing:
		return
	music_playing = playing
	if music_playing and not pose_locked and active_mood not in ["angry", "sad"]:
		action_name = "dance"
		action_t = 0.0
		action_dur = rng.randf_range(8.0, 13.0)
	elif not music_playing and action_name in ["music_sway", "dance"]:
		_pick_action(false)

func needs_window_walk() -> bool:
	return action_name == "walk_side" and walk_dir != 0.0

func stop_walking() -> void:
	walk_dir = 0.0

func notify_at_edge() -> void:
	walk_dir *= -1.0

func recall_from_wander() -> bool:
	return false

func trigger_tap_react(rel_pos := Vector2(0.5, 0.5)) -> String:
	var picks: Array = []
	if rel_pos.y < 0.38:
		picks = [
			["headpat", "happy", "Hehe, enak banget dielus kepalanya!", "cheeky"],
			["headpat", "relaxed", "Ehehe, lagi dong elusnya~", "wink_l"],
			["headpat", "happy", "Yey, aku anak pintar ya makanya dielus!", "wink_r"],
		]
	elif rel_pos.y < 0.56:
		picks = [
			["cheek_poke", "surprised", "Ih, pipiku dicolek! Geli tau!", "wink_l"],
			["cheek_poke", "shy", "Eeh jangan pencet-pencet pipiku dong!", "cheeky"],
			["touch_glass", "happy", "Hehe, tangan kamu dingin ya di kaca!", "wink_r"],
		]
	else:
		picks = [
			["tickle", "happy", "Aaa geli! Jangan digelitikin dong!", "cheeky"],
			["jump_cheer", "happy", "Wih, ayo main yuk! Mau ngapain nih?", "wink_l"],
			["wave_greet", "happy", "Halo! Aku di dalem layar nih!", "wink_r"],
			["dance", "happy", "Yey! Liat nih aku joget!", "cheeky"],
		]
	var c: Array = picks[rng.randi() % picks.size()]
	set_mood(c[1])
	react_timer = 2.4
	action_name = c[0]
	action_t = 0.0
	action_dur = 3.2 if c[0] == "dance" else 2.5
	walk_dir = 0.0
	_trigger_micro(c[3], 1.2)
	return c[2]

func _trigger_micro(kind: String, dur: float) -> void:
	micro_expr = kind
	micro_t = 0.0
	micro_dur = dur

func start_outfit_swap(res_path: String) -> void:
	if swap_state != "" or _parent == null or _cam == null:
		return
	pending_model_path = res_path
	swap_state = "leaving"
	swap_t = 0.0

static var _vrm_ext_registered := false

func load_model(parent: Node3D, cam: Camera3D, res_path: String) -> bool:
	_parent = parent
	_cam = cam
	if root != null:
		root.queue_free()
		root = null
	skeleton = null
	head_bone = -1
	bone_ids.clear()
	bone_rest.clear()
	bone_inv_rest.clear()
	finger_groups = {"L": {}, "R": {}}
	for k in blend_targets.keys():
		blend_targets[k] = []
		last_blend[k] = 0.0

	var packed: PackedScene = null
	if ResourceLoader.exists(res_path):
		packed = ResourceLoader.load(res_path) as PackedScene
	if packed:
		root = packed.instantiate()
	else:
		var gltf := GLTFDocument.new()
		var state := GLTFState.new()
		if res_path.ends_with(".vrm") and not _vrm_ext_registered:
			var ext_script = load("res://addons/vrm/vrm_extension.gd")
			GLTFDocument.register_gltf_document_extension(ext_script.new(), true)
			_vrm_ext_registered = true
		if gltf.append_from_file(ProjectSettings.globalize_path(res_path), state) != OK:
			return false
		root = gltf.generate_scene(state)

	parent.add_child(root)
	_find_rig(root)
	_cache_bone_rests()
	rng.randomize()
	_pick_action(false)
	Callable(self, "frame_camera").call_deferred(cam)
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
		if swap_state == "":
			base_x = root.position.x
			base_y = root.position.y
		var center := aabb.get_center()
		var dist := aabb.size.y * 2.55
		var focus_y := aabb.position.y + aabb.size.y * 0.58
		var cx := center.x - root.position.x + base_x
		var cy := focus_y - root.position.y + base_y
		var cz := center.z - root.position.z
		cam.fov = 30.0
		cam.near = max(0.01, dist * 0.02)
		cam.far = max(100.0, dist * 20.0)
		cam.position = Vector3(cx, cy, cz + dist)
		cam.look_at(Vector3(cx, cy, cz))

func set_cover_mode(enabled: bool) -> void:
	if cover_mode == enabled:
		return
	cover_mode = enabled
	if cover_mode:
		_pick_action(false)

func set_tease_mode(enabled: bool) -> void:
	tease_mode = enabled
	if tease_mode and not cover_mode:
		_pick_action(false)

func trigger_pose(pose_name: String, dur := 3.5) -> void:
	action_name = pose_name
	action_t = 0.0
	action_dur = dur
	pose_locked = true
	_sfx_stage = 0
	walk_dir = 1.0 if pose_name == "walk_side" else 0.0

func set_mood(mood: String) -> void:
	if mood in ["shy", "blush"]:
		active_mood = "shy"
	elif mood in ["tease", "flirt"]:
		active_mood = "tease"
	elif mood in ["aggressive", "aggro", "dominant"]:
		active_mood = "aggressive"
	elif blend_targets.has(mood):
		active_mood = mood

func trigger_reaction(duration := 1.5, mood := "happy") -> void:
	set_mood(mood)
	react_timer = max(react_timer, duration)
	if not pose_locked:
		_pick_action(true)

func update(delta: float, viewport: Viewport, is_playing: bool) -> void:
	t += delta
	if react_timer > 0.0:
		react_timer = max(0.0, react_timer - delta)
	var talking := is_playing or react_timer > 0.0
	if talking and not pose_locked and action_name in ["idle", "idle_sway", "music_sway"]:
		_pick_action(true)
	action_t += delta
	if action_t >= action_dur:
		_pick_action(talking)

	var target_x := base_x
	var target_y := base_y + sin(t * 1.45) * model_height * 0.002
	var target_z := 0.0
	var target_yaw := sin(t * 0.45) * (0.025 if talking else 0.012)
	if action_name == "touch_glass":
		target_z = model_height * 0.40
	elif action_name == "knock_glass":
		target_z = model_height * 0.36
	elif action_name == "headpat":
		target_z = model_height * 0.14
	elif action_name == "clap_summon":
		var p := clampf(action_t / maxf(action_dur, 0.01), 0.0, 1.0)
		var hop1 := sin(clampf((p - 0.20) / 0.16, 0.0, 1.0) * PI)
		var hop2 := sin(clampf((p - 0.50) / 0.16, 0.0, 1.0) * PI)
		var tada := sin(clampf((p - 0.72) / 0.28, 0.0, 1.0) * PI)
		target_y = base_y + (hop1 * 0.010 + hop2 * 0.014 + tada * 0.018) * model_height
		target_yaw = (hop1 - hop2) * 0.05
	elif action_name == "walk_side":
		target_y = base_y + absf(sin(t * 8.5)) * model_height * 0.014
		target_yaw = 0.45 if walk_dir > 0.0 else -0.45
	elif action_name == "dance":
		var beat := sin(t * 6.4)
		target_x = base_x + sin(t * 3.2) * model_height * 0.055
		target_y = base_y + absf(beat) * model_height * 0.028
		target_yaw = sin(t * 3.2) * 0.18
	elif action_name == "jump_cheer":
		target_y = base_y + maxf(0.0, sin(t * 7.8)) * model_height * 0.055
		target_yaw = sin(t * 3.9) * 0.08
	if swap_state == "leaving":
		swap_t += delta
		target_x = base_x + model_height * 1.3
		target_y = base_y + absf(sin(t * 9.0)) * model_height * 0.012
		target_yaw = 1.4
		if swap_t >= 0.75:
			var next_path := pending_model_path
			pending_model_path = ""
			if load_model(_parent, _cam, next_path) and root:
				root.position.x = base_x + model_height * 1.3
				root.rotation.y = -1.4
			swap_state = "entering"
			swap_t = 0.0
	elif swap_state == "entering":
		swap_t += delta
		target_x = base_x
		target_y = base_y + absf(sin(t * 9.0)) * model_height * 0.012
		target_yaw = 0.0
		if swap_t >= 0.75:
			swap_state = ""
			swap_t = 0.0
	elif action_name == "music_sway":
		target_y = base_y + absf(sin(t * 3.4)) * model_height * 0.006
		target_yaw = sin(t * 1.7) * 0.055

	if root:
		root.position.x = lerpf(root.position.x, target_x, min(1.0, delta * 5.0))
		root.position.y = lerpf(root.position.y, target_y, min(1.0, delta * 5.0))
		root.position.z = lerpf(root.position.z, target_z, min(1.0, delta * 5.0))
		root.rotation.y = lerpf(root.rotation.y, target_yaw, min(1.0, delta * 4.0))

	if skeleton:
		var fast_pose := action_name in ["clap_summon", "dance", "jump_cheer", "knock_glass"]
		var dt_core: float = min(1.0, delta * (5.2 if fast_pose else 3.0))
		var dt_arm: float = min(1.0, delta * (11.0 if action_name == "clap_summon" else (5.2 if fast_pose else 2.6)))
		var dt_head: float = min(1.0, delta * (5.5 if fast_pose else 4.2))
		var g_mouse := Vector2(DisplayServer.mouse_get_position())
		var win_pos := Vector2(DisplayServer.window_get_position())
		var vs := viewport.get_visible_rect().size
		var scr := Vector2(DisplayServer.screen_get_size(0))
		var head_pos := win_pos + Vector2(vs.x * 0.5, vs.y * 0.32)
		var nx := clampf((g_mouse.x - head_pos.x) / max(scr.x * 0.75, 1.0), -1.0, 1.0)
		var ny := clampf((g_mouse.y - head_pos.y) / max(scr.y * 0.75, 1.0), -1.0, 1.0)

		# Calm natural breathing & very subtle weight shift
		var breath := sin(t * 1.45) * 0.014
		var hip_roll := sin(t * 0.55) * 0.012
		var hip_yaw := sin(t * 0.42 + 0.7) * 0.015
		var c_pitch := 0.0
		var c_roll := sin(t * 0.55 + 0.5) * 0.010
		var h_pitch := 0.0
		var h_yaw_off := 0.0
		var h_tilt := sin(t * 0.6 + 0.9) * 0.022
		if micro_expr == "wink_l":
			h_tilt += 0.07
		elif micro_expr == "wink_r":
			h_tilt -= 0.07
		elif micro_expr == "cheeky":
			h_tilt += 0.08
			h_pitch -= 0.03

		# Default relaxed arms neatly at sides: [down, fwd, twist, elbow, wrist, hand_shape]
		var la := [1.18, 0.06, 0.05, 0.22, 0.04, "relaxed"]
		var ra := [1.18, 0.06, 0.05, 0.22, 0.04, "relaxed"]
		var legs_pose := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
		var w1 := sin(t * 1.4)
		var w2 := cos(t * 1.1)

		match action_name:
			"idle":
				pass
			"idle_sway":
				hip_roll = sin(t * 0.85) * 0.022
				c_roll = -hip_roll * 0.6
			"head_tilt":
				h_tilt = 0.11
				c_pitch = 0.02
			"hands_front":
				c_pitch = 0.02
				la = [1.08, 0.28, 0.16, 0.62, 0.08, "relaxed"]
				ra = [1.08, 0.28, 0.16, 0.62, 0.08, "relaxed"]
			"talk_nod":
				h_pitch = sin(t * 3.0) * 0.035
				la = [1.14, 0.12, 0.08, 0.34, 0.05, "relaxed"]
				ra = [1.14, 0.12, 0.08, 0.34, 0.05, "relaxed"]
			"talk_gentle":
				var g1 := sin(t * 2.2) * 0.05
				h_tilt = g1
				la = [1.10, 0.16, 0.10, 0.38, 0.05, "relaxed"]
				ra = [0.96 + g1, 0.30, 0.35, 0.72 + g1 * 1.5, -0.06, "open"]
			"wave_greet":
				var wav := sin(t * 4.5) * 0.14
				h_tilt = 0.08
				la = [1.14, 0.08, 0.05, 0.26, 0.04, "relaxed"]
				ra = [0.35, 0.32, 0.95, 1.10 + wav * 0.4, -0.08 + wav * 0.6, "open"]
			"music_sway":
				var sw := sin(t * 2.4)
				var b2 := absf(sin(t * 4.8))
				hip_roll = sw * 0.065
				c_roll = sw * 0.055
				h_tilt = sw * 0.11
				h_pitch = b2 * 0.05
				la = [0.85 + sw * 0.20, 0.26, 0.25, 0.72 + b2 * 0.22, -0.05, "open"]
				ra = [0.85 - sw * 0.20, 0.26, 0.25, 0.72 + b2 * 0.22, -0.05, "open"]
			"dance":
				var b1 := sin(t * 3.2)
				var b2 := sin(t * 6.4)
				var step := maxf(0.0, b2)
				hip_roll = b1 * 0.11
				hip_yaw = b1 * 0.14
				c_roll = -b1 * 0.07
				c_pitch = 0.04 + absf(b2) * 0.03
				h_tilt = b1 * 0.16
				h_pitch = absf(b2) * 0.07 - 0.03
				la = [0.20 + b1 * 0.48, 0.36, 0.65, 0.85 + b2 * 0.35, -0.10 + b2 * 0.18, "peace"]
				ra = [0.20 - b1 * 0.48, 0.36, 0.65, 0.85 - b2 * 0.35, -0.10 - b2 * 0.18, "open"]
				legs_pose = [step * 0.22, (1.0 - step) * 0.22, step * 0.35, (1.0 - step) * 0.35, 0.0, 0.0]
			"jump_cheer":
				var jp := maxf(0.0, sin(t * 7.8))
				c_pitch = -0.05
				h_pitch = -0.06
				h_tilt = sin(t * 3.9) * 0.10
				la = [-0.45 + jp * 0.15, 0.22, 0.85, 0.45, -0.05, "open"]
				ra = [-0.45 + jp * 0.15, 0.22, 0.85, 0.45, -0.05, "open"]
				legs_pose = [jp * 0.24, jp * 0.24, jp * 0.42, jp * 0.42, 0.0, 0.0]
			"touch_glass":
				c_pitch = 0.09
				h_pitch = -0.04
				h_tilt = sin(t * 1.6) * 0.12
				la = [0.45, 0.92, 0.40, 0.42, -0.25, "open"]
				ra = [0.45, 0.92, 0.40, 0.42, -0.25, "open"]
			"knock_glass":
				var kn := sin(t * 14.0) * 0.22
				if _sfx_stage == 0 and action_t >= 0.22:
					_sfx_stage = 1
					_pending_sfx = "knock"
				elif _sfx_stage == 1 and action_t >= 0.67:
					_sfx_stage = 2
					_pending_sfx = "knock"
				elif _sfx_stage == 2 and action_t >= 1.12:
					_sfx_stage = 3
					_pending_sfx = "knock"
				c_pitch = 0.08
				h_pitch = -0.04
				h_tilt = 0.10
				la = [1.08, 0.14, 0.08, 0.36, 0.04, "relaxed"]
				ra = [0.42, 0.95 + kn, 0.55, 0.75 - kn * 1.4, 0.10, "fist"]
			"clap_summon":
				var p := clampf(action_t / maxf(action_dur, 0.01), 0.0, 1.0)
				if _sfx_stage == 0 and p >= 0.27:
					_sfx_stage = 1
					_pending_sfx = "clap"
				elif _sfx_stage == 1 and p >= 0.56:
					_sfx_stage = 2
					_pending_sfx = "clap"
				# Two clear, deliberate chest-level claps (peaks at p=0.28 and p=0.57), then open "ta-da!"
				var c1 := sin(clampf((p - 0.14) / 0.28, 0.0, 1.0) * PI)
				var c2 := sin(clampf((p - 0.43) / 0.28, 0.0, 1.0) * PI)
				var clap := pow(maxf(c1, c2), 0.75)
				var reveal := smoothstep(0.72, 0.92, p)
				hip_roll = (c1 - c2) * 0.035
				c_pitch = 0.04 * clap - 0.04 * reveal
				h_pitch = 0.04 * clap - 0.05 * reveal
				h_tilt = (c1 - c2) * 0.07 + reveal * 0.10
				if p < 0.72:
					var arm_down := lerpf(0.96, 1.00, clap)
					var arm_fwd := lerpf(0.72, 1.16, clap)
					var arm_elb := lerpf(0.92, 1.62, clap)
					var arm_wr := lerpf(0.05, -0.18, clap)
					la = [arm_down, arm_fwd, -0.06, arm_elb, arm_wr, "open"]
					ra = [arm_down, arm_fwd, -0.06, arm_elb, arm_wr, "open"]
				else:
					var arm_down := lerpf(0.96, 0.50, reveal)
					var arm_fwd := lerpf(0.72, 0.22, reveal)
					var arm_tw := lerpf(-0.06, 0.72, reveal)
					var arm_elb := lerpf(0.92, 0.52, reveal)
					la = [arm_down, arm_fwd, arm_tw, arm_elb, -0.08, "open"]
					ra = [arm_down, arm_fwd, arm_tw, arm_elb, -0.08, "open"]
			"walk_side":
				var st := sin(t * 8.5)
				hip_roll = st * 0.05
				c_pitch = 0.03
				h_tilt = st * 0.04
				la = [1.08, st * 0.32, 0.08, 0.35 + maxf(0.0, st) * 0.25, 0.04, "relaxed"]
				ra = [1.08, -st * 0.32, 0.08, 0.35 + maxf(0.0, -st) * 0.25, 0.04, "relaxed"]
				legs_pose = [st * 0.30, -st * 0.30, maxf(0.0, st) * 0.45, maxf(0.0, -st) * 0.45, 0.0, 0.0]
			"headpat":
				c_pitch = 0.04
				h_pitch = -0.08 + sin(t * 4.0) * 0.03
				h_tilt = 0.14 + sin(t * 2.5) * 0.05
				la = [1.02, 0.24, 0.18, 0.75, 0.08, "soft_cup"]
				ra = [1.02, 0.24, 0.18, 0.75, 0.08, "soft_cup"]
			"cheek_poke":
				c_pitch = 0.04
				h_tilt = -0.16
				h_yaw_off = 0.10
				la = [0.68, 0.42, 0.55, 1.32, 0.10, "open"]
				ra = [1.10, 0.16, 0.10, 0.40, 0.05, "relaxed"]
			"tickle":
				var sq := sin(t * 11.0)
				hip_roll = sq * 0.09
				c_roll = -sq * 0.08
				h_tilt = sq * 0.14
				la = [0.75, 0.45, 0.35, 1.15 + sq * 0.20, 0.08, "open"]
				ra = [0.75, 0.45, 0.35, 1.15 - sq * 0.20, 0.08, "open"]
			"idle_pout":
				h_yaw_off = -0.14
				h_tilt = -0.06
				c_pitch = 0.03
			"idle_shy":
				c_pitch = 0.04
				h_pitch = 0.05
				h_tilt = -0.07
				la = [1.10, 0.24, 0.14, 0.54, 0.08, "relaxed"]
				ra = [1.10, 0.24, 0.14, 0.54, 0.08, "relaxed"]
			"shy_cover":
				c_pitch = 0.08
				h_pitch = 0.10
				h_tilt = -0.10
				h_yaw_off = 0.10
				la = [0.75, 0.70, 0.20, 1.55, 0.25, "open"]
				ra = [1.25, 0.45, -0.15, 0.95, 0.10, "open"]
			"tease_kiss":
				c_pitch = 0.10
				h_pitch = -0.05
				h_tilt = 0.06
				la = [1.05, 0.35, 0.15, 0.85, 0.10, "soft_cup"]
				ra = [1.05, 0.35, 0.15, 0.85, 0.10, "soft_cup"]
			"tease_lean":
				c_pitch = 0.12
				h_pitch = -0.08
				h_tilt = -0.08
				la = [1.10, 0.25, 0.12, 0.55, 0.08, "open"]
				ra = [1.10, 0.25, 0.12, 0.55, 0.08, "open"]
			"tease_show":
				c_pitch = -0.05
				h_pitch = 0.04
				h_tilt = 0.08
				la = [1.20, -0.25, 0.45, 0.40, -0.15, "open"]
				ra = [1.20, -0.25, 0.45, 0.40, -0.15, "open"]
			"tease_armpit":
				c_pitch = -0.04
				h_pitch = 0.03
				h_tilt = 0.06
				la = [-0.85, 0.25, 0.45, 1.65, 0.0, "open"]
				ra = [-0.85, 0.25, 0.45, 1.65, 0.0, "open"]
			"tease_crotch":
				c_pitch = -0.10
				h_pitch = 0.08
				h_tilt = -0.06
				la = [1.15, -0.15, 0.35, 0.50, -0.10, "open"]
				ra = [1.15, -0.15, 0.35, 0.50, -0.10, "open"]
				legs_pose = [0.15, 0.0, 0.28, 0.0, 0.0, 0.0]
			"aggro_pin":
				c_pitch = 0.14
				h_pitch = -0.10
				h_tilt = 0.05
				la = [0.65, 0.85, 0.25, 0.35, 0.15, "open"]
				ra = [0.65, 0.85, 0.25, 0.35, 0.15, "open"]

		_look_bone("Hips", hip_yaw, 0.0, hip_roll, dt_core)
		_look_bone("Spine", nx * 0.04 - hip_yaw * 0.35, breath * 0.6, -hip_roll * 0.5 - c_roll * 0.3, dt_core)
		_look_bone("UpperChest", nx * 0.08 - hip_yaw * 0.25, breath + ny * 0.04 + c_pitch, c_roll - hip_roll * 0.25, dt_core)
		_look_bone("Neck", nx * 0.10 + h_yaw_off * 0.4, ny * 0.06 + h_pitch * 0.5, c_roll * 0.4, dt_head)
		_pose_legs(legs_pose, dt_core)

		var micro := 0.020 if talking else 0.008
		_pose_arm("L", 1.0, la, w1 * micro, w2 * micro, dt_arm)
		_pose_arm("R", -1.0, ra, w2 * micro, w1 * micro, dt_arm)

		var head_nod := sin(t * 3.2) * 0.025 if talking else 0.0
		if head_bone != -1 and bone_rest.has(head_bone):
			_look_bone_idx(head_bone, nx * 0.22 + h_yaw_off, ny * 0.14 + h_pitch + head_nod, h_tilt, dt_head)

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

	_set_blend("mouth", maxf(v_a, cheeky_w * 0.45), delta * 18.0)
	_set_blend("mth_i", v_i, delta * 18.0)
	var kiss_w := 0.65 if action_name == "tease_kiss" else 0.0
	_set_blend("mth_u", maxf(v_u, maxf(pout_w * 0.65, kiss_w)), delta * 14.0)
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
		var c: float = curls[fi]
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
