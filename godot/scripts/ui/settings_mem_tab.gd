extends RefCounted

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const SysdAPI := preload("res://scripts/core/sysd_api.gd")

var _list: VBoxContainer
var _q: LineEdit
var _make_row: Callable
var _make_danger: Callable

func build(parent: VBoxContainer, make_row: Callable, make_danger: Callable) -> void:
	_make_row = make_row
	_make_danger = make_danger
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	parent.add_child(bar)
	_q = LineEdit.new()
	_q.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_q.placeholder_text = "Cari memori..."
	UITheme.style_input(_q, 32)
	_q.text_submitted.connect(func(_t): refresh())
	bar.add_child(_q)
	bar.add_child(UITheme.btn("Cari", false, refresh, 32, 12))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_list)

func refresh() -> void:
	if _list == null:
		return
	for c in _list.get_children():
		c.queue_free()
	var q := _q.text.strip_edges() if _q else ""
	WorkerThreadPool.add_task(func():
		var hits := SysdAPI.memory_search(q, 25)
		call_deferred("_render", hits)
	)

func _render(hits: Array) -> void:
	if _list == null:
		return
	for c in _list.get_children():
		c.queue_free()
	if hits.is_empty():
		_list.add_child(UITheme.label("Belum ada memori.", 12, UITheme.MUTED))
		return
	for h in hits:
		if typeof(h) != TYPE_DICTIONARY:
			continue
		var txt := str(h.get("text", "")).strip_edges()
		if txt == "":
			continue
		var kind := str(h.get("kind", "fact"))
		var row: HBoxContainer = _make_row.call(_list, "[%s] %s" % [kind, txt.left(48)])
		var del: Button = _make_danger.call("✕")
		del.custom_minimum_size = Vector2(28, 26)
		var target_txt := txt
		del.pressed.connect(func():
			WorkerThreadPool.add_task(func():
				SysdAPI.memory_delete(target_txt)
				call_deferred("refresh")
			)
		)
		row.add_child(del)
