extends RefCounted

# Per-finger curl shapes: [Index, Middle, Ring, Little, Thumb] (0.0=straight .. 0.95=full curl)
const SHAPES := {
	"relaxed":   [0.32, 0.44, 0.56, 0.68, 0.30],
	"open":      [0.10, 0.14, 0.20, 0.28, 0.16],
	"spread":    [0.02, 0.02, 0.02, 0.02, 0.02],
	"soft_cup":  [0.36, 0.42, 0.48, 0.54, 0.30],
	"fist":      [0.92, 0.95, 0.95, 0.95, 0.72],
	"peace":     [0.08, 0.08, 0.88, 0.92, 0.70],
	"point":     [0.06, 0.90, 0.92, 0.94, 0.72],
	"thumbs_up": [0.92, 0.94, 0.95, 0.95, 0.05],
	"ok":        [0.82, 0.10, 0.12, 0.16, 0.72],
	"rock":      [0.06, 0.92, 0.92, 0.08, 0.12],
	"pinky":     [0.92, 0.94, 0.94, 0.06, 0.72],
	"gun":       [0.06, 0.08, 0.92, 0.94, 0.06],
	"pinch":     [0.74, 0.30, 0.36, 0.44, 0.68],
	"three":     [0.08, 0.08, 0.08, 0.92, 0.70],
	"four":      [0.08, 0.08, 0.08, 0.08, 0.85],
	"heart":     [0.62, 0.92, 0.94, 0.94, 0.58],
	"claw":      [0.52, 0.55, 0.58, 0.60, 0.42],
	"middle":    [0.92, 0.06, 0.94, 0.94, 0.72],
}

static func is_valid(spec: String) -> bool:
	return SHAPES.has(spec) or _is_code(spec)

static func resolve(spec: String) -> Array:
	if SHAPES.has(spec):
		return SHAPES[spec]
	if _is_code(spec):
		var out: Array = []
		for i in 5:
			out.append(clampf(float(spec.unicode_at(i) - 48) / 9.5, 0.0, 0.95))
		return out
	return SHAPES["relaxed"]

static func _is_code(s: String) -> bool:
	if s.length() != 5:
		return false
	for i in 5:
		var c := s.unicode_at(i)
		if c < 48 or c > 57:
			return false
	return true
