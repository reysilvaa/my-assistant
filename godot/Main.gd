extends Node3D

@onready var cam: Camera3D = $Camera3D
@onready var http: HTTPRequest = $HTTPRequest
@onready var player: AudioStreamPlayer = $AudioPlayer
@onready var bubble_panel: PanelContainer = $UI/Root/Bubble
@onready var bubble_label: Label = $UI/Root/Bubble/BubbleLabel
@onready var input_box: LineEdit = $UI/Root/BottomBar/Input
@onready var mic_btn: Button = $UI/Root/BottomBar/MicBtn
@onready var close_btn: Button = $UI/Root/CloseBtn
@onready var quiet_btn: Button = $UI/Root/QuietBtn

var avatar := AvatarController.new()
var memory := MemoryStore.new()
var llm := LLMClient.new()
var voice := Voice.new()
var win_ctrl := WindowController.new()
var ptt := PTTBridge.new()
var observer := ScreenObserver.new()

var busy := false
var quiet_mode := false
var pending_followup := ""
var cmd_retries := 0
var bubble_timer := 6.0
var recent_comments: Array[String] = []
var angle_idx := 0

const COMMENT_ANGLES := [
	"empati hangat singkat yang peka sama suasana/lagu/aktivitas user (pernyataan hangat, tanpa bertanya)",
	"godaan usil/playful ringan soal kecepatan ketikan atau gerak kursornya (tanpa bertanya)",
	"celetukan perhatian singkat soal minum air, peregangan, atau kondisi laptop (tanpa bertanya)",
	"reaksi spontan soal lagu/tab browser atau perpindahan aplikasinya di Flow (tanpa bertanya)",
	"komentar akrab 1 kalimat yang bikin user merasa ditemani (pernyataan, bukan pertanyaan)",
	"ekspresi hangat/manja/kaget spontan yang selaras sama perasaan user saat ini (tanpa bertanya)",
]

func _ready() -> void:
	get_viewport().transparent_bg = true
	win_ctrl.position_bottom_right()
	win_ctrl.update_passthrough(get_viewport().get_visible_rect().size)
	win_ctrl.apply_wm_hints()

	_style_ui()
	memory.load_disk()
	avatar.set_mood(memory.bot_mood)
	voice.start_daemon()
	if not avatar.load_model(self, cam, "res://model.vrm"):
		bubble_label.text = "Gagal load res://model.vrm"

	llm.setup(http, memory, _on_llm_reply)
	input_box.text_submitted.connect(_on_submit)
	mic_btn.pressed.connect(_on_mic_pressed)
	close_btn.pressed.connect(func(): get_tree().quit())
	quiet_btn.pressed.connect(_on_quiet_toggled)

func _frame_avatar(c: Camera3D) -> void:
	avatar.frame_camera(c)

func _style_ui() -> void:
	var card := StyleBoxFlat.new()
	card.bg_color = Color(1, 1, 1, 0.92)
	card.border_color = Color(0.86, 0.85, 0.94, 1)
	card.set_border_width_all(2)
	card.set_corner_radius_all(14)
	card.set_content_margin_all(10)
	bubble_panel.add_theme_stylebox_override("panel", card)
	bubble_label.add_theme_color_override("font_color", Color(0.11, 0.10, 0.29))

	var inp := StyleBoxFlat.new()
	inp.bg_color = Color(1, 1, 1, 0.95)
	inp.border_color = Color(0.11, 0.10, 0.29)
	inp.set_border_width_all(2)
	inp.set_corner_radius_all(12)
	inp.content_margin_left = 10
	inp.content_margin_right = 10
	input_box.add_theme_stylebox_override("normal", inp)
	input_box.add_theme_stylebox_override("focus", inp)
	input_box.add_theme_color_override("font_color", Color(0.11, 0.10, 0.29))
	input_box.add_theme_color_override("font_placeholder_color", Color(0.52, 0.50, 0.69))

	var btn := StyleBoxFlat.new()
	btn.bg_color = Color(0.11, 0.10, 0.29)
	btn.set_corner_radius_all(12)
	mic_btn.add_theme_stylebox_override("normal", btn)
	mic_btn.add_theme_color_override("font_color", Color.WHITE)

