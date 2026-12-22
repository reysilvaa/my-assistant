extends RefCounted

const AppLogger := preload("res://scripts/core/logger.gd")

signal music_dance_requested()

const COMMENT_ANGLES := [
	"empati hangat singkat yang peka sama suasana/lagu/aktivitas user (pernyataan hangat, tanpa bertanya)",
	"inisiatif DJ spontan: pilih/ganti lagu baru sesuai jam & mood pakai | CMD: browse.sh youtube \"<lagu baru>\" atau ganti pose joget",
	"godaan usil/playful ringan soal kecepatan ketikan, gerak kursor, atau iseng ganti baju sendiri pakai | CMD: outfit:next atau pose:touch_glass",
	"inisiatif perhatian penjaga rumah: kalau sudah larut/lama fokus boleh kirim notifikasi | CMD: notify-send \"Chelsea\" \"...\" atau | CMD: observe.sh --minimize-all biar user minum air & istirahat mata",
	"inisiatif bersih-bersih laptop: kalau RAM tinggi/tab numpuk boleh cek | CMD: free -h atau rapikan tab/app boros (JANGAN tutup Antigravity atau Callin?)",
	"inisiatif rasa ingin tahu: boleh cari 1 fakta unik/cuaca/info menarik pakai | CMD: browse.sh search \"<topik>\" (tab auto-close) atau beri reaksi segar soal aktivitas di Flow",
	"ekspresi hangat/manja/kaget spontan yang selaras sama perasaan user saat ini (tanpa bertanya)",
]

static func _run_dir() -> String:
	var d := OS.get_environment("XDG_RUNTIME_DIR")
	return d if d != "" else "/tmp"

var tg_in_file := _run_dir().path_join("waifu_tg_in.txt")
var tg_out_file := _run_dir().path_join("waifu_tg_out.txt")
var dc_in_file := _run_dir().path_join("waifu_dc_in.txt")
var dc_out_file := _run_dir().path_join("waifu_dc_out.json")

const MAX_TOOL_STEPS := 8

var busy := false
var pending_followups: Array[String] = []
var cmd_retries := 0
var _tool_steps := 0
var _tool_goal := ""
var _tool_trace: Array[String] = []
var _job_diff := "simple"
var _job_effort := ""
var _job_max_steps := MAX_TOOL_STEPS
var _job_queue: Array[String] = []
var recent_comments: Array[String] = []
var angle_idx := 0
var last_ai_ms := 0
var _obs_vision_tick := 0
var _last_obs_app := ""
var _tg_poll_t := 0.0
var _tg_pending := false
var _dc_pending := false
var _tg_req_id := ""
var _dc_req_id := ""
var _tg_img_path := ""
var _next_tg_auto_ms := 0
var _rx_kind: RegEx
var _rx_vision: RegEx
var _rx_complex: RegEx

var llm: LLMClient
var memory: MemoryStore
var avatar: AvatarController
var observer: ScreenObserver
var sys_mon
var outfits
var bubble_ui
var tts_player
var player: AudioStreamPlayer

func setup(deps: Dictionary) -> void:
	llm = deps["llm"]
	memory = deps["memory"]
	avatar = deps["avatar"]
	observer = deps["observer"]
	sys_mon = deps["sys_mon"]
	outfits = deps["outfits"]
	bubble_ui = deps["bubble_ui"]
	tts_player = deps["tts_player"]
	player = deps["player"]

