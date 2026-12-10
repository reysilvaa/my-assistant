extends Node3D

@onready var cam: Camera3D = $Camera3D
@onready var http: HTTPRequest = $HTTPRequest
@onready var player: AudioStreamPlayer = $AudioPlayer
@onready var bubble_panel: PanelContainer = $UI/Root/Bubble
@onready var bubble_label: Label = $UI/Root/Bubble/BubbleLabel
@onready var bottom_bar: HBoxContainer = $UI/Root/BottomBar
@onready var input_box: LineEdit = $UI/Root/BottomBar/Input
@onready var mic_btn: Button = $UI/Root/BottomBar/MicBtn
@onready var close_btn: Button = $UI/Root/CloseBtn
@onready var quiet_btn: Button = $UI/Root/QuietBtn
@onready var size_btn: Button = $UI/Root/SizeBtn
@onready var music_btn: Button = $UI/Root/MusicBtn
@onready var next_btn: Button = $UI/Root/NextBtn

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
var slide_timer := 0.0
const SLIDE_INTERVAL := 2.4
var music_poll_t := 0.0
var music_polling := false
var bat_poll_t := 0.0
var last_bat_status := ""
var low_bat_warned := false
var active_timers: Array[Dictionary] = []
var recent_comments: Array[String] = []
var angle_idx := 0
var vad_poll_t := 0.0
var vad_cooldown := 0.0
var was_vad_speaking := false
var current_outfit := "old"
const OUTFITS := {
	"old": "res://model.vrm",
	"normal": "res://models/backup/ミヤコ（通常）.vrm",
	"swimsuit": "res://models/backup/miyako_ps.vrm",
	"nude": "res://models/backup/ミヤコ（通常ヌード）.vrm",
	"blush": "res://models/backup/ミヤコ（通常ヌード赤面）.vrm",
}

func _sync_cover_mode() -> void:
	avatar.set_cover_mode(current_outfit in ["nude", "blush"] and memory.affection < 75)

func switch_outfit(outfit_name: String, announce := false) -> void:
	var key := outfit_name.strip_edges().to_lower()
	if key == "next":
		var keys := OUTFITS.keys()
		key = keys[(keys.find(current_outfit) + 1) % keys.size()]
	if OUTFITS.has(key):
		current_outfit = key
		if outfit_opt:
			var idx := OUTFITS.keys().find(key)
			if idx != -1 and outfit_opt.selected != idx:
				outfit_opt.selected = idx
		_sync_cover_mode()
		avatar.start_outfit_swap(OUTFITS[key])
		if announce:
			var line := ""
			match key:
				"swimsuit": line = "Hmph, dicuekin terus... lihat nih aku ganti baju renang buat kamu~"
				"blush", "nude": line = "Kamu nyuekin aku terus ya... jangan salahin aku kalau aku lepas semuanya di depanmu~"
				"normal": line = "Oke deh, aku pakai baju lagi ya~"
			if line != "":
				_show_bubble(line, 6.0)
				voice.synthesize_async(line, func(wav_path: String):
					if wav_path != "" and FileAccess.file_exists(wav_path):
						var stream := AudioStreamWAV.load_from_file(wav_path)
						if stream:
							player.stream = stream
							player.pitch_scale = 1.0
							player.play()
				, 0)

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
	_build_settings_ui()
	memory.load_disk()
	avatar.set_mood(memory.bot_mood)
	_sync_cover_mode()
	voice.start_daemon()
	if not avatar.load_model(self, cam, OUTFITS[current_outfit]):
		bubble_label.text = "Gagal load " + OUTFITS[current_outfit]

	llm.setup(http, memory, _on_llm_reply)
	input_box.text_submitted.connect(_on_submit)
	mic_btn.pressed.connect(_on_mic_pressed)
	close_btn.pressed.connect(func():
		voice.stop_auto_listen()
		get_tree().quit()
	)
	quiet_btn.pressed.connect(_on_quiet_toggled)
	size_btn.pressed.connect(_on_size_toggled)
	music_btn.pressed.connect(_on_music_toggle)
	next_btn.pressed.connect(_on_music_next)
	get_viewport().size_changed.connect(_on_viewport_resized)
	voice.start_auto_listen()
	_on_viewport_resized()

func _exit_tree() -> void:
	voice.stop_auto_listen()

func _frame_avatar(c: Camera3D) -> void:
	avatar.frame_camera(c)

