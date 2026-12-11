extends RefCounted

const OUTFITS := {
	"old": "res://model.vrm",
	"normal": "res://models/backup/ミヤコ（通常）.vrm",
	"swimsuit": "res://models/backup/miyako_ps.vrm",
	"nude": "res://models/backup/ミヤコ（通常ヌード）.vrm",
	"blush": "res://models/backup/ミヤコ（通常ヌード赤面）.vrm",
}

var current := "old"
var avatar: AvatarController
var memory: MemoryStore
var settings_ui
var bubble_ui
var tts_player

func setup(p_avatar: AvatarController, p_memory: MemoryStore, p_settings, p_bubble, p_tts) -> void:
	avatar = p_avatar
	memory = p_memory
	settings_ui = p_settings
	bubble_ui = p_bubble
	tts_player = p_tts

func sync_cover() -> void:
	avatar.set_cover_mode(current in ["nude", "blush"] and memory.affection < 75)

func switch_outfit(outfit_name: String, announce := false) -> void:
	var key := outfit_name.strip_edges().to_lower()
	if key == "next":
		var keys := OUTFITS.keys()
		key = keys[(keys.find(current) + 1) % keys.size()]
	if OUTFITS.has(key):
		current = key
		if settings_ui.outfit_opt:
			var idx := OUTFITS.keys().find(key)
			if idx != -1 and settings_ui.outfit_opt.selected != idx:
				settings_ui.outfit_opt.selected = idx
		sync_cover()
		avatar.start_outfit_swap(OUTFITS[key])
		if announce:
			var line := ""
			match key:
				"swimsuit": line = "Hmph, dicuekin terus... lihat nih aku ganti baju renang buat kamu~"
				"blush", "nude": line = "Kamu nyuekin aku terus ya... jangan salahin aku kalau aku lepas semuanya di depanmu~"
				"normal": line = "Oke deh, aku pakai baju lagi ya~"
			if line != "":
				bubble_ui.show(line, 6.0)
				tts_player.speak_once(line, 0)