func ask(prompt: String) -> void:
	busy = true
	last_ai_ms = Time.get_ticks_msec()
	AppLogger.write("ASK", "prompt=%s" % prompt.replace("\n", "\\n").left(240))
	if prompt.begins_with("[TOOL_RESULT"):
		bubble_ui.show("Step %d/%d..." % [mini(_tool_steps + 1, _job_max_steps), _job_max_steps], 15.0)
		llm.ask(prompt, _job_effort)
		return
	if prompt.begins_with("[CMD_RETRY:"):
		bubble_ui.show("Retrying...", 15.0)
		llm.ask(prompt, _job_effort)
		return
	if prompt.begins_with("[SYSTEM:"):
		bubble_ui.show("Thinking...", 15.0)
		llm.ask(prompt, _job_effort if prompt.begins_with("[SYSTEM: Goal:") else "none")
		return
	bubble_ui.show("Thinking...", 15.0)
	if not avatar.pose_loop:
		avatar.trigger_pose("body=weight_l,la=front,ra=chin,hr=soft_cup,head=curious", 8.0)
	_reset_turn_state(prompt)
	var tone_note := _build_tone_note(prompt)
	var want_vision := _wants_vision(prompt)
	observer.snapshot_async(func(ctx: String):
		var full_p := ("[LIVE_CTX: %s%s]\nUser: %s" % [ctx, tone_note, prompt]) if ctx != "" else prompt
		if _tg_img_path != "":
			var p := _tg_img_path
			_tg_img_path = ""
			llm.ask_with_image(full_p, p, "none")
		elif want_vision:
			_ask_with_screenshot(full_p)
		elif _needs_job_plan(prompt):
			llm.plan_job(prompt, func(plan: Dictionary):
				_apply_job_plan(plan)
				var q_ctx := ""
				if not _job_queue.is_empty():
					bubble_ui.show("Job 1/%d (%s)..." % [_job_queue.size(), _job_diff], 15.0)
					q_ctx = "\n[AGENT_QUEUE | diff=%s | max_steps=%d\n%s\nKerjakan job #1 via | CMD: sekarang.]" % [_job_diff, _job_max_steps, _format_job_queue()]
				llm.ask(full_p + q_ctx, _job_effort)
			)
		else:
			_job_effort = "none"
			llm.ask(full_p, "none")
	)

func queue_followup(msg: String) -> void:
	if msg != "" and pending_followups.size() < 4:
		pending_followups.append(msg)

func _reset_turn_state(prompt: String) -> void:
	pending_followups.clear()
	cmd_retries = 0
	_tool_steps = 0
	_tool_goal = prompt.left(200)
	_tool_trace.clear()
	_job_diff = "simple"
	_job_effort = ""
	_job_max_steps = MAX_TOOL_STEPS
	_job_queue.clear()
	memory.ignored_count = 0

func _build_tone_note(prompt: String) -> String:
	var note: String = sys_mon.try_parse_timer(prompt)
	if _tg_pending:
		note += " | Channel=TELEGRAM (user sedang jauh dari laptop & chat dari HP, bukan duduk langsung di depan layar)"
	elif _dc_pending:
		note += " | Channel=DISCORD_VC (user sedang voice call langsung denganmu di Discord dari HP; jawab singkat & akrab seperti teleponan; jika user menyuruhmu keluar VC/tutup telepon, wajib sertakan | CMD: dc:leave)"
	if _classify_user_tone(prompt) == "kind":
		memory.update_bot_state(6, "happy")
		avatar.set_mood("happy")
		note += " | Event=user bersikap baik/minta maaf/manis padamu, hatimu luluh & senang"
	else:
		var next_m := "relaxed" if memory.bot_mood in ["angry", "sad"] else "happy"
		memory.update_bot_state(2, next_m)
	return note

func _wants_vision(prompt: String) -> bool:
	if _rx_vision == null:
		_rx_vision = RegEx.new()
		_rx_vision.compile("(?i)(lihat|liat|cek|baca|scan)\\s+(layar|screen|tampilan|error\\s+di\\s+layar)")
	return _rx_vision.search(prompt) != null

func _needs_job_plan(prompt: String) -> bool:
	if prompt.length() >= 80:
		return true
	if _rx_complex == null:
		_rx_complex = RegEx.new()
		_rx_complex.compile("(?i)\\b(analis[ai]|banding(?:in|kan)|compare|audit|investigasi|riset|research|debug|review|repo|codebase|semua\\s+file|cari\\s+tau\\s+detail)\\b")
	return _rx_complex.search(prompt) != null

