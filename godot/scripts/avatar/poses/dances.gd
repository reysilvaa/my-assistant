extends RefCounted

const SysdAPI := preload("res://scripts/core/sysd_api.gd")

const VIBE_SLOTS := {
	"hype": {
		"body": ["dance", "bounce", "dance", "sway"],
		"legs": ["step", "tiptoe", "cross", ""],
		"hips": ["wiggle", "pop", "sway", "twist_l", "twist_r"],
		"arms": ["ears", "wave", "fist_up", "clap", "up", "heart", "shrug", "peace"],
		"la": ["hip", "up", "point", "wave", "cheek", "salute", "beckon", "behind"],
		"ra": ["up", "hip", "point", "wave", "cheek", "peace", "clap"],
		"hand": ["open", "peace", "gun", "fist", "ok"],
		"head": ["nod", "tilt_r", "tilt_l", "laugh", "curious"],
		"eyes": ["joy", "wink_l", "wink_r", "wide"],
		"mouth": ["grin", "open", "fang", "cat"],
		"speed": [1.05, 1.25], "amp": [0.95, 1.15],
	},
	"rock": {
		"body": ["bounce", "dance", "lean_back", "lean_fwd"],
		"legs": ["step", "lunge", "cross", ""],
		"hips": ["pop", "wiggle", "twist_l", "twist_r"],
		"arms": ["fist_up", "cross", "front", "clap", "shrug"],
		"la": ["hip", "behind", "point", "fist_up", "salute"],
		"ra": ["fist_up", "point", "hip", "behind"],
		"hand": ["rock", "fist", "gun"],
		"head": ["nod", "shake", "tilt_l", "tilt_r", "proud"],
		"eyes": ["squint", "glare", "joy", "wink_l", "wink_r"],
		"mouth": ["grin", "open", "fang", "smug"],
		"speed": [1.18, 1.38], "amp": [1.05, 1.18],
	},
	"sad": {
		"body": ["sway", "shy_sway", "sigh", "weight_l", "weight_r"],
		"legs": ["cross", "curtsy", ""],
		"hips": ["sway"],
		"arms": ["heart", "front", "hug", "praying", "down"],
		"la": ["heart", "down", "cheek", "behind", "front"],
		"ra": ["down", "heart", "cheek", "front", "hand_mouth"],
		"hand": ["soft_cup", "open"],
		"head": ["tilt_l", "tilt_r", "down", "droop", "away"],
		"eyes": ["close", "squint"],
		"mouth": ["smile", "pout"],
		"extra": ",brows=sad",
		"speed": [0.48, 0.62], "amp": [0.48, 0.66],
	},
	"chill": {
		"body": ["sway", "weight_l", "weight_r", "shy_sway", "lean_back"],
		"legs": ["cross", "tiptoe", ""],
		"hips": ["sway", "twist_l", "twist_r"],
		"arms": ["front", "hug", "behind", "cheek", "stretch", "clap"],
		"la": ["chin", "behind", "hip", "wave", "heart"],
		"ra": ["front", "cheek", "wave", "chin", "hip", "hand_mouth"],
		"hand": ["soft_cup", "open", "peace"],
		"head": ["nod", "tilt_r", "tilt_l", "up", "curious"],
		"eyes": ["squint", "close", "joy", "wink_l", "wink_r"],
		"mouth": ["smile", "cat", "smug"],
		"speed": [0.68, 0.86], "amp": [0.66, 0.84],
	},
	"upbeat": {
		"body": ["dance", "sway", "bounce", "weight_l", "weight_r", "shy_sway"],
		"legs": ["step", "cross", "tiptoe", "curtsy", ""],
		"hips": ["wiggle", "pop", "sway", "twist_l", "twist_r"],
		"arms": ["ears", "up", "heart", "clap", "wave", "peace", "shrug"],
		"la": ["wave", "hip", "cheek", "peace", "point", "behind", "beckon"],
		"ra": ["up", "wave", "peace", "hip", "cheek", "salute", "front"],
		"hand": ["peace", "open", "heart", "ok", "gun"],
		"head": ["tilt_r", "tilt_l", "nod", "curious"],
		"eyes": ["joy", "wink_l", "wink_r"],
		"mouth": ["smile", "grin", "cat", "fang"],
		"speed": [0.98, 1.18], "amp": [0.92, 1.12],
	},
	"idle": {
		"body": ["weight_l", "weight_r", "sway", "shy_sway", "lean_back", "lean_fwd", "sigh", "bow", "peek"],
		"legs": ["cross", "curtsy", "", ""],
		"hips": ["sway"],
		"arms": ["front", "behind", "hip", "cross", "heart", "hug", "cheek", "shrug", "stretch", "praying", "cover", "wave"],
		"la": ["hip", "behind", "down", "front", "heart", "cheek", "glass"],
		"ra": ["cheek", "chin", "wave", "salute", "shush", "hand_mouth", "beckon", "scratch", "knock", "peace", "point"],
		"hand": ["soft_cup", "open", "peace", "ok", "gun", "heart"],
		"head": ["tilt_l", "tilt_r", "curious", "nod", "proud", "away", "up", "down"],
		"eyes": ["joy", "squint", "wink_l", "wink_r", "close", "wide"],
		"mouth": ["smile", "cat", "smug", "pout", "o", "grin", "fang"],
		"speed": [0.62, 0.88], "amp": [0.60, 0.88],
	},
}

