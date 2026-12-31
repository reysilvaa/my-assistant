class_name AvatarController
extends RefCounted

const AvatarPoses := preload("res://scripts/avatar/avatar_poses.gd")
const AvatarRig := preload("res://scripts/avatar/avatar_rig.gd")
const DancePoses := preload("res://scripts/avatar/poses/dances.gd")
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
var pose_loop := false
var walk_dir := 0.0
var _sfx_stage := 0
var _pending_sfx := ""
var music_playing := false
var music_vibe := "upbeat"
var _anim_t := 0.0
var _audio_rms := 0.0
var _audio_bass := 0.0
var _audio_bpm := 120.0
var _audio_beat := 0.0
var _audio_poll_t := 0.0
var _audio_polling := false
var _rest_foot_y := 0.0
var _rest_lf_pos := Vector3.ZERO
var _rest_rf_pos := Vector3.ZERO
var _rest_lf_basis := Basis.IDENTITY
var _rest_rf_basis := Basis.IDENTITY
var _skel_in_root := Transform3D.IDENTITY
var _leg_len_l := 0.58
var _leg_len_r := 0.58
var _fk_leg_q := {}
var _ik_blend := 1.0
var _rest_foot_ok := false
# ponytail: closed-loop self-tuner (no LLM/code-rewrite loop); persists to user://motion_tune.json
var _tune_ground_lerp := 24.0
var _tune_leg_lerp := 6.5
var _tune_t := 0.0
var _tune_y_err := 0.0
var _tune_xz_slide := 0.0
var _tune_n := 0
var _prev_foot_xz := Vector2.ZERO
var _prev_foot_ok := false
var swap_state := ""
var swap_t := 0.0
var pending_model_path := ""
var _swap_threaded := false
var _parent: Node3D
var _cam: Camera3D
var rng := RandomNumberGenerator.new()
var _pose_st := {
	"hip_roll": 0.0, "hip_yaw": 0.0, "hip_pitch": 0.0, "c_pitch": 0.0, "c_roll": 0.0,
	"sh_l": 0.0, "sh_r": 0.0,
	"h_pitch": 0.0, "h_yaw_off": 0.0, "h_tilt": 0.0,
	"la": [1.18, 0.06, 0.05, 0.22, 0.04, "relaxed"],
	"ra": [1.18, 0.06, 0.05, 0.22, 0.04, "relaxed"],
	"legs": [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
	"rx": 0.0, "ry": 0.0, "rz": 0.0, "ryaw": 0.0,
	"eyes": {}, "mouth": {}, "brows": {}, "sfx_stage": 0, "sfx": "",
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
		pool = ["arms=cross,head=away", "body=close,la=down,ra=knock,hr=fist,head=tilt_r,sfx=knock", "arms=hip,head=away", "idle"]
	elif active_mood == "shy":
		pool = ["la=cover,ra=front,head=down", "arms=front,head=tilt_l", "body=bow,arms=front"]
	elif active_mood == "sad":
		pool = ["body=bow,arms=front", "body=close,arms=glass,head=down", "idle"]
	elif talking:
		pool = DancePoses.TALK_POOL
	elif music_playing:
		pool = DancePoses.pool_for(music_vibe)
	else:
		pool = DancePoses.idle_pool()

	var bag_key := "mood_" + active_mood if (not talking and not music_playing and active_mood in ["angry", "sad"]) else ("talk" if talking else ("dance_" + music_vibe if music_playing else "idle"))
	var next_act := DancePoses.next_fair(bag_key, pool, rng)
	if music_playing and rng.randf() < 0.45 and not next_act.contains("mir="):
		next_act += ",mir=1"
	action_name = next_act
	walk_dir = 0.0
	if action_name.contains("body=walk"):
		walk_dir = -1.0 if rng.randf() < 0.5 else 1.0

	if action_name == "idle":
		action_dur = rng.randf_range(7.0, 12.0)
	elif action_name.contains("body=dance") or action_name.contains("body=sway"):
		action_dur = rng.randf_range(7.0, 12.0)
	elif action_name.contains("body=walk"):
		action_dur = rng.randf_range(2.2, 4.0)
	elif action_name.contains("sfx=") or action_name.contains("body=jump"):
		action_dur = 2.6
	else:
		action_dur = rng.randf_range(4.0, 7.0)

func is_moving() -> bool:
	return swap_state != "" or action_name != "idle"

func set_music_playing(playing: bool, vibe := "upbeat") -> void:
	if playing == music_playing and (not playing or vibe == music_vibe):
		return
	music_playing = playing
	if playing:
		music_vibe = vibe
	if music_playing and not pose_locked and active_mood not in ["angry", "sad"]:
		_pick_action(false)
	elif not music_playing and (action_name.contains("dance") or action_name.contains("sway") or action_name.contains("bounce")):
		_pick_action(false)

func needs_window_walk() -> bool:
	return action_name.contains("body=walk") and walk_dir != 0.0

func stop_walking() -> void:
	walk_dir = 0.0

func trigger_tap_react(rel_pos := Vector2(0.5, 0.5)) -> String:
	var picks: Array = []
	if rel_pos.y < 0.38:
		picks = [
			["body=shy_sway,arms=front,hand=soft_cup,head=tilt_r,eyes=joy,z=0.14", "happy", "Hehe, enak banget dielus kepalanya!", "cheeky"],
			["body=shy_sway,arms=front,hand=soft_cup,head=tilt_l,eyes=joy,z=0.14", "relaxed", "Ehehe, lagi dong elusnya~", "wink_l"],
			["body=shy_sway,arms=front,hand=soft_cup,head=tilt_r,eyes=joy,z=0.14", "happy", "Yey, aku anak pintar ya makanya dielus!", "wink_r"],
		]
	elif rel_pos.y < 0.56:
		picks = [
			["la=cheek,hl=open,ra=down,head=shy", "surprised", "Ih, pipiku dicolek! Geli tau!", "wink_l"],
			["la=cheek,hl=open,ra=down,head=shy,brows=worried", "shy", "Eeh jangan pencet-pencet pipiku dong!", "cheeky"],
			["body=close,arms=glass,hand=open,head=curious", "happy", "Hehe, tangan kamu dingin ya di kaca!", "wink_r"],
		]
	else:
		picks = [
			["body=tickle,arms=front,hand=open,mouth=grin", "happy", "Aaa geli! Jangan digelitikin dong!", "cheeky"],
			["body=jump,legs=hop,arms=up,hand=open,mouth=grin", "happy", "Wih, ayo main yuk! Mau ngapain nih?", "wink_l"],
			["body=weight_r,la=down,ra=wave,hr=open,head=tilt_r", "happy", "Halo! Aku di dalem layar nih!", "wink_r"],
			["body=dance,legs=step,la=wave,ra=up,hl=peace,hr=open", "happy", "Yey! Liat nih aku joget!", "cheeky"],
		]
	var c: Array = picks[rng.randi() % picks.size()]
	set_mood(c[1])
	react_timer = 2.4
	action_name = c[0]
	action_t = 0.0
	action_dur = 3.2 if c[0].contains("body=dance") else 2.5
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
		var dist := aabb.size.y * 3.2
		var focus_y := aabb.position.y + aabb.size.y * 0.62
		var cx := center.x - root.position.x + base_x
		var cy := focus_y - root.position.y + base_y
		var cz := center.z - root.position.z
		cam.fov = 30.0
		cam.near = max(0.01, dist * 0.02)
		cam.far = max(100.0, dist * 20.0)
		cam.position = Vector3(cx, cy, cz + dist)
		cam.look_at(Vector3(cx, cy, cz))

func trigger_pose(pose_name: String, dur := 3.5, loop := false) -> void:
	action_name = pose_name
	action_t = 0.0
	action_dur = dur
	pose_locked = true
	pose_loop = loop
	_sfx_stage = 0
	walk_dir = 1.0 if pose_name.contains("body=walk") else 0.0

func release_pose_loop() -> void:
	if pose_loop:
		pose_loop = false
		pose_locked = false

func trigger_selfie_pose(dur := 2.8) -> String:
	var poses := [
		"body=selfie,la=down,ra=peace,hr=peace,head=tilt_r",
		"body=selfie,arms=peace,hand=peace,head=tilt_l",
		"body=selfie,arms=cheek,hand=soft_cup,head=tilt_r",
		"body=selfie,la=front,ra=wave,hr=open,head=tilt_l",
	]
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
	if talking and not pose_locked and (action_name == "idle" or action_name.contains("body=sway")):
		_pick_action(true)
	action_t += delta
	if action_t >= action_dur:
		if pose_loop:
			action_t = fmod(action_t, maxf(action_dur, 0.25))
		else:
			_pick_action(talking)

	if skeleton:
		_update_skeleton(delta, viewport, talking)
	else:
		_update_root_transform(delta, talking, true)
	face.update(delta, t, active_mood, action_name, react_timer, is_playing, rng, _pose_st["eyes"], _pose_st["mouth"], _pose_st["brows"])

func _update_root_transform(delta: float, talking: bool, update_y := true) -> void:
	var target_x := base_x + float(_pose_st["rx"]) * model_height
	var target_y := base_y + sin(t * 1.45) * model_height * 0.002 + float(_pose_st["ry"]) * model_height
	var target_z := float(_pose_st["rz"]) * model_height
	var target_yaw := sin(t * 0.45) * (0.025 if talking else 0.012) + float(_pose_st["ryaw"])
	if action_name.contains("body=walk"):
		target_yaw = 0.45 if walk_dir > 0.0 else -0.45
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

	if root:
		var root_dt: float = min(1.0, delta * (10.0 if action_name.contains("selfie") else 5.0))
		root.position.x = lerpf(root.position.x, target_x, root_dt)
		if update_y:
			root.position.y = lerpf(root.position.y, target_y, root_dt)
		root.position.z = lerpf(root.position.z, target_z, root_dt)
		root.rotation.y = lerpf(root.rotation.y, target_yaw, min(1.0, delta * 5.0))

func _update_skeleton(delta: float, viewport: Viewport, talking: bool) -> void:
	var fast_pose := action_name.contains("selfie") or action_name.contains("clap") or action_name.contains("dance") or action_name.contains("jump") or action_name.contains("knock")
	var dt_core: float = min(1.0, delta * (5.2 if fast_pose else 3.0))
	var dt_arm: float = min(1.0, delta * (11.0 if action_name.contains("arms=clap") else (5.2 if fast_pose else 2.6)))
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
	st["legs"] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	st["sfx_stage"] = _sfx_stage
	st["sfx"] = ""
	var tempo_mul := clampf(_audio_bpm / 120.0, 0.82, 1.22) if (music_playing and _audio_rms > 0.04) else 1.0
	_anim_t += delta * tempo_mul
	_audio_beat = lerpf(_audio_beat, 0.0, minf(1.0, delta * 6.0))
	st["audio_rms"] = _audio_rms
	st["audio_bass"] = _audio_bass
	st["audio_beat"] = _audio_beat
	var eff_action := "body=walk,legs=walk,arms=down" if swap_state != "" else action_name
	AvatarPoses.apply_pose(eff_action, _anim_t, action_t, action_dur, st)
	_sfx_stage = st["sfx_stage"]
	if st["sfx"] != "":
		_pending_sfx = st["sfx"]

	var airborne := bool(st.get("airborne", false)) or swap_state != ""
	# Update root XZ & yaw BEFORE skeleton IK so world-space foot targets match rendered frame
	_update_root_transform(delta, talking, airborne)

	var hip_roll: float = st["hip_roll"]
	var hip_yaw: float = st["hip_yaw"]
	var c_pitch: float = st["c_pitch"]
	var c_roll: float = st["c_roll"]
	var h_yaw_off: float = st["h_yaw_off"]
	_look_bone("Hips", hip_yaw, float(st["hip_pitch"]), hip_roll, dt_core)
	_look_bone("Spine", nx * 0.04 - hip_yaw * 0.35, breath * 0.6, -hip_roll * 0.5 - c_roll * 0.3, dt_core)
	_look_bone("UpperChest", nx * 0.08 - hip_yaw * 0.25, breath + ny * 0.04 + c_pitch, c_roll - hip_roll * 0.25, dt_core)
	_look_bone("Neck", nx * 0.10 + h_yaw_off * 0.4, ny * 0.06 + st["h_pitch"] * 0.5, c_roll * 0.4, dt_head)
	if music_playing:
		_audio_poll_t += delta
		if _audio_poll_t >= 0.14 and not _audio_polling:
			_audio_poll_t = 0.0
			_audio_polling = true
			WorkerThreadPool.add_task(_poll_audio_http)
	else:
		_audio_rms = lerpf(_audio_rms, 0.0, minf(1.0, delta * 5.0))
		_audio_bass = lerpf(_audio_bass, 0.0, minf(1.0, delta * 6.0))
		_audio_beat = lerpf(_audio_beat, 0.0, minf(1.0, delta * 8.0))
	var dt_leg: float = min(1.0, delta * (maxf(7.5, _tune_leg_lerp) if fast_pose else _tune_leg_lerp))
	var leg_bnames := ["LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg", "LeftFoot", "RightFoot"]
	for bn in leg_bnames:
		if bone_ids.has(bn):
			var bi: int = bone_ids[bn]
			if _fk_leg_q.has(bi):
				skeleton.set_bone_pose_rotation(bi, _fk_leg_q[bi])
	_pose_legs(st["legs"], dt_leg)
	for bn in leg_bnames:
		if bone_ids.has(bn):
			var bi: int = bone_ids[bn]
			_fk_leg_q[bi] = skeleton.get_bone_pose_rotation(bi)

	# Floor grounding + twist-free 3D Foot IK
	if root and not airborne and bone_ids.has("LeftFoot") and bone_ids.has("RightFoot"):
		var lf: int = bone_ids["LeftFoot"]
		var rf: int = bone_ids["RightFoot"]
		var ids: Array = [lf, rf, bone_ids.get("LeftToes", lf), bone_ids.get("RightToes", rf)]
		if not _rest_foot_ok:
			_rest_foot_y = ids.map(func(i): return skeleton.get_bone_global_rest(i).origin.y).min()
			_rest_lf_pos = skeleton.get_bone_global_rest(lf).origin
			_rest_rf_pos = skeleton.get_bone_global_rest(rf).origin
			_rest_lf_basis = skeleton.get_bone_global_rest(lf).basis.orthonormalized()
			_rest_rf_basis = skeleton.get_bone_global_rest(rf).basis.orthonormalized()
			_skel_in_root = root.global_transform.affine_inverse() * skeleton.global_transform
			if bone_ids.has("LeftUpperLeg") and bone_ids.has("LeftLowerLeg"):
				var pu := skeleton.get_bone_global_rest(bone_ids["LeftUpperLeg"]).origin
				var pl := skeleton.get_bone_global_rest(bone_ids["LeftLowerLeg"]).origin
				_leg_len_l = pu.distance_to(pl) + pl.distance_to(_rest_lf_pos)
			if bone_ids.has("RightUpperLeg") and bone_ids.has("RightLowerLeg"):
				var pu2 := skeleton.get_bone_global_rest(bone_ids["RightUpperLeg"]).origin
				var pl2 := skeleton.get_bone_global_rest(bone_ids["RightLowerLeg"]).origin
				_leg_len_r = pu2.distance_to(pl2) + pl2.distance_to(_rest_rf_pos)
			_rest_foot_ok = true
		var sy := maxf(0.001, skeleton.global_transform.basis.get_scale().y)
		var fk_cur_y: float = ids.map(func(i): return skeleton.get_bone_global_pose(i).origin.y).min()
		var fk_drop := clampf((_rest_foot_y - fk_cur_y) * sy, -model_height * 0.45, model_height * 0.25)
		var want_ik := not needs_window_walk() and bool(st.get("ik_lock", true)) and bone_ids.has("LeftUpperLeg") and bone_ids.has("LeftLowerLeg") and bone_ids.has("RightUpperLeg") and bone_ids.has("RightLowerLeg")
		_ik_blend = lerpf(_ik_blend, 1.0 if want_ik else 0.0, minf(1.0, delta * 10.0))
		var desired_y := base_y + fk_drop
		var anchor_xf := Transform3D(Basis.IDENTITY, Vector3(root.position.x, base_y, root.position.z)) * _skel_in_root
		var w_lf := anchor_xf * _rest_lf_pos
		var w_rf := anchor_xf * _rest_rf_pos
		var lg_w := float(st.get("l_ground", 1.0))
		var rg_w := float(st.get("r_ground", 1.0))
		if _ik_blend > 0.01:
			var ik_y := minf(desired_y, base_y + minf(0.0, float(st["ry"]) * model_height))
			# Ensure pelvis drops enough when Hips rolls so raised leg keeps a natural 3D knee bend (never hyperextends)
			var dy_shift := ik_y - root.position.y
			if lg_w > 0.05:
				var wu_l := skeleton.global_transform * skeleton.get_bone_global_pose(bone_ids["LeftUpperLeg"]).origin + Vector3(0.0, dy_shift, 0.0)
				var reach_l := _leg_len_l * sy * 0.994
				var dxz_l := Vector2(wu_l.x - w_lf.x, wu_l.z - w_lf.z).length_squared()
				var max_h_l := sqrt(maxf(0.0001, reach_l * reach_l - dxz_l))
				if wu_l.y - w_lf.y > max_h_l:
					ik_y -= (wu_l.y - w_lf.y) - max_h_l
			if rg_w > 0.05:
				var dy_shift2 := ik_y - root.position.y
				var wu_r := skeleton.global_transform * skeleton.get_bone_global_pose(bone_ids["RightUpperLeg"]).origin + Vector3(0.0, dy_shift2, 0.0)
				var reach_r := _leg_len_r * sy * 0.994
				var dxz_r := Vector2(wu_r.x - w_rf.x, wu_r.z - w_rf.z).length_squared()
				var max_h_r := sqrt(maxf(0.0001, reach_r * reach_r - dxz_r))
				if wu_r.y - w_rf.y > max_h_r:
					ik_y -= (wu_r.y - w_rf.y) - max_h_r
			desired_y = lerpf(desired_y, ik_y, _ik_blend)
		root.position.y = lerpf(root.position.y, desired_y, minf(1.0, delta * _tune_ground_lerp))
		if _ik_blend > 0.01:
			var w_rest_lf_b := (anchor_xf.basis * _rest_lf_basis).orthonormalized()
			var w_rest_rf_b := (anchor_xf.basis * _rest_rf_basis).orthonormalized()
			var legs_arr: Array = st["legs"]
			var lfy: float = float(legs_arr[12]) if legs_arr.size() > 12 else 0.0
			var rfy: float = float(legs_arr[13]) if legs_arr.size() > 13 else 0.0
			# Solid floor contact: planted foot locks to w_lf/w_rf; lifting foot follows 3D FK arc but never sinks below floor
			var w_fk_l := skeleton.global_transform * skeleton.get_bone_global_pose(lf).origin
			var w_fk_r := skeleton.global_transform * skeleton.get_bone_global_pose(rf).origin
			var t_l := Vector3(lerpf(w_fk_l.x, w_lf.x, lg_w), maxf(w_lf.y, lerpf(w_fk_l.y, w_lf.y, lg_w)), lerpf(w_fk_l.z, w_lf.z, lg_w))
			var t_r := Vector3(lerpf(w_fk_r.x, w_rf.x, rg_w), maxf(w_rf.y, lerpf(w_fk_r.y, w_rf.y, rg_w)), lerpf(w_fk_r.z, w_rf.z, rg_w))
			var sole_l := _ik_blend * maxf(lg_w, 0.65 if w_fk_l.y <= w_lf.y + 0.02 * sy else 0.0)
			var sole_r := _ik_blend * maxf(rg_w, 0.65 if w_fk_r.y <= w_rf.y + 0.02 * sy else 0.0)
			AvatarRig.solve_leg_ik(skeleton, bone_inv_rest, bone_ids["LeftUpperLeg"], bone_ids["LeftLowerLeg"], lf, t_l, w_rest_lf_b, lfy, _ik_blend, sole_l)
			AvatarRig.solve_leg_ik(skeleton, bone_inv_rest, bone_ids["RightUpperLeg"], bone_ids["RightLowerLeg"], rf, t_r, w_rest_rf_b, rfy, _ik_blend, sole_r)
		var post_y: float = ids.map(func(i): return skeleton.get_bone_global_pose(i).origin.y).min()
		_self_analyze_motion(delta, absf((root.position.y - base_y) + (post_y - _rest_foot_y) * sy), lf, rf)
	else:
		_prev_foot_ok = false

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
	_rest_foot_ok = false
	_prev_foot_ok = false
	_fk_leg_q.clear()
	_load_motion_tune()
	if skeleton == null:
		return
	finger_groups = AvatarRig.cache_bones(skeleton, bone_ids, bone_rest, bone_inv_rest)
	for bn in ["LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg", "LeftFoot", "RightFoot"]:
		if bone_ids.has(bn):
			var bi: int = bone_ids[bn]
			_fk_leg_q[bi] = bone_rest[bi]

func _load_motion_tune() -> void:
	var f := FileAccess.open("user://motion_tune.json", FileAccess.READ)
	if f == null:
		return
	var d = JSON.parse_string(f.get_as_text())
	if typeof(d) == TYPE_DICTIONARY:
		_tune_ground_lerp = clampf(float(d.get("ground_lerp", 24.0)), 18.0, 34.0)
		_tune_leg_lerp = clampf(float(d.get("leg_lerp", 6.5)), 6.0, 9.5)

func _save_motion_tune() -> void:
	var f := FileAccess.open("user://motion_tune.json", FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"ground_lerp": _tune_ground_lerp,
		"leg_lerp": _tune_leg_lerp,
	}))

