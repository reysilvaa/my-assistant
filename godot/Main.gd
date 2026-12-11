extends Node3D

const AppLogger := preload("res://scripts/core/logger.gd")
const SfxFactory := preload("res://scripts/audio/sfx.gd")
const SettingsUI := preload("res://scripts/ui/settings_ui.gd")
const SystemMonitor := preload("res://scripts/system/system_monitor.gd")
const BubbleUI := preload("res://scripts/ui/bubble_ui.gd")
const TtsPlayer := preload("res://scripts/audio/tts_player.gd")
const OutfitManager := preload("res://scripts/avatar/outfit_manager.gd")
const ChatRouter := preload("res://scripts/core/chat_router.gd")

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
var sys_mon := SystemMonitor.new()
var settings_ui := SettingsUI.new()
var bubble_ui := BubbleUI.new()
var tts_player := TtsPlayer.new()
var outfits := OutfitManager.new()
var router := ChatRouter.new()

var quiet_mode := false
var sfx_player: AudioStreamPlayer
var sfx_streams := {}
var _last_action := ""
var _last_mood := ""
var _last_music := false
var _last_vad_speaking := false

func switch_outfit(outfit_name: String, announce := false) -> void:
	outfits.switch_outfit(outfit_name, announce)

func _ready() -> void:
	get_viewport().transparent_bg = true
	win_ctrl.position_bottom_right()
	win_ctrl.update_passthrough(get_viewport().get_visible_rect().size)
	win_ctrl.apply_wm_hints()

	bubble_ui.setup(bubble_panel, bubble_label, input_box, mic_btn, bottom_bar)
	tts_player.setup(player, voice, bubble_ui.extend)
	outfits.setup(avatar, memory, settings_ui, bubble_ui, tts_player)
	router.setup(llm, memory, avatar, observer, sys_mon, outfits, bubble_ui, tts_player, player, _start_music_dance)

	settings_ui.build(
		$UI/Root, outfits.OUTFITS, outfits.current, _toggle_settings, outfits.switch_outfit,
		func(v: float):
			var db := -80.0 if v <= 0.01 else linear_to_db(v)
			player.volume_db = db
			if sfx_player:
				sfx_player.volume_db = db,
		func(pose_name: String, dur: float, msg: String):
			avatar.trigger_pose(pose_name, dur)
			avatar.set_mood("happy")
			bubble_ui.show(msg, 4.0)
	)
	sfx_player = AudioStreamPlayer.new()
	add_child(sfx_player)
	sfx_streams = SfxFactory.load_streams()
	memory.load_disk()
	avatar.set_mood(memory.bot_mood)
	outfits.sync_cover()
	voice.start_daemon()
	if not avatar.load_model(self, cam, outfits.OUTFITS[outfits.current]):
		bubble_label.text = "Gagal load " + outfits.OUTFITS[outfits.current]

	llm.setup(http, memory, router.on_llm_reply)
	input_box.text_submitted.connect(_on_submit)
	mic_btn.pressed.connect(_on_mic_pressed)
	close_btn.pressed.connect(func():
		voice.stop_auto_listen()
		get_tree().quit()
	)
	quiet_btn.pressed.connect(_on_quiet_toggled)
	size_btn.pressed.connect(_on_size_toggled)
	music_btn.pressed.connect(func(): Executor.run_async(ProjectSettings.globalize_path("res://scripts/system/browse.sh") + " toggle"))
	next_btn.pressed.connect(func(): Executor.run_async(ProjectSettings.globalize_path("res://scripts/system/browse.sh") + " next"))
	get_viewport().size_changed.connect(_on_viewport_resized)
	_on_viewport_resized()

func _exit_tree() -> void:
	tts_player.set_duck(false)
	if voice.recording:
		voice.stop_and_transcribe_async(func(_t): pass)
	voice.stop_auto_listen()

func _toggle_settings() -> void:
	settings_ui.panel.visible = not settings_ui.panel.visible
	if settings_ui.panel.visible:
		bubble_ui.hide("settings")
	win_ctrl.update_passthrough(get_viewport().get_visible_rect().size, settings_ui.panel.visible)

