extends RefCounted

const AvatarPoses := preload("res://scripts/avatar/avatar_poses.gd")
const _FINGER_NAMES := ["Index", "Middle", "Ring", "Little", "Thumb"]

static func cache_bones(skeleton: Skeleton3D, bone_ids: Dictionary, bone_rest: Dictionary, bone_inv_rest: Dictionary) -> Dictionary:
	for bname in [
		"Hips", "UpperChest", "Spine", "Neck",
		"LeftShoulder", "RightShoulder", "LeftUpperArm", "RightUpperArm",
		"LeftLowerArm", "RightLowerArm", "LeftHand", "RightHand",
		"LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg",
		"LeftFoot", "RightFoot", "LeftToes", "RightToes",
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

	if last_shape[side_key] != shape_name:
		last_shape[side_key] = shape_name
		hand_settle[side_key] = 14
	if hand_settle[side_key] > 0:
		hand_settle[side_key] -= 1
		var curls: Array = AvatarPoses.Fingers.resolve(shape_name)
		for fi in _FINGER_NAMES.size():
			var c: float = curls[fi]
			var axis := Vector3.UP if fi == 4 else Vector3.BACK
			var scale := 0.55 if fi == 4 else 1.0
			for b_idx in finger_groups[side_key][_FINGER_NAMES[fi]]:
				var inv: Basis = bone_inv_rest[b_idx]
				var q_f: Quaternion = bone_rest[b_idx] * Quaternion((inv * axis).normalized(), -s * c * scale)
				skeleton.set_bone_pose_rotation(b_idx, skeleton.get_bone_pose_rotation(b_idx).slerp(q_f, weight))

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
