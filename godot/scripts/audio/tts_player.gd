extends RefCounted

const AppLogger := preload("res://scripts/core/logger.gd")

var player: AudioStreamPlayer
var voice: Voice
var on_extend_bubble: Callable
var queued_wav := ""
var seq := 0
var _ducked := false

func setup(p_player: AudioStreamPlayer, p_voice: Voice, p_extend_cb: Callable) -> void:
	player = p_player
	voice = p_voice
	on_extend_bubble = p_extend_cb
	player.finished.connect(on_finished)

func speak(tts_text: String, style_id := 0, speed := 0.94) -> void:
	var chunks := _split_chunks(tts_text)
	seq += 1
	var my_seq := seq
	queued_wav = ""
	voice.synthesize_async(chunks[0] if chunks.size() > 0 else "", func(wav_path: String):
		if my_seq != seq:
			return
		_play_wav(wav_path, 3.5, 0)
	, style_id, speed)
	if chunks.size() > 1:
		voice.synthesize_async(chunks[1], func(wav2: String):
			if my_seq != seq or wav2 == "" or not FileAccess.file_exists(wav2):
				return
			if player.playing:
				queued_wav = wav2
			else:
				_play_wav(wav2, 2.5, 1)
		, style_id, speed)

func speak_once(tts_text: String, style_id := 0) -> void:
	voice.synthesize_async(tts_text, func(wav_path: String):
		_play_wav(wav_path, 2.0, 0)
	, style_id)

func on_finished() -> void:
	if queued_wav != "" and FileAccess.file_exists(queued_wav):
		var path := queued_wav
		queued_wav = ""
		_play_wav(path, 2.0, 1)
	else:
		set_duck(false)

func set_duck(enabled: bool) -> void:
	if enabled == _ducked:
		return
	_ducked = enabled
	var flag := "--duck" if enabled else "--unduck"
	var obs := ProjectSettings.globalize_path("res://scripts/system/observe.sh")
	WorkerThreadPool.add_task(func():
		var out := []
		OS.execute(obs, PackedStringArray([flag]), out)
	)

func _play_wav(wav_path: String, pad_sec: float, chunk_idx: int) -> void:
	if wav_path == "" or not FileAccess.file_exists(wav_path):
		return
	var stream := AudioStreamWAV.load_from_file(wav_path)
	if stream:
		set_duck(true)
		player.stream = stream
		player.pitch_scale = 1.0
		player.play()
		AppLogger.write("AUDIO", "play chunk=%d len=%.2fs wav=%s" % [chunk_idx, stream.get_length(), wav_path])
		if on_extend_bubble.is_valid():
			on_extend_bubble.call(stream.get_length() + pad_sec)

func _split_chunks(txt: String) -> Array[String]:
	var s := txt.strip_edges()
	if s.length() <= 16:
		return [s]
	var best := -1
	for sep in ["！", "？", "。", "、"]:
		var idx := s.find(sep, 3)
		if idx != -1 and idx <= 18 and (best == -1 or idx < best):
			best = idx
	if best != -1 and best + 1 < s.length():
		var c1 := s.substr(0, best + 1).strip_edges()
		var c2 := s.substr(best + 1).strip_edges()
		if c2 != "":
			return [c1, c2]
	return [s]