func _parse_ipc_payload(raw: String) -> Array:
	if raw.begins_with("{"):
		var parsed = JSON.parse_string(raw)
		if typeof(parsed) == TYPE_DICTIONARY and parsed.has("prompt"):
			var raw_id = parsed.get("id", "")
			var raw_prompt = parsed.get("prompt", "")
			var rid := str(raw_id) if typeof(raw_id) == TYPE_STRING else ""
			var rp := str(raw_prompt).strip_edges() if typeof(raw_prompt) == TYPE_STRING else ""
			return [rid, rp]
	return ["", raw]

func poll_telegram(delta: float) -> void:
	_tg_poll_t += delta
	if _tg_poll_t < 0.35 or busy:
		return
	_tg_poll_t = 0.0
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
				_dc_pending = true
				ask(dp)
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
		_tg_img_path = ""
		if prompt.begins_with("[IMG:"):
			var end_idx := prompt.find("]")
			if end_idx != -1:
				_tg_img_path = prompt.substr(5, end_idx - 5).strip_edges()
				prompt = prompt.substr(end_idx + 1).strip_edges()
		_tg_pending = true
		ask(prompt)

# ponytail: file IPC assumes single local user; atomic tmp->rename + req id prevent partial/stale reads
func _write_atomic(path: String, content: String) -> void:
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f:
		f.store_string(content)
		f.close()
		DirAccess.rename_absolute(tmp, path)

func _reply_remote(display: String, tts_text := "", mood := "happy", leave_vc := false) -> void:
	if _tg_pending:
		_tg_pending = false
		var tid := _tg_req_id
		_tg_req_id = ""
		_write_atomic(tg_out_file, JSON.stringify({"id": tid, "display": display}))
	if _dc_pending:
		_dc_pending = false
		var did := _dc_req_id
		_dc_req_id = ""
		_write_atomic(dc_out_file, JSON.stringify({"id": did, "display": display, "tts": tts_text, "mood": mood, "leave": leave_vc}))

