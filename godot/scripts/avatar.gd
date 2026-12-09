class_name AvatarController
extends RefCounted

var root: Node3D
var skeleton: Skeleton3D
var head_bone := -1
var bone_ids := {}
var bone_rest := {}
var bone_inv_rest := {}
var finger_groups := {"L": {}, "R": {}}
var blend_targets := {"blink": [], "happy": [], "sad": [], "angry": [], "surprised": [], "relaxed": [], "mouth": []}
var last_blend := {"blink": -1.0, "happy": -1.0, "sad": -1.0, "angry": -1.0, "surprised": -1.0, "relaxed": -1.0, "mouth": -1.0}
var model_height := 1.6
var base_y := 0.0
var t := 0.0
var react_timer := 0.0
var active_mood := "happy"
var blink_t := 0.0
var next_blink := 3.2
var action_name := "look_closer"
var action_t := 0.0
var action_dur := 4.0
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
		pool = ["look_closer", "chin_think", "scratch_cheek", "scratch_head", "shy_fidget", "hands_hips"]
		if late_night or active_mood == "relaxed":
			pool.append_array(["yawn", "stretch", "yawn"])

	var next_act := pool[rng.randi() % pool.size()]
	if next_act == action_name and pool.size() > 1:
		next_act = pool[(pool.find(next_act) + 1) % pool.size()]
	action_name = next_act
	match action_name:
		"yawn": action_dur = 3.2
		"stretch": action_dur = 3.6
		"scratch_head", "scratch_cheek": action_dur = 2.8
		"wave_greet", "peace_pose": action_dur = 2.6
		_: action_dur = rng.randf_range(2.6, 4.2) if talking else rng.randf_range(4.0, 6.5)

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
	action_t += delta
	if action_t >= action_dur:
		_pick_action(talking)
	var p_norm := clampf(action_t / max(action_dur, 0.1), 0.0, 1.0)
	var mood_speed := 0.65 if active_mood in ["sad", "relaxed"] else (1.15 if active_mood in ["happy", "surprised"] else 0.9)

	if root:
		var target_y := base_y + sin(t * 2.0 * mood_speed) * model_height * 0.004
		root.position.y = lerpf(root.position.y, target_y, min(1.0, delta * 6.0))
		var sway_amp := 0.045 if talking else 0.025
		root.rotation.y = lerpf(root.rotation.y, sin(t * 0.7 * mood_speed) * sway_amp, min(1.0, delta * 4.0))

	var yawn_mouth := 0.0
	var force_blink := 0.0

	if skeleton:
		var dt_w: float = min(1.0, delta * 4.5)
		var g_mouse := Vector2(DisplayServer.mouse_get_position())
		var win_pos := Vector2(DisplayServer.window_get_position())
		var vs := viewport.get_visible_rect().size
		var scr := Vector2(DisplayServer.screen_get_size(0))
		var head_pos := win_pos + Vector2(vs.x * 0.5, vs.y * 0.32)
		var nx := clampf((g_mouse.x - head_pos.x) / max(scr.x * 0.65, 1.0), -1.0, 1.0)
		var ny := clampf((g_mouse.y - head_pos.y) / max(scr.y * 0.65, 1.0), -1.0, 1.0)

		var breath := sin(t * 2.1 * mood_speed) * 0.025
		var c_pitch := 0.0
		var c_roll := sin(t * 1.3 * mood_speed) * 0.02
		var h_pitch := 0.0
		var h_yaw_off := 0.0
		var h_tilt := sin(t * 1.0) * 0.03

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

		_look_bone("UpperChest", nx * 0.10, breath + ny * 0.05 + c_pitch, c_roll, dt_w)
		_look_bone("Spine", nx * 0.05, breath * 0.6, -c_roll * 0.4, dt_w)
		_look_bone("Neck", nx * 0.12 + h_yaw_off * 0.4, ny * 0.08 + h_pitch * 0.5, c_roll * 0.5, dt_w)

		var micro := 0.05 if talking else 0.02
		_pose_arm("L", 1.0, la, w1 * micro, w2 * micro, dt_w)
		_pose_arm("R", -1.0, ra, w2 * micro, w1 * micro, dt_w)

		var head_nod := sin(t * 4.8 * mood_speed) * 0.04 if talking else 0.0
		if head_bone != -1 and bone_rest.has(head_bone):
			_look_bone_idx(head_bone, nx * 0.26 + h_yaw_off, ny * 0.18 + h_pitch + head_nod, h_tilt, dt_w)

	# Smooth natural blink (or sleepy squint during yawn/stretch)
	blink_t += delta
	var blink_val := 0.0
	if blink_t >= next_blink:
		var phase := (blink_t - next_blink) / 0.16
		if phase >= 1.0:
			blink_t = 0.0
			next_blink = 2.6 + fmod(t * 1.37, 2.8)
		else:
			blink_val = sin(phase * PI)
	_set_blend("blink", maxf(blink_val, force_blink))
	var idle_expr := 0.55 if active_mood in ["angry", "sad"] else (0.25 if active_mood == "happy" else 0.15)
	var expr_val := clampf(react_timer / 0.5, idle_expr, 1.0) if react_timer > 0.0 else (maxf(idle_expr, 0.45) if is_playing else idle_expr)
	for mood_key in ["happy", "sad", "angry", "surprised", "relaxed"]:
		_set_blend(mood_key, expr_val if mood_key == active_mood else 0.0)
	var talk_mouth := clampf(db_to_linear(AudioServer.get_bus_peak_volume_left_db(0, 0)) * 3.5, 0.0, 1.0) if is_playing else 0.0
	_set_blend("mouth", maxf(talk_mouth, yawn_mouth))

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
			["happy", ["happy", "joy", "Joy", "Fun", "Fcl_ALL_Joy"]],
			["sad", ["sad", "Sorrow", "Fcl_ALL_Sorrow"]],
			["angry", ["angry", "Angry", "Fcl_ALL_Angry"]],
			["surprised", ["Surprised", "surprised", "Fcl_ALL_Surprised"]],
			["relaxed", ["relaxed", "Fun", "Fcl_ALL_Fun"]],
			["mouth", ["aa", "A", "Fcl_MTH_A"]],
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
	for bname in ["UpperChest", "Spine", "Neck", "LeftShoulder", "RightShoulder", "LeftUpperArm", "RightUpperArm", "LeftLowerArm", "RightLowerArm", "LeftHand", "RightHand"]:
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

func _look_bone(bname: String, yaw: float, pitch: float, roll: float, weight := 1.0) -> void:
	if skeleton == null or not bone_ids.has(bname):
		return
	_look_bone_idx(bone_ids[bname], yaw, pitch, roll, weight)

func _look_bone_idx(idx: int, yaw: float, pitch: float, roll: float, weight := 1.0) -> void:
	var inv := skeleton.get_bone_global_rest(idx).basis.inverse()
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

func _set_blend(key: String, value: float) -> void:
	if absf(last_blend[key] - value) < 0.01:
		return
	last_blend[key] = value
	for pair in blend_targets[key]:
		(pair[0] as MeshInstance3D).set_blend_shape_value(pair[1], value)
