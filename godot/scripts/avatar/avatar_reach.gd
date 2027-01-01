extends RefCounted

const AvatarRig := preload("res://scripts/avatar/avatar_rig.gd")

# Body-awareness: named landmarks on the character's own body, snapped to its real mesh surface.
# name: [anchor bone, rest-space offset (in head-units) from the anchor, motion kind]
const LM := {
	"head_top": ["Head", Vector3(0.0, 1.0, -0.05), "scratch"],
	"scalp_l": ["Head", Vector3(0.45, 0.85, -0.1), "scratch"],
	"scalp_r": ["Head", Vector3(-0.45, 0.85, -0.1), "scratch"],
	"hair_l": ["Head", Vector3(0.5, 0.45, -0.05), "stroke"],
	"hair_r": ["Head", Vector3(-0.5, 0.45, -0.05), "stroke"],
	"nape": ["Head", Vector3(0.0, -0.15, -0.45), "scratch"],
	"cheek_l": ["Head", Vector3(0.33, 0.4, 0.33), "rub"],
	"cheek_r": ["Head", Vector3(-0.33, 0.4, 0.33), "rub"],
	"eye_l": ["Head", Vector3(0.18, 0.55, 0.42), "rub"],
	"eye_r": ["Head", Vector3(-0.18, 0.55, 0.42), "rub"],
	"mouth": ["Head", Vector3(0.0, 0.2, 0.37), "hold"],
	"chin": ["Head", Vector3(0.0, 0.02, 0.35), "hold"],
	"shoulder_l": ["LeftUpperArm", Vector3(0.0, 0.2, 0.0), "hold"],
	"shoulder_r": ["RightUpperArm", Vector3(0.0, 0.2, 0.0), "hold"],
	"chest": ["UpperChest", Vector3(0.0, 0.0, 0.5), "hold"],
	"belly": ["Hips", Vector3(0.0, 0.35, 0.55), "rub"],
}
const ARM_BONES := ["LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm", "RightHand"]
const SKIN_GAP := 0.055

var _fk := {}
var _snap := {}
var _chunks: Array = []
var _w := {"L": 0.0, "R": 0.0}
var _last := {"L": "", "R": ""}
var _hu := 0.27
var _finger := {"L": 0.12, "R": 0.12}
var _finger_bone := {"L": -1, "R": -1}
var err := {"L": 0.0, "R": 0.0}

func reset(root: Node, skeleton: Skeleton3D, bone_ids: Dictionary, bone_rest: Dictionary) -> void:
	_fk.clear()
	_snap.clear()
	_chunks.clear()
	_w = {"L": 0.0, "R": 0.0}
	_last = {"L": "", "R": ""}
	if skeleton == null:
		return
	for bn in ARM_BONES:
		if bone_ids.has(bn):
			_fk[bone_ids[bn]] = bone_rest[bone_ids[bn]]
	if bone_ids.has("Hips") and bone_ids.has("Head"):
		_hu = 0.7 * skeleton.get_bone_global_rest(bone_ids["Hips"]).origin.distance_to(skeleton.get_bone_global_rest(bone_ids["Head"]).origin)
	for side in ["L", "R"]:
		var pre := "Left" if side == "L" else "Right"
		var fi := skeleton.find_bone(pre + "MiddleDistal")
		_finger_bone[side] = fi
		if fi != -1 and bone_ids.has(pre + "Hand"):
			var hand_o := skeleton.get_bone_global_rest(bone_ids[pre + "Hand"]).origin
			_finger[side] = 0.9 * (skeleton.get_bone_global_rest(fi).origin.distance_to(hand_o) + 0.02)
	if root == null:
		return
	var inv := skeleton.global_transform.affine_inverse()
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var m := node as MeshInstance3D
		if m.mesh == null:
			continue
		var xf := inv * m.global_transform
		for si in m.mesh.get_surface_count():
			var arr := m.mesh.surface_get_arrays(si)
			var vs = arr[Mesh.ARRAY_VERTEX]
			if typeof(vs) != TYPE_PACKED_VECTOR3_ARRAY:
				continue
			var ns = arr[Mesh.ARRAY_NORMAL]
			var has_n: bool = typeof(ns) == TYPE_PACKED_VECTOR3_ARRAY and ns.size() == vs.size()
			var pv := PackedVector3Array()
			var pn := PackedVector3Array()
			pv.resize(vs.size())
			pn.resize(vs.size())
			for i in vs.size():
				pv[i] = xf * vs[i]
				pn[i] = (xf.basis * ns[i]).normalized() if has_n else Vector3.ZERO
			_chunks.append({"p": pv, "n": pn})

func restore_fk(skeleton: Skeleton3D) -> void:
	for idx in _fk:
		skeleton.set_bone_pose_rotation(idx, _fk[idx])

func save_fk(skeleton: Skeleton3D) -> void:
	for idx in _fk.keys():
		_fk[idx] = skeleton.get_bone_pose_rotation(idx)

