extends RefCounted

const AppLogger := preload("res://scripts/core/logger.gd")

var player: AudioStreamPlayer
var voice: Voice
var on_extend_bubble: Callable
var on_chunk_start: Callable
var _chunks: Array[String] = []
var _next_idx := 0
var _ready_wavs := {}
var _fetched := {}
var _style_id := 0
var _speed := 0.94
var _mood := "happy"
var seq := 0
var _ducked := false
var _duck_seq := 0
var _duck_mtx := Mutex.new()

func setup(p_player: AudioStreamPlayer, p_voice: Voice, p_extend_cb: Callable, p_chunk_cb := Callable()) -> void:
	player = p_player
	voice = p_voice
	on_extend_bubble = p_extend_cb
	on_chunk_start = p_chunk_cb
	player.finished.connect(on_finished)

func speak(tts_text: String, style_id := 0, speed := 0.94, mood := "happy") -> void:
	if player and player.playing:
		player.stop()
	_chunks = _split_chunks(tts_text)
	_next_idx = 0
	_ready_wavs.clear()
	_fetched.clear()
	_style_id = style_id
	_speed = speed
	_mood = mood
	seq += 1
	if _chunks.is_empty():
		set_duck(false)
		return
	if on_chunk_start.is_valid():
		on_chunk_start.call(0, _chunks.size(), 0.0)
	_fetch_chunk(0, seq)

func _fetch_chunk(idx: int, my_seq: int) -> void:
	if my_seq != seq or idx >= _chunks.size() or _fetched.has(idx):
		return
	_fetched[idx] = true
	voice.synthesize_async(_chunks[idx], func(wav_path: String):
		if my_seq != seq:
			return
		_ready_wavs[idx] = wav_path
		if idx == _next_idx and not player.playing:
			_play_next(my_seq)
		elif idx + 1 < _chunks.size():
			_fetch_chunk(idx + 1, my_seq)
	, _style_id, _speed, _mood)

func _play_next(my_seq: int) -> void:
	if my_seq != seq:
		return
	while _next_idx < _chunks.size() and _ready_wavs.has(_next_idx):
		var idx := _next_idx
		var path: String = _ready_wavs[idx]
		_ready_wavs.erase(idx)
		_next_idx += 1
		if idx + 1 < _chunks.size():
			_fetch_chunk(idx + 1, my_seq)
		if path != "" and FileAccess.file_exists(path):
			if _play_wav(path, 3.5 if idx == 0 else 2.5, idx):
				return
	if _next_idx >= _chunks.size():
		set_duck(false)
		if on_chunk_start.is_valid():
			on_chunk_start.call(-1, _chunks.size(), 0.0)

func on_finished() -> void:
	if _next_idx < _chunks.size():
		if _ready_wavs.has(_next_idx):
			_play_next(seq)
	else:
		set_duck(false)
		if on_chunk_start.is_valid():
			on_chunk_start.call(-1, _chunks.size(), 0.0)

func set_duck(enabled: bool, sync := false) -> void:
	if not enabled and not _ducked:
		return
	_ducked = enabled
	_duck_seq += 1
	var my_seq := _duck_seq
	var flag := "--duck" if enabled else "--unduck"
	var is_win := OS.get_name() == "Windows"
	var bin := ProjectSettings.globalize_path("res://scripts/system/sysd.exe" if is_win else "res://scripts/system/observe.sh")
	if not FileAccess.file_exists(bin):
		return
	var args := PackedStringArray(["observe", flag]) if is_win else PackedStringArray([flag])
	var exec_flag := func():
		_duck_mtx.lock()
		if sync or my_seq == _duck_seq:
			var out := []
			OS.execute(bin, args, out)
		_duck_mtx.unlock()
	if sync:
		exec_flag.call()
	else:
		WorkerThreadPool.add_task(exec_flag)

func _play_wav(wav_path: String, pad_sec: float, chunk_idx: int) -> bool:
	if wav_path == "" or not FileAccess.file_exists(wav_path):
		return false
	var stream := AudioStreamWAV.load_from_file(wav_path)
	if stream == null:
		return false
	set_duck(true)
	player.stream = stream
	player.pitch_scale = 1.0
	player.play()
	AppLogger.write("AUDIO", "play chunk=%d len=%.2fs wav=%s" % [chunk_idx, stream.get_length(), wav_path])
	if on_chunk_start.is_valid():
		on_chunk_start.call(chunk_idx, max(1, _chunks.size()), stream.get_length())
	if on_extend_bubble.is_valid():
		on_extend_bubble.call(stream.get_length() + pad_sec)
	return true

func _split_chunks(txt: String) -> Array[String]:
	var s := txt.strip_edges()
	var out: Array[String] = []
	while s != "":
		var first := out.is_empty()
		var max_len := 24 if first else 38
		var min_sep := 2 if first else 12
		var max_sep := 24 if first else 44
		if s.length() <= max_len:
			out.append(s)
			break
		var cut := -1
		for sep in ["！", "？", "。", "、"]:
			var idx := s.find(sep, min_sep)
			if idx != -1 and idx <= max_sep and (cut == -1 or idx < cut):
				cut = idx
		if cut == -1:
			var comma := s.rfind("、", 38)
			if comma >= 10:
				cut = comma
		if cut == -1:
			if s.length() <= 38:
				out.append(s)
				break
			cut = 35
		out.append(s.substr(0, cut + 1).strip_edges())
		s = s.substr(cut + 1).strip_edges()
	return out
