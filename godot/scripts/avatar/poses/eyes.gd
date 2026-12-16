extends RefCounted

static func apply(kv: Dictionary, st: Dictionary) -> void:
	var e := {}
	for k in ["eyes", "eye_l", "eye_r"]:
		if kv.has(k):
			e[k] = str(kv[k])
	st["eyes"] = e

static func blend(ov: Dictionary, blink_val: float, micro_expr: String, micro_env: float, is_headpat: bool) -> Dictionary:
	var mode: String = str(ov.get("eyes", ""))
	var el: String = str(ov.get("eye_l", ""))
	var er: String = str(ov.get("eye_r", ""))
	var is_wink := (micro_expr in ["wink_l", "wink_r", "cheeky"] and micro_env > 0.05) or is_headpat or mode in ["wink_l", "wink_r", "joy"] or el != "" or er != ""

	var blink := 0.0 if is_wink else blink_val
	var bl := micro_env if micro_expr == "wink_l" else 0.0
	var br := micro_env if micro_expr == "wink_r" else 0.0
	var jl := 0.95 if is_headpat else (micro_env * 0.95 if micro_expr == "cheeky" else 0.0)
	var jr := 0.95 if is_headpat else 0.0
	var wide := 0.0

	match mode:
		"close": blink = 1.0
		"squint", "glare": blink = 0.45
		"wink_l": bl = 1.0
		"wink_r": br = 1.0
		"joy", "sparkle": jl = 0.95; jr = 0.95
		"wide": blink = 0.0; wide = 0.75
		"open": blink = 0.0; bl = 0.0; br = 0.0

	if el == "close": bl = 1.0
	elif el == "squint": bl = 0.45
	elif el == "joy": jl = 0.95
	if er == "close": br = 1.0
	elif er == "squint": br = 0.45
	elif er == "joy": jr = 0.95

	return {"blink": blink, "blink_l": bl, "blink_r": br, "joy_l": jl, "joy_r": jr, "wide": wide, "is_wink": is_wink}