func apply(delta: float, skeleton: Skeleton3D, bone_ids: Dictionary, st: Dictionary, tt: float) -> void:
	if skeleton == null:
		return
	var rw := float(st.get("reach_w", 0.0))
	for side in ["L", "R"]:
		var req := str(st.get("reach_" + side.to_lower(), ""))
		if LM.has(req):
			_last[side] = req
		_w[side] = lerpf(_w[side], rw if LM.has(req) else 0.0, minf(1.0, delta * 10.0))
		var w: float = _w[side]
		var lm: String = _last[side]
		var pre := "Left" if side == "L" else "Right"
		if w < 0.01 or lm == "" or not (bone_ids.has(pre + "UpperArm") and bone_ids.has(pre + "LowerArm") and bone_ids.has(pre + "Hand")):
			continue
		var snap := _get_snap(lm, skeleton, bone_ids)
		if snap.is_empty():
			continue
		var def: Array = LM[lm]
		var c := _contact(skeleton, snap, _motion(str(def[2]), lm, snap, tt))
		var up: int = bone_ids[pre + "UpperArm"]
		var lo: int = bone_ids[pre + "LowerArm"]
		var hi: int = bone_ids[pre + "Hand"]
		var dir := (c - skeleton.get_bone_global_pose(up).origin).normalized()
		var wrist := c - dir * float(_finger[side])
		var p_l := skeleton.get_bone_global_pose(bone_ids["LeftUpperArm"]).origin
		var p_r := skeleton.get_bone_global_pose(bone_ids["RightUpperArm"]).origin
		var out_dir := (p_l - p_r).normalized() if side == "L" else (p_r - p_l).normalized()
		var pole := (out_dir * 1.0 + Vector3.DOWN * (0.20 if str(def[2]) == "scratch" else 0.55)).normalized()
		AvatarRig.two_bone_ik(skeleton, up, lo, hi, wrist, pole, w)
		_align_hand(skeleton, side, hi, dir, w)
		err[side] = skeleton.get_bone_global_pose(hi).origin.distance_to(wrist)

func _align_hand(skeleton: Skeleton3D, side: String, hi: int, dir: Vector3, w: float) -> void:
	var fi: int = _finger_bone[side]
	if fi == -1:
		return
	var g_h := skeleton.get_bone_global_pose(hi)
	var r_h := skeleton.get_bone_global_rest(hi)
	var v_rest := skeleton.get_bone_global_rest(fi).origin - r_h.origin
	if v_rest.length() < 0.001:
		return
	var v_cur := (g_h.basis * r_h.basis.inverse() * v_rest).normalized()
	var q := Quaternion.IDENTITY.slerp(Quaternion(v_cur, dir), w)
	var par := skeleton.get_bone_parent(hi)
	var par_b := skeleton.get_bone_global_pose(par).basis if par != -1 else Basis.IDENTITY
	skeleton.set_bone_pose_rotation(hi, (par_b.inverse() * (Basis(q) * g_h.basis)).orthonormalized().get_rotation_quaternion())

func _get_snap(lm: String, skeleton: Skeleton3D, bone_ids: Dictionary) -> Dictionary:
	if _snap.has(lm):
		return _snap[lm]
	var def: Array = LM[lm]
	var res := {}
	if bone_ids.has(def[0]) and not _chunks.is_empty():
		var ai: int = bone_ids[def[0]]
		var rest := skeleton.get_bone_global_rest(ai)
		var off_v: Vector3 = def[1]
		var p: Vector3 = rest.origin + (off_v.normalized() * (_hu * 2.2) if off_v.length_squared() > 0.01 else off_v * _hu)
		var best := INF
		var bc := 0
		var bi := 0
		for ci in _chunks.size():
			var pv: PackedVector3Array = _chunks[ci]["p"]
			for i in pv.size():
				var d := pv[i].distance_squared_to(p)
				if d < best:
					best = d
					bc = ci
					bi = i
		var bp: Vector3 = (_chunks[bc]["p"] as PackedVector3Array)[bi]
		var bn: Vector3 = (_chunks[bc]["n"] as PackedVector3Array)[bi]
		var out_dir := (bp - rest.origin).normalized()
		if bn.length_squared() < 0.5:
			bn = out_dir
		elif bn.dot(out_dir) < 0.0:
			bn = -bn
		res = {"anchor": ai, "off": bp + bn * SKIN_GAP - rest.origin, "n": bn}
	_snap[lm] = res
	return res

func _contact(skeleton: Skeleton3D, snap: Dictionary, extra: Vector3) -> Vector3:
	var ai: int = snap["anchor"]
	var g := skeleton.get_bone_global_pose(ai)
	var d := g.basis * skeleton.get_bone_global_rest(ai).basis.inverse()
	return g.origin + d * ((snap["off"] as Vector3) + extra)

func _motion(kind: String, lm: String, snap: Dictionary, tt: float) -> Vector3:
	match kind:
		"scratch":
			var n: Vector3 = snap["n"]
			var t1 := n.cross(Vector3.UP)
			if t1.length_squared() < 1e-4:
				t1 = n.cross(Vector3.RIGHT)
			t1 = t1.normalized()
			var t2 := n.cross(t1)
			var w := tt * 16.0
			return (t1 * sin(w) + t2 * cos(w) * 0.5) * (0.07 * _hu)
		"rub":
			var n: Vector3 = snap["n"]
			var t1 := n.cross(Vector3.UP)
			if t1.length_squared() < 1e-4:
				t1 = n.cross(Vector3.RIGHT)
			t1 = t1.normalized()
			var t2 := n.cross(t1)
			var w2 := tt * 8.0
			return (t1 * cos(w2) + t2 * sin(w2)) * (0.05 * _hu)
		"stroke":
			var sign := 1.0 if lm.ends_with("_l") else -1.0
			var p := 0.5 - 0.5 * cos(tt * 2.2)
			return Vector3(sign * 0.08, -0.75, -0.12) * _hu * p
	return Vector3.ZERO
