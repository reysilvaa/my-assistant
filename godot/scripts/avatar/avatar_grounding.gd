extends RefCounted

const AvatarRig := preload("res://scripts/avatar/avatar_rig.gd")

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
var tune_ground_lerp := 24.0
var tune_leg_lerp := 6.5
var _tune_t := 0.0
var _tune_y_err := 0.0
var _tune_xz_slide := 0.0
var _tune_n := 0
var _prev_foot_xz := Vector2.ZERO
var _prev_foot_ok := false
var _pin_lf := Vector3.ZERO
var _pin_rf := Vector3.ZERO
var _pin_ok := false
var _step_side := 0

const LEG_BONES := ["LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg", "LeftFoot", "RightFoot"]

func reset(bone_ids: Dictionary, bone_rest: Dictionary) -> void:
	_rest_foot_ok = false
	_prev_foot_ok = false
	_pin_ok = false
	_step_side = 0
	_fk_leg_q.clear()
	_load_motion_tune()
	for bn in LEG_BONES:
		if bone_ids.has(bn):
			var bi: int = bone_ids[bn]
			_fk_leg_q[bi] = bone_rest[bi]

func restore_fk_legs(skeleton: Skeleton3D, bone_ids: Dictionary) -> void:
	for bn in LEG_BONES:
		if bone_ids.has(bn):
			var bi: int = bone_ids[bn]
			if _fk_leg_q.has(bi):
				skeleton.set_bone_pose_rotation(bi, _fk_leg_q[bi])

func save_fk_legs(skeleton: Skeleton3D, bone_ids: Dictionary) -> void:
	for bn in LEG_BONES:
		if bone_ids.has(bn):
			var bi: int = bone_ids[bn]
			_fk_leg_q[bi] = skeleton.get_bone_pose_rotation(bi)