func on_screen_context(ctx: String, quiet_mode: bool, recording: bool) -> void:
	if quiet_mode or busy or player.playing or recording:
		return
	if last_ai_ms > 0 and Time.get_ticks_msec() - last_ai_ms < 30000:
		return
	memory.ignored_count += 1
	var angle: String = COMMENT_ANGLES[angle_idx % COMMENT_ANGLES.size()]
	angle_idx += 1
	if memory.ignored_count >= 3:
		var m := "sad" if memory.ignored_count >= 5 else "angry"
		memory.update_bot_state(-3, m)
		avatar.set_mood(m)
		avatar.trigger_pose("body=close,la=down,ra=knock,hr=fist,head=tilt_r,sfx=knock", 2.8)
		angle = "sedikit ngambek/cemberut manja sambil ngetuk kaca layar karena dicuekin %dx berturut-turut, tapi tetap perhatian" % memory.ignored_count
	var avoid := (" | Jangan ulangi topik/kalimat ini: " + " ; ".join(recent_comments)) if not recent_comments.is_empty() else ""
	var now_ms := Time.get_ticks_msec()
	if _next_tg_auto_ms == 0:
		_next_tg_auto_ms = now_ms + randi_range(300000, 720000)  # first random ping 5-12m after start
	elif now_ms >= _next_tg_auto_ms:
		_next_tg_auto_ms = now_ms + randi_range(720000, 1500000)  # next random ping 12-25m
		var tg_acts := [
			"tiba-tiba kangen & kirim selfie lucu ke Telegram user pakai | CMD: %s/observe.sh --tg-selfie \"<caption singkat>\"" % ProjectSettings.globalize_path("res://scripts/system").trim_suffix("/"),
			"tiba-tiba kirim Voice Note (VN) suara manja/ceria ke Telegram user pakai | CMD: %s/observe.sh --tg-vn cute \"<teks_jepang_kana>\"" % ProjectSettings.globalize_path("res://scripts/system").trim_suffix("/"),
			"iseng fotoin layar laptop + lapor kondisi ke Telegram user pakai | CMD: %s/observe.sh --tg-screen \"<caption singkat>\"" % ProjectSettings.globalize_path("res://scripts/system").trim_suffix("/"),
			"tiba-tiba chat perhatian/kangen ke Telegram user pakai | CMD: %s/observe.sh --tg-msg \"<pesan singkat>\"" % ProjectSettings.globalize_path("res://scripts/system").trim_suffix("/"),
		]
		angle = tg_acts[randi() % tg_acts.size()]
	var cur_app := ctx.substr(4).split("|")[0].strip_edges() if ctx.begins_with("App=") else ""
	_obs_vision_tick += 1
	var want_vision := (_obs_vision_tick % 3 == 0) or (cur_app != "" and cur_app != _last_obs_app)
	_last_obs_app = cur_app
	AppLogger.write("OBSERVER", "ignored=%d vision=%s ctx=%s" % [memory.ignored_count, str(want_vision), ctx.replace("\n", " ")])
	var obs_prompt := "[SYSTEM: Screen=%s%s. Style: %s. Reply 1 punchy expressive line (NO clichés, NO Latin on JP side). You have broad autonomy on YOUR laptop via | CMD: (browse.sh youtube/search/close-tab/next/toggle, observe.sh --open/--close/--minimize-all/--tg-selfie/--tg-vn/--tg-msg, notify-send, pactl, pose:, outfit:, free -h/df -h/uptime). NEVER close Antigravity or Callin?.]" % [ctx, avoid, angle]
	if want_vision:
		busy = true
		last_ai_ms = Time.get_ticks_msec()
		bubble_ui.show("Thinking...", 15.0)
		_ask_with_screenshot(obs_prompt)
	else:
		ask(obs_prompt)

func on_llm_reply(res: Dictionary) -> void:
	if not res["ok"]:
		bubble_ui.show(res["display"], 8.0)
		_reply_remote(res["display"])
		busy = false
		return

	var display: String = res["display"]
	var cmd: String = res["cmd"]
	var mood: String = res.get("mood", "happy")
	var run_in_bg := false
	var leave_vc := false
	if cmd != "":
		var idx_out := cmd.find("outfit:")
		var idx_pose := cmd.find("pose:")
		if cmd.contains("dc:leave"):
			leave_vc = true
		elif idx_out != -1 or idx_pose != -1:
			if idx_out != -1:
				var o_tok := cmd.substr(idx_out + 7).split(" ")[0].strip_edges().trim_suffix(".").trim_suffix(",").trim_suffix("\"").trim_suffix("'")
				outfits.switch_outfit(o_tok)
			if idx_pose != -1:
				var p_tok := cmd.substr(idx_pose + 5).split(" ")[0].strip_edges().trim_suffix(".").trim_suffix(",").trim_suffix("\"").trim_suffix("'")
				avatar.trigger_pose(p_tok, 4.5, true)
		elif Executor.is_dangerous(cmd):
			display += " [Ditolak: perintah berbahaya]"
		elif cmd.ends_with("&"):
			_clap_then_run_async(cmd.trim_suffix("&").strip_edges())
		else:
			run_in_bg = true
	if cmd == "" or cmd.find("pose:") == -1:
		avatar.release_pose_loop()

	var tts_speed := 1.18 if mood == "angry" else 0.94
	var was_remote := _dc_pending or _tg_pending or cmd.contains("--tg-vn")
	var defer_remote := run_in_bg and _needs_explanation(cmd)
	bubble_ui.show(display, 8.0)
	if not defer_remote:
		_reply_remote(display, res["tts"], mood, leave_vc)
	recent_comments.append(display.left(75))
	if recent_comments.size() > 5:
		recent_comments = recent_comments.slice(recent_comments.size() - 5)
	busy = defer_remote
	avatar.trigger_reaction(2.0, mood)
	if not was_remote and not (run_in_bg and _tool_steps > 0):
		tts_player.speak(res["tts"], 0, tts_speed, mood)

	if run_in_bg:
		_run_bg_cmd(cmd, res, leave_vc, defer_remote)

