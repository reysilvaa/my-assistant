class_name PTTBridge
extends RefCounted

const TRIGGER_FILE := "/tmp/waifu_ptt_trigger"
var accum := 0.0

func poll(delta: float, on_trigger: Callable) -> void:
	accum += delta
	if accum < 0.12:
		return
	accum = 0.0
	if FileAccess.file_exists(TRIGGER_FILE):
		DirAccess.remove_absolute(TRIGGER_FILE)
		on_trigger.call()
