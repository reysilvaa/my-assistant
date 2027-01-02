extends RefCounted

const AppLogger := preload("res://scripts/core/logger.gd")
const RemoteBridge := preload("res://scripts/core/remote_bridge.gd")
const LLMTasks := preload("res://scripts/core/llm_tasks.gd")
const SysdAPI := preload("res://scripts/core/sysd_api.gd")
const CmdRunner := preload("res://scripts/core/cmd_runner.gd")

signal music_dance_requested()

const COMMENT_ANGLES := [
	"get-to-know-you: tanya 1 hal personal santai tentang Kakak yang belum ada di [USER_PROFILE] (hobi, makanan favorit, mimpi, film, kebiasaan, atau kenangan seru) biar makin kenal — boleh pakai | CHOICES:",
	"cerita mini spontan: LANGSUNG ceritain kisah pendek lucu/polos atau petualangan khayalan Chelsea di dalam laptop / dunia nyata (2 kalimat singkat yang seru, JANGAN cuma janji, TIDAK usah bahas layar)",
	"curhat & celoteh random: LANGSUNG cerita hal aneh yang baru kepikiran (mimpi semalam, pengen jalan-jalan, atau bayangin jadi manusia) dengan nada ceria/manja (TIDAK usah bahas layar)",
	"fun knowledge / trivia: LANGSUNG sebutkan 1 fakta unik & menarik (isi faktanya, JANGAN cuma janji/tease) dari sains, sejarah, luar angkasa, musik, psikologi, atau budaya Jepang (TIDAK usah bahas layar)",
	"would-you-rather / imajinasi polos: lempar 1 pertanyaan lucu atau pilihan seru (mis. 'lebih pilih X atau Y?') pakai | CHOICES: <opt1> / <opt2> (TIDAK usah bahas layar)",
	"perhatian hangat sesuai jam & suasana: ingatkan minum air, peregangan, atau tanya kabar/mood Kakak hari ini dengan hangat",
	"godaan usil/playful ringan atau iseng ketuk kaca pakai | CMD: pose:body=close,la=down,ra=knock,hr=fist,head=tilt_r,sfx=knock",
	"reaksi segar & singkat soal musik, aktivitas layar, atau cuaca/suasana hari ini (jangan klise)",
]

const TOPIC_SEEDS := [
	"antariksa & planet", "hewan unik", "makanan & jajanan", "mimpi & imajinasi",
	"musik & lirik", "psikologi unik", "mitologi & legenda", "teknologi masa depan",
	"film & anime", "kebiasaan sehari-hari", "teka-teki lucu", "sejarah aneh",
	"game klasik", "kopi/teh/minuman", "jalan-jalan & tempat impian", "fakta tubuh manusia",
	"bahasa & kata unik", "superpower khayalan",
]

var _rng := RandomNumberGenerator.new()
var _angle_bag: Array[int] = []
var _topic_bag: Array[int] = []
var remote := RemoteBridge.new()

const MAX_TOOL_STEPS := 8

