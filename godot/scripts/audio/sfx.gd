extends RefCounted

static func load_streams() -> Dictionary:
	var streams := {}
	var clap_path := ProjectSettings.globalize_path("res://sfx/clap.mp3")
	if FileAccess.file_exists(clap_path):
		var mp3 := AudioStreamMP3.new()
		mp3.data = FileAccess.get_file_as_bytes(clap_path)
		streams["clap"] = mp3
	else:
		streams["clap"] = make_clap_wav()
	streams["knock"] = make_knock_wav()
	return streams

static func make_clap_wav() -> AudioStreamWAV:
	var rate := 22050
	var count := int(rate * 0.13)
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var lp := 0.0
	for i in count:
		var tt := float(i) / float(rate)
		var env := exp(-tt * 34.0)
		if tt < 0.018:
			env *= 0.65 + 0.35 * sin(tt * 520.0)
		var n := rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, n, 0.42)
		var hp := n - lp * 0.45
		var s := clampf(hp * env * 0.95, -1.0, 1.0)
		data.encode_s16(i * 2, int(s * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w

static func make_knock_wav() -> AudioStreamWAV:
	var rate := 22050
	var count := int(rate * 0.09)
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for i in count:
		var tt := float(i) / float(rate)
		var env := exp(-tt * 48.0)
		var tone := sin(TAU * 430.0 * tt) * 0.65 + sin(TAU * 980.0 * tt) * 0.30
		var click := rng.randf_range(-1.0, 1.0) * exp(-tt * 220.0) * 0.35
		var s := clampf((tone * env + click) * 0.9, -1.0, 1.0)
		data.encode_s16(i * 2, int(s * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w