func _show_bubble(msg: String, duration := 8.0) -> void:
	bubble_label.text = msg
	bubble_panel.visible = true
	bubble_timer = duration

func _process(delta: float) -> void:
	Engine.max_fps = 30 if (player.playing or win_ctrl.dragging or avatar.react_timer > 0.0) else 15
	avatar.update(delta, get_viewport(), player.playing)
	ptt.poll(delta, _on_mic_pressed)

	if bubble_panel.visible and not busy and not player.playing and not voice.recording:
		bubble_timer -= delta
		if bubble_timer <= 0.0:
			bubble_panel.visible = false

	if pending_followup != "" and not busy and not player.playing and not voice.recording:
		var f := pending_followup
		pending_followup = ""
		_ask(f)

	observer.tick(delta, not quiet_mode and not busy and not player.playing and not voice.recording, _on_screen_context)

func _on_screen_context(ctx: String) -> void:
	if quiet_mode or busy or player.playing or voice.recording:
		return
	if not observer.should_comment(ctx):
		return
	memory.ignored_count += 1
	var angle: String = COMMENT_ANGLES[angle_idx % COMMENT_ANGLES.size()]
	angle_idx += 1
	if memory.ignored_count >= 3:
		var m := "sad" if memory.ignored_count >= 5 else "angry"
		memory.update_bot_state(-3, m)
		avatar.set_mood(m)
		angle = "sedikit ngambek/cemberut manja karena dicuekin %dx berturut-turut, tapi tetap perhatian" % memory.ignored_count
	var avoid := (" | Jangan ulangi topik/kalimat ini: " + " ; ".join(recent_comments)) if not recent_comments.is_empty() else ""
	_ask("[SYSTEM: Konteks layar: %s%s. Gaya komentar kali ini: %s. Balas 1 kalimat singkat yang segar, ekspresif, DILARANG pakai klise 'Lagi serius/santai di...' atau 'Semangat ya', DILARANG huruf Latin di sisi Jepang, tanpa CMD.]" % [ctx, avoid, angle])

func _input(event: InputEvent) -> void:
	win_ctrl.handle_input(event, get_viewport(), func():
		memory.ignored_count = 0
		memory.update_bot_state(3, "happy")
		avatar.trigger_reaction(1.6, "happy")
	)

func _on_quiet_toggled() -> void:
	quiet_mode = not quiet_mode
	quiet_btn.text = "Z" if quiet_mode else "Q"
	_show_bubble("Quiet mode aktif (aku diam dulu ya)" if quiet_mode else "Quiet mode mati (aku temenin lagi!)", 4.0)

func _on_submit(text: String) -> void:
	var p := text.strip_edges()
	if p == "" or busy:
		return
	input_box.text = ""
	_ask(p)

func _classify_user_tone(text: String) -> String:
	var rude_rx := RegEx.new()
	rude_rx.compile("(?i)\\b(anjing|anjir|bangsat|kontol|memek|babi|tolol|goblok|bodoh|bacot|bajingan|tai|fuck|bitch|shit|diem\\s+lo|brisik|berisik|ganggu|bego|asu|jancok|pantek)\\b")
	if rude_rx.search(text) != null:
		return "rude"
	var kind_rx := RegEx.new()
	kind_rx.compile("(?i)\\b(maaf|sorry|sori|sayang|makasih|terima\\s+kasih|thanks|keren|lucu|pintar|cantik|love|baik|peluk)\\b")
	if kind_rx.search(text) != null:
		return "kind"
	return "normal"