var busy := false
var pending_followups: Array[String] = []
var cmd_retries := 0
var _last_failed_cmd := ""
var _tool_steps := 0
var _tool_goal := ""
var _tool_trace: Array[String] = []
var _goal_seq := 0
var _ran_cmds := {}
var _job_diff := "simple"
var _job_effort := ""
var _job_max_steps := MAX_TOOL_STEPS
var _job_queue: Array[String] = []
var _ask_queue: Array[String] = []
var _silent_req := false
const MAX_ASK_QUEUE := 5
var recent_comments: Array[String] = []
var angle_idx := 0
var last_ai_ms := 0
var _obs_vision_tick := 0
var _last_obs_app := ""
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
	var is_internal := prompt.begins_with("[TOOL_RESULT") or prompt.begins_with("[CMD_RETRY:") or prompt.begins_with("[SYSTEM:")
	if not is_internal:
		bubble_ui._clear_confirm()
	if busy and not is_internal:
		if _ask_queue.size() < MAX_ASK_QUEUE:
			_ask_queue.append(prompt)
			bubble_ui.show("Antri (#%d)..." % _ask_queue.size(), 4.0)
			AppLogger.write("QUEUE", "added size=%d prompt=%s" % [_ask_queue.size(), prompt.left(120)])
		return
	if busy and prompt.begins_with("[SYSTEM:") and not prompt.begins_with("[SYSTEM: Goal:"):
		return
	busy = true
	last_ai_ms = Time.get_ticks_msec()
	AppLogger.write("ASK", "prompt=%s" % prompt.replace("\n", "\\n").left(240))
	if prompt.begins_with("[TOOL_RESULT"):
		if not bubble_ui.bubble_panel.visible:
			bubble_ui.show("...", 15.0)
		llm.ask(prompt, _job_effort if _job_effort != "" and _job_effort != "none" else "low")
		return
	if prompt.begins_with("[CMD_RETRY:"):
		if not bubble_ui.bubble_panel.visible:
			bubble_ui.show("...", 15.0)
		llm.ask(prompt, _job_effort)
		return
	if prompt.begins_with("[SYSTEM:"):
		if not prompt.begins_with("[SYSTEM: Goal:"):
			_tool_goal = ""
			_tool_steps = 0
			_tool_trace.clear()
		# Prefetch silently in background: don't wake avatar/bubble until reply text arrives
		_silent_req = not prompt.begins_with("[SYSTEM: Goal:")
		if not _silent_req:
			bubble_ui.show("...", 15.0)
		llm.ask(prompt, _job_effort if prompt.begins_with("[SYSTEM: Goal:") else "none")
		return
	_silent_req = false
	bubble_ui.show("...", 15.0)
	if not avatar.pose_loop:
		avatar.trigger_pose("body=weight_l,la=front,ra=chin,hr=soft_cup,head=curious", 8.0)
	_reset_turn_state(prompt)
	var lp := prompt.to_lower()
	for kw in ["banding", "perbandingan", "analisa", "analisis", "jelaskan", "kenapa", "perbedaan", "compare", "review", "debug", "refactor", "arsitektur"]:
		if lp.contains(kw):
			_job_effort = "medium"
			break
	var tone_note := _build_tone_note(prompt)
	var low_p := prompt.strip_edges().to_lower()
	if observer.last_error_ctx != "" and (low_p == "gas" or low_p == "fix" or low_p == "perbaiki"):
		var err_ctx := observer.last_error_ctx
		observer.last_error_ctx = ""
		prompt = "Perbaiki error yang terdeteksi di layar ini dengan langkah konkret: " + err_ctx
	var want_vision := _wants_vision(prompt)
	observer.snapshot_async(func(ctx: String):
		var full_p := ("[LIVE_CTX: %s%s]\nUser: %s" % [ctx, tone_note, prompt]) if ctx != "" else prompt
		var tg_img := remote.take_tg_image()
		if tg_img != "":
			llm.ask_with_image(full_p, tg_img, "none")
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
	_goal_seq += 1
	_ran_cmds.clear()
	pending_followups.clear()
	cmd_retries = 0
	_last_failed_cmd = ""
	_tool_steps = 0
	_tool_goal = prompt.left(200)
	_tool_trace.clear()
	_job_diff = "simple"
	_job_effort = ""
	_job_max_steps = MAX_TOOL_STEPS
	_job_queue.clear()
	memory.ignored_count = 0

func _build_tone_note(prompt: String) -> String:
	var note: String = sys_mon.try_parse_timer(prompt) + remote.channel_note()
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

func poll_telegram(delta: float) -> void:
	remote.poll(delta, busy, ask)

func _reply_remote(display: String, tts_text := "", mood := "happy", leave_vc := false) -> void:
	remote.reply(display, tts_text, mood, leave_vc)

func _pick_bag(bag: Array[int], size: int) -> int:
	if bag.is_empty():
		_rng.randomize()
		for i in size:
			bag.append(i)
		for i in range(size - 1, 0, -1):
			var j := _rng.randi() % (i + 1)
			var tmp := bag[i]; bag[i] = bag[j]; bag[j] = tmp
	return bag.pop_back()

func on_screen_context(ctx: String, quiet_mode: bool, recording: bool) -> void:
	if quiet_mode or busy or player.playing or recording:
		return
	if ctx.contains("Alert: terdeteksi error/crash") and observer.last_error_ctx != "":
		bubble_ui.show("Eh, ada error di layar! Mau aku bantu fix?", 10.0)
		bubble_ui.show_choices(["Fix", "Ignore"], func(picked: String):
			if picked == "Fix": ask("fix")
		)
		return
	if last_ai_ms > 0 and Time.get_ticks_msec() - last_ai_ms < 30000:
		return
	memory.ignored_count += 1
	var angle: String = COMMENT_ANGLES[_pick_bag(_angle_bag, COMMENT_ANGLES.size())]
	var topic: String = TOPIC_SEEDS[_pick_bag(_topic_bag, TOPIC_SEEDS.size())]
	angle += " (tema segar: %s)" % topic
	if memory.ignored_count >= 3:
		var m := "sad" if memory.ignored_count >= 5 else "angry"
		memory.update_bot_state(-3, m)
		avatar.set_mood(m)
		avatar.trigger_pose("body=close,la=down,ra=knock,hr=fist,head=tilt_r,sfx=knock", 2.8)
		angle = "sedikit ngambek/cemberut manja sambil ngetuk kaca layar karena dicuekin %dx berturut-turut, tapi tetap perhatian" % memory.ignored_count
	var avoid := (" | Jangan ulangi topik/kalimat ini: " + " ; ".join(recent_comments)) if not recent_comments.is_empty() else ""
	var now_ms := Time.get_ticks_msec()
	var has_tg := llm._load_env("TELEGRAM_BOT_TOKEN").strip_edges() != ""
	if _next_tg_auto_ms == 0:
		_next_tg_auto_ms = now_ms + randi_range(300000, 720000)  # first random ping 5-12m after start
	elif has_tg and now_ms >= _next_tg_auto_ms:
		_next_tg_auto_ms = now_ms + randi_range(720000, 1500000)  # next random ping 12-25m
		var tg_acts := [
			"tiba-tiba kangen & kirim selfie lucu ke Telegram user pakai | CMD: mcp:telegram:{\"flag\":\"--tg-selfie\",\"args\":[\"<caption singkat>\"]}",
			"tiba-tiba kirim Voice Note (VN) suara manja/ceria ke Telegram user pakai | CMD: mcp:telegram:{\"flag\":\"--tg-vn\",\"args\":[\"cute\",\"<teks_jepang_kana>\"]}",
			"iseng fotoin layar laptop + lapor kondisi ke Telegram user pakai | CMD: mcp:telegram:{\"flag\":\"--tg-screen\",\"args\":[\"<caption singkat>\"]}",
			"tiba-tiba chat perhatian/kangen ke Telegram user pakai | CMD: mcp:telegram:{\"flag\":\"--tg-msg\",\"args\":[\"<pesan singkat>\"]}",
		]
		angle = tg_acts[randi() % tg_acts.size()]
	var cur_app := ctx.substr(4).split("|")[0].strip_edges() if ctx.begins_with("App=") else ""
	_obs_vision_tick += 1
	var want_vision := (_obs_vision_tick % 3 == 0) or (cur_app != "" and cur_app != _last_obs_app)
	_last_obs_app = cur_app
	AppLogger.write("OBSERVER", "ignored=%d vision=%s ctx=%s" % [memory.ignored_count, str(want_vision), ctx.replace("\n", " ")])
	var tg_hint := ", telegram" if has_tg else ""
	var obs_tpl := FileAccess.get_file_as_string(AppLogger.root_dir().path_join("prompts/observer.txt")).strip_edges()
	var obs_prompt := obs_tpl.replace("{{CTX}}", ctx).replace("{{AVOID}}", avoid).replace("{{ANGLE}}", angle).replace("{{TG}}", tg_hint)
	if want_vision:
		_tool_goal = ""
		_tool_steps = 0
		_tool_trace.clear()
		busy = true
		_silent_req = true
		last_ai_ms = Time.get_ticks_msec()
		_ask_with_screenshot(obs_prompt)
	else:
		ask(obs_prompt)

func on_llm_reply(res: Dictionary) -> void:
	if not res["ok"]:
		var was_silent := _silent_req
		_silent_req = false
		if not was_silent:
			bubble_ui.show(res["display"], 8.0)
			_reply_remote(res["display"])
		busy = false
		_drain_ask_queue()
		return
	_silent_req = false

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
				var p_tok := CmdRunner.sanitize_pose_token(cmd.substr(idx_pose + 5))
				if p_tok != "":
					var is_dance := p_tok.contains("body=dance") or p_tok.contains("body=bounce") or p_tok.contains("body=sway")
					avatar.trigger_pose(p_tok, 4.5 if is_dance else 3.2, is_dance)
					if is_dance:
						SysdAPI.memory_save_async("dance", p_tok, "dance_" + avatar.music_vibe)
		elif Executor.is_dangerous(cmd):
			display += " [Ditolak: perintah berbahaya]"
		elif cmd.ends_with("&"):
			_clap_then_run_async(cmd.trim_suffix("&").strip_edges())
		else:
			run_in_bg = true
	var extra_pose := CmdRunner.sanitize_pose_token(str(res.get("pose", "")))
	if extra_pose != "":
		var is_d := extra_pose.contains("body=dance") or extra_pose.contains("body=bounce") or extra_pose.contains("body=sway")
		avatar.trigger_pose(extra_pose, 4.5 if is_d else 3.2, is_d)
	if (cmd == "" or cmd.find("pose:") == -1) and extra_pose == "":
		avatar.release_pose_loop()

	var tts_speed := 1.18 if mood == "angry" else 0.94
	var was_remote := remote.is_remote() or cmd.contains("--tg-vn")
	var defer_remote := run_in_bg and _needs_explanation(cmd)
	bubble_ui.show(display, 8.0)
	var ch_str := str(res.get("choices", "")).strip_edges()
	if ch_str != "" and not was_remote:
		var opts: Array[String] = []
		for p in ch_str.split("/", false):
			if p.strip_edges() != "" and opts.size() < 3:
				opts.append(p.strip_edges())
		bubble_ui.show_choices(opts, func(picked: String): ask(picked))
	if not defer_remote:
		_reply_remote(display, res["tts"], mood, leave_vc)
	recent_comments.append(display.left(75))
	if recent_comments.size() > 5:
		recent_comments = recent_comments.slice(recent_comments.size() - 5)
	busy = defer_remote
	if not busy:
		_drain_ask_queue()
	avatar.trigger_reaction(2.8, mood, display)
	if not was_remote and not (run_in_bg and _tool_steps > 0):
		tts_player.speak(res["tts"], 0, tts_speed, mood)

	if run_in_bg:
		var cmds: Array = res.get("cmds", [])
		if cmds.size() > 1 and cmds.all(func(c): return not Executor.is_dangerous(str(c)) and LLMTasks.classify_risk("mcp_call" if str(c).begins_with("mcp:") else "run_cmd", str(c)) != "confirm"):
			_run_bg_cmds_parallel(cmds, defer_remote)
			return
		var risk := LLMTasks.classify_risk("mcp_call" if cmd.begins_with("mcp:") else "run_cmd", cmd)
		if risk == "confirm" and not cmd.contains("--tg-selfie") and not defer_remote:
			busy = true
			bubble_ui.ask_confirm("Izinkan eksekusi?\n" + cmd.left(120), func(allowed: bool):
				if allowed:
					_run_bg_cmd(cmd, res, leave_vc, defer_remote)
				else:
					bubble_ui.show("Dibatalkan.", 3.0)
					busy = false
					_drain_ask_queue()
			)
		else:
			_run_bg_cmd(cmd, res, leave_vc, defer_remote)

func _drain_ask_queue() -> void:
	if not busy and not _ask_queue.is_empty():
		var next_p: String = _ask_queue.pop_front()
		ask(next_p)

func _parse_mcp(cmd: String) -> Dictionary:
	return CmdRunner.parse_mcp(cmd)

func _run_bg_cmds_parallel(cmds: Array, deferred_remote := false) -> void:
	var my_seq := _goal_seq
	var state := {"done": 0, "ok": true, "out": PackedStringArray(), "mu": Mutex.new()}
	var total := cmds.size()
	for raw_c in cmds:
		var c := str(raw_c)
		var mcp := _parse_mcp(c)
		WorkerThreadPool.add_task(func():
			var r := SysdAPI.mcp_call(str(mcp["server"]), str(mcp["tool"]), mcp["args"])
			var m: Mutex = state["mu"]
			m.lock()
			if not r["ok"]:
				state["ok"] = false
			state["out"].append("[%s] %s" % [c.left(60), str(r["output"]).left(1500)])
			state["done"] = int(state["done"]) + 1
			var finished: bool = int(state["done"]) == total
			var joined := "\n".join(state["out"]) if finished else ""
			var all_ok: bool = bool(state["ok"])
			m.unlock()
			if finished:
				Callable(self, "_on_cmd_result").call_deferred(" | ".join(cmds), all_ok, 0 if all_ok else 1, joined, deferred_remote, my_seq)
		)

func _run_bg_cmd(cmd: String, reply: Dictionary = {}, leave_vc := false, deferred_remote := false) -> void:
	var my_seq := _goal_seq
	var norm_cmd := cmd.strip_edges()
	if _ran_cmds.has(norm_cmd):
		AppLogger.write("CMD_SKIP", "duplicate=%s" % norm_cmd.left(120))
		_on_cmd_result(cmd, true, 0, "(Perintah ini SUDAH dieksekusi sebelumnya di sesi ini — jangan ulangi, langsung lanjut step berikutnya atau jawab user)", true, my_seq)
		return
	var is_selfie := cmd.contains("--tg-selfie")
	var wants_summon := cmd.contains("mcp:media:") or cmd.contains("mcp:browser:") or cmd.contains("--open")
	var is_yt := cmd.contains("\"youtube\"")
	var summon_kw := "YouTube" if is_yt else ("Browser" if cmd.contains("mcp:browser:") else "")
	if cmd.contains("--open-file"):
		summon_kw = ""
	if is_selfie:
		bubble_ui.hide("selfie")
		var sp := avatar.trigger_selfie_pose(2.8)
		AppLogger.write("POSE", "selfie pose=%s" % sp)
		_capture_selfie_and_send(cmd)
		return
	elif wants_summon:
		AppLogger.write("POSE", "clap_summon keyword=%s dance=%s" % [summon_kw, str(is_yt)])
		avatar.trigger_pose("body=bounce,arms=clap,hand=open,sfx=clap", 2.4)
	var mcp := _parse_mcp(cmd)
	var srv := str(mcp["server"])
	var tname := str(mcp["tool"])
	var targs: Dictionary = mcp["args"]
	WorkerThreadPool.add_task(func():
		if wants_summon:
			OS.delay_msec(1350)
		var r := SysdAPI.mcp_call(srv, tname, targs)
		AppLogger.write("MCP", "server=%s tool=%s ok=%s out=%s" % [srv, tname, str(r["ok"]), str(r["output"]).replace("\n", "\\n").left(240)])
		if r["ok"] and wants_summon:
			var args := PackedStringArray(["--summon-window"])
			if summon_kw != "":
				args.append(summon_kw)
			Executor.observe(args)
			if is_yt:
				call_deferred("_emit_music_dance")
		if not r["ok"] or (r["output"] != "" and _needs_explanation(cmd)):
			var fix_hint := ""
			if not r["ok"]:
				var hints := PackedStringArray()
				for h in SysdAPI.memory_search(cmd.left(80), 4, "lesson"):
					if typeof(h) == TYPE_DICTIONARY and str(h.get("tags", "")) == "tool_fix" and str(h.get("text", "")).strip_edges() != "":
						hints.append(str(h.get("text", "")).strip_edges().left(100))
						if hints.size() >= 2:
							break
				if not hints.is_empty():
					fix_hint = " | Past fix: " + "; ".join(hints)
			Callable(self, "_on_cmd_result").call_deferred(cmd, bool(r["ok"]), int(r.get("code", -1)), str(r["output"]), deferred_remote, my_seq, fix_hint)
		elif deferred_remote:
			Callable(self, "_finish_deferred_remote").call_deferred(str(reply.get("display", "")), str(reply.get("tts", "")), str(reply.get("mood", "happy")), leave_vc)
	)

func _finish_deferred_remote(display: String, tts_text: String, mood: String, leave_vc: bool) -> void:
	_reply_remote(display, tts_text, mood, leave_vc)
	busy = false
	_drain_ask_queue()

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
		bg.save_png(Executor.run_dir().path_join("waifu_tg_selfie.png"))
	var mcp := _parse_mcp(cmd)
	var srv := str(mcp["server"])
	var tname := str(mcp["tool"])
	var targs: Dictionary = mcp["args"]
	WorkerThreadPool.add_task(func():
		var r := SysdAPI.mcp_call(srv, tname, targs)
		AppLogger.write("MCP", "server=%s tool=%s ok=%s out=%s" % [srv, tname, str(r["ok"]), str(r["output"]).replace("\n", "\\n").left(240)])
		if not r["ok"]:
			Callable(self, "_on_cmd_result").call_deferred(cmd, false, int(r.get("code", -1)), str(r["output"]))
	)

func _ask_with_screenshot(full_p: String) -> void:
	var shot_path := ProjectSettings.globalize_path("user://waifu_screen.png")
	WorkerThreadPool.add_task(func():
		var code := Executor.observe(PackedStringArray(["--screenshot", shot_path]))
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
	var mcp := _parse_mcp(bg_cmd)
	var srv := str(mcp["server"])
	var tname := str(mcp["tool"])
	var targs: Dictionary = mcp["args"]
	WorkerThreadPool.add_task(func():
		OS.delay_msec(1350)
		var r := SysdAPI.mcp_call(srv, tname, targs)
		AppLogger.write("MCP", "server=%s tool=%s ok=%s out=%s" % [srv, tname, str(r["ok"]), str(r["output"]).replace("\n", "\\n").left(240)])
		OS.delay_msec(500)
		Executor.observe(PackedStringArray(["--summon-window"]))
	)

func _on_cmd_result(cmd: String, ok: bool, code: int, out: String, release_busy := false, req_seq := -1, fix_hint := "") -> void:
	var start_seq := _goal_seq
	if release_busy:
		busy = false
		_drain_ask_queue()
	if _goal_seq != start_seq or (req_seq != -1 and req_seq != _goal_seq):
		AppLogger.write("CMD_DROP", "stale seq=%d cur=%d cmd=%s" % [req_seq, _goal_seq, cmd.left(80)])
		return
	if ok:
		_ran_cmds[cmd.strip_edges()] = true
		if _last_failed_cmd != "" and _last_failed_cmd != cmd.strip_edges():
			SysdAPI.memory_save_async("lesson", ("Fix tool: %s -> %s" % [_last_failed_cmd.left(60), cmd.left(80)]).strip_edges(), "tool_fix")
			_last_failed_cmd = ""
	var prompt := ""
	if not ok:
		_last_failed_cmd = cmd.strip_edges()
		SysdAPI.memory_save_async("tool_log", ("CMD gagal (%d): %s -> %s" % [code, cmd.left(80), out.left(80)]).strip_edges(), "cmd_fail")
	if not ok and cmd_retries < 1:
		cmd_retries += 1
		var err_txt := out if out != "" else "(tanpa output)"
		prompt = "[CMD_RETRY: Perintah '%s' gagal (exit=%d): %s%s. Perbaiki dengan | CMD: alternatif yang tepat, atau jelaskan singkat jika tidak bisa.]" % [cmd, code, err_txt, fix_hint]
	elif not ok:
		var err_txt := out if out != "" else "(tanpa output)"
		prompt = "[SYSTEM: Perintah '%s' gagal (exit=%d): %s. Jelaskan singkat penyebabnya dalam 1 kalimat santai, tanpa CMD.]" % [cmd, code, err_txt]
	else:
		_tool_steps += 1
		_tool_trace.append("Step %d (`%s`): %s" % [_tool_steps, cmd.left(100), out.left(4500)])
		var trace_txt := "\n".join(_tool_trace).right(9000)
		var q_block := ("\nQueue:\n" + _format_job_queue()) if not _job_queue.is_empty() else ""
		if _tool_steps < _job_max_steps:
			prompt = "[TOOL_RESULT %d/%d | diff=%s | Goal: %s%s\n%s\nJika tujuan SUDAH tercapai, langsung jawab singkat di sisi KIRI (tanpa CMD, jangan ulang --snapshot). Jika belum selesai, lanjut | CMD: berikutnya.]" % [_tool_steps, _job_max_steps, _job_diff, _tool_goal, q_block, trace_txt]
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
	return CmdRunner.needs_explanation(cmd)
