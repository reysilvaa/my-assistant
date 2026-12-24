extends RefCounted

const BY_VIBE := {
	"hype": [  # ~145-170 BPM: EDM, funkot, nightcore, sped up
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
	],
	"rock": [  # ~125-140 BPM: rock, metal, punk, j-rock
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
	],
	"sad": [  # ~60-75 BPM: ballad, galau, slowed, acoustic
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
	],
	"chill": [  # ~75-95 BPM: lofi, jazz, city pop, ambient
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
	],
	"upbeat": [  # ~100-120 BPM: pop, anime OP, upbeat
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
	],
}

static func pool_for(vibe: String) -> Array[String]:
	var out: Array[String] = []
	out.assign(BY_VIBE.get(vibe, BY_VIBE["upbeat"]))
	return out
