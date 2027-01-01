extends Node3D

const AppLogger := preload("res://scripts/core/logger.gd")
const SfxFactory := preload("res://scripts/audio/sfx.gd")
const SettingsUI := preload("res://scripts/ui/settings_ui.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const EnvStore := preload("res://scripts/core/env_store.gd")
const SystemMonitor := preload("res://scripts/system/system_monitor.gd")
const BubbleUI := preload("res://scripts/ui/bubble_ui.gd")
const TtsPlayer := preload("res://scripts/audio/tts_player.gd")
const OutfitManager := preload("res://scripts/avatar/outfit_manager.gd")
const ChatRouter := preload("res://scripts/core/chat_router.gd")
const SysdAPI := preload("res://scripts/core/sysd_api.gd")

@onready var cam: Camera3D = $Camera3D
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
var _hud_btn: Button
var _rec_btn: Button
var _hud_collapsed := false

var avatar := AvatarController.new()
var memory := MemoryStore.new()
var llm := LLMClient.new()
var voice := Voice.new()
var win_ctrl := WindowController.new()
var observer := ScreenObserver.new()
var sys_mon := SystemMonitor.new()
var settings_ui := SettingsUI.new()
var bubble_ui := BubbleUI.new()
var tts_player := TtsPlayer.new()
var outfits := OutfitManager.new()
var _last_interactive := false
var router := ChatRouter.new()

const EDGE_HIDE_DELAY := 18.0
const EDGE_PEEK_PX := 0
const EDGE_WALK_OUT_SPD := 220.0
const HOVER_BOTTOM_PX := 68.0
const HOVER_RIGHT_W := 52.0
const HOVER_RIGHT_H := 190.0

var quiet_mode := false
var _ui_fade := 0.0
var _ui_hold := 0.0
var _home_x := -1
var _edge_idle := 0.0
var _peeking := false
var _slide_x := 0.0
var sfx_player: AudioStreamPlayer
var sfx_streams := {}
var _last_action := ""
var _last_mood := ""
var _last_music := false
var _last_vibe := ""
var _show_poll_accum := 0.0
var _rec_pid := -1
var _rec_out := ""

func _ready() -> void:
	PhysicsServer2D.set_active(false)
	PhysicsServer3D.set_active(false)
	get_viewport().transparent_bg = true
	win_ctrl.position_bottom_right()
	var _wp0 := DisplayServer.window_get_position()
	var _us0 := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	_home_x = _wp0.x
	_slide_x = float(_us0.position.x + _us0.size.x - EDGE_PEEK_PX)
	_peeking = true
	avatar.action_name = "body=walk,legs=walk,arms=down"
	avatar.walk_dir = -1.0
	_edge_idle = EDGE_HIDE_DELAY
	DisplayServer.window_set_position(Vector2i(int(_slide_x), _wp0.y))
	win_ctrl.update_passthrough(get_viewport().get_visible_rect().size)
	win_ctrl.apply_wm_hints()

	bubble_ui.setup(bubble_panel, bubble_label, input_box, mic_btn, bottom_bar)
	sys_mon.init_perf(get_viewport())
	tts_player.setup(player, voice, bubble_ui.extend, bubble_ui.sync_audio_chunk)
	outfits.setup(avatar, settings_ui)
	router.setup({
		"llm": llm, "memory": memory, "avatar": avatar, "observer": observer,
		"sys_mon": sys_mon, "outfits": outfits, "bubble_ui": bubble_ui,
		"tts_player": tts_player, "player": player,
	})
	router.music_dance_requested.connect(_start_music_dance)
	sys_mon.timer_done.connect(_on_timer_done)
	sys_mon.music_state_changed.connect(_on_music_state)
	sys_mon.low_battery.connect(_on_low_battery)
	sys_mon.charging_started.connect(_on_charging_started)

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
			bubble_ui.show(msg, 4.0),
		_toggle_record
	)
	sfx_player = AudioStreamPlayer.new()
	add_child(sfx_player)
	sfx_streams = SfxFactory.load_streams()
	memory.load_disk()
	avatar.set_mood(memory.bot_mood)
	voice.start_daemon()
	if not avatar.load_model(self, cam, outfits.OUTFITS[outfits.current]):
		bubble_label.text = "Gagal load " + outfits.OUTFITS[outfits.current]

	llm.models_updated.connect(settings_ui.set_models)
	llm.on_prewarm_tts = func(jp: String): voice.synthesize_async(jp, func(_w): pass)
	llm.on_stream_text = bubble_ui.update_stream
	llm.setup(self, memory, router.on_llm_reply)
	input_box.text_submitted.connect(_on_submit)
	_hud_btn = Button.new()
	_hud_btn.anchor_left = 1.0; _hud_btn.anchor_right = 1.0; _hud_btn.z_index = 2
	_hud_btn.tooltip_text = "Collapse / Expand tombol"
	UITheme.style_icon_btn(_hud_btn)
	UITheme.set_icon(_hud_btn, "chev_u", 14)
	_hud_btn.pressed.connect(func():
		_hud_collapsed = not _hud_collapsed
		UITheme.set_icon(_hud_btn, "chev_d" if _hud_collapsed else "chev_u", 14)
	)
	$UI/Root.add_child(_hud_btn)
	_rec_btn = Button.new()
	_rec_btn.anchor_left = 1.0; _rec_btn.anchor_right = 1.0; _rec_btn.z_index = 2
	_rec_btn.tooltip_text = "Rekam avatar"
	UITheme.style_icon_btn(_rec_btn)
	UITheme.set_icon(_rec_btn, "rec", 14)
	_rec_btn.pressed.connect(func():
		var is_rec := _toggle_record()
		UITheme.set_icon(_rec_btn, "stop" if is_rec else "rec", 14)
		_rec_btn.tooltip_text = "Stop rekam" if is_rec else "Rekam avatar"
		var sb := _rec_btn.get_theme_stylebox("normal") as StyleBoxFlat
		if sb:
			sb.bg_color = UITheme.DANGER if is_rec else UITheme.BG_SOLID
	)
	$UI/Root.add_child(_rec_btn)
	close_btn.tooltip_text = "Tutup"; UITheme.set_icon(close_btn, "close", 14)
	quiet_btn.tooltip_text = "Mode diam (aktif)"; UITheme.set_icon(quiet_btn, "bell", 14)
	size_btn.tooltip_text = "Ubah ukuran"; UITheme.set_icon(size_btn, "size", 14)
	music_btn.tooltip_text = "Pause / Play"; UITheme.set_icon(music_btn, "pause", 14)
	next_btn.tooltip_text = "Lagu berikutnya"; UITheme.set_icon(next_btn, "next", 14)
	mic_btn.pressed.connect(_on_mic_pressed)
	close_btn.pressed.connect(func(): get_tree().quit())
	quiet_btn.pressed.connect(_on_quiet_toggled)
	size_btn.pressed.connect(_on_size_toggled)
	music_btn.pressed.connect(func(): WorkerThreadPool.add_task(func(): SysdAPI.mcp_call("media", "media", {"action": "toggle"})))
	next_btn.pressed.connect(func(): WorkerThreadPool.add_task(func(): SysdAPI.mcp_call("media", "media", {"action": "next"})))
	get_viewport().size_changed.connect(_on_viewport_resized)
	_on_viewport_resized()