var settings_panel: PanelContainer
var settings_btn: Button
var outfit_opt: OptionButton
var _rx_timer: RegEx
var _rx_kind: RegEx

func _toggle_settings() -> void:
	settings_panel.visible = not settings_panel.visible
	if settings_panel.visible:
		bubble_panel.visible = false
	win_ctrl.update_passthrough(get_viewport().get_visible_rect().size, settings_panel.visible)

func _build_settings_ui() -> void:
	var root_ui := $UI/Root
	var ink := Color(0.11, 0.10, 0.29)

	settings_btn = Button.new()
	settings_btn.text = "⚙"
	settings_btn.tooltip_text = "Pengaturan (Model, Volume, Mode)"
	settings_btn.anchor_left = 1.0
	settings_btn.anchor_right = 1.0
	settings_btn.pressed.connect(_toggle_settings)
	root_ui.add_child(settings_btn)

	settings_panel = PanelContainer.new()
	settings_panel.visible = false
	settings_panel.anchor_left = 0.0
	settings_panel.anchor_right = 1.0
	settings_panel.offset_left = 12.0
	settings_panel.offset_top = 8.0
	settings_panel.offset_right = -44.0
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1, 1, 1, 0.96)
	style.border_color = Color(0.86, 0.85, 0.94, 1)
	style.set_border_width_all(2)
	style.set_corner_radius_all(14)
	style.set_content_margin_all(12)
	settings_panel.add_theme_stylebox_override("panel", style)
	root_ui.add_child(settings_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	settings_panel.add_child(vbox)

	var lbl_m := Label.new()
	lbl_m.text = "Model / Outfit"
	lbl_m.add_theme_color_override("font_color", ink)
	vbox.add_child(lbl_m)

	outfit_opt = OptionButton.new()
	for k in OUTFITS.keys():
		outfit_opt.add_item(k)
	outfit_opt.selected = OUTFITS.keys().find(current_outfit)
	outfit_opt.item_selected.connect(func(idx: int):
		switch_outfit(outfit_opt.get_item_text(idx))
	)
	vbox.add_child(outfit_opt)

	var lbl_v := Label.new()
	lbl_v.text = "Volume"
	lbl_v.add_theme_color_override("font_color", ink)
	vbox.add_child(lbl_v)

	var vol := HSlider.new()
	vol.min_value = 0.0
	vol.max_value = 1.0
	vol.step = 0.05
	vol.value = 1.0
	vol.value_changed.connect(func(v: float):
		player.volume_db = -80.0 if v <= 0.01 else linear_to_db(v)
	)
	vbox.add_child(vol)

	var tease_chk := CheckButton.new()
	tease_chk.text = "Tease Mode"
	tease_chk.add_theme_color_override("font_color", ink)
	tease_chk.add_theme_color_override("font_hover_color", ink)
	tease_chk.add_theme_color_override("font_pressed_color", ink)
	tease_chk.toggled.connect(func(on: bool): avatar.set_tease_mode(on))
	vbox.add_child(tease_chk)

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
	bubble_label.lines_skipped = 0
	slide_timer = SLIDE_INTERVAL
	bubble_panel.visible = true
	bubble_timer = duration
	if bubble_label.max_lines_visible > 0:
		call_deferred("_fit_slide_duration")

func _fit_slide_duration() -> void:
	var page := bubble_label.max_lines_visible
	if page <= 0:
		return
	var total := bubble_label.get_line_count()
	if total > page:
		var slides := ceilf(float(total) / float(page))
		bubble_timer = maxf(bubble_timer, slides * SLIDE_INTERVAL + 1.0)

func _process(delta: float) -> void:
	Engine.max_fps = 30 if (player.playing or win_ctrl.dragging or avatar.react_timer > 0.0 or avatar.is_moving() or (settings_panel and settings_panel.visible)) else 12
	avatar.update(delta, get_viewport(), player.playing)
	var can_walk := not win_ctrl.dragging and not player.playing and not voice.recording and not input_box.has_focus()
	if avatar.needs_window_walk():
		if can_walk:
			var is_wander := avatar.action_name == "wander_away"
			var spd := 165.0 if is_wander else 135.0
			var margin := 0 if is_wander else 8
			if not win_ctrl.walk_step(avatar.walk_dir, delta, spd, margin):
				if is_wander:
					avatar.notify_at_edge()
				else:
					avatar.walk_dir *= -1.0
		else:
			avatar.stop_walking()
	if input_box.has_focus() and avatar.recall_from_wander():
		_show_bubble("Eh dipanggil! Bentar aku balik~", 3.0)
	ptt.poll(delta, _on_mic_pressed)
	if busy or player.playing:
		vad_cooldown = 0.6
	elif vad_cooldown > 0.0:
		vad_cooldown = maxf(0.0, vad_cooldown - delta)
	voice.set_vad_paused(busy or player.playing or vad_cooldown > 0.0 or input_box.has_focus())
	vad_poll_t += delta
	if vad_poll_t >= 0.2:
		vad_poll_t = 0.0
		voice.poll_vad(_on_vad_wav)
		if voice.vad_speaking != was_vad_speaking:
			was_vad_speaking = voice.vad_speaking
			_update_mic_ui()
			if voice.vad_speaking:
				_show_bubble("Mendengarkan...", 20.0)

	if bubble_panel.visible and bubble_label.max_lines_visible > 0:
		var total_lines := bubble_label.get_line_count()
		var page := bubble_label.max_lines_visible
		if total_lines > page:
			slide_timer -= delta
			if slide_timer <= 0.0:
				slide_timer = SLIDE_INTERVAL
				var next_skip := bubble_label.lines_skipped + page
				if next_skip < total_lines:
					bubble_label.lines_skipped = next_skip

	if bubble_panel.visible and not busy and not player.playing and not voice.recording:
		bubble_timer -= delta
		if bubble_timer <= 0.0:
			bubble_panel.visible = false

	if pending_followup != "" and not busy and not player.playing and not voice.recording:
		var f := pending_followup
		pending_followup = ""
		_ask(f)

	observer.tick(delta, not quiet_mode and not busy and not player.playing and not voice.recording, _on_screen_context)

	music_poll_t += delta
	if music_poll_t >= 8.0 and not music_polling and not player.playing and not voice.recording:
		music_poll_t = 0.0
		music_polling = true
		WorkerThreadPool.add_task(func():
			var out := []
			OS.execute(ProjectSettings.globalize_path("res://scripts/observe.sh"), PackedStringArray(["--music"]), out)
			var playing := ("".join(out)).strip_edges() == "1"
			call_deferred("_on_music_state", playing)
		)

	_tick_timers(delta)
	bat_poll_t += delta
	if bat_poll_t >= 30.0:
		bat_poll_t = 0.0
		_check_battery()

func _on_music_state(playing: bool) -> void:
	music_polling = false
	avatar.set_music_playing(playing)
	music_btn.visible = playing
	next_btn.visible = playing

func _on_music_toggle() -> void:
	Executor.run_async(ProjectSettings.globalize_path("res://scripts/browse.sh") + " toggle")

func _on_music_next() -> void:
	Executor.run_async(ProjectSettings.globalize_path("res://scripts/browse.sh") + " next")

func _tick_timers(delta: float) -> void:
	for i in range(active_timers.size() - 1, -1, -1):
		active_timers[i]["left"] -= delta
		if active_timers[i]["left"] <= 0.0:
			var label: String = active_timers[i]["label"]
			active_timers.remove_at(i)
			avatar.trigger_reaction(3.0, "surprised")
			avatar.action_name = "wave_greet"
			var msg := "[SYSTEM: Timer/pengingat selesai! Pesan: %s. Ingatkan user dengan ceria dalam 1 kalimat singkat, tanpa CMD.]" % label
			if busy or player.playing:
				pending_followup = msg
			else:
				_ask(msg)

func _try_parse_timer(text: String) -> String:
	var low := text.to_lower()
	if low.contains("pomodoro"):
		active_timers.append({"left": 1500.0, "label": "Pomodoro 25 menit selesai, waktunya istirahat!"})
		return " | Event=user baru set timer Pomodoro 25 menit, konfirmasi singkat dengan ceria"
	if _rx_timer == null:
		_rx_timer = RegEx.new()
		_rx_timer.compile("(?i)(?:inget(?:in|kan)|timer|alarm|countdown|bangunin).*?(\\d+)\\s*(detik|dtk|sec|menit|mnt|min|jam|hour)")
	var m := _rx_timer.search(text)
	if m == null:
		return ""
	var n := int(m.get_string(1))
	if n <= 0 or n > 720:
		return ""
	var unit := m.get_string(2).to_lower()
	var mult := 1.0
	if unit.begins_with("j") or unit.begins_with("h"):
		mult = 3600.0
	elif unit.begins_with("m"):
		mult = 60.0
	var secs := float(n) * mult
	var after := text.substr(m.get_end()).strip_edges().trim_prefix("lagi").strip_edges()
	var label := after if after != "" else "Timer %d %s selesai" % [n, unit]
	active_timers.append({"left": secs, "label": label})
	return " | Event=timer diset untuk %d %s (%s), konfirmasi singkat" % [n, unit, label]

func _check_battery() -> void:
	var cap := -1
	var st := ""
	for b in ["BAT0", "BAT1"]:
		var cp := "/sys/class/power_supply/%s/capacity" % b
		var sp := "/sys/class/power_supply/%s/status" % b
		if FileAccess.file_exists(cp):
			cap = int(FileAccess.get_file_as_string(cp).strip_edges())
			st = FileAccess.get_file_as_string(sp).strip_edges() if FileAccess.file_exists(sp) else ""
			break
	if cap < 0 or st == "":
		return
	if st == "Discharging" and cap <= 20 and not low_bat_warned and not busy and not player.playing and not quiet_mode:
		low_bat_warned = true
		avatar.trigger_reaction(2.4, "surprised")
		_ask("[SYSTEM: Baterai laptop user tinggal %d%% dan belum dicas! Ingatkan dengan panik tapi perhatian dalam 1 kalimat singkat, tanpa CMD.]" % cap)
	elif st == "Charging":
		low_bat_warned = false
		if last_bat_status == "Discharging" and not busy and not player.playing:
			avatar.trigger_reaction(1.8, "happy")
			_show_bubble("Nah gitu dong dicas, aman deh~", 4.0)
	last_bat_status = st

func _on_screen_context(ctx: String) -> void:
	if quiet_mode or busy or player.playing or voice.recording:
		return
	if not observer.should_comment(ctx):
		return
	memory.ignored_count += 1
	var angle: String = COMMENT_ANGLES[angle_idx % COMMENT_ANGLES.size()]
	angle_idx += 1
	if memory.ignored_count >= 3:
		if current_outfit != "old":
			if memory.ignored_count >= 5 and current_outfit != "blush":
				switch_outfit("blush", true)
				avatar.set_tease_mode(true)
			elif memory.ignored_count == 3 and current_outfit == "normal":
				switch_outfit("swimsuit", true)
				avatar.set_tease_mode(true)
		var m := "sad" if memory.ignored_count >= 5 else "angry"
		memory.update_bot_state(-3, m)
		avatar.set_mood(m)
		angle = "sedikit ngambek/cemberut manja karena dicuekin %dx berturut-turut, tapi tetap perhatian" % memory.ignored_count
	var avoid := (" | Jangan ulangi topik/kalimat ini: " + " ; ".join(recent_comments)) if not recent_comments.is_empty() else ""
	_ask("[SYSTEM: Konteks layar: %s%s. Gaya komentar kali ini: %s. Balas 1 kalimat singkat yang segar, ekspresif, DILARANG pakai klise 'Lagi serius/santai di...' atau 'Semangat ya', DILARANG huruf Latin di sisi Jepang, tanpa CMD.]" % [ctx, avoid, angle])

func _input(event: InputEvent) -> void:
	if settings_panel and settings_panel.visible:
		return
	if settings_btn and event is InputEventMouseButton and settings_btn.get_global_rect().has_point(event.position):
		return
	win_ctrl.handle_input(event, get_viewport(), func():
		memory.ignored_count = 0
		memory.update_bot_state(3, "happy")
		if avatar.recall_from_wander():
			_show_bubble("Eh dipanggil! Aku balik nih~", 3.0)
		else:
			var quip := avatar.trigger_tap_react()
			if not busy and not player.playing:
				_show_bubble(quip, 3.5)
	)

func _on_quiet_toggled() -> void:
	quiet_mode = not quiet_mode
	quiet_btn.text = "Z" if quiet_mode else "Q"
	_show_bubble("Quiet mode aktif (aku diam dulu ya)" if quiet_mode else "Quiet mode mati (aku temenin lagi!)", 4.0)

func _on_size_toggled() -> void:
	win_ctrl.toggle_mini()
	_on_viewport_resized()

func _on_viewport_resized() -> void:
	var w := get_viewport().get_visible_rect().size.x
	var s := clampf(w / 400.0, 0.32, 1.2)
	var mini := s < 0.75
	var tiny := s <= 0.44
	bubble_label.add_theme_font_size_override("font_size", 10 if tiny else clampi(int(round(14.0 * s)), 11, 15))
	bubble_label.max_lines_visible = 2 if mini else -1
	if not mini:
		bubble_label.lines_skipped = 0
	else:
		slide_timer = SLIDE_INTERVAL
	var card := bubble_panel.get_theme_stylebox("panel") as StyleBoxFlat
	if card:
		var pad := 10
		var rad := 14
		if tiny:
			pad = 4
			rad = 6
		elif mini:
			pad = 5
			rad = 8
		card.set_content_margin_all(pad)
		card.set_corner_radius_all(rad)

	bubble_panel.offset_left = 4.0 if tiny else 12.0
	bubble_panel.offset_top = 4.0 if tiny else 8.0
	bubble_panel.offset_right = -28.0 if tiny else -44.0
	if settings_panel:
		settings_panel.offset_left = 4.0 if tiny else 12.0
		settings_panel.offset_top = 4.0 if tiny else 8.0
		settings_panel.offset_right = -28.0 if tiny else -44.0

	var btns: Array[Button] = [close_btn, quiet_btn, size_btn, settings_btn, music_btn, next_btn]
	var bsz := 20.0 if tiny else 26.0
	var bpad := 4.0 if tiny else 10.0
	var bgap := 22.0 if tiny else 30.0
	for i in btns.size():
		btns[i].offset_left = -(bpad + bsz)
		btns[i].offset_right = -bpad
		btns[i].offset_top = bpad + i * bgap
		btns[i].offset_bottom = bpad + i * bgap + bsz
		btns[i].add_theme_font_size_override("font_size", 10 if tiny else 13)

	bottom_bar.offset_left = 4.0 if tiny else 12.0
	bottom_bar.offset_right = -4.0 if tiny else -12.0
	bottom_bar.offset_top = -32.0 if tiny else -52.0
	bottom_bar.offset_bottom = -4.0 if tiny else -12.0
	bottom_bar.add_theme_constant_override("separation", 4 if tiny else 8)
	mic_btn.custom_minimum_size = Vector2(34.0 if tiny else 68.0, 0.0)
	mic_btn.add_theme_font_size_override("font_size", 10 if tiny else 13)
	_update_mic_ui()
	input_box.add_theme_font_size_override("font_size", 10 if tiny else 13)
	input_box.placeholder_text = "Chat..." if tiny else "Tanya waifu... (Enter)"

	if win_ctrl.is_tiny:
		size_btn.text = "+"
	elif win_ctrl.is_mini:
		size_btn.text = "v"
	else:
		size_btn.text = "-"

func _on_submit(text: String) -> void:
	var p := text.strip_edges()
	if p == "" or busy:
		return
	input_box.text = ""
	input_box.release_focus()
	if p.begins_with("/outfit "):
		switch_outfit(p.trim_prefix("/outfit "))
		return
	elif p.begins_with("/pose "):
		avatar.trigger_pose(p.trim_prefix("/pose ").strip_edges())
		return
	_ask(p)

func _classify_user_tone(text: String) -> String:
	if _rx_kind == null:
		_rx_kind = RegEx.new()
		_rx_kind.compile("(?i)\\b(maaf|sorry|sori|sayang|makasih|terima\\s+kasih|thanks|keren|lucu|pintar|cantik|love|baik|peluk)\\b")
	if _rx_kind.search(text) != null:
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
	var tone_note := _try_parse_timer(prompt)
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

	var vision_rx := RegEx.new()
	vision_rx.compile("(?i)(lihat|liat|cek|baca|scan)\\s+(layar|screen|tampilan|error\\s+di\\s+layar)")
	var want_vision := vision_rx.search(prompt) != null
	observer.snapshot_async(func(ctx: String):
		var full_p := ("[LIVE_CTX: %s%s]\nUser: %s" % [ctx, tone_note, prompt]) if ctx != "" else prompt
		if want_vision:
			_ask_with_screenshot(full_p)
		else:
			llm.ask(full_p)
	)

func _ask_with_screenshot(full_p: String) -> void:
	var shot_path := ProjectSettings.globalize_path("user://waifu_screen.png")
	WorkerThreadPool.add_task(func():
		var out := []
		var code := OS.execute(ProjectSettings.globalize_path("res://scripts/observe.sh"), PackedStringArray(["--screenshot", shot_path]), out)
		var ok := code == 0 and FileAccess.file_exists(shot_path)
		call_deferred("_on_screenshot_ready", full_p, shot_path if ok else "")
	)

func _on_screenshot_ready(full_p: String, shot_path: String) -> void:
	if shot_path != "":
		llm.ask_with_image(full_p, shot_path)
	else:
		llm.ask(full_p + "\n[Catatan: screenshot tidak tersedia di sesi ini, bantu dari konteks teks/window saja]")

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
		var idx_out := cmd.find("outfit:")
		var idx_pose := cmd.find("pose:")
		if idx_out != -1 or idx_pose != -1:
			if idx_out != -1:
				var o_tok := cmd.substr(idx_out + 7).split(" ")[0].strip_edges().trim_suffix(".").trim_suffix(",").trim_suffix("\"").trim_suffix("'")
				switch_outfit(o_tok)
			if idx_pose != -1:
				var p_tok := cmd.substr(idx_pose + 5).split(" ")[0].strip_edges().trim_suffix(".").trim_suffix(",").trim_suffix("\"").trim_suffix("'")
				avatar.trigger_pose(p_tok)
		elif Executor.is_dangerous(cmd):
			display += " [Ditolak: perintah berbahaya]"
		elif cmd.ends_with("&"):
			Executor.run_async(cmd.trim_suffix("&").strip_edges())
		else:
			run_in_bg = true

	var style_id := 0

	voice.synthesize_async(res["tts"], func(wav_path: String):
		_show_bubble(display, 8.0)
		recent_comments.append(display.left(75))
		if recent_comments.size() > 5:
			recent_comments = recent_comments.slice(recent_comments.size() - 5)
		busy = false
		_sync_cover_mode()
		avatar.trigger_reaction(2.0, mood)
		if wav_path != "" and FileAccess.file_exists(wav_path):
			var stream := AudioStreamWAV.load_from_file(wav_path)
			if stream:
				player.stream = stream
				player.pitch_scale = 1.0
				player.play()
	, style_id)

	if run_in_bg:
		WorkerThreadPool.add_task(func():
			var r := Executor.run(cmd)
			LLMClient.write_log("CMD", "cmd=%s ok=%s code=%s out=%s" % [cmd, str(r["ok"]), str(r.get("code", -1)), str(r["output"]).replace("\n", "\\n")])
			if not r["ok"] or (r["output"] != "" and _needs_explanation(cmd)):
				call_deferred("_on_cmd_result", cmd, r["ok"], int(r.get("code", -1)), r["output"])
		)

func _needs_explanation(cmd: String) -> bool:
	for simple in ["browse.sh play", "browse.sh pause", "browse.sh toggle", "browse.sh next", "browse.sh mute", "browse.sh fullscreen", "browse.sh close-tab", "browse.sh next-tab", "browse.sh prev-tab", "browse.sh scroll-", "browse.sh reload", "browse.sh back", "browse.sh forward"]:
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

func _update_mic_ui() -> void:
	var tiny := win_ctrl.is_tiny
	var btn := mic_btn.get_theme_stylebox("normal") as StyleBoxFlat
	if voice.vad_speaking:
		mic_btn.text = "..." if tiny else "Rec"
		if btn:
			btn.bg_color = Color(0.78, 0.18, 0.24)
	elif voice.auto_listen:
		mic_btn.text = "A" if tiny else "Auto"
		if btn:
			btn.bg_color = Color(0.14, 0.48, 0.34)
	else:
		mic_btn.text = "M" if tiny else "Mute"
		if btn:
			btn.bg_color = Color(0.11, 0.10, 0.29)

func _on_vad_wav(wav_path: String) -> void:
	if busy or player.playing:
		return
	was_vad_speaking = false
	_update_mic_ui()
	busy = true
	_show_bubble("Transcribing...", 15.0)
	voice.transcribe_async(wav_path, func(txt: String):
		busy = false
		if txt != "":
			_ask(txt)
		else:
			bubble_panel.visible = false
	)

func _on_mic_pressed() -> void:
	if voice.auto_listen:
		voice.stop_auto_listen()
		was_vad_speaking = false
		_update_mic_ui()
		_show_bubble("Auto-mic dimatikan.", 3.0)
	else:
		if voice.start_auto_listen():
			_update_mic_ui()
			_show_bubble("Auto-mic aktif, langsung ngomong aja~", 3.5)
		else:
			_show_bubble("Gagal menyalakan auto-mic.", 4.0)