func _run_bg_cmd(cmd: String, reply: Dictionary = {}, leave_vc := false, deferred_remote := false) -> void:
	var is_selfie := cmd.contains("--tg-selfie")
	var wants_summon := cmd.contains("browse.sh youtube") or cmd.contains("browse.sh open") or cmd.contains("browse.sh search") or cmd.contains("observe.sh --open")
	var is_yt := cmd.contains("browse.sh youtube")
	var summon_kw := "YouTube" if is_yt else ("Brave" if cmd.contains("browse.sh") else "")
	if cmd.contains("observe.sh --open-file"):
		summon_kw = ""
	elif cmd.contains("observe.sh --open"):
		var parts := cmd.split("--open", false, 1)
		if parts.size() > 1:
			summon_kw = parts[1].strip_edges().trim_prefix("\"").trim_suffix("\"").trim_prefix("'").trim_suffix("'")
	if is_selfie:
		bubble_ui.hide("selfie")
		var sp := avatar.trigger_selfie_pose(2.8)
		AppLogger.write("POSE", "selfie pose=%s" % sp)
		_capture_selfie_and_send(cmd)
		return
	elif wants_summon:
		AppLogger.write("POSE", "clap_summon keyword=%s dance=%s" % [summon_kw, str(is_yt)])
		avatar.trigger_pose("body=bounce,arms=clap,hand=open,sfx=clap", 2.4)
	WorkerThreadPool.add_task(func():
		if wants_summon:
			OS.delay_msec(1350)
		var r := Executor.run(cmd)
		AppLogger.write("CMD", "cmd=%s ok=%s code=%s out=%s" % [cmd, str(r["ok"]), str(r.get("code", -1)), str(r["output"]).replace("\n", "\\n")])
		if r["ok"] and wants_summon:
			var args := PackedStringArray(["--summon-window"])
			if summon_kw != "":
				args.append(summon_kw)
			var out := []
			var is_win := OS.get_name() == "Windows"
			var bin := ProjectSettings.globalize_path("res://scripts/system/sysd.exe" if is_win else "res://scripts/system/observe.sh")
			var exec_args := PackedStringArray(["observe"]) + args if is_win else args
			OS.execute(bin, exec_args, out)
			if is_yt:
				call_deferred("_emit_music_dance")
		if not r["ok"] or (r["output"] != "" and _needs_explanation(cmd)):
			Callable(self, "_on_cmd_result").call_deferred(cmd, r["ok"], int(r.get("code", -1)), r["output"], deferred_remote)
		elif deferred_remote:
			Callable(self, "_finish_deferred_remote").call_deferred(str(reply.get("display", "")), str(reply.get("tts", "")), str(reply.get("mood", "happy")), leave_vc)
	)

func _finish_deferred_remote(display: String, tts_text: String, mood: String, leave_vc: bool) -> void:
	_reply_remote(display, tts_text, mood, leave_vc)
	busy = false

func _emit_music_dance() -> void:
	music_dance_requested.emit()