func apply(
	delta: float,
	root: Node3D,
	skeleton: Skeleton3D,
	bone_ids: Dictionary,
	bone_inv_rest: Dictionary,
	st: Dictionary,
	base_y: float,
	model_height: float,
	airborne: bool,
	walking: bool,
	swapping: bool
) -> void:
	if not root or airborne or not bone_ids.has("LeftFoot") or not bone_ids.has("RightFoot"):
		_prev_foot_ok = false
		_pin_ok = false
		_step_side = 0
		return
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
	var want_ik := not walking and bool(st.get("ik_lock", true)) and bone_ids.has("LeftUpperLeg") and bone_ids.has("LeftLowerLeg") and bone_ids.has("RightUpperLeg") and bone_ids.has("RightLowerLeg")
	_ik_blend = lerpf(_ik_blend, 1.0 if want_ik else 0.0, minf(1.0, delta * 10.0))
	var desired_y := base_y + fk_drop
	var anchor_xf := Transform3D(Basis(Vector3.UP, root.rotation.y), Vector3(root.position.x, base_y, root.position.z)) * _skel_in_root
	var w_lf := anchor_xf * _rest_lf_pos
	var w_rf := anchor_xf * _rest_rf_pos
	if bool(st.get("ik_use_fk_xz", false)):
		var fk_l0 := skeleton.global_transform * skeleton.get_bone_global_pose(lf).origin
		var fk_r0 := skeleton.global_transform * skeleton.get_bone_global_pose(rf).origin
		w_lf = Vector3(fk_l0.x, w_lf.y, fk_l0.z)
		w_rf = Vector3(fk_r0.x, w_rf.y, fk_r0.z)
	var lg_w := float(st.get("l_ground", 1.0))
	var rg_w := float(st.get("r_ground", 1.0))
	var max_stride := model_height * 0.22
	var pin_dt := minf(1.0, delta * 14.0)
	var step_lift_l := 0.0
	var step_lift_r := 0.0
	if not _pin_ok or walking or swapping:
		_pin_lf = w_lf; _pin_rf = w_rf; _pin_ok = true; _step_side = 0
	elif lg_w <= 0.7 or rg_w <= 0.7:
		_step_side = 0
		if lg_w <= 0.7:
			_pin_lf = _pin_lf.lerp(w_lf, pin_dt)
		if rg_w <= 0.7:
			_pin_rf = _pin_rf.lerp(w_rf, pin_dt)
	else:
		var l_err := Vector2(w_lf.x - _pin_lf.x, w_lf.z - _pin_lf.z).length()
		var r_err := Vector2(w_rf.x - _pin_rf.x, w_rf.z - _pin_rf.z).length()
		if _step_side == 0 and (l_err > max_stride or r_err > max_stride):
			_step_side = -1 if l_err >= r_err else 1
		var step_dt := minf(1.0, delta * 18.0)
		if _step_side == -1:
			_pin_lf = _pin_lf.lerp(w_lf, step_dt)
			step_lift_l = sin(clampf(l_err / max_stride, 0.0, 1.0) * PI) * model_height * 0.045
			if Vector2(w_lf.x - _pin_lf.x, w_lf.z - _pin_lf.z).length() < max_stride * 0.2:
				_step_side = 0
		elif _step_side == 1:
			_pin_rf = _pin_rf.lerp(w_rf, step_dt)
			step_lift_r = sin(clampf(r_err / max_stride, 0.0, 1.0) * PI) * model_height * 0.045
			if Vector2(w_rf.x - _pin_rf.x, w_rf.z - _pin_rf.z).length() < max_stride * 0.2:
				_step_side = 0
	w_lf = Vector3(_pin_lf.x, w_lf.y + step_lift_l, _pin_lf.z)
	w_rf = Vector3(_pin_rf.x, w_rf.y + step_lift_r, _pin_rf.z)
	if _ik_blend > 0.01:
		var ik_y := minf(desired_y, base_y + minf(0.0, float(st["ry"]) * model_height))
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
	root.position.y = lerpf(root.position.y, desired_y, minf(1.0, delta * tune_ground_lerp))
	if _ik_blend > 0.01:
		var w_rest_lf_b := (anchor_xf.basis * _rest_lf_basis).orthonormalized()
		var w_rest_rf_b := (anchor_xf.basis * _rest_rf_basis).orthonormalized()
		var legs_arr: Array = st["legs"]
		var lfy: float = float(legs_arr[12]) if legs_arr.size() > 12 else 0.0
		var rfy: float = float(legs_arr[13]) if legs_arr.size() > 13 else 0.0
		var w_fk_l := skeleton.global_transform * skeleton.get_bone_global_pose(lf).origin
		var w_fk_r := skeleton.global_transform * skeleton.get_bone_global_pose(rf).origin
		var t_l := Vector3(lerpf(w_fk_l.x, w_lf.x, lg_w), maxf(w_lf.y, lerpf(w_fk_l.y, w_lf.y, lg_w)), lerpf(w_fk_l.z, w_lf.z, lg_w))
		var t_r := Vector3(lerpf(w_fk_r.x, w_rf.x, rg_w), maxf(w_rf.y, lerpf(w_fk_r.y, w_rf.y, rg_w)), lerpf(w_fk_r.z, w_rf.z, rg_w))
		var flat_sole := bool(st.get("ik_flat_sole", true))
		var sole_l := (_ik_blend * maxf(lg_w, 0.65 if w_fk_l.y <= w_lf.y + 0.02 * sy else 0.0)) if flat_sole else 0.0
		var sole_r := (_ik_blend * maxf(rg_w, 0.65 if w_fk_r.y <= w_rf.y + 0.02 * sy else 0.0)) if flat_sole else 0.0
		AvatarRig.leg_ik(skeleton, bone_inv_rest, bone_ids["LeftUpperLeg"], bone_ids["LeftLowerLeg"], lf, t_l, w_rest_lf_b, lfy, _ik_blend, sole_l)
		AvatarRig.leg_ik(skeleton, bone_inv_rest, bone_ids["RightUpperLeg"], bone_ids["RightLowerLeg"], rf, t_r, w_rest_rf_b, rfy, _ik_blend, sole_r)
	var post_y: float = ids.map(func(i): return skeleton.get_bone_global_pose(i).origin.y).min()
	_self_analyze(delta, skeleton, absf((root.position.y - base_y) + (post_y - _rest_foot_y) * sy), lf, rf, model_height, walking or swapping)

func _load_motion_tune() -> void:
	var f := FileAccess.open("user://motion_tune.json", FileAccess.READ)
	if f == null:
		return
	var d = JSON.parse_string(f.get_as_text())
	if typeof(d) == TYPE_DICTIONARY:
		tune_ground_lerp = clampf(float(d.get("ground_lerp", 24.0)), 18.0, 34.0)
		tune_leg_lerp = clampf(float(d.get("leg_lerp", 6.5)), 6.0, 9.5)

func _save_motion_tune() -> void:
	var f := FileAccess.open("user://motion_tune.json", FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"ground_lerp": tune_ground_lerp,
		"leg_lerp": tune_leg_lerp,
	}))

func _self_analyze(delta: float, skeleton: Skeleton3D, y_err: float, lf: int, rf: int, model_height: float, skip: bool) -> void:
	if skip or model_height <= 0.01:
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
	var old_g := tune_ground_lerp; var old_l := tune_leg_lerp
	if avg_y > model_height * 0.012:
		tune_ground_lerp = minf(34.0, tune_ground_lerp + 1.5)
	elif avg_y < model_height * 0.003 and tune_ground_lerp > 24.0:
		tune_ground_lerp = maxf(24.0, tune_ground_lerp - 1.0)
	if avg_xz > model_height * 0.008:
		tune_leg_lerp = minf(9.5, tune_leg_lerp + 0.5)
	elif avg_xz < model_height * 0.002 and tune_leg_lerp > 6.5:
		tune_leg_lerp = maxf(6.5, tune_leg_lerp - 0.3)
	if old_g != tune_ground_lerp or old_l != tune_leg_lerp:
		_save_motion_tune()