const _MIRROR_MAP := {
	"la=": "ra=", "ra=": "la=",
	"hl=": "hr=", "hr=": "hl=",
	"lleg=": "rleg=", "rleg=": "lleg=",
	"lknee=": "rknee=", "rknee=": "lknee=",
	"lfoot=": "rfoot=", "rfoot=": "lfoot=",
	"lankle=": "rankle=", "rankle=": "lankle=",
	"ltoe=": "rtoe=", "rtoe=": "ltoe=",
	"lwrist=": "rwrist=", "rwrist=": "lwrist=",
	"lpalm=": "rpalm=", "rpalm=": "lpalm=",
	"tilt_l": "tilt_r", "tilt_r": "tilt_l",
	"twist_l": "twist_r", "twist_r": "twist_l",
	"weight_l": "weight_r", "weight_r": "weight_l",
	"wink_l": "wink_r", "wink_r": "wink_l",
}

static func mirror_stage(stage: String) -> String:
	var out: PackedStringArray = []
	for tok in stage.split(","):
		var t := tok.strip_edges()
		var swapped := false
		for pref in ["la=", "ra=", "hl=", "hr=", "lleg=", "rleg=", "lknee=", "rknee=", "lfoot=", "rfoot=", "lankle=", "rankle=", "ltoe=", "rtoe=", "lwrist=", "rwrist=", "lpalm=", "rpalm="]:
			if t.begins_with(pref):
				t = _MIRROR_MAP[pref] + t.substr(pref.length())
				swapped = true
				break
		if not swapped:
			for k in ["tilt_l", "tilt_r", "twist_l", "twist_r", "weight_l", "weight_r", "wink_l", "wink_r"]:
				if t.ends_with("=" + k):
					t = t.trim_suffix(k) + _MIRROR_MAP[k]
					break
		out.append(t)
	return ",".join(out)

static func _build_stage(spec: Dictionary, rng: RandomNumberGenerator) -> String:
	var body: String = spec["body"][rng.randi() % spec["body"].size()]
	var parts := PackedStringArray(["body=" + body])
	# Keep legs grounded unless body itself is jumping
	if body == "jump":
		parts.append("legs=hop")
	elif spec.has("legs") and rng.randf() < 0.85:
		var leg_pick := str(spec["legs"][rng.randi() % spec["legs"].size()])
		if leg_pick != "":
			parts.append("legs=" + leg_pick)
	if spec.has("hips") and rng.randf() < 0.65:
		parts.append("hips=" + str(spec["hips"][rng.randi() % spec["hips"].size()]))
	if not (body in ["peek", "close", "selfie", "walk"]) and rng.randf() < 0.25:
		parts.append("yaw=" + str(["left", "right", "back", "spin"][rng.randi() % 4]))
	if rng.randf() < 0.35:
		parts.append("shoulders=" + str(["up", "relaxed", "drop", "shrug"][rng.randi() % 4]))
	if rng.randf() < 0.42:
		parts.append("arms=" + str(spec["arms"][rng.randi() % spec["arms"].size()]))
		parts.append("hand=" + str(spec["hand"][rng.randi() % spec["hand"].size()]))
	else:
		parts.append("la=" + str(spec["la"][rng.randi() % spec["la"].size()]))
		parts.append("ra=" + str(spec["ra"][rng.randi() % spec["ra"].size()]))
		if rng.randf() < 0.65:
			parts.append("hl=" + str(spec["hand"][rng.randi() % spec["hand"].size()]))
		if rng.randf() < 0.65:
			parts.append("hr=" + str(spec["hand"][rng.randi() % spec["hand"].size()]))
	# Independent wrist flexion & palm orientation for lifelike hands
	if rng.randf() < 0.55:
		parts.append("lwrist=" + str(["straight", "flex", "back", "up"][rng.randi() % 4]))
	if rng.randf() < 0.55:
		parts.append("rwrist=" + str(["straight", "flex", "back", "up"][rng.randi() % 4]))
	if rng.randf() < 0.45:
		parts.append("lpalm=" + str(["neutral", "front", "up", "in"][rng.randi() % 4]))
	if rng.randf() < 0.45:
		parts.append("rpalm=" + str(["neutral", "front", "up", "in"][rng.randi() % 4]))
	parts.append("head=" + str(spec["head"][rng.randi() % spec["head"].size()]))
	parts.append("eyes=" + str(spec["eyes"][rng.randi() % spec["eyes"].size()]))
	parts.append("mouth=" + str(spec["mouth"][rng.randi() % spec["mouth"].size()]))
	if rng.randf() < 0.25:
		parts.append("blush=%.2f" % rng.randf_range(0.25, 0.55))
	var sp: Array = spec["speed"]
	var am: Array = spec["amp"]
	parts.append("speed=%.2f" % rng.randf_range(float(sp[0]), float(sp[1])))
	parts.append("amp=%.2f" % rng.randf_range(float(am[0]), float(am[1])))
	return ",".join(parts) + str(spec.get("extra", ""))

