extends RefCounted

const AppLogger := preload("res://scripts/core/logger.gd")

const COMMENT_ANGLES := [
	"empati hangat singkat yang peka sama suasana/lagu/aktivitas user (pernyataan hangat, tanpa bertanya)",
	"godaan usil/playful ringan soal kecepatan ketikan atau gerak kursornya (tanpa bertanya)",
	"inisiatif spontan di laptopmu sendiri: boleh putar/ganti lagu, joget/pose, atau minimize-all kalau user capek (pakai | CMD: jika mau bertindak)",
	"celetukan perhatian singkat soal minum air, peregangan, atau kondisi laptop (tanpa bertanya)",
	"reaksi spontan soal lagu/tab browser atau perpindahan aplikasinya di Flow (tanpa bertanya)",
	"ekspresi hangat/manja/kaget spontan yang selaras sama perasaan user saat ini (tanpa bertanya)",
]

var busy := false
var pending_followup := ""
var cmd_retries := 0
var recent_comments: Array[String] = []
var angle_idx := 0
var last_ai_ms := 0
var _rx_kind: RegEx
var _rx_vision: RegEx

var llm: LLMClient
var memory: MemoryStore
var avatar: AvatarController
var observer: ScreenObserver
var sys_mon
var outfits
var bubble_ui
var tts_player
var player: AudioStreamPlayer
var on_music_dance: Callable

func setup(p_llm: LLMClient, p_memory: MemoryStore, p_avatar: AvatarController, p_observer: ScreenObserver, p_sys_mon, p_outfits, p_bubble, p_tts, p_player: AudioStreamPlayer, p_dance_cb: Callable) -> void:
	llm = p_llm
	memory = p_memory
	avatar = p_avatar
	observer = p_observer
	sys_mon = p_sys_mon
	outfits = p_outfits
	bubble_ui = p_bubble
	tts_player = p_tts
	player = p_player
	on_music_dance = p_dance_cb

func ask(prompt: String) -> void:
	busy = true
	last_ai_ms = Time.get_ticks_msec()
	AppLogger.write("ASK", "prompt=%s" % prompt.replace("\n", "\\n").left(240))
	bubble_ui.show("Thinking...", 15.0)
	if prompt.begins_with("[SYSTEM:") or prompt.begins_with("[CMD_RETRY:"):
		llm.ask(prompt)
		return
	pending_followup = ""
	cmd_retries = 0
	memory.ignored_count = 0
	var tone := _classify_user_tone(prompt)
	var tone_note: String = sys_mon.try_parse_timer(prompt)
	if tone == "rude":
		var m := "sad" if memory.affection < 35 else "angry"
		memory.update_bot_state(-10, m)
		avatar.trigger_reaction(2.2, m)
		tone_note += " | Event=user baru bicara kasar/ketus padamu, respon dengan kesal/ngambek/tersinggung (jangan langsung ceria!)"
	elif tone == "kind":
		memory.update_bot_state(6, "happy")
		avatar.set_mood("happy")
		tone_note += " | Event=user bersikap baik/minta maaf/manis padamu, hatimu luluh & senang"
	else:
		var next_m := "relaxed" if memory.bot_mood in ["angry", "sad"] else "happy"
		memory.update_bot_state(2, next_m)

	if _rx_vision == null:
		_rx_vision = RegEx.new()
		_rx_vision.compile("(?i)(lihat|liat|cek|baca|scan)\\s+(layar|screen|tampilan|error\\s+di\\s+layar)")
	var want_vision := _rx_vision.search(prompt) != null
	observer.snapshot_async(func(ctx: String):
		var full_p := ("[LIVE_CTX: %s%s]\nUser: %s" % [ctx, tone_note, prompt]) if ctx != "" else prompt
		if want_vision:
			_ask_with_screenshot(full_p)
		else:
			llm.ask(full_p)
	)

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
		avatar.trigger_pose("knock_glass", 2.8)
		angle = "sedikit ngambek/cemberut manja sambil ngetuk kaca layar karena dicuekin %dx berturut-turut, tapi tetap perhatian" % memory.ignored_count
	var avoid := (" | Jangan ulangi topik/kalimat ini: " + " ; ".join(recent_comments)) if not recent_comments.is_empty() else ""
	AppLogger.write("OBSERVER", "ignored=%d ctx=%s" % [memory.ignored_count, ctx.replace("\n", " ")])
	ask("[SYSTEM: Konteks layar: %s%s. Gaya kali ini: %s. Balas 1 kalimat singkat segar & ekspresif, DILARANG klise 'Lagi serius/santai di...' atau 'Semangat ya', DILARANG huruf Latin di sisi Jepang. Boleh sesekali ambil inisiatif aman pakai | CMD: (browse.sh, observe.sh --open/--minimize-all, pactl, pose:, outfit:), JANGAN tutup Antigravity IDE.]" % [ctx, avoid, angle])

