extends RefCounted

const IdlePoses := preload("res://scripts/avatar/poses/idle_poses.gd")
const TalkPoses := preload("res://scripts/avatar/poses/talk_poses.gd")
const ActionPoses := preload("res://scripts/avatar/poses/action_poses.gd")
const ReactPoses := preload("res://scripts/avatar/poses/react_poses.gd")

# Per-finger curl shapes: [Index, Middle, Ring, Little, Thumb]
const HAND_SHAPES := {
	"relaxed":  [0.32, 0.44, 0.56, 0.68, 0.30],
	"open":     [0.10, 0.14, 0.20, 0.28, 0.16],
	"soft_cup": [0.36, 0.42, 0.48, 0.54, 0.30],
	"fist":     [0.92, 0.95, 0.95, 0.95, 0.72],
	"peace":    [0.08, 0.08, 0.88, 0.92, 0.70],
	"point":    [0.06, 0.90, 0.92, 0.94, 0.72],
}

static func apply_pose(action_name: String, t: float, action_t: float, action_dur: float, st: Dictionary) -> void:
	if IdlePoses.apply(action_name, t, st): return
	if TalkPoses.apply(action_name, t, st): return
	if ActionPoses.apply(action_name, t, action_t, action_dur, st): return
	ReactPoses.apply(action_name, t, st)
