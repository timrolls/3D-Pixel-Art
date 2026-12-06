@tool
extends PanelContainer
## Pixel-style indicator chip ("CEL", "PIXEL ART", ...) used by the showcase
## and the demo. Dim outline (theme type TagPanel) when off; when it turns on it
## switches to the theme's TagPanelActive style (accent fill) and blinks a few
## times, like a selection in an old game menu.

@export var text := "PASS":
	set(value):
		text = value
		if is_node_ready():
			%Label.text = value

@export var ink := Color(0.04, 0.05, 0.1)
@export var inactive_alpha := 0.4

var _tween: Tween
var _on := false


func _ready() -> void:
	%Label.text = text
	if not Engine.is_editor_hint():
		set_active(false, false)


func set_active(on: bool, animate := true) -> void:
	if animate and on == _on:
		return  # already in this state; don't blink again
	_on = on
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
		add_theme_stylebox_override(&"panel", get_theme_stylebox(&"panel", &"TagPanelActive"))
		%Label.add_theme_color_override(&"font_color", ink)
	else:
		remove_theme_stylebox_override(&"panel")
		%Label.remove_theme_color_override(&"font_color")
