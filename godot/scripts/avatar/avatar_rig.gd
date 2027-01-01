extends RefCounted

const AvatarPoses := preload("res://scripts/avatar/avatar_poses.gd")
const _FINGER_NAMES := ["Index", "Middle", "Ring", "Little", "Thumb"]

static func cache_bones(skeleton: Skeleton3D, bone_ids: Dictionary, bone_rest: Dictionary, bone_inv_rest: Dictionary) -> Dictionary:
	for bname in [
		"Hips", "UpperChest", "Spine", "Neck",
		"LeftShoulder", "RightShoulder", "LeftUpperArm", "RightUpperArm",
		"LeftLowerArm", "RightLowerArm", "LeftHand", "RightHand",
		"LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg",
		"LeftFoot", "RightFoot", "LeftToes", "RightToes", "Head",
	]:
		var idx := skeleton.find_bone(bname)
		if idx != -1:
			bone_ids[bname] = idx
	var finger_groups := {
		"L": {"Index": [], "Middle": [], "Ring": [], "Little": [], "Thumb": []},
		"R": {"Index": [], "Middle": [], "Ring": [], "Little": [], "Thumb": []},
	}
	for i in skeleton.get_bone_count():
		bone_rest[i] = skeleton.get_bone_pose_rotation(i)
		bone_inv_rest[i] = skeleton.get_bone_global_rest(i).basis.inverse()
		var n := skeleton.get_bone_name(i)
		for side in [["L", "Left"], ["R", "Right"]]:
			if n.begins_with(side[1]):
				for fname in _FINGER_NAMES:
					if n.contains(fname):
						finger_groups[side[0]][fname].append(i)
						break
	return finger_groups

static func pose_arm(skeleton: Skeleton3D, bone_ids: Dictionary, bone_rest: Dictionary, bone_inv_rest: Dictionary, finger_groups: Dictionary, pose_st: Dictionary, last_shape: Dictionary, hand_settle: Dictionary, side_key: String, s: float, p: Array, wa: float, wb: float, weight: float) -> void:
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
		var sh_off: float = float(pose_st["sh_l" if side_key == "L" else "sh_r"])
		var sh_lift := clampf((0.7 - down) * 0.22 + sh_off, -0.15, 0.38)
		var q_sh: Quaternion = bone_rest[sh_idx] * Quaternion((inv * Vector3.BACK).normalized(), s * sh_lift)
		skeleton.set_bone_pose_rotation(sh_idx, skeleton.get_bone_pose_rotation(sh_idx).slerp(q_sh, weight))

	if bone_ids.has(prefix + "UpperArm"):
		var u_idx: int = bone_ids[prefix + "UpperArm"]
		var inv: Basis = bone_inv_rest[u_idx]
		var q_u: Quaternion = bone_rest[u_idx] \
			* Quaternion((inv * Vector3.BACK).normalized(), -s * down) \
			* Quaternion((inv * Vector3.UP).normalized(), -s * fwd) \
			* Quaternion((inv * Vector3.RIGHT).normalized(), -twist)
		skeleton.set_bone_pose_rotation(u_idx, skeleton.get_bone_pose_rotation(u_idx).slerp(q_u, weight))

	if bone_ids.has(prefix + "LowerArm"):
		var l_idx: int = bone_ids[prefix + "LowerArm"]
		var inv: Basis = bone_inv_rest[l_idx]
		var q_l: Quaternion = bone_rest[l_idx] * Quaternion((inv * Vector3.UP).normalized(), -s * elbow)
		skeleton.set_bone_pose_rotation(l_idx, skeleton.get_bone_pose_rotation(l_idx).slerp(q_l, weight))

	if bone_ids.has(prefix + "Hand"):
		var h_idx: int = bone_ids[prefix + "Hand"]
		var inv: Basis = bone_inv_rest[h_idx]
		var w_twist: float = float(p[6]) if p.size() > 6 else 0.0
		var w_dev: float = float(p[7]) if p.size() > 7 else 0.0
		var q_h: Quaternion = bone_rest[h_idx] \
			* Quaternion((inv * Vector3.BACK).normalized(), -s * wrist) \
			* Quaternion((inv * Vector3.UP).normalized(), -s * (wa + w_dev)) \
			* Quaternion((inv * Vector3.RIGHT).normalized(), -w_twist)
		skeleton.set_bone_pose_rotation(h_idx, skeleton.get_bone_pose_rotation(h_idx).slerp(q_h, weight))

	var curls: Array = AvatarPoses.Fingers.resolve(shape_name)
	var phal_w := [0.78, 1.18, 0.88]
	var splays := [0.09, 0.02, -0.05, -0.12, 0.0]
	var f_w := minf(1.0, weight * 1.6)
	for fi in _FINGER_NAMES.size():
		var c: float = clampf(float(curls[fi]) + wa * (0.5 + fi * 0.18), 0.0, 0.98)
		var bones: Array = finger_groups[side_key][_FINGER_NAMES[fi]]
		for ji in bones.size():
			var b_idx: int = bones[ji]
			var inv: Basis = bone_inv_rest[b_idx]
			var pw: float = phal_w[mini(ji, 2)]
			var q_f: Quaternion
			if fi == 4:
				q_f = bone_rest[b_idx] * Quaternion((inv * Vector3.UP).normalized(), -s * c * 0.55 * pw) * Quaternion((inv * Vector3.BACK).normalized(), -s * c * 0.28 * pw)
			else:
				var splay: float = splays[fi] * (1.0 - c) if ji == 0 else 0.0
				q_f = bone_rest[b_idx] * Quaternion((inv * Vector3.UP).normalized(), s * splay) * Quaternion((inv * Vector3.BACK).normalized(), -s * c * pw)
			skeleton.set_bone_pose_rotation(b_idx, skeleton.get_bone_pose_rotation(b_idx).slerp(q_f, f_w))