static func generate_combo(vibe: String, rng: RandomNumberGenerator, stages := 0) -> String:
	var spec: Dictionary = VIBE_SLOTS.get(vibe, VIBE_SLOTS["upbeat"])
	var n := stages if stages > 0 else rng.randi_range(2, 4)
	var first := _build_stage(spec, rng)
	var seq := PackedStringArray([first])
	for i in range(1, n):
		# Mix mirrored beats (55%) with fresh freestyle stages (45%)
		var use_mirror := (i % 2 == 1 and rng.randf() < 0.55)
		seq.append(mirror_stage(seq[i - 1]) if use_mirror else _build_stage(spec, rng))
	return ">".join(seq)

static func _load_custom_dances(vibe: String) -> Array[String]:
	var out: Array[String] = []
	var path := ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir().path_join("dances.json")
	if not FileAccess.file_exists(path):
		return out
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) == TYPE_DICTIONARY and typeof(parsed.get(vibe)) == TYPE_ARRAY:
		for item in parsed[vibe]:
			var s := str(item).strip_edges()
			if s != "":
				out.append(s)
	return out

const IDLE_POOL: Array[String] = [
	# Cute / Manja (10)
	"body=shy_sway,arms=heart,hand=heart,head=tilt_l,eyes=joy,mouth=smile,blush=0.6",
	"body=weight_l,la=behind,ra=cheek,hr=soft_cup,head=tilt_r,eyes=wink_l,mouth=cat,blush=0.5",
	"body=shy_sway,arms=cross,shoulders=up,head=away,eyes=squint,mouth=pout,blush=0.4",
	"body=sway,arms=cheek,head=tilt_l,eyes=joy,mouth=o,blush=0.6",
	"body=shy_sway,la=behind,ra=hand_mouth,head=tilt_r,eyes=joy,mouth=smile,blush=0.5",
	"body=sway,arms=hug,head=tilt_l,eyes=close,mouth=smile,blush=0.3",
	"body=shy_sway,arms=praying,head=up,eyes=wide,mouth=o,blush=0.5",
	"body=weight_r,la=heart,ra=wave,hr=open,head=tilt_r,eyes=joy,mouth=cat,blush=0.4",
	"body=shy_sway,arms=cover,head=tilt_l,eyes=squint,mouth=cat,blush=0.7",
	"body=bow,legs=curtsy,arms=wide,head=tilt_r,eyes=joy,mouth=smile,blush=0.4",
	# Anime / Idol / Ekspresif (10)
	"body=bounce,la=hip,ra=peace,hr=peace,head=tilt_r,eyes=wink_l,mouth=grin>body=sway,arms=heart,hand=heart,eyes=joy,mouth=smile",
	"body=lean_back,la=hip,ra=point,hr=gun,head=proud,eyes=wink_r,mouth=fang",
	"body=jump,arms=cheek,head=shake,eyes=wide,mouth=shock",
	"body=weight_r,la=behind,ra=salute,head=tilt_r,eyes=wink_l,mouth=grin",
	"body=bounce,arms=peace,hand=peace,head=tilt_l,eyes=joy,mouth=cat",
	"body=bounce,arms=fist_up,hand=fist,head=laugh,eyes=joy,mouth=open",
	"body=sway,hips=wiggle,arms=claw,hand=claw,head=tilt_r,eyes=wink_l,mouth=cat",
	"body=dance,la=point,ra=hip,hl=gun,eyes=wink_l,mouth=fang>body=dance,la=hip,ra=point,hr=gun,eyes=wink_r,mouth=grin",
	"body=bounce,la=up,ra=hip,hl=open,head=tilt_r,eyes=wink_l,mouth=grin>body=bounce,la=hip,ra=up,hr=open,head=tilt_l,eyes=wink_r,mouth=open",
	"body=weight_l,la=hip,ra=cheek,hr=ok,head=tilt_r,eyes=joy,mouth=cat",
	# Dewasa / Elegan / Anggun (10)
	"body=weight_l,legs=cross,la=hip,ra=chin,hr=soft_cup,head=tilt_r,eyes=squint,mouth=smug",
	"body=sway,arms=behind,shoulders=relaxed,head=tilt_l,eyes=close,mouth=smile,speed=0.7",
	"body=weight_r,la=front,ra=chin,hr=soft_cup,head=curious,eyes=squint,mouth=smile",
	"body=lean_fwd,la=behind,ra=shush,head=tilt_r,eyes=wink_l,mouth=smug,speed=0.8",
	"body=bow,arms=front,head=down,eyes=close,mouth=smile",
	"body=weight_r,legs=cross,arms=hip,shoulders=relaxed,head=proud,eyes=squint,mouth=smile",
	"body=weight_l,la=down,ra=cheek,hr=open,head=tilt_l,eyes=close,mouth=smile,speed=0.75",
	"body=sigh,la=heart,ra=down,shoulders=drop,head=tilt_r,eyes=close,mouth=smile",
	"body=weight_l,legs=cross,arms=cross,shoulders=relaxed,head=tilt_l,eyes=squint,mouth=smug",
	"body=sway,la=behind,ra=wave,hr=soft_cup,head=tilt_r,eyes=close,mouth=smile,speed=0.72",
	# Playful / Tsundere / Usil (10)
	"body=peek,la=glass,ra=down,head=curious,eyes=wide,mouth=o>body=close,arms=glass,hand=open,eyes=joy,mouth=grin",
	"body=weight_l,arms=shrug,shoulders=shrug,head=tilt_r,eyes=wink_r,mouth=smug",
	"body=lean_fwd,la=hip,ra=beckon,hr=open,head=tilt_l,eyes=wink_l,mouth=fang",
	"body=sigh,la=hip,ra=facepalm,head=shake,eyes=squint,mouth=frown",
	"body=weight_r,arms=cross,head=away,eyes=glare,mouth=pout,blush=0.5",
	"body=close,la=down,ra=knock,hr=fist,head=tilt_r,eyes=joy,mouth=grin",
	"body=shy_sway,la=behind,ra=scratch,head=tilt_l,eyes=squint,mouth=cat,blush=0.3",
	"body=bounce,arms=clap,hand=open,head=nod,eyes=joy,mouth=grin",
	"body=peek,la=down,ra=shush,head=curious,eyes=wink_r,mouth=cat",
	"body=lean_fwd,arms=point,hand=gun,head=tilt_l,eyes=wink_l,mouth=smug",
	# Cozy / Santai / Menggemaskan (10)
	"body=float,legs=hover,arms=stretch,head=droop,eyes=close,mouth=o",
	"body=sit,legs=swing,la=chin,ra=behind,head=tilt_r,eyes=close,mouth=smile",
	"body=sit,legs=swing,arms=wave,hand=open,head=tilt_l,eyes=joy,mouth=grin",
	"body=float,legs=hover,arms=wide,head=tilt_l,eyes=joy,mouth=smile>body=float,legs=hover,arms=heart,head=tilt_r,eyes=close,mouth=cat",
	"body=lean_back,arms=stretch,shoulders=up,head=up,eyes=close,mouth=o",
	"body=walk,legs=walk,arms=behind,head=tilt_r,eyes=joy,mouth=smile",
	"body=walk,legs=walk,la=down,ra=wave,hr=open,head=tilt_l,eyes=wink_l,mouth=grin",
	"body=sway,arms=front,shoulders=drop,head=nod,speed=0.65,eyes=close,mouth=smile",
	"body=sit,legs=swing,arms=behind,head=nod,eyes=joy,mouth=smile",
	"body=float,legs=hover,la=cheek,ra=heart,head=tilt_r,eyes=close,mouth=smile,speed=0.68",
]

