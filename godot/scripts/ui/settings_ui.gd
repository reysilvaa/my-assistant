extends RefCounted

var panel: PanelContainer
var button: Button
var outfit_opt: OptionButton

func build(
	root_ui: Control,
	outfits: Dictionary,
	current_outfit: String,
	on_toggle: Callable,
	on_outfit: Callable,
	on_volume: Callable,
	on_pose: Callable
) -> void:
	var ink := Color(0.11, 0.10, 0.29)

	button = Button.new()
	button.text = "⚙"
	button.tooltip_text = "Pengaturan (Model, Volume, Mode)"
	button.anchor_left = 1.0
	button.anchor_right = 1.0
	button.z_index = 2
	button.pressed.connect(on_toggle)
	root_ui.add_child(button)

	panel = PanelContainer.new()
	panel.visible = false
	panel.anchor_left = 0.0
	panel.anchor_right = 1.0
	panel.offset_left = 12.0
	panel.offset_top = 8.0
	panel.offset_right = -44.0
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1, 1, 1, 0.96)
	style.border_color = Color(0.86, 0.85, 0.94, 1)
	style.set_border_width_all(2)
	style.set_corner_radius_all(14)
	style.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", style)
	root_ui.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	var lbl_m := Label.new()
	lbl_m.text = "Model / Outfit"
	lbl_m.add_theme_color_override("font_color", ink)
	vbox.add_child(lbl_m)

	outfit_opt = OptionButton.new()
	for k in outfits.keys():
		outfit_opt.add_item(k)
	outfit_opt.selected = outfits.keys().find(current_outfit)
	outfit_opt.item_selected.connect(func(idx: int):
		on_outfit.call(outfit_opt.get_item_text(idx))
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
	vol.value_changed.connect(on_volume)
	vbox.add_child(vol)

	var lbl_voice := Label.new()
	lbl_voice.text = "Suara (restart)"
	lbl_voice.add_theme_color_override("font_color", ink)
	vbox.add_child(lbl_voice)

	var voice_opt := OptionButton.new()
	var voices := [["Metan (default)", "0"], ["Zundamon Sweet", "1"], ["Tsumugi Normal", "8"]]
	var cur_voice := _read_env("VOICEVOX_STYLE", "0")
	for i in voices.size():
		voice_opt.add_item(voices[i][0])
		if voices[i][1] == cur_voice:
			voice_opt.selected = i
	voice_opt.item_selected.connect(func(idx: int):
		_save_env("VOICEVOX_STYLE", voices[idx][1])
	)
	vbox.add_child(voice_opt)

	var lbl_br := Label.new()
	lbl_br.text = "Browser EXE (opsional)"
	lbl_br.add_theme_color_override("font_color", ink)
	vbox.add_child(lbl_br)

	var br_edit := LineEdit.new()
	br_edit.placeholder_text = "Auto (default OS browser)"
	br_edit.text = _read_env("WAIFU_BROWSER", "")
	br_edit.text_submitted.connect(func(t: String):
		_save_env("WAIFU_BROWSER", t.strip_edges())
	)
	vbox.add_child(br_edit)

	var dance_btn := Button.new()
	dance_btn.text = "Joget / Dance"
	dance_btn.pressed.connect(func():
		on_pose.call("body=dance,legs=step,la=wave,ra=up,hl=peace,hr=open", 8.0, "Yey! Liat nih aku joget!")
	)
	vbox.add_child(dance_btn)

	var glass_btn := Button.new()
	glass_btn.text = "Ketuk Layar"
	glass_btn.pressed.connect(func():
		on_pose.call("body=close,la=down,ra=knock,hr=fist,head=tilt_r,sfx=knock", 3.0, "Tok tok! Halo di luar sana!")
	)
	vbox.add_child(glass_btn)

	var close_btn := Button.new()
	close_btn.text = "Tutup"
	close_btn.pressed.connect(on_toggle)
	vbox.add_child(close_btn)

static func _env_path() -> String:
	return ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir().path_join(".env")

static func _read_env(key: String, fallback: String) -> String:
	var p := _env_path()
	if not FileAccess.file_exists(p):
		return fallback
	for line in FileAccess.get_file_as_string(p).split("\n"):
		var t := line.strip_edges()
		if t.begins_with(key + "="):
			return t.substr(key.length() + 1).strip_edges()
	return fallback

static func _save_env(key: String, value: String) -> void:
	var p := _env_path()
	var lines: PackedStringArray = FileAccess.get_file_as_string(p).split("\n") if FileAccess.file_exists(p) else PackedStringArray()
	var found := false
	for i in lines.size():
		if lines[i].strip_edges().begins_with(key + "="):
			lines[i] = key + "=" + value
			found = true
			break
	if not found:
		lines.append(key + "=" + value)
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f:
		f.store_string("\n".join(lines).strip_edges() + "\n")
		f.close()