static func pose_legs(skeleton: Skeleton3D, bone_ids: Dictionary, bone_rest: Dictionary, bone_inv_rest: Dictionary, p: Array, weight: float) -> void:
	var lr: float = float(p[6]) if p.size() > 6 else 0.0
	var rr: float = float(p[7]) if p.size() > 7 else 0.0
	var ly: float = float(p[8]) if p.size() > 8 else 0.0
	var ry: float = float(p[9]) if p.size() > 9 else 0.0
	look_bone(skeleton, bone_ids, bone_rest, bone_inv_rest, "LeftUpperLeg", ly, p[0], lr, weight)
	look_bone(skeleton, bone_ids, bone_rest, bone_inv_rest, "RightUpperLeg", ry, p[1], rr, weight)
	look_bone(skeleton, bone_ids, bone_rest, bone_inv_rest, "LeftLowerLeg", 0.0, p[2], 0.0, weight)
	look_bone(skeleton, bone_ids, bone_rest, bone_inv_rest, "RightLowerLeg", 0.0, p[3], 0.0, weight)
	var lfr: float = float(p[10]) if p.size() > 10 else (-lr * 0.5)
	var rfr: float = float(p[11]) if p.size() > 11 else (-rr * 0.5)
	var lfy: float = float(p[12]) if p.size() > 12 else (ly * 0.4)
	var rfy: float = float(p[13]) if p.size() > 13 else (ry * 0.4)
	look_bone(skeleton, bone_ids, bone_rest, bone_inv_rest, "LeftFoot", lfy, p[4], lfr, weight)
	look_bone(skeleton, bone_ids, bone_rest, bone_inv_rest, "RightFoot", rfy, p[5], rfr, weight)

static func look_bone(skeleton: Skeleton3D, bone_ids: Dictionary, bone_rest: Dictionary, bone_inv_rest: Dictionary, bname: String, yaw: float, pitch: float, roll: float, weight := 1.0) -> void:
	if skeleton == null or not bone_ids.has(bname):
		return
	look_bone_idx(skeleton, bone_rest, bone_inv_rest, bone_ids[bname], yaw, pitch, roll, weight)

static func look_bone_idx(skeleton: Skeleton3D, bone_rest: Dictionary, bone_inv_rest: Dictionary, idx: int, yaw: float, pitch: float, roll: float, weight := 1.0) -> void:
	var inv: Basis = bone_inv_rest[idx]
	var q_yaw := Quaternion((inv * Vector3.UP).normalized(), yaw)
	var q_pitch := Quaternion((inv * Vector3.RIGHT).normalized(), pitch)
	var q_roll := Quaternion((inv * Vector3.BACK).normalized(), roll)
	var target_q: Quaternion = bone_rest[idx] * q_yaw * q_pitch * q_roll
	skeleton.set_bone_pose_rotation(idx, skeleton.get_bone_pose_rotation(idx).slerp(target_q, weight))