const TALK_POOL: Array[String] = [
	"arms=front,head=nod", "la=front,ra=wide,head=tilt_r", "arms=hip,body=lean_back",
	"la=down,ra=point,head=tilt_r", "arms=fist_up,body=bounce",
	"body=weight_r,la=down,ra=wave,hr=open,head=tilt_r", "la=down,ra=salute",
	"body=weight_l,la=hip,ra=beckon,hr=open,head=curious",
	"arms=shrug,shoulders=shrug,head=tilt_l,mouth=cat",
	"la=heart,ra=front,head=nod,mouth=smile",
	"body=lean_fwd,la=behind,ra=point,hr=gun,head=tilt_r",
	"arms=clap,hand=open,body=bounce,mouth=grin",
	"body=shy_sway,arms=heart,hand=heart,head=tilt_l,eyes=joy,mouth=smile,blush=0.5",
	"body=weight_l,la=behind,ra=cheek,hr=soft_cup,head=tilt_r,eyes=wink_l,mouth=cat",
	"body=weight_r,la=front,ra=chin,hr=soft_cup,head=curious,eyes=squint,mouth=smile",
	"body=lean_fwd,la=behind,ra=shush,head=tilt_r,eyes=wink_l,mouth=smug",
	"body=weight_l,legs=cross,arms=cross,shoulders=relaxed,head=tilt_l,eyes=squint,mouth=smug",
	"body=bounce,arms=peace,hand=peace,head=tilt_l,eyes=joy,mouth=cat",
	"body=lean_back,la=hip,ra=point,hr=gun,head=proud,eyes=wink_r,mouth=fang",
	"body=shy_sway,la=behind,ra=scratch,head=tilt_l,eyes=squint,mouth=cat,blush=0.3",
]