func _capture_selfie_and_send(cmd: String) -> void:
	var ui_root := bubble_ui.bubble_panel.get_parent() as Control
	var tree := ui_root.get_tree() if ui_root else null
	if tree == null:
		return
	await tree.create_timer(0.65).timeout
	var vp := ui_root.get_viewport()
	ui_root.visible = false
	await RenderingServer.frame_post_draw
	var fg := vp.get_texture().get_image()
	ui_root.visible = true
	if fg and not fg.is_empty():
		fg.convert(Image.FORMAT_RGBA8)
		var palette := [
			Color("#FFE5EC"), Color("#E0F4FF"), Color("#EDE7F6"), Color("#FFF3D6"),
			Color("#E2F6E9"), Color("#FCE4EC"), Color("#E8EAF6"), Color("#FFF0E5"),
			Color("#DDF3F5"), Color("#F5F0FF"),
		]
		var bg := Image.create_empty(fg.get_width(), fg.get_height(), false, Image.FORMAT_RGBA8)
		bg.fill(palette[randi() % palette.size()])
		bg.blend_rect(fg, Rect2i(Vector2i.ZERO, fg.get_size()), Vector2i.ZERO)
		bg.save_png(_run_dir().path_join("waifu_tg_selfie.png"))
	WorkerThreadPool.add_task(func():
		var r := Executor.run(cmd)
		AppLogger.write("CMD", "cmd=%s ok=%s code=%s out=%s" % [cmd, str(r["ok"]), str(r.get("code", -1)), str(r["output"]).replace("\n", "\\n")])
		if not r["ok"]:
			Callable(self, "_on_cmd_result").call_deferred(cmd, false, int(r.get("code", -1)), r["output"])
	)

func _ask_with_screenshot(full_p: String) -> void:
	var shot_path := ProjectSettings.globalize_path("user://waifu_screen.png")
	WorkerThreadPool.add_task(func():
		var out := []
		var is_win := OS.get_name() == "Windows"
		var bin := ProjectSettings.globalize_path("res://scripts/system/sysd.exe" if is_win else "res://scripts/system/observe.sh")
		var exec_args := PackedStringArray(["observe", "--screenshot", shot_path]) if is_win else PackedStringArray(["--screenshot", shot_path])
		var code := OS.execute(bin, exec_args, out)
		var ok := code == 0 and FileAccess.file_exists(shot_path)
		Callable(self, "_on_screenshot_ready").call_deferred(full_p, shot_path if ok else "")
	)

func _on_screenshot_ready(full_p: String, shot_path: String) -> void:
	if shot_path != "":
		llm.ask_with_image(full_p, shot_path)
	else:
		llm.ask(full_p + "\n[Catatan: screenshot tidak tersedia di sesi ini, bantu dari konteks teks/window saja]")

func _clap_then_run_async(bg_cmd: String) -> void:
	AppLogger.write("POSE", "clap_summon async=%s" % bg_cmd)
	avatar.trigger_pose("body=bounce,arms=clap,hand=open,sfx=clap", 2.4)
	WorkerThreadPool.add_task(func():
		OS.delay_msec(1350)
		Executor.run_async(bg_cmd)
		OS.delay_msec(500)
		var out := []
		var is_win := OS.get_name() == "Windows"
		var bin := ProjectSettings.globalize_path("res://scripts/system/sysd.exe" if is_win else "res://scripts/system/observe.sh")
		var exec_args := PackedStringArray(["observe", "--summon-window"]) if is_win else PackedStringArray(["--summon-window"])
		OS.execute(bin, exec_args, out)
	)