func _process(delta: float) -> void:
	Engine.max_fps = 30 if (player.playing or win_ctrl.dragging or avatar.react_timer > 0.0 or avatar.is_moving() or (settings_ui.panel and settings_ui.panel.visible)) else 12
	avatar.update(delta, get_viewport(), player.playing)
	if avatar.action_name != _last_action or avatar.active_mood != _last_mood:
		_last_action = avatar.action_name
		_last_mood = avatar.active_mood
		AppLogger.write("ACTIVITY", "action=%s mood=%s outfit=%s" % [_last_action, _last_mood, outfits.current])
	if voice.vad_speaking != _last_vad_speaking:
		_last_vad_speaking = voice.vad_speaking
		AppLogger.write("VOICE", "vad_speaking=%s" % str(_last_vad_speaking))

	var sfx_id := avatar.pop_sfx()
	if sfx_id != "" and sfx_player and sfx_streams.has(sfx_id):
		sfx_player.stream = sfx_streams[sfx_id]
		sfx_player.pitch_scale = randf_range(0.95, 1.06)
		sfx_player.play()

	var can_walk := not win_ctrl.dragging and not player.playing and not voice.recording and not input_box.has_focus()
	var dodge_dir := win_ctrl.evade_cursor(delta, can_walk and not (settings_ui.panel and settings_ui.panel.visible))
	if dodge_dir != 0.0:
		avatar.action_name = "walk_side"
		avatar.walk_dir = dodge_dir
		avatar.action_t = 0.0
		avatar.action_dur = 0.4
	elif avatar.needs_window_walk():
		if can_walk:
			var is_wander := avatar.action_name == "wander_away"
			if not win_ctrl.walk_step(avatar.walk_dir, delta, 165.0 if is_wander else 135.0, 0 if is_wander else 8):
				if is_wander:
					avatar.notify_at_edge()
				else:
					avatar.walk_dir *= -1.0
		else:
			avatar.stop_walking()
	if input_box.has_focus() and avatar.recall_from_wander():
		bubble_ui.show("Eh dipanggil! Bentar aku balik~", 3.0)

	ptt.poll(delta, _on_mic_pressed)
	bubble_ui.tick(delta, not router.busy and not player.playing and not voice.recording)
	if router.pending_followup != "" and not router.busy and not player.playing and not voice.recording:
		var f: String = router.pending_followup
		router.pending_followup = ""
		router.ask(f)

	observer.tick(delta, not quiet_mode and not router.busy and not player.playing and not voice.recording, func(ctx: String): router.on_screen_context(ctx, quiet_mode, voice.recording))
	sys_mon.tick(
		delta,
		not player.playing and not voice.recording,
		func(label: String):
			avatar.trigger_reaction(3.0, "surprised")
			avatar.action_name = "wave_greet"
			var msg := "[SYSTEM: Timer/pengingat selesai! Pesan: %s. Ingatkan user dengan ceria dalam 1 kalimat singkat, tanpa CMD.]" % label
			if router.busy or player.playing:
				router.pending_followup = msg
			else:
				router.ask(msg),
		_on_music_state,
		func(cap: int):
			if not router.busy and not player.playing and not quiet_mode:
				avatar.trigger_reaction(2.4, "surprised")
				router.ask("[SYSTEM: Baterai laptop user tinggal %d%% dan belum dicas! Ingatkan dengan panik tapi perhatian dalam 1 kalimat singkat, tanpa CMD.]" % cap),
		func():
			if not router.busy and not player.playing:
				avatar.trigger_reaction(1.8, "happy")
				bubble_ui.show("Nah gitu dong dicas, aman deh~", 4.0)
	)

func _on_music_state(playing: bool) -> void:
	sys_mon.music_polling = false
	if playing != _last_music:
		_last_music = playing
		AppLogger.write("MUSIC", "playing=%s" % str(playing))
	avatar.set_music_playing(playing)
	music_btn.visible = playing
	next_btn.visible = playing

func _start_music_dance() -> void:
	_on_music_state(true)
	avatar.set_mood("happy")
	avatar.trigger_pose("dance", 10.0)
	AppLogger.write("POSE", "dance started")

func _input(event: InputEvent) -> void:
	if settings_ui.panel and settings_ui.panel.visible:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			_toggle_settings()
		return
	if settings_ui.button and event is InputEventMouseButton and settings_ui.button.get_global_rect().has_point(event.position):
		return
	win_ctrl.handle_input(event, get_viewport(), func(rel_pos: Vector2):
		memory.ignored_count = 0
		memory.update_bot_state(3, "happy")
		if avatar.recall_from_wander():
			bubble_ui.show("Eh dipanggil! Aku balik nih~", 3.0)
		else:
			var quip := avatar.trigger_tap_react(rel_pos)
			if not router.busy and not player.playing:
				bubble_ui.show(quip, 3.5)
	)

func _on_quiet_toggled() -> void:
	quiet_mode = not quiet_mode
	AppLogger.write("STATE", "quiet_mode=%s" % str(quiet_mode))
	quiet_btn.text = "Z" if quiet_mode else "Q"
	bubble_ui.show("Quiet mode aktif (aku diam dulu ya)" if quiet_mode else "Quiet mode mati (aku temenin lagi!)", 4.0)

func _on_size_toggled() -> void:
	win_ctrl.toggle_mini()
	_on_viewport_resized()

func _on_viewport_resized() -> void:
	var btns: Array[Button] = [close_btn, quiet_btn, size_btn, settings_ui.button, music_btn, next_btn]
	bubble_ui.apply_resize(get_viewport().get_visible_rect().size.x, win_ctrl, settings_ui.panel, btns, size_btn, voice.recording)

func _on_submit(text: String) -> void:
	var p := text.strip_edges()
	if p == "" or router.busy:
		return
	input_box.text = ""
	input_box.release_focus()
	if p.begins_with("/outfit "):
		outfits.switch_outfit(p.trim_prefix("/outfit "))
		return
	elif p.begins_with("/pose "):
		avatar.trigger_pose(p.trim_prefix("/pose ").strip_edges())
		return
	router.ask(p)

func _on_mic_pressed() -> void:
	if router.busy:
		return
	if voice.recording:
		bubble_ui.update_mic(voice.recording, win_ctrl.is_tiny)
		router.busy = true
		bubble_ui.show("Transcribing...", 15.0)
		voice.stop_and_transcribe_async(func(txt: String):
			router.busy = false
			bubble_ui.update_mic(voice.recording, win_ctrl.is_tiny)
			if txt != "":
				router.ask(txt)
			else:
				bubble_ui.show("Suara tidak terdengar, coba lagi ya!", 3.0)
		)
	elif voice.start_record():
		bubble_ui.update_mic(voice.recording, win_ctrl.is_tiny)
		bubble_ui.show("Mendengarkan... (Super+F9 lagi untuk kirim)", 30.0)
	else:
		bubble_ui.show("Gagal mulai rekam mic.", 4.0)