static var _bags := {}

# Self-care: hands reach real landmarks on her own body (see avatar_reach.gd)
const SELF_CARE: Array[String] = [
	"body=weight_l,rreach=scalp_r,hr=claw,head=tilt_r,eyes=squint,mouth=cat",
	"body=weight_r,lreach=scalp_l,hl=claw,head=tilt_l,eyes=squint,mouth=pout,blush=0.3",
	"body=sway,lreach=hair_l,hl=soft_cup,head=tilt_r,eyes=joy,mouth=smile,blush=0.3",
	"body=sway,rreach=hair_r,hr=soft_cup,head=tilt_l,eyes=joy,mouth=smile,blush=0.3",
	"body=lean_fwd,lreach=nape,hl=claw,head=tilt_l,eyes=squint,mouth=pout,blush=0.3",
	"body=weight_r,rreach=chin,hr=point,head=curious,eyes=squint,mouth=smug",
	"body=sigh,lreach=belly,hl=open,head=tilt_l,eyes=squint,mouth=pout",
	"body=shy_sway,rreach=cheek_r,hr=soft_cup,eyes=joy,mouth=cat,blush=0.6",
]

const SLEEPY_CARE: Array[String] = [
	"body=sleepy,rreach=eye_r,hr=soft_cup,eyes=close,mouth=o",
	"body=sleepy,lreach=eye_l,hl=soft_cup,eyes=close,mouth=o",
	"body=sleepy,rreach=mouth,hr=open,eyes=close,mouth=o",
	"body=sleepy,lreach=cheek_l,hl=soft_cup,eyes=squint,mouth=smile",
]

static func idle_pool() -> Array[String]:
	var out: Array[String] = _load_custom_dances("idle")
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for _i in 24:
		var stages := 1 if rng.randf() < 0.72 else 2
		out.append(generate_combo("idle", rng, stages))
	out.append_array(SELF_CARE)
	var hour: int = int(Time.get_datetime_dict_from_system()["hour"])
	if hour >= 23 or hour < 5:
		for _k in 2:
			out.append_array(SLEEPY_CARE)
	return out

static func pool_for(vibe: String) -> Array[String]:
	var out: Array[String] = _load_custom_dances(vibe)
	for hit in SysdAPI.memory_search("dance_" + vibe, 50, "dance"):
		if typeof(hit) == TYPE_DICTIONARY and str(hit.get("kind", "")) == "dance":
			var dsl := str(hit.get("text", "")).strip_edges()
			if dsl != "" and not out.has(dsl):
				out.append(dsl)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for _i in 24:
		out.append(generate_combo(vibe, rng))
	return out

static func next_fair(key: String, pool: Array[String], rng: RandomNumberGenerator) -> String:
	if pool.is_empty():
		return "idle"
	var bag: Array = _bags.get(key, [])
	if bag.is_empty():
		bag = pool.duplicate()
		for i in range(bag.size() - 1, 0, -1):
			var j := rng.randi() % (i + 1)
			var tmp = bag[i]
			bag[i] = bag[j]
			bag[j] = tmp
	var picked: String = bag.pop_back()
	_bags[key] = bag
	return picked
