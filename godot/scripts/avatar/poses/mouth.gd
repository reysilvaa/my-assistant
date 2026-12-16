extends RefCounted

static func apply(kv: Dictionary, st: Dictionary) -> void:
	var m := {}
	if kv.has("mouth"):
		m["mouth"] = str(kv["mouth"])
	if kv.has("fang"):
		m["fang"] = clampf(float(kv["fang"]), 0.0, 1.0)
	st["mouth"] = m

static func blend(ov: Dictionary, v: Dictionary, cheeky_w: float, wink_w: float, pout_w: float) -> Dictionary:
	var out := {
		"mouth": maxf(float(v["a"]), cheeky_w * 0.45),
		"mth_i": float(v["i"]),
		"mth_u": maxf(float(v["u"]), pout_w * 0.65),
		"mth_e": maxf(float(v["e"]), cheeky_w * 0.60),
		"mth_o": float(v["o"]),
		"mth_fun": maxf(wink_w * 0.75, cheeky_w * 0.50),
		"mth_up": cheeky_w * 0.70,
		"mth_down": pout_w * 0.75,
		"fang": maxf(cheeky_w * 0.95, wink_w * 0.55),
	}
	match str(ov.get("mouth", "")):
		"smile": out["mth_fun"] = maxf(out["mth_fun"], 0.85); out["mth_up"] = maxf(out["mth_up"], 0.55)
		"grin": out["mouth"] = maxf(out["mouth"], 0.45); out["mth_e"] = maxf(out["mth_e"], 0.65); out["mth_up"] = maxf(out["mth_up"], 0.75)
		"open", "a": out["mouth"] = maxf(out["mouth"], 0.85)
		"shock": out["mouth"] = maxf(out["mouth"], 0.75); out["mth_o"] = maxf(out["mth_o"], 0.70)
		"o": out["mth_o"] = maxf(out["mth_o"], 0.90)
		"u", "kiss": out["mth_u"] = maxf(out["mth_u"], 0.92)
		"e": out["mth_e"] = maxf(out["mth_e"], 0.90)
		"i": out["mth_i"] = maxf(out["mth_i"], 0.90)
		"pout": out["mth_u"] = maxf(out["mth_u"], 0.75); out["mth_down"] = maxf(out["mth_down"], 0.75)
		"frown": out["mth_down"] = maxf(out["mth_down"], 0.95)
		"fang": out["fang"] = 1.0; out["mth_fun"] = maxf(out["mth_fun"], 0.65)
		"smug", "cat": out["mth_up"] = maxf(out["mth_up"], 0.80); out["fang"] = 0.95; out["mth_e"] = maxf(out["mth_e"], 0.55)
	if ov.has("fang"):
		out["fang"] = maxf(out["fang"], float(ov["fang"]))
	return out