func _self_analyze_motion(delta: float, y_err: float, lf: int, rf: int) -> void:
	if needs_window_walk() or swap_state != "" or model_height <= 0.01:
		_prev_foot_ok = false
		return
	var lp: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(lf).origin
	var rp: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(rf).origin
	var planted: Vector3 = lp if lp.y <= rp.y else rp
	var xz := Vector2(planted.x, planted.z)
	if _prev_foot_ok:
		_tune_y_err += y_err
		_tune_xz_slide += xz.distance_to(_prev_foot_xz)
		_tune_n += 1
	_prev_foot_xz = xz
	_prev_foot_ok = true
	_tune_t += delta
	if _tune_t < 2.5 or _tune_n < 30:
		return
	var avg_y := _tune_y_err / float(_tune_n)
	var avg_xz := _tune_xz_slide / float(_tune_n)
	_tune_t = 0.0; _tune_y_err = 0.0; _tune_xz_slide = 0.0; _tune_n = 0
	var old_g := _tune_ground_lerp; var old_l := _tune_leg_lerp
	if avg_y > model_height * 0.012:
		_tune_ground_lerp = minf(34.0, _tune_ground_lerp + 1.5)
	elif avg_y < model_height * 0.003 and _tune_ground_lerp > 24.0:
		_tune_ground_lerp = maxf(24.0, _tune_ground_lerp - 1.0)
	if avg_xz > model_height * 0.008:
		_tune_leg_lerp = minf(9.5, _tune_leg_lerp + 0.5)
	elif avg_xz < model_height * 0.002 and _tune_leg_lerp > 6.5:
		_tune_leg_lerp = maxf(6.5, _tune_leg_lerp - 0.3)
	if old_g != _tune_ground_lerp or old_l != _tune_leg_lerp:
		_save_motion_tune()

