extends Control

## Intro de KFK Games al arrancar el juego. Al acabar el video (o al tocar la
## pantalla / pulsar una tecla) se pasa al menu principal.

const MENU_SCENE := "res://scenes/main_menu.tscn"
const VIDEO := "res://intro/kfk_intro.ogv"
## Por si el video no avisara de que ha terminado.
const MAX_SECONDS := 6.0

var _player: VideoStreamPlayer
var _left := MAX_SECONDS
var _done := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var stream: VideoStream = load(VIDEO) if ResourceLoader.exists(VIDEO) else null
	if stream == null:
		_go_menu.call_deferred()
		return
	# El video es 16:9 y el fondo negro: en pantallas mas anchas sobran bandas
	# negras a los lados, que no se notan.
	var center := AspectRatioContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.ratio = 16.0 / 9.0
	center.stretch_mode = AspectRatioContainer.STRETCH_FIT
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_player = VideoStreamPlayer.new()
	_player.stream = stream
	_player.expand = true
	_player.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_player.finished.connect(_go_menu)
	center.add_child(_player)
	_player.play()


func _process(delta: float) -> void:
	_left -= delta
	if _left <= 0.0:
		_go_menu()


## Tocar la pantalla o pulsar una tecla se salta la intro.
func _input(event: InputEvent) -> void:
	var skip: bool = (event is InputEventScreenTouch and event.pressed) \
		or (event is InputEventKey and event.pressed and not event.echo) \
		or (event is InputEventMouseButton and event.pressed)
	if skip:
		get_viewport().set_input_as_handled()
		_go_menu()


func _go_menu() -> void:
	if _done:
		return
	_done = true
	set_process(false)
	if _player != null:
		_player.stop()
	get_tree().change_scene_to_file(MENU_SCENE)
