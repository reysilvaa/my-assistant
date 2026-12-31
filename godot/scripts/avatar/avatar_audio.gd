extends RefCounted

var rms := 0.0
var bass := 0.0
var bpm := 120.0
var beat := 0.0
var _poll_t := 0.0
var _polling := false
var _tempo := 1.0

func tick(delta: float, music_playing: bool) -> float:
	var target := clampf(bpm / 120.0, 0.82, 1.22) if (music_playing and rms > 0.04) else 1.0
	_tempo = lerpf(_tempo, target, minf(1.0, delta * 1.5))
	var tempo_mul := _tempo
	beat = lerpf(beat, 0.0, minf(1.0, delta * 6.0))
	if music_playing:
		_poll_t += delta
		if _poll_t >= 0.14 and not _polling:
			_poll_t = 0.0
			_polling = true
			WorkerThreadPool.add_task(_poll_http)
	else:
		rms = lerpf(rms, 0.0, minf(1.0, delta * 5.0))
		bass = lerpf(bass, 0.0, minf(1.0, delta * 6.0))
		beat = lerpf(beat, 0.0, minf(1.0, delta * 8.0))
	return tempo_mul

func _poll_http() -> void:
	var hc := HTTPClient.new()
	var addr := OS.get_environment("SYSD_ADDR")
	if addr == "": addr = "127.0.0.1:5056"
	var sp := addr.split(":")
	var host := sp[0]
	var port := int(sp[1]) if sp.size() > 1 else 5056
	if hc.connect_to_host(host, port) == OK:
		var t0 := Time.get_ticks_msec()
		while hc.get_status() in [HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_RESOLVING] and Time.get_ticks_msec() - t0 < 250:
			hc.poll()
			OS.delay_msec(2)
		if hc.get_status() == HTTPClient.STATUS_CONNECTED:
			var hdrs := PackedStringArray(["Content-Type: application/json"])
			var tok := OS.get_environment("SYSD_TOKEN")
			if tok != "": hdrs.append("Authorization: Bearer " + tok)
			hc.request(HTTPClient.METHOD_POST, "/observe", hdrs, "{\"args\":[\"--audio-level\"]}")
			while hc.get_status() == HTTPClient.STATUS_REQUESTING and Time.get_ticks_msec() - t0 < 350:
				hc.poll()
				OS.delay_msec(2)
			if hc.has_response():
				var body := PackedByteArray()
				while hc.get_status() == HTTPClient.STATUS_BODY and Time.get_ticks_msec() - t0 < 400:
					hc.poll()
					body.append_array(hc.read_response_body_chunk())
				var parts := body.get_string_from_utf8().strip_edges().split(" ", false)
				if parts.size() >= 4:
					rms = lerpf(rms, clampf(float(parts[0]), 0.0, 1.0), 0.55)
					bass = lerpf(bass, clampf(float(parts[1]), 0.0, 1.0), 0.65)
					bpm = lerpf(bpm, clampf(float(parts[2]), 65.0, 200.0), 0.35)
					beat = maxf(beat * 0.65, clampf(float(parts[3]), 0.0, 1.0))
	hc.close()
	_polling = false