func _poll_audio_http() -> void:
	var hc := HTTPClient.new()
	var addr := OS.get_environment("SYSD_ADDR")
	if addr == "": addr = "127.0.0.1:5056"
	var sp := addr.split(":")
	var host := sp[0]
	var port := int(sp[1]) if sp.size() > 1 else 5056
	if hc.connect_to_host(host, port) == OK:
		var t0 := Time.get_ticks_msec()
		while hc.get_status() in [HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_RESOLVING] and Time.get_ticks_msec() - t0 < 250:
			hc.poll()
			OS.delay_msec(2)
		if hc.get_status() == HTTPClient.STATUS_CONNECTED:
			var hdrs := PackedStringArray(["Content-Type: application/json"])
			var tok := OS.get_environment("SYSD_TOKEN")
			if tok != "": hdrs.append("Authorization: Bearer " + tok)
			hc.request(HTTPClient.METHOD_POST, "/observe", hdrs, "{\"args\":[\"--audio-level\"]}")
			while hc.get_status() == HTTPClient.STATUS_REQUESTING and Time.get_ticks_msec() - t0 < 350:
				hc.poll()
				OS.delay_msec(2)
			if hc.has_response():
				var body := PackedByteArray()
				while hc.get_status() == HTTPClient.STATUS_BODY and Time.get_ticks_msec() - t0 < 400:
					hc.poll()
					body.append_array(hc.read_response_body_chunk())
				var parts := body.get_string_from_utf8().strip_edges().split(" ", false)
				if parts.size() >= 4:
					_audio_rms = lerpf(_audio_rms, clampf(float(parts[0]), 0.0, 1.0), 0.55)
					_audio_bass = lerpf(_audio_bass, clampf(float(parts[1]), 0.0, 1.0), 0.65)
					_audio_bpm = lerpf(_audio_bpm, clampf(float(parts[2]), 65.0, 200.0), 0.35)
					_audio_beat = maxf(_audio_beat * 0.65, clampf(float(parts[3]), 0.0, 1.0))
	hc.close()
	_audio_polling = false

func _pose_arm(side_key: String, s: float, p: Array, wa: float, wb: float, weight: float) -> void:
	AvatarRig.pose_arm(skeleton, bone_ids, bone_rest, bone_inv_rest, finger_groups, _pose_st, _last_hand_shape, _hand_settle, side_key, s, p, wa, wb, weight)

func _pose_legs(p: Array, weight: float) -> void:
	AvatarRig.pose_legs(skeleton, bone_ids, bone_rest, bone_inv_rest, p, weight)

func _look_bone(bname: String, yaw: float, pitch: float, roll: float, weight := 1.0) -> void:
	AvatarRig.look_bone(skeleton, bone_ids, bone_rest, bone_inv_rest, bname, yaw, pitch, roll, weight)

func _look_bone_idx(idx: int, yaw: float, pitch: float, roll: float, weight := 1.0) -> void:
	AvatarRig.look_bone_idx(skeleton, bone_rest, bone_inv_rest, idx, yaw, pitch, roll, weight)
