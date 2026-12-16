class_name AvatarController
extends RefCounted

const AvatarPoses := preload("res://scripts/avatar/avatar_poses.gd")
const AvatarFace := preload("res://scripts/avatar/avatar_face.gd")
const _FINGER_NAMES := ["Index", "Middle", "Ring", "Little", "Thumb"]

var root: Node3D
var skeleton: Skeleton3D
var head_bone := -1
var bone_ids := {}
var bone_rest := {}
var bone_inv_rest := {}
var finger_groups := {"L": {}, "R": {}}
var _last_hand_shape := {"L": "", "R": ""}
var _hand_settle := {"L": 0, "R": 0}
var face := AvatarFace.new()
var model_height := 1.6
var base_x := 0.0
var base_y := 0.0
var t := 0.0
var react_timer := 0.0
var active_mood := "happy"
var action_name := "idle"
var action_t := 0.0
var action_dur := 10.0
var pose_locked := false
var walk_dir := 0.0
var _sfx_stage := 0
var _pending_sfx := ""
var music_playing := false
var swap_state := ""
var swap_t := 0.0
var pending_model_path := ""
var _swap_threaded := false
var _parent: Node3D
var _cam: Camera3D
var rng := RandomNumberGenerator.new()
var _pose_st := {
	"hip_roll": 0.0, "hip_yaw": 0.0, "c_pitch": 0.0, "c_roll": 0.0,
	"h_pitch": 0.0, "h_yaw_off": 0.0, "h_tilt": 0.0,
	"la": [1.18, 0.06, 0.05, 0.22, 0.04, "relaxed"],
	"ra": [1.18, 0.06, 0.05, 0.22, 0.04, "relaxed"],
	"legs": [0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
	"sfx_stage": 0, "sfx": "",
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

	if active_mood == "angry":
		pool = ["arms_cross", "idle_pout", "knock_glass", "idle"]
	elif active_mood == "shy":
		pool = ["shy_cover", "idle_shy", "bow_sorry"]
	elif active_mood == "sad":
		pool = ["bow_sorry", "idle_shy", "touch_glass", "idle"]
	elif talking:
		pool = ["talk_nod", "talk_gentle", "hands_front", "point_up", "wave_greet", "salute", "jump_cheer"]
	elif music_playing:
		pool = ["dance", "dance", "music_sway", "jump_cheer"]
	else:
		pool = ["idle", "idle", "hands_front", "head_tilt", "idle_sway", "stretch", "sit_swing", "sleepy_nod", "think", "touch_glass", "walk_side"]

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
	return swap_state != "" or action_name.begins_with("selfie_") or action_name in [
		"wave_greet", "music_sway", "dance", "jump_cheer", "talk_gentle",
		"touch_glass", "knock_glass", "clap_summon", "walk_side", "headpat", "cheek_poke", "tickle",
		"stretch", "sleepy_nod", "sit_swing", "salute", "point_up", "bow_sorry"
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
	face.trigger_micro(c[3], 1.2)
	return c[2]

func start_outfit_swap(res_path: String) -> void:
	if swap_state != "" or _parent == null or _cam == null:
		return
	pending_model_path = res_path
	_swap_threaded = ResourceLoader.exists(res_path) and ResourceLoader.load_threaded_request(res_path) == OK
	swap_state = "leaving"
	swap_t = 0.0

static var _vrm_ext_registered := false

func load_model(parent: Node3D, cam: Camera3D, res_path: String, preloaded: PackedScene = null, skip_res_load := false) -> bool:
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
	face.reset()

	var packed: PackedScene = preloaded
	if packed == null and not skip_res_load and ResourceLoader.exists(res_path):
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

func trigger_pose(pose_name: String, dur := 3.5) -> void:
	action_name = pose_name
	action_t = 0.0
	action_dur = dur
	pose_locked = true
	_sfx_stage = 0
	walk_dir = 1.0 if pose_name == "walk_side" else 0.0

func trigger_selfie_pose(dur := 2.8) -> String:
	var poses := ["selfie_peace", "selfie_double_peace", "selfie_cheek", "selfie_wink_wave"]
	var exprs := ["wink_l", "wink_r", "cheeky"]
	var p: String = poses[rng.randi() % poses.size()]
	set_mood("happy")
	trigger_pose(p, dur)
	face.trigger_micro(exprs[rng.randi() % exprs.size()], dur)
	return p

func set_mood(mood: String) -> void:
	if mood in ["shy", "tease"]:
		active_mood = mood
	elif mood == "cute":
		active_mood = "happy"
	elif mood in ["plead", "scared"]:
		active_mood = "sad"
	elif mood in ["sleepy", "whisper", "flat"]:
		active_mood = "relaxed"
	elif mood in ["serious", "cynical"]:
		active_mood = "angry"
	elif face.has_mood(mood):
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

	_update_root_transform(delta, talking)
	if skeleton:
		_update_skeleton(delta, viewport, talking)
	face.update(delta, t, active_mood, action_name, react_timer, is_playing, rng)

func _update_root_transform(delta: float, talking: bool) -> void:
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
	elif action_name.begins_with("selfie_"):
		target_z = model_height * 0.72
		target_y = base_y - model_height * 0.15
		target_yaw = 0.06 if action_name in ["selfie_peace", "selfie_cheek"] else -0.06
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
	elif action_name == "sit_swing":
		target_y = base_y - model_height * 0.08
	elif action_name == "bow_sorry":
		target_z = model_height * 0.05
	if swap_state == "leaving":
		swap_t += delta
		target_x = base_x + model_height * 1.3
		target_y = base_y + absf(sin(t * 9.0)) * model_height * 0.012
		target_yaw = 1.4
		if swap_t >= 0.75:
			var ready := true
			var preloaded: PackedScene = null
			var tried_threaded := _swap_threaded
			if _swap_threaded:
				var st_load := ResourceLoader.load_threaded_get_status(pending_model_path)
				if st_load == ResourceLoader.THREAD_LOAD_IN_PROGRESS and swap_t < 8.0:
					ready = false
				else:
					if st_load == ResourceLoader.THREAD_LOAD_LOADED:
						preloaded = ResourceLoader.load_threaded_get(pending_model_path) as PackedScene
					_swap_threaded = false
			if ready:
				var next_path := pending_model_path
				pending_model_path = ""
				if load_model(_parent, _cam, next_path, preloaded, tried_threaded and preloaded == null) and root:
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
		var root_dt: float = min(1.0, delta * (10.0 if action_name.begins_with("selfie_") else 5.0))
		root.position.x = lerpf(root.position.x, target_x, root_dt)
		root.position.y = lerpf(root.position.y, target_y, root_dt)
		root.position.z = lerpf(root.position.z, target_z, root_dt)
		root.rotation.y = lerpf(root.rotation.y, target_yaw, min(1.0, delta * 5.0))

func _update_skeleton(delta: float, viewport: Viewport, talking: bool) -> void:
	var fast_pose := action_name.begins_with("selfie_") or action_name in ["clap_summon", "dance", "jump_cheer", "knock_glass"]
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

	var breath := sin(t * 1.45) * 0.014
	var h_tilt := sin(t * 0.6 + 0.9) * 0.022
	var h_pitch := 0.0
	if face.micro_expr == "wink_l":
		h_tilt += 0.07
	elif face.micro_expr == "wink_r":
		h_tilt -= 0.07
	elif face.micro_expr == "cheeky":
		h_tilt += 0.08
		h_pitch -= 0.03

	var st := _pose_st
	st["hip_roll"] = sin(t * 0.55) * 0.012
	st["hip_yaw"] = sin(t * 0.42 + 0.7) * 0.015
	st["c_pitch"] = 0.0
	st["c_roll"] = sin(t * 0.55 + 0.5) * 0.010
	st["h_pitch"] = h_pitch
	st["h_yaw_off"] = 0.0
	st["h_tilt"] = h_tilt
	st["la"] = [1.18, 0.06, 0.05, 0.22, 0.04, "relaxed"]
	st["ra"] = [1.18, 0.06, 0.05, 0.22, 0.04, "relaxed"]
	st["legs"] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	st["sfx_stage"] = _sfx_stage
	st["sfx"] = ""
	AvatarPoses.apply_pose(action_name, t, action_t, action_dur, st)
	_sfx_stage = st["sfx_stage"]
	if st["sfx"] != "":
		_pending_sfx = st["sfx"]

	var hip_roll: float = st["hip_roll"]
	var hip_yaw: float = st["hip_yaw"]
	var c_pitch: float = st["c_pitch"]
	var c_roll: float = st["c_roll"]
	var h_yaw_off: float = st["h_yaw_off"]
	_look_bone("Hips", hip_yaw, 0.0, hip_roll, dt_core)
	_look_bone("Spine", nx * 0.04 - hip_yaw * 0.35, breath * 0.6, -hip_roll * 0.5 - c_roll * 0.3, dt_core)
	_look_bone("UpperChest", nx * 0.08 - hip_yaw * 0.25, breath + ny * 0.04 + c_pitch, c_roll - hip_roll * 0.25, dt_core)
	_look_bone("Neck", nx * 0.10 + h_yaw_off * 0.4, ny * 0.06 + st["h_pitch"] * 0.5, c_roll * 0.4, dt_head)
	_pose_legs(st["legs"], dt_core)

	var w1 := sin(t * 1.4)
	var w2 := cos(t * 1.1)
	var micro := 0.020 if talking else 0.008
	_pose_arm("L", 1.0, st["la"], w1 * micro, w2 * micro, dt_arm)
	_pose_arm("R", -1.0, st["ra"], w2 * micro, w1 * micro, dt_arm)

	var head_nod := sin(t * 3.2) * 0.025 if talking else 0.0
	if head_bone != -1 and bone_rest.has(head_bone):
		_look_bone_idx(head_bone, nx * 0.22 + h_yaw_off, ny * 0.14 + st["h_pitch"] + head_nod, st["h_tilt"], dt_head)

func _find_rig(node: Node) -> void:
	if node is Skeleton3D and skeleton == null:
		skeleton = node as Skeleton3D
		for bname in ["Head", "head", "J_Bip_C_Head"]:
			var idx := skeleton.find_bone(bname)
			if idx != -1:
				head_bone = idx
				break
	if node is MeshInstance3D and node.get_blend_shape_count() > 0:
		face.register_mesh(node as MeshInstance3D)
	for c in node.get_children():
		_find_rig(c)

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

	# Per-finger hand shapes — skip once settled so we don't slerp 30 finger bones every frame
	if _last_hand_shape[side_key] != shape_name:
		_last_hand_shape[side_key] = shape_name
		_hand_settle[side_key] = 14
	if _hand_settle[side_key] > 0:
		_hand_settle[side_key] -= 1
		var curls: Array = AvatarPoses.HAND_SHAPES.get(shape_name, AvatarPoses.HAND_SHAPES["relaxed"])
		for fi in _FINGER_NAMES.size():
			var c: float = curls[fi]
			var axis := Vector3.UP if fi == 4 else Vector3.BACK
			var scale := 0.55 if fi == 4 else 1.0
			for b_idx in finger_groups[side_key][_FINGER_NAMES[fi]]:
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