func _ask(prompt: String) -> void:
	busy = true
	_show_bubble("Thinking...", 15.0)
	if prompt.begins_with("[SYSTEM:") or prompt.begins_with("[CMD_RETRY:"):
		llm.ask(prompt)
		return
	pending_followup = ""
	cmd_retries = 0
	memory.ignored_count = 0
	var tone := _classify_user_tone(prompt)
	var tone_note := ""
	if tone == "rude":
		var m := "sad" if memory.affection < 35 else "angry"
		memory.update_bot_state(-10, m)
		avatar.trigger_reaction(2.2, m)
		tone_note = " | Event=user baru bicara kasar/ketus padamu, respon dengan kesal/ngambek/tersinggung (jangan langsung ceria!)"
	elif tone == "kind":
		memory.update_bot_state(6, "happy")
		avatar.set_mood("happy")
		tone_note = " | Event=user bersikap baik/minta maaf/manis padamu, hatimu luluh & senang"
	else:
		var next_m := "relaxed" if memory.bot_mood in ["angry", "sad"] else "happy"
		memory.update_bot_state(2, next_m)
	observer.snapshot_async(func(ctx: String):
		if ctx != "":
			llm.ask("[LIVE_CTX: %s%s]\nUser: %s" % [ctx, tone_note, prompt])
		else:
			llm.ask(prompt)
	)

func _on_llm_reply(res: Dictionary) -> void:
	if not res["ok"]:
		_show_bubble(res["display"], 8.0)
		busy = false
		return

	var display: String = res["display"]
	var cmd: String = res["cmd"]
	var mood: String = res.get("mood", "happy")
	var run_in_bg := false
	if cmd != "":
		if Executor.is_dangerous(cmd):
			display += " [Ditolak: perintah berbahaya]"
		elif cmd.ends_with("&"):
			Executor.run_async(cmd.trim_suffix("&").strip_edges())
		else:
			run_in_bg = true

	voice.synthesize_async(res["tts"], func(wav_path: String):
		_show_bubble(display, 8.0)
		recent_comments.append(display.left(75))
		if recent_comments.size() > 5:
			recent_comments = recent_comments.slice(recent_comments.size() - 5)
		busy = false
		avatar.trigger_reaction(2.0, mood)
		if wav_path != "" and FileAccess.file_exists(wav_path):
			var stream := AudioStreamWAV.load_from_file(wav_path)
			if stream:
				player.stream = stream
				player.pitch_scale = 1.26
				player.play()
	)

	if run_in_bg:
		WorkerThreadPool.add_task(func():
			var r := Executor.run(cmd)
			LLMClient.write_log("CMD", "cmd=%s ok=%s code=%s out=%s" % [cmd, str(r["ok"]), str(r.get("code", -1)), str(r["output"]).replace("\n", "\\n")])
			if not r["ok"] or (r["output"] != "" and _needs_explanation(cmd)):
				call_deferred("_on_cmd_result", cmd, r["ok"], int(r.get("code", -1)), r["output"])
		)

func _needs_explanation(cmd: String) -> bool:
	for simple in ["browse.sh play", "browse.sh pause", "browse.sh mute", "browse.sh fullscreen", "browse.sh close-tab", "browse.sh next-tab", "browse.sh prev-tab", "browse.sh scroll-", "browse.sh reload", "browse.sh back", "browse.sh forward"]:
		if cmd.contains(simple):
			return false
	return true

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
		_ask(prompt)

func _on_mic_pressed() -> void:
	if not voice.recording:
		if busy:
			return
		if voice.start_record():
			mic_btn.text = "Send"
			_show_bubble("Merekam suara...", 30.0)
	else:
		mic_btn.text = "Mic"
		busy = true
		_show_bubble("Transcribing...", 15.0)
		voice.stop_and_transcribe_async(func(txt: String):
			busy = false
			if txt != "":
				_ask(txt)
			else:
				_show_bubble("Suara tidak terdengar.", 4.0)
		)
