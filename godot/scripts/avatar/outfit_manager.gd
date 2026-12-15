extends RefCounted

const OUTFITS := {
	"old": "res://model.vrm",
	"normal": "res://models/backup/ミヤコ（通常）.vrm",
}

var current := "old"
var avatar: AvatarController
var settings_ui

func setup(p_avatar: AvatarController, p_settings) -> void:
	avatar = p_avatar
	settings_ui = p_settings

func switch_outfit(outfit_name: String) -> void:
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
		avatar.start_outfit_swap(OUTFITS[key])
