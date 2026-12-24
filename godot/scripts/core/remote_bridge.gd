extends RefCounted

var tg_in_file := Executor.run_dir().path_join("waifu_tg_in.txt")
var tg_out_file := Executor.run_dir().path_join("waifu_tg_out.txt")
var dc_in_file := Executor.run_dir().path_join("waifu_dc_in.txt")
var dc_out_file := Executor.run_dir().path_join("waifu_dc_out.json")

var _poll_t := 0.0
var tg_pending := false
var dc_pending := false
var _tg_req_id := ""
var _dc_req_id := ""
var tg_img_path := ""

func is_remote() -> bool:
	return tg_pending or dc_pending

func channel_note() -> String:
	if tg_pending:
		return " | Channel=TELEGRAM (user sedang jauh dari laptop & chat dari HP, bukan duduk langsung di depan layar)"
	if dc_pending:
		return " | Channel=DISCORD_VC (user sedang voice call langsung denganmu di Discord dari HP; jawab singkat & akrab seperti teleponan; jika user menyuruhmu keluar VC/tutup telepon, wajib sertakan | CMD: dc:leave)"
	return ""

func take_tg_image() -> String:
	var p := tg_img_path
	tg_img_path = ""
	return p

func poll(delta: float, busy: bool, on_prompt: Callable) -> void:
	_poll_t += delta
	if _poll_t < 0.35 or busy:
		return
	_poll_t = 0.0
	if FileAccess.file_exists(dc_in_file):
		var df := FileAccess.open(dc_in_file, FileAccess.READ)
		if df != null:
			var raw_dc := df.get_as_text().strip_edges()
			df.close()
			DirAccess.remove_absolute(dc_in_file)
			var parsed_dc := _parse_ipc_payload(raw_dc)
			var dp: String = parsed_dc[1]
			if dp != "":
				_dc_req_id = parsed_dc[0]
				dc_pending = true
				on_prompt.call(dp)
				return
	if not FileAccess.file_exists(tg_in_file):
		return
	var f := FileAccess.open(tg_in_file, FileAccess.READ)
	if f == null:
		return
	var raw_tg := f.get_as_text().strip_edges()
	f.close()
	DirAccess.remove_absolute(tg_in_file)
	var parsed_tg := _parse_ipc_payload(raw_tg)
	var prompt: String = parsed_tg[1]
	if prompt != "":
		_tg_req_id = parsed_tg[0]
		tg_img_path = ""
		if prompt.begins_with("[IMG:"):
			var end_idx := prompt.find("]")
			if end_idx != -1:
				tg_img_path = prompt.substr(5, end_idx - 5).strip_edges()
				prompt = prompt.substr(end_idx + 1).strip_edges()
		tg_pending = true
		on_prompt.call(prompt)

func reply(display: String, tts_text := "", mood := "happy", leave_vc := false) -> void:
	if tg_pending:
		tg_pending = false
		var tid := _tg_req_id
		_tg_req_id = ""
		_write_atomic(tg_out_file, JSON.stringify({"id": tid, "display": display}))
	if dc_pending:
		dc_pending = false
		var did := _dc_req_id
		_dc_req_id = ""
		_write_atomic(dc_out_file, JSON.stringify({"id": did, "display": display, "tts": tts_text, "mood": mood, "leave": leave_vc}))

static func _parse_ipc_payload(raw: String) -> Array:
	if raw.begins_with("{"):
		var parsed = JSON.parse_string(raw)
		if typeof(parsed) == TYPE_DICTIONARY and parsed.has("prompt"):
			var raw_id = parsed.get("id", "")
			var raw_prompt = parsed.get("prompt", "")
			var rid := str(raw_id) if typeof(raw_id) == TYPE_STRING else ""
			var rp := str(raw_prompt).strip_edges() if typeof(raw_prompt) == TYPE_STRING else ""
			return [rid, rp]
	return ["", raw]

static func _write_atomic(path: String, content: String) -> void:
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f:
		f.store_string(content)
		f.close()
		DirAccess.rename_absolute(tmp, path)
