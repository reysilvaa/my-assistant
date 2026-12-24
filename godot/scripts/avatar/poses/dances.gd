extends RefCounted

const BY_VIBE := {
	"hype": [  # 20 moves (~145-170 BPM: EDM, funkot, nightcore, sped up)
		"body=dance,legs=step,la=wave,ra=up,hl=peace,hr=open,speed=1.5,amp=1.25,eyes=joy,mouth=grin",
		"body=jump,legs=hop,arms=fist_up,speed=1.45,amp=1.2,eyes=joy,mouth=open",
		"body=dance,legs=step,hips=wiggle,arms=wave,hand=open,speed=1.5,amp=1.2,eyes=wink_l,mouth=grin",
		"body=bounce,la=hip,ra=point,hr=gun,head=nod,speed=1.5,amp=1.15,eyes=wink_r,mouth=fang",
		"body=dance,legs=step,arms=clap,hand=open,hips=sway,speed=1.45,amp=1.2,eyes=joy,mouth=grin",
		"body=bounce,arms=up,hand=peace,hips=wiggle,speed=1.5,amp=1.2,eyes=wide,mouth=open",
		"body=dance,la=up,ra=hip,hl=open,head=tilt_r,speed=1.5,amp=1.2,eyes=joy,mouth=cat",
		"body=jump,legs=hop,arms=wide,hand=open,head=laugh,speed=1.48,amp=1.2,eyes=joy,mouth=grin",
		"body=dance,legs=step,la=point,ra=wave,hl=gun,hr=peace,hips=twist_r,speed=1.52,amp=1.2,eyes=wink_l,mouth=fang",
		"body=bounce,legs=step,arms=fist_up,hand=fist,shoulders=up,head=nod,speed=1.55,amp=1.2,eyes=joy,mouth=open",
		# Multi-stage hype combos (>)
		"body=dance,legs=step,la=up,ra=hip,hl=peace,speed=1.5,eyes=joy,mouth=grin>body=dance,legs=step,la=hip,ra=up,hr=peace,speed=1.5,eyes=wink_l,mouth=open",
		"body=bounce,arms=clap,hand=open,speed=1.5,eyes=joy,mouth=grin>body=jump,legs=hop,arms=up,hand=open,speed=1.5,eyes=wide,mouth=open",
		"body=dance,legs=step,hips=wiggle,la=point,ra=hip,hl=gun,speed=1.52,eyes=wink_r,mouth=fang>body=dance,legs=step,hips=wiggle,la=hip,ra=point,hr=gun,speed=1.52,eyes=wink_l,mouth=grin",
		"body=bounce,arms=cross,hand=fist,head=nod,speed=1.5,eyes=squint,mouth=smug>body=dance,legs=step,arms=wide,hand=open,speed=1.55,eyes=joy,mouth=open",
		"body=dance,legs=step,arms=wave,hand=peace,hips=twist_l,speed=1.5,eyes=joy,mouth=cat>body=jump,legs=hop,arms=fist_up,speed=1.5,eyes=joy,mouth=grin",
		"body=bounce,legs=step,la=cheek,ra=up,hr=peace,speed=1.48,eyes=wink_l,mouth=cat>body=dance,legs=step,la=up,ra=cheek,hl=peace,speed=1.48,eyes=wink_r,mouth=grin",
		"body=dance,hips=wiggle,arms=shrug,shoulders=shrug,speed=1.5,eyes=wink_l,mouth=cat>body=bounce,legs=step,arms=up,hand=open,speed=1.55,eyes=joy,mouth=open",
		"body=dance,legs=step,la=salute,ra=hip,speed=1.5,eyes=wink_r,mouth=grin>body=bounce,legs=hop,arms=peace,hand=peace,speed=1.5,eyes=joy,mouth=grin",
		"body=bounce,legs=step,arms=heart,hand=heart,speed=1.48,eyes=joy,mouth=smile>body=dance,legs=step,arms=wide,hand=open,speed=1.55,eyes=joy,mouth=open",
		"body=dance,legs=step,hips=wiggle,la=beckon,ra=up,hr=peace,speed=1.52,eyes=wink_l,mouth=fang>body=jump,legs=hop,arms=clap,hand=open,speed=1.52,eyes=joy,mouth=grin",
	],
	"rock": [  # 20 moves (~125-140 BPM: rock, metal, punk, j-rock)
		"body=bounce,legs=step,la=hip,ra=fist_up,hr=rock,head=nod,speed=1.3,amp=1.15,mouth=grin",
		"body=dance,arms=wide,hand=rock,head=nod,speed=1.25,amp=1.15,eyes=squint,mouth=grin",
		"body=bounce,hips=twist_l,arms=fist_up,hand=rock,head=nod,speed=1.32,mouth=open",
		"body=bounce,la=behind,ra=point,hr=rock,head=nod,speed=1.28,amp=1.15,eyes=glare,mouth=fang",
		"body=jump,legs=hop,arms=wide,hand=fist,head=shake,speed=1.32,amp=1.15,eyes=joy,mouth=open",
		"body=dance,legs=step,arms=cross,hand=rock,head=nod,speed=1.3,amp=1.15,eyes=wink_l,mouth=smug",
		"body=bounce,hips=twist_r,la=fist_up,ra=hip,hl=rock,head=nod,speed=1.32,amp=1.15,eyes=squint,mouth=fang",
		"body=dance,legs=step,la=wide,ra=up,hl=rock,hr=fist,head=shake,speed=1.3,amp=1.15,eyes=joy,mouth=open",
		"body=bounce,arms=front,hand=fist,shoulders=shrug,head=nod,speed=1.28,amp=1.1,eyes=glare,mouth=grin",
		"body=dance,hips=wiggle,la=point,ra=fist_up,hl=gun,hr=rock,head=tilt_l,speed=1.34,amp=1.15,eyes=wink_r,mouth=smug",
		# Multi-stage rock combos (>)
		"body=bounce,arms=cross,hand=fist,head=nod,speed=1.3,eyes=glare,mouth=smug>body=dance,legs=step,arms=wide,hand=rock,head=shake,speed=1.32,eyes=joy,mouth=open",
		"body=bounce,hips=twist_l,la=hip,ra=fist_up,hr=rock,speed=1.3,eyes=squint,mouth=grin>body=bounce,hips=twist_r,la=fist_up,ra=hip,hl=rock,speed=1.3,eyes=wink_l,mouth=fang",
		"body=dance,legs=step,la=point,ra=behind,hl=gun,head=nod,speed=1.3,eyes=wink_r,mouth=smug>body=jump,legs=hop,arms=fist_up,hand=rock,speed=1.34,eyes=joy,mouth=open",
		"body=bounce,legs=step,arms=fist_up,hand=rock,head=nod,speed=1.32,eyes=joy,mouth=grin>body=dance,legs=step,arms=clap,hand=open,speed=1.32,eyes=joy,mouth=grin",
		"body=dance,hips=twist_l,la=wide,ra=hip,hl=rock,speed=1.28,eyes=glare,mouth=fang>body=dance,hips=twist_r,la=hip,ra=wide,hr=rock,speed=1.28,eyes=wink_l,mouth=grin",
		"body=bounce,la=front,ra=point,hr=rock,head=nod,speed=1.3,eyes=squint,mouth=grin>body=bounce,arms=up,hand=rock,head=shake,speed=1.35,eyes=joy,mouth=open",
		"body=dance,legs=step,arms=shrug,hand=rock,head=tilt_r,speed=1.28,eyes=wink_l,mouth=smug>body=bounce,legs=step,arms=fist_up,hand=fist,speed=1.34,eyes=joy,mouth=grin",
		"body=bounce,legs=step,la=salute,ra=hip,head=nod,speed=1.3,eyes=wink_r,mouth=fang>body=dance,arms=wide,hand=rock,head=nod,speed=1.32,eyes=joy,mouth=open",
		"body=dance,hips=wiggle,la=up,ra=front,hl=rock,hr=fist,speed=1.3,eyes=squint,mouth=grin>body=jump,legs=hop,arms=wide,hand=rock,speed=1.34,eyes=joy,mouth=open",
		"body=bounce,legs=step,la=behind,ra=fist_up,hr=rock,head=nod,speed=1.32,eyes=glare,mouth=smug>body=dance,legs=step,la=fist_up,ra=behind,hl=rock,speed=1.32,eyes=wink_l,mouth=grin",
	],
	"sad": [  # 20 moves (~60-75 BPM: ballad, galau, slowed, acoustic)
		"body=sway,arms=heart,head=tilt_l,speed=0.55,amp=0.6,eyes=close,mouth=smile,brows=sad",
		"body=sway,arms=front,head=down,speed=0.5,amp=0.55,eyes=close,brows=sad",
		"body=sigh,la=heart,ra=down,head=tilt_r,speed=0.55,amp=0.6,eyes=squint",
		"body=sway,arms=hug,head=tilt_l,speed=0.52,amp=0.55,eyes=close,mouth=pout,brows=sad",
		"body=float,legs=hover,la=cheek,ra=down,head=droop,speed=0.58,amp=0.55,eyes=close,brows=worried",
		"body=sit,legs=swing,arms=heart,head=down,speed=0.52,amp=0.5,eyes=squint,brows=sad",
		"body=sway,la=behind,ra=heart,head=tilt_r,speed=0.54,amp=0.55,eyes=close,mouth=smile,brows=worried",
		"body=sway,arms=praying,head=down,speed=0.52,amp=0.55,eyes=close,brows=sad",
		"body=shy_sway,la=down,ra=cheek,hr=soft_cup,head=tilt_l,speed=0.56,amp=0.55,eyes=squint,mouth=pout",
		"body=sway,legs=cross,arms=front,head=droop,speed=0.52,amp=0.55,eyes=close,brows=sad",
		# Multi-stage gentle ballad combos (>)
		"body=sway,arms=heart,head=tilt_l,speed=0.54,amp=0.55,eyes=close,brows=sad>body=sway,arms=hug,head=tilt_r,speed=0.54,amp=0.55,eyes=close,mouth=smile",
		"body=sway,la=cheek,ra=down,head=tilt_l,speed=0.55,amp=0.55,eyes=squint,brows=worried>body=sigh,arms=front,head=down,speed=0.52,amp=0.55,eyes=close",
		"body=shy_sway,arms=praying,head=down,speed=0.52,amp=0.55,eyes=close,brows=sad>body=sway,la=heart,ra=front,head=tilt_r,speed=0.55,amp=0.55,eyes=squint,mouth=smile",
		"body=sway,legs=cross,la=behind,ra=cheek,head=tilt_r,speed=0.54,amp=0.55,eyes=close,brows=worried>body=sway,legs=cross,arms=heart,head=down,speed=0.52,amp=0.55,eyes=close",
		"body=sit,legs=swing,arms=hug,head=tilt_l,speed=0.52,amp=0.5,eyes=close,brows=sad>body=sit,legs=swing,la=cheek,ra=front,head=tilt_r,speed=0.54,amp=0.5,eyes=squint",
		"body=float,legs=hover,arms=heart,head=tilt_l,speed=0.56,amp=0.55,eyes=close,mouth=smile>body=float,legs=hover,arms=wide,head=up,speed=0.56,amp=0.55,eyes=close",
		"body=sway,la=front,ra=heart,head=droop,speed=0.54,amp=0.55,eyes=close,brows=sad>body=sway,la=heart,ra=front,head=tilt_l,speed=0.54,amp=0.55,eyes=squint,mouth=smile",
		"body=weight_l,arms=hug,head=tilt_l,speed=0.52,amp=0.55,eyes=close,brows=sad>body=weight_r,arms=heart,head=tilt_r,speed=0.52,amp=0.55,eyes=close,mouth=smile",
		"body=sway,arms=down,shoulders=drop,head=down,speed=0.5,amp=0.5,eyes=close,brows=sad>body=sway,la=cheek,ra=heart,head=tilt_r,speed=0.54,amp=0.55,eyes=squint",
		"body=shy_sway,la=heart,ra=behind,head=tilt_l,speed=0.55,amp=0.55,eyes=close,mouth=pout>body=sway,arms=praying,head=tilt_r,speed=0.52,amp=0.55,eyes=close,mouth=smile",
	],
	"chill": [  # 20 moves (~75-95 BPM: lofi, jazz, city pop, ambient)
		"body=sway,arms=front,head=nod,speed=0.75,amp=0.75,eyes=squint,mouth=smile",
		"body=float,legs=hover,arms=wide,head=tilt_r,speed=0.72,amp=0.75,eyes=close,mouth=smile",
		"body=sit,legs=swing,la=chin,ra=front,head=nod,speed=0.78,amp=0.7,mouth=smile",
		"body=sway,hips=sway,la=behind,ra=cheek,head=tilt_l,speed=0.76,amp=0.75,eyes=close,mouth=cat",
		"body=weight_l,la=hip,ra=wave,hr=soft_cup,head=nod,speed=0.8,amp=0.75,eyes=squint,mouth=smile",
		"body=sway,legs=cross,arms=hug,head=tilt_r,speed=0.74,amp=0.7,eyes=joy,mouth=smile",
		"body=sway,la=hip,ra=chin,hr=soft_cup,head=tilt_r,speed=0.76,amp=0.7,eyes=wink_l,mouth=smile",
		"body=sway,hips=sway,arms=behind,head=nod,speed=0.78,amp=0.75,eyes=close,mouth=smile",
		"body=sit,legs=swing,arms=cheek,head=tilt_l,speed=0.74,amp=0.7,eyes=joy,mouth=cat",
		"body=weight_r,la=wave,ra=hip,hl=soft_cup,head=nod,speed=0.78,amp=0.75,eyes=squint,mouth=smile",
		# Multi-stage chill combos (>)
		"body=sway,la=hip,ra=chin,head=tilt_r,speed=0.75,amp=0.75,eyes=squint,mouth=smile>body=sway,la=chin,ra=hip,head=tilt_l,speed=0.75,amp=0.75,eyes=close,mouth=cat",
		"body=weight_l,la=behind,ra=wave,hr=soft_cup,head=nod,speed=0.78,amp=0.75,eyes=wink_l,mouth=smile>body=weight_r,la=wave,ra=behind,hl=soft_cup,head=nod,speed=0.78,amp=0.75,eyes=joy,mouth=smile",
		"body=sway,hips=sway,arms=front,head=nod,speed=0.76,amp=0.75,eyes=close,mouth=smile>body=sway,hips=sway,arms=heart,head=tilt_r,speed=0.76,amp=0.75,eyes=joy,mouth=smile",
		"body=sit,legs=swing,la=chin,ra=down,head=nod,speed=0.76,amp=0.7,eyes=squint,mouth=smile>body=sit,legs=swing,arms=wide,head=tilt_l,speed=0.74,amp=0.7,eyes=close,mouth=smile",
		"body=sway,legs=cross,la=hip,ra=cheek,head=tilt_l,speed=0.74,amp=0.7,eyes=wink_r,mouth=cat>body=sway,legs=cross,arms=behind,head=nod,speed=0.76,amp=0.7,eyes=close,mouth=smile",
		"body=float,legs=hover,arms=front,head=tilt_l,speed=0.72,amp=0.75,eyes=close,mouth=smile>body=float,legs=hover,la=cheek,ra=wave,head=tilt_r,speed=0.74,amp=0.75,eyes=joy,mouth=smile",
		"body=sway,arms=stretch,head=up,speed=0.72,amp=0.7,eyes=close,mouth=smile>body=sway,arms=front,head=nod,speed=0.78,amp=0.75,eyes=squint,mouth=smile",
		"body=shy_sway,la=behind,ra=hand_mouth,head=tilt_r,speed=0.75,amp=0.7,eyes=wink_l,mouth=cat>body=sway,arms=hip,head=nod,speed=0.78,amp=0.75,eyes=joy,mouth=smile",
		"body=sway,hips=sway,la=heart,ra=wave,hr=soft_cup,speed=0.76,amp=0.75,eyes=close,mouth=smile>body=sway,hips=sway,la=wave,ra=heart,hl=soft_cup,speed=0.76,amp=0.75,eyes=joy,mouth=smile",
		"body=sway,arms=clap,hand=open,head=nod,speed=0.8,amp=0.7,eyes=joy,mouth=smile>body=sway,hips=sway,arms=behind,head=tilt_l,speed=0.76,amp=0.75,eyes=squint,mouth=cat",
	],
	"upbeat": [  # 20 moves (~100-120 BPM: pop, anime OP, upbeat)
		"body=dance,legs=step,la=wave,ra=up,hl=peace,hr=open,speed=1.08,eyes=joy,mouth=smile",
		"body=sway,hips=sway,la=hip,ra=wave,hr=peace,head=tilt_r,speed=1.05,eyes=wink_l,mouth=smile",
		"body=bounce,legs=hop,arms=up,hand=open,speed=1.1,eyes=joy,mouth=grin",
		"body=dance,legs=step,hips=wiggle,la=cheek,ra=peace,hr=peace,speed=1.1,amp=1.05,eyes=wink_r,mouth=cat",
		"body=bounce,arms=heart,hand=heart,head=tilt_l,speed=1.06,amp=1.0,eyes=joy,mouth=smile",
		"body=dance,legs=step,la=hip,ra=beckon,hr=open,head=nod,speed=1.1,amp=1.05,eyes=wink_l,mouth=grin",
		"body=sway,hips=wiggle,arms=clap,hand=open,head=tilt_r,speed=1.08,amp=1.0,eyes=joy,mouth=smile",
		"body=dance,la=peace,ra=hip,hl=peace,hips=sway,head=tilt_l,speed=1.08,amp=1.0,eyes=wink_l,mouth=cat",
		"body=bounce,legs=step,la=up,ra=wave,hl=open,hr=peace,head=nod,speed=1.12,amp=1.05,eyes=joy,mouth=grin",
		"body=dance,legs=step,arms=wide,hand=open,hips=wiggle,head=tilt_r,speed=1.1,amp=1.05,eyes=joy,mouth=smile",
		# Multi-stage upbeat pop combos (>)
		"body=dance,legs=step,la=hip,ra=peace,hr=peace,speed=1.08,eyes=wink_l,mouth=smile>body=dance,legs=step,la=peace,ra=hip,hl=peace,speed=1.08,eyes=wink_r,mouth=grin",
		"body=sway,hips=wiggle,arms=heart,hand=heart,speed=1.06,eyes=joy,mouth=smile>body=bounce,legs=step,arms=up,hand=open,speed=1.12,eyes=joy,mouth=grin",
		"body=dance,legs=step,arms=clap,hand=open,speed=1.08,eyes=joy,mouth=smile>body=dance,legs=step,la=cheek,ra=wave,hr=peace,speed=1.1,eyes=wink_l,mouth=cat",
		"body=bounce,la=point,ra=hip,hl=gun,head=tilt_l,speed=1.08,eyes=wink_r,mouth=fang>body=dance,legs=step,la=hip,ra=point,hr=gun,head=tilt_r,speed=1.08,eyes=wink_l,mouth=grin",
		"body=dance,legs=step,arms=wave,hand=open,hips=sway,speed=1.08,eyes=joy,mouth=smile>body=bounce,legs=hop,arms=peace,hand=peace,speed=1.1,eyes=joy,mouth=grin",
		"body=sway,hips=sway,la=behind,ra=salute,head=tilt_r,speed=1.06,eyes=wink_l,mouth=smile>body=dance,legs=step,arms=wide,hand=open,speed=1.1,eyes=joy,mouth=grin",
		"body=dance,legs=step,arms=shrug,shoulders=shrug,head=tilt_l,speed=1.08,eyes=wink_r,mouth=cat>body=bounce,legs=step,arms=heart,hand=heart,speed=1.08,eyes=joy,mouth=smile",
		"body=bounce,legs=step,la=wave,ra=cheek,hl=open,speed=1.1,eyes=joy,mouth=cat>body=bounce,legs=step,la=cheek,ra=wave,hr=open,speed=1.1,eyes=wink_l,mouth=smile",
		"body=dance,hips=wiggle,la=up,ra=front,hl=peace,hr=ok,speed=1.08,eyes=wink_r,mouth=grin>body=dance,legs=step,arms=clap,hand=open,speed=1.1,eyes=joy,mouth=smile",
		"body=sway,hips=sway,la=beckon,ra=hip,head=tilt_l,speed=1.06,eyes=wink_l,mouth=cat>body=bounce,legs=step,arms=up,hand=peace,speed=1.12,eyes=joy,mouth=grin",
	],
}

const IDLE_POOL: Array[String] = [
	"idle", "body=sway", "head=tilt_r", "head=droop",
	"body=float,legs=hover,arms=wide", "arms=stretch,body=lean_back",
	"body=sit,legs=swing,arms=front", "body=sit,legs=swing,la=chin,ra=front,head=tilt_l",
	"body=weight_l,la=front,ra=chin,hr=soft_cup,head=curious",
	"body=weight_r,la=behind,ra=hip,head=tilt_r,mouth=cat",
	"body=sway,arms=behind,head=tilt_l,eyes=squint,mouth=smile",
	"body=shy_sway,la=heart,ra=down,head=tilt_r,mouth=smile",
	"body=peek,la=glass,ra=down", "body=close,arms=glass,hand=open,head=curious",
	"body=walk,legs=walk,arms=down",
	"body=sway,legs=cross,la=hip,ra=cheek,head=tilt_r,mouth=cat",
	"body=weight_l,arms=hip,head=proud,mouth=smug",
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
]

static var _bags := {}

static func pool_for(vibe: String) -> Array[String]:
	var out: Array[String] = []
	out.assign(BY_VIBE.get(vibe, BY_VIBE["upbeat"]))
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