func _exit_tree() -> void:
	if _rec_pid != -1:
		_toggle_record()
	memory.flush_disk()
	tts_player.set_duck(false, true)
	if voice.recording:
		voice.stop_and_transcribe_async(func(_t): pass)
	SysdAPI.mcp_call("browsermcp", "browser", {"commands": "tab close"}, "2")
	if OS.get_name() == "Windows":
		OS.execute("powershell", PackedStringArray(["-NoProfile", "-Command", "Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like '*piper_daemon.py*' -or $_.CommandLine -like '*sysd.exe*' -or $_.CommandLine -like '*discord-voice*bot.mjs*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }"]))
	else:
		OS.execute("pkill", PackedStringArray(["-f", "piper_daemon\\.py|scripts/system/sysd|discord-voice/bot\\.mjs"]))

func _toggle_record() -> bool:
	if _rec_pid != -1:
		if OS.get_name() == "Windows":
			OS.execute("taskkill", PackedStringArray(["/PID", str(_rec_pid), "/T"]))
		else:
			OS.execute("kill", PackedStringArray(["-INT", str(_rec_pid)]))
		_rec_pid = -1
		bubble_ui.show("Rekaman disimpan:\n" + _rec_out, 5.0)
		return false
	var wp := DisplayServer.window_get_position()
	var ws := DisplayServer.window_get_size()
	var w := (ws.x / 2) * 2
	var h := (ws.y / 2) * 2
	var home := OS.get_environment("USERPROFILE" if OS.get_name() == "Windows" else "HOME")
	var vdir := home.path_join("Videos")
	DirAccess.make_dir_recursive_absolute(vdir)
	_rec_out = vdir.path_join("chelsea_%s.mp4" % Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_"))
	var args: PackedStringArray
	if OS.get_name() == "Windows":
		args = PackedStringArray(["-y", "-f", "gdigrab", "-framerate", "24", "-offset_x", str(wp.x), "-offset_y", str(wp.y), "-video_size", "%dx%d" % [w, h], "-i", "desktop", "-c:v", "libx264", "-pix_fmt", "yuv420p", _rec_out])
	else:
		var disp := OS.get_environment("DISPLAY")
		if disp == "": disp = ":0.0"
		args = PackedStringArray(["-y", "-f", "x11grab", "-framerate", "24", "-video_size", "%dx%d" % [w, h], "-i", "%s+%d,%d" % [disp, wp.x, wp.y], "-f", "pulse", "-i", "@DEFAULT_MONITOR@", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "128k", _rec_out])
	_rec_pid = OS.create_process("ffmpeg", args)
	if _rec_pid == -1:
		bubble_ui.show("Gagal rekam (ffmpeg belum terinstall).", 4.0)
		return false
	bubble_ui.show("Merekam avatar...", 3.0)
	return true

func _sync_settings_pos() -> void:
	settings_ui.sync_pos(DisplayServer.window_get_position(), DisplayServer.window_get_size(), DisplayServer.screen_get_usable_rect())

func _toggle_settings() -> void:
	if not settings_ui.win.visible:
		_sync_settings_pos()
		settings_ui.set_visible(true)
		bubble_ui.hide("settings")
	else:
		settings_ui.set_visible(false)
	win_ctrl.update_passthrough(get_viewport().get_visible_rect().size, bubble_ui.is_confirming())

func _process(delta: float) -> void:
	if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MINIMIZED:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	var panel_open: bool = settings_ui.win and settings_ui.win.visible
	if panel_open:
		_sync_settings_pos()
	var interactive: bool = panel_open or bubble_ui.is_confirming()
	if interactive != _last_interactive:
		_last_interactive = interactive
		win_ctrl.update_passthrough(get_viewport().get_visible_rect().size, interactive)
	var model_vis: bool = avatar.root == null or avatar.root.visible
	var ov_fps := int(EnvStore.get_var("WAIFU_FPS", "0"))
	var a_fps := ov_fps if ov_fps > 0 else sys_mon.active_fps
	var i_fps := clampi(ov_fps / 5, 8, 24) if ov_fps > 0 else sys_mon.idle_fps
	var high_motion := player.playing or win_ctrl.dragging or avatar.react_timer > 0.0 or avatar.music_playing or panel_open
	Engine.max_fps = a_fps if (model_vis and high_motion) else (mini(24, a_fps) if (model_vis and avatar.is_moving()) else i_fps)
	if model_vis:
		avatar.update(delta, get_viewport(), player.playing)
	if avatar.action_name != _last_action or avatar.active_mood != _last_mood:
		_last_action = avatar.action_name
		_last_mood = avatar.active_mood
		AppLogger.write("ACTIVITY", "action=%s mood=%s outfit=%s" % [_last_action, _last_mood, outfits.current])

	var sfx_id := avatar.pop_sfx()
	if sfx_id != "" and sfx_player and sfx_streams.has(sfx_id):
		sfx_player.stream = sfx_streams[sfx_id]
		sfx_player.pitch_scale = randf_range(0.95, 1.06)
		sfx_player.play()

	var stepped := absf(cos(avatar._anim_t * 8.5)) > 0.25
	var walk_px := get_viewport().get_visible_rect().size.y * 0.24 * (8.5 / PI) if stepped else 0.0
	var sliding: bool = _peeking or _edge_idle >= EDGE_HIDE_DELAY
	var can_walk := not sliding and not win_ctrl.dragging and not player.playing and not voice.recording and not input_box.has_focus() and not avatar.pose_loop and not _last_music
	var dodge_dir := win_ctrl.walk(delta, can_walk and not panel_open, walk_px)
	if dodge_dir != 0.0:
		var walk_dsl := "body=walk,legs=walk,arms=down"
		if avatar.action_name != walk_dsl:
			avatar.action_name = walk_dsl
			avatar.action_t = 0.0
		avatar.walk_dir = dodge_dir
		avatar.action_dur = avatar.action_t + 0.45
	elif not _peeking and avatar.needs_window_walk():
		if can_walk:
			if not win_ctrl.walk_step(avatar.walk_dir, delta, walk_px, 8):
				avatar.walk_dir *= -1.0
		else:
			avatar.stop_walking()

	voice.poll_ptt(delta, _on_mic_pressed)
	router.poll_telegram(delta)
	var is_idle := not router.busy and not player.playing and not voice.recording
	bubble_ui.tick(delta, is_idle)
	var mpos := get_viewport().get_mouse_position()
	var vp_sz := get_viewport().get_visible_rect().size
	var hover_ui := mpos.y > vp_sz.y - HOVER_BOTTOM_PX or (mpos.x > vp_sz.x - HOVER_RIGHT_W and mpos.y < HOVER_RIGHT_H)

	# External trigger file: `./assist show` / `assist.bat show` wakes Chelsea immediately
	var forced_show := false
	_show_poll_accum += delta
	if _show_poll_accum >= 0.2:
		_show_poll_accum = 0.0
		var show_flag := Executor.run_dir().path_join("chelsea_show_trigger")
		if FileAccess.file_exists(show_flag):
			DirAccess.remove_absolute(show_flag)
			forced_show = true
			_ui_hold = 6.0
			_edge_idle = 0.0

	var triggered := forced_show or bubble_panel.visible or player.playing or voice.recording or (router.busy and not router._silent_req) or input_box.has_focus() or panel_open or hover_ui
	if triggered:
		_ui_hold = 3.5
	else:
		_ui_hold = maxf(0.0, _ui_hold - delta)
	var want_a := 1.0 if _ui_hold > 0.0 else 0.0
	_ui_fade = lerpf(_ui_fade, want_a, clampf(delta * 8.0, 0.0, 1.0))
	bottom_bar.modulate.a = _ui_fade
	bottom_bar.visible = _ui_fade > 0.03
	if _hud_btn:
		_hud_btn.modulate.a = 1.0 if panel_open else _ui_fade
		_hud_btn.visible = _hud_btn.modulate.a > 0.03
	var show_hud := not _hud_collapsed or panel_open
	for b in [close_btn, quiet_btn, size_btn, settings_ui.button, _rec_btn]:
		if b:
			b.modulate.a = (1.0 if panel_open else _ui_fade) if show_hud else 0.0
			b.visible = show_hud and b.modulate.a > 0.03
	for mb in [music_btn, next_btn]:
		if mb:
			mb.modulate.a = _ui_fade if (_last_music and not _hud_collapsed) else 0.0
			mb.visible = _last_music and not _hud_collapsed and _ui_fade > 0.03

	# Edge walk-in / walk-out: hide model + UI completely when idle, walk back in on any trigger
	var awake := triggered or _last_music or win_ctrl.dragging
	var wp := DisplayServer.window_get_position()
	var us := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	var peek_x := us.position.x + us.size.x - EDGE_PEEK_PX
	if _home_x < 0:
		_home_x = wp.x
		_slide_x = float(wp.x)
	if awake:
		_edge_idle = 0.0
		if avatar.root and not avatar.root.visible:
			avatar.root.visible = true
		if _peeking and not win_ctrl.dragging:
			_slide_x = move_toward(_slide_x, float(_home_x), walk_px * delta)
			DisplayServer.window_set_position(Vector2i(int(round(_slide_x)), wp.y))
			if absf(_slide_x - float(_home_x)) < 2.0:
				_peeking = false
				avatar.stop_walking()
			else:
				avatar.action_name = "body=walk,legs=walk,arms=down"
				avatar.walk_dir = -1.0
				avatar.action_dur = avatar.action_t + 0.25
		elif not win_ctrl.dragging and wp.x < peek_x - 24:
			_home_x = wp.x
			_slide_x = float(wp.x)
	else:
		_edge_idle += delta
		if _edge_idle >= EDGE_HIDE_DELAY and not win_ctrl.dragging:
			if not _peeking:
				_home_x = wp.x
				_slide_x = float(wp.x)
				_peeking = true
			if _slide_x < float(peek_x) - 2.0:
				_slide_x = move_toward(_slide_x, float(peek_x), EDGE_WALK_OUT_SPD * delta)
				DisplayServer.window_set_position(Vector2i(int(round(_slide_x)), wp.y))
				avatar.action_name = "body=walk,legs=walk,arms=down"
				avatar.walk_dir = 1.0
				avatar.action_dur = avatar.action_t + 0.25
			elif avatar.root and avatar.root.visible:
				avatar.root.visible = false
	if not router.pending_followups.is_empty() and is_idle:
		var f: String = router.pending_followups.pop_front()
		is_idle = false
		router.ask(f)

	observer.tick(delta, not quiet_mode and is_idle, func(ctx: String): router.on_screen_context(ctx, quiet_mode, voice.recording))
	sys_mon.tick(delta, not player.playing and not voice.recording)
	memory.tick_save()

func _on_timer_done(label: String) -> void:
	avatar.trigger_reaction(3.0, "surprised")
	avatar.action_name = "body=weight_r,la=down,ra=wave,hr=open,head=tilt_r"
	var msg := "[SYSTEM: Timer/pengingat selesai! Pesan: %s. Ingatkan user dengan ceria dalam 1 kalimat singkat, tanpa CMD.]" % label
	if router.busy or player.playing:
		router.queue_followup(msg)
	else:
		router.ask(msg)

func _on_low_battery(cap: int) -> void:
	if not router.busy and not player.playing and not voice.recording and not quiet_mode:
		avatar.trigger_reaction(2.4, "surprised")
		router.ask("[SYSTEM: Baterai laptop user tinggal %d%% dan belum dicas! Ingatkan dengan panik tapi perhatian dalam 1 kalimat singkat, tanpa CMD.]" % cap)

func _on_charging_started() -> void:
	if not router.busy and not player.playing and not voice.recording:
		avatar.trigger_reaction(1.8, "happy")
		bubble_ui.show("Nah gitu dong dicas, aman deh~", 4.0)

func _on_music_state(playing: bool, vibe := "upbeat") -> void:
	if playing != _last_music or (playing and vibe != _last_vibe):
		_last_music = playing
		_last_vibe = vibe if playing else ""
		AppLogger.write("MUSIC", "playing=%s vibe=%s" % [str(playing), _last_vibe])
	avatar.set_music_playing(playing, vibe)
	music_btn.visible = playing
	next_btn.visible = playing

func _start_music_dance() -> void:
	_on_music_state(true)
	avatar.set_mood("happy")
	avatar.trigger_pose("body=dance,legs=step,la=wave,ra=up,hl=peace,hr=open", 10.0)
	AppLogger.write("POSE", "dance started")

func _input(event: InputEvent) -> void:
	if settings_ui.win and settings_ui.win.visible and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_toggle_settings()
		return
	if settings_ui.button and event is InputEventMouseButton and settings_ui.button.get_global_rect().has_point(event.position):
		return
	win_ctrl.handle_input(event, get_viewport(), func(rel_pos: Vector2):
		_ui_hold = 5.0
		_edge_idle = 0.0
		memory.ignored_count = 0
		memory.update_bot_state(3, "happy")
		var quip := avatar.trigger_tap_react(rel_pos)
		if not router.busy and not player.playing:
			bubble_ui.show(quip, 3.5)
	)

func _on_quiet_toggled() -> void:
	quiet_mode = not quiet_mode
	AppLogger.write("STATE", "quiet_mode=%s" % str(quiet_mode))
	UITheme.set_icon(quiet_btn, "bell_off" if quiet_mode else "bell", 14)
	quiet_btn.tooltip_text = "Mode diam: ON" if quiet_mode else "Mode diam: OFF"
	if quiet_mode:
		avatar.trigger_pose("body=lean_fwd,la=down,ra=shush,hr=point,head=tilt_r", 3.0)
	bubble_ui.show("Quiet mode aktif (aku diam dulu ya)" if quiet_mode else "Quiet mode mati (aku temenin lagi!)", 4.0)

func _on_size_toggled() -> void:
	win_ctrl.toggle_mini()
	_on_viewport_resized()

func _on_viewport_resized() -> void:
	var btns: Array[Button] = [_hud_btn, close_btn, quiet_btn, size_btn, settings_ui.button, _rec_btn, music_btn, next_btn]
	bubble_ui.apply_resize(get_viewport().get_visible_rect().size.x, win_ctrl, btns, size_btn, voice.recording)

func _on_submit(text: String) -> void:
	var p := text.strip_edges()
	if p == "":
		return
	input_box.text = ""
	input_box.release_focus()
	if p.begins_with("/outfit "):
		outfits.switch_outfit(p.trim_prefix("/outfit "))
		return
	elif p.begins_with("/pose "):
		avatar.trigger_pose(p.trim_prefix("/pose ").strip_edges(), 4.5, true)
		return
	elif p.begins_with("/parallel "):
		var raw_cmds := p.trim_prefix("/parallel ").split(";;")
		var cmds: Array[String] = []
		for rc in raw_cmds:
			var t := rc.strip_edges()
			if t != "":
				cmds.append(t)
		bubble_ui.show("Menjalankan %d task paralel..." % cmds.size(), 10.0)
		Executor.run_parallel(cmds, func(done: int, total: int):
			bubble_ui.show("Paralel %d/%d..." % [done, total], 10.0),
			func(results: Array):
				var ok_n := 0
				for r in results:
					if r.get("ok", false):
						ok_n += 1
				bubble_ui.show("Paralel selesai: %d/%d ok" % [ok_n, results.size()], 5.0)
		)
		return
	router.ask(p)

func _on_mic_pressed() -> void:
	if player.playing:
		# Barge-in: interrupt TTS immediately so user can talk over avatar
		player.stop()
	if router.busy and not voice.recording:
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
