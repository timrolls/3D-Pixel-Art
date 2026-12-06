@tool
extends PanelContainer
## One pass indicator in the showcase ("CEL", "PIXEL", ...). Dim outline when
## off; when its pass turns on it switches to active_style (accent fill) and blinks a few
## times, like a selection in an old game menu.

@export var text := "PASS":
	set(value):
		text = value
		if is_node_ready():
			%Label.text = value

## Panel style while the pass is on (accent fill).
@export var active_style: StyleBox
@export var ink := Color(0.04, 0.05, 0.1)
@export var inactive_alpha := 0.4

var _tween: Tween


func _ready() -> void:
	%Label.text = text
	if not Engine.is_editor_hint():
		set_active(false, false)


func set_active(on: bool, animate := true) -> void:
	if _tween != null:
		_tween.kill()
	modulate.a = 1.0 if on else inactive_alpha
	_set_fill(on)
	if not (on and animate):
		return
	# Blink the fill on and off (stepped, no easing).
	_tween = create_tween().set_loops(3)
	_tween.tween_callback(_set_fill.bind(false)).set_delay(0.06)
	_tween.tween_callback(_set_fill.bind(true)).set_delay(0.06)


func _set_fill(on: bool) -> void:
	if on:
		add_theme_stylebox_override(&"panel", active_style)
		%Label.add_theme_color_override(&"font_color", ink)
	else:
		remove_theme_stylebox_override(&"panel")
		%Label.remove_theme_color_override(&"font_color")
