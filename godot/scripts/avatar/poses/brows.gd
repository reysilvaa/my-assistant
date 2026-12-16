extends RefCounted

static func apply(kv: Dictionary, st: Dictionary) -> void:
	var b := {}
	if kv.has("brows"):
		b["brows"] = str(kv["brows"])
	if kv.has("blush"):
		b["blush"] = clampf(float(kv["blush"]), 0.0, 1.0)
	st["brows"] = b

static func blend(ov: Dictionary, pout_w: float) -> Dictionary:
	var mode: String = str(ov.get("brows", ""))
	return {
		"brw_angry": 0.90 if mode == "angry" else pout_w * 0.65,
		"brw_sad": 0.90 if mode in ["sad", "worried"] else 0.0,
		"brw_up": 0.90 if mode in ["up", "worried"] else 0.0,
		"brw_fun": 0.85 if mode == "fun" else 0.0,
		"blush": float(ov.get("blush", 0.0)),
	}