# Generic analytical 2-bone IK (law of cosines) in Skeleton3D space.
# bend_dir = preferred direction of the middle joint (knee/elbow), projected perpendicular to the chain.
static func two_bone_ik(skeleton: Skeleton3D, up_i: int, lo_i: int, end_i: int, target: Vector3, bend_dir: Vector3, weight: float) -> void:
	if skeleton == null or weight <= 0.005:
		return
	var g_up := skeleton.get_bone_global_pose(up_i)
	var g_lo := skeleton.get_bone_global_pose(lo_i)
	var g_en := skeleton.get_bone_global_pose(end_i)
	var p_up := g_up.origin
	var p_lo := g_lo.origin
	var a := p_up.distance_to(p_lo)
	var b := p_lo.distance_to(g_en.origin)
	if a < 0.001 or b < 0.001:
		return
	var to_t := target - p_up
	var d := clampf(to_t.length(), absf(a - b) + 0.005, (a + b) * 0.998)
	var dir_t := to_t.normalized()
	var off := bend_dir - dir_t * bend_dir.dot(dir_t)
	if off.length_squared() < 1e-6:
		off = Vector3.BACK - dir_t * Vector3.BACK.dot(dir_t)
	var bd := off.normalized()
	var cos_up := clampf((a * a + d * d - b * b) / (2.0 * a * d), -1.0, 1.0)
	var sin_up := sqrt(maxf(0.0, 1.0 - cos_up * cos_up))
	var p_lo_des := p_up + dir_t * (a * cos_up) + bd * (a * sin_up)
	var u_from := (p_lo - p_up).normalized()
	var u_to := (p_lo_des - p_up).normalized()
	var q_u := Quaternion.IDENTITY.slerp(Quaternion(u_from, u_to), weight)
	var par_up := skeleton.get_bone_parent(up_i)
	var par_b := skeleton.get_bone_global_pose(par_up).basis if par_up != -1 else Basis.IDENTITY
	skeleton.set_bone_pose_rotation(up_i, (par_b.inverse() * (Basis(q_u) * g_up.basis)).orthonormalized().get_rotation_quaternion())
	g_lo = skeleton.get_bone_global_pose(lo_i)
	g_en = skeleton.get_bone_global_pose(end_i)
	var l_from := (g_en.origin - g_lo.origin).normalized()
	var l_to := (target - g_lo.origin).normalized()
	var q_l := Quaternion.IDENTITY.slerp(Quaternion(l_from, l_to), weight)
	var par_lo := skeleton.get_bone_parent(lo_i)
	var par_b2 := skeleton.get_bone_global_pose(par_lo).basis if par_lo != -1 else Basis.IDENTITY
	skeleton.set_bone_pose_rotation(lo_i, (par_b2.inverse() * (Basis(q_l) * g_lo.basis)).orthonormalized().get_rotation_quaternion())

# Twist-free 3D sagittal-plane 2-bone Foot IK + flat world-floor sole alignment.
# Must be called on a pure-FK leg pose after root.global_transform is finalized for the frame.
static func leg_ik(
	skeleton: Skeleton3D,
	bone_inv_rest: Dictionary,
	up_i: int,
	lo_i: int,
	ft_i: int,
	world_target: Vector3,
	world_rest_ft_basis: Basis,
	foot_yaw: float,
	weight: float,
	sole_weight := -1.0
) -> void:
	if skeleton == null or weight <= 0.005:
		return
	if sole_weight < 0.0:
		sole_weight = weight
	var skel_xf := skeleton.global_transform
	var target: Vector3 = skel_xf.affine_inverse() * world_target
	var g_up := skeleton.get_bone_global_pose(up_i)
	# True 3D anatomical knee-forward pole from pure-FK thigh basis (never collapses sideways into 2D)
	var inv_up: Basis = bone_inv_rest.get(up_i, Basis.IDENTITY)
	var knee_fwd := (g_up.basis * (inv_up * Vector3.BACK)).normalized()
	two_bone_ik(skeleton, up_i, lo_i, ft_i, target, knee_fwd, weight)
	# 3) Lock planted Foot sole flat to world floor (with subtle turnout yaw) so ankle never buckles
	if sole_weight > 0.005:
		var g_ft_cur := skeleton.get_bone_global_pose(ft_i).basis.orthonormalized()
		var skel_rot_inv := skel_xf.basis.orthonormalized().inverse()
		var flat_skel := (skel_rot_inv * Basis(Vector3.UP, foot_yaw) * world_rest_ft_basis).orthonormalized()
		var q_ft := g_ft_cur.get_rotation_quaternion().slerp(flat_skel.get_rotation_quaternion(), sole_weight)
		var par_ft := skeleton.get_bone_parent(ft_i)
		var par_b3 := skeleton.get_bone_global_pose(par_ft).basis if par_ft != -1 else Basis.IDENTITY
		skeleton.set_bone_pose_rotation(ft_i, (par_b3.inverse() * Basis(q_ft)).orthonormalized().get_rotation_quaternion())