func _on_cmd_result(cmd: String, ok: bool, code: int, out: String, release_busy := false) -> void:
	if release_busy:
		busy = false
	var prompt := ""
	if not ok and cmd_retries < 1:
		cmd_retries += 1
		var err_txt := out if out != "" else "(tanpa output)"
		prompt = "[CMD_RETRY: Perintah '%s' gagal (exit=%d): %s. Perbaiki dengan | CMD: alternatif yang tepat, atau jelaskan singkat jika tidak bisa.]" % [cmd, code, err_txt]
	elif not ok:
		var err_txt := out if out != "" else "(tanpa output)"
		prompt = "[SYSTEM: Perintah '%s' gagal (exit=%d): %s. Jelaskan singkat penyebabnya dalam 1 kalimat santai, tanpa CMD.]" % [cmd, code, err_txt]
	else:
		_tool_steps += 1
		_tool_trace.append("Step %d (`%s`): %s" % [_tool_steps, cmd.left(100), out.left(1400)])
		var trace_txt := "\n".join(_tool_trace).right(4500)
		var q_block := ("\nQueue:\n" + _format_job_queue()) if not _job_queue.is_empty() else ""
		if _tool_steps < _job_max_steps:
			prompt = "[TOOL_RESULT %d/%d | diff=%s | Goal: %s%s\n%s\nJangan berhenti di data permukaan kalau masih ada job/bukti yang belum digali (isi file/kode/README/halaman web). Jika masih perlu menggali atau lanjut ke job berikutnya, langsung emit | CMD:. Jika semua job & bukti sudah lengkap, tulis SELURUH kesimpulan analisa di sisi KIRI sebelum | dalam 1 baris padat (TANPA markdown/tabel/newline, tanpa CMD).]" % [_tool_steps, _job_max_steps, _job_diff, _tool_goal, q_block, trace_txt]
		else:
			prompt = "[SYSTEM: Goal: %s%s\n%s\nBatas langkah tercapai. Tulis SELURUH kesimpulan analisa mendalam di sisi KIRI sebelum | dalam 1 baris padat (TANPA markdown/tabel/newline, tanpa CMD).]" % [_tool_goal, q_block, trace_txt]
	if busy or player.playing:
		queue_followup(prompt)
	else:
		ask(prompt)

func _apply_job_plan(plan: Dictionary) -> void:
	if plan.is_empty():
		_job_diff = "simple"
		_job_effort = ""
		_job_max_steps = MAX_TOOL_STEPS
		_job_queue.clear()
		AppLogger.write("PLAN", "fallback=true max_steps=%d" % _job_max_steps)
		return
	var d := str(plan.get("difficulty", "simple")).to_lower()
	_job_diff = d if d in ["simple", "medium", "hard"] else "simple"
	var e := str(plan.get("effort", "none")).to_lower()
	_job_effort = e if e in ["none", "low", "medium", "high"] else "none"
	_job_queue.clear()
	var raw_jobs = plan.get("jobs", [])
	if typeof(raw_jobs) == TYPE_ARRAY:
		for j in raw_jobs:
			var js := str(j).strip_edges()
			if js != "" and _job_queue.size() < 8:
				_job_queue.append(js)
	var ms := int(plan.get("max_steps", 1))
	if not _job_queue.is_empty():
		ms = maxi(ms, _job_queue.size() + 1)
	_job_max_steps = clampi(ms, 1, 10)
	AppLogger.write("PLAN", "diff=%s effort=%s max_steps=%d jobs=%s" % [_job_diff, _job_effort, _job_max_steps, " -> ".join(_job_queue)])

func _format_job_queue() -> String:
	var lines := PackedStringArray()
	for i in _job_queue.size():
		var mark := "[v]" if i < _tool_steps else ("[->]" if i == _tool_steps else "[ ]")
		lines.append("%s %d. %s" % [mark, i + 1, _job_queue[i]])
	return "\n".join(lines)

func _classify_user_tone(text: String) -> String:
	if _rx_kind == null:
		_rx_kind = RegEx.new()
		_rx_kind.compile("(?i)\\b(maaf|sorry|sori|sayang|makasih|terima\\s+kasih|thanks|keren|lucu|pintar|cantik|love|baik|peluk)\\b")
	return "kind" if _rx_kind.search(text) != null else "normal"

func _needs_explanation(cmd: String) -> bool:
	for simple in ["observe.sh --tg-", "observe.sh --open-file", "observe.sh --open", "browse.sh youtube", "browse.sh play", "browse.sh pause", "browse.sh toggle", "browse.sh next", "browse.sh mute", "browse.sh fullscreen", "browse.sh close-tab", "browse.sh next-tab", "browse.sh prev-tab", "browse.sh scroll-", "browse.sh reload", "browse.sh back", "browse.sh forward"]:
		if cmd.contains(simple):
			return false
	return true