func on_llm_reply(res: Dictionary) -> void:
	if not res["ok"]:
		bubble_ui.show(res["display"], 8.0)
		busy = false
		return

	var display: String = res["display"]
	var cmd: String = res["cmd"]
	var mood: String = res.get("mood", "happy")
	var run_in_bg := false
	if cmd != "":
		var idx_out := cmd.find("outfit:")
		var idx_pose := cmd.find("pose:")
		if idx_out != -1 or idx_pose != -1:
			if idx_out != -1:
				var o_tok := cmd.substr(idx_out + 7).split(" ")[0].strip_edges().trim_suffix(".").trim_suffix(",").trim_suffix("\"").trim_suffix("'")
				outfits.switch_outfit(o_tok)
			if idx_pose != -1:
				var p_tok := cmd.substr(idx_pose + 5).split(" ")[0].strip_edges().trim_suffix(".").trim_suffix(",").trim_suffix("\"").trim_suffix("'")
				avatar.trigger_pose(p_tok)
		elif Executor.is_dangerous(cmd):
			display += " [Ditolak: perintah berbahaya]"
		elif cmd.ends_with("&"):
			_clap_then_run_async(cmd.trim_suffix("&").strip_edges())
		else:
			run_in_bg = true

	var tts_speed := 1.18 if mood == "angry" else 0.94
	bubble_ui.show(display, 8.0)
	recent_comments.append(display.left(75))
	if recent_comments.size() > 5:
		recent_comments = recent_comments.slice(recent_comments.size() - 5)
	busy = false
	avatar.trigger_reaction(2.0, mood)
	tts_player.speak(res["tts"], 0, tts_speed, mood)

	if run_in_bg:
		_run_bg_cmd(cmd)

func _run_bg_cmd(cmd: String) -> void:
	var wants_summon := cmd.contains("browse.sh youtube") or cmd.contains("browse.sh open") or cmd.contains("browse.sh search") or cmd.contains("observe.sh --open")
	var is_yt := cmd.contains("browse.sh youtube")
	var summon_kw := "YouTube" if is_yt else ("Brave" if cmd.contains("browse.sh") else "")
	if cmd.contains("observe.sh --open-file"):
		summon_kw = ""
	elif cmd.contains("observe.sh --open"):
		var parts := cmd.split("--open", false, 1)
		if parts.size() > 1:
			summon_kw = parts[1].strip_edges().trim_prefix("\"").trim_suffix("\"").trim_prefix("'").trim_suffix("'")
	if wants_summon:
		AppLogger.write("POSE", "clap_summon keyword=%s dance=%s" % [summon_kw, str(is_yt)])
		avatar.trigger_pose("clap_summon", 2.4)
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
			OS.execute(ProjectSettings.globalize_path("res://scripts/system/observe.sh"), args, out)
			if is_yt and on_music_dance.is_valid():
				on_music_dance.call_deferred()
		if not r["ok"] or (r["output"] != "" and _needs_explanation(cmd)):
			Callable(self, "_on_cmd_result").call_deferred(cmd, r["ok"], int(r.get("code", -1)), r["output"])
	)

func _ask_with_screenshot(full_p: String) -> void:
	var shot_path := ProjectSettings.globalize_path("user://waifu_screen.png")
	WorkerThreadPool.add_task(func():
		var out := []
		var code := OS.execute(ProjectSettings.globalize_path("res://scripts/system/observe.sh"), PackedStringArray(["--screenshot", shot_path]), out)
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
	avatar.trigger_pose("clap_summon", 2.4)
	WorkerThreadPool.add_task(func():
		OS.delay_msec(1350)
		Executor.run_async(bg_cmd)
		OS.delay_msec(500)
		var out := []
		OS.execute(ProjectSettings.globalize_path("res://scripts/system/observe.sh"), PackedStringArray(["--summon-window"]), out)
	)

func _on_cmd_result(cmd: String, ok: bool, code: int, out: String) -> void:
	var prompt := ""
	if not ok and cmd_retries < 1:
		cmd_retries += 1
		var err_txt := out if out != "" else "(tanpa output)"
		prompt = "[CMD_RETRY: Perintah '%s' gagal (exit=%d): %s. Perbaiki dengan | CMD: alternatif yang tepat, atau jelaskan singkat jika tidak bisa.]" % [cmd, code, err_txt]
	elif not ok:
		var err_txt := out if out != "" else "(tanpa output)"
		prompt = "[SYSTEM: Perintah '%s' gagal (exit=%d): %s. Jelaskan singkat penyebabnya dalam 1 kalimat santai, tanpa CMD.]" % [cmd, code, err_txt]
	else:
		prompt = "[SYSTEM: Hasil dari perintah '%s' adalah: %s. Laporkan singkat dalam 1 kalimat santai, JANGAN bertanya balik dan JANGAN tanya apakah ada yang bisa dibantu lagi, tanpa CMD.]" % [cmd, out]
	if busy or player.playing:
		pending_followup = prompt
	else:
		ask(prompt)

func _classify_user_tone(text: String) -> String:
	if _rx_kind == null:
		_rx_kind = RegEx.new()
		_rx_kind.compile("(?i)\\b(maaf|sorry|sori|sayang|makasih|terima\\s+kasih|thanks|keren|lucu|pintar|cantik|love|baik|peluk)\\b")
	return "kind" if _rx_kind.search(text) != null else "normal"

func _needs_explanation(cmd: String) -> bool:
	for simple in ["observe.sh --open-file", "observe.sh --open", "browse.sh youtube", "browse.sh play", "browse.sh pause", "browse.sh toggle", "browse.sh next", "browse.sh mute", "browse.sh fullscreen", "browse.sh close-tab", "browse.sh next-tab", "browse.sh prev-tab", "browse.sh scroll-", "browse.sh reload", "browse.sh back", "browse.sh forward"]:
		if cmd.contains(simple):
			return false
	return true
