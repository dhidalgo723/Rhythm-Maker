class_name TouchScroll
extends Node

## Arrastrar con el dedo una lista dentro de un ScrollContainer, aunque el dedo
## empiece encima de un boton (el ScrollContainer de Godot no lo hace si el
## boton se queda el toque). Al pasar de DEADZONE_PX el toque deja de ser un
## clic: el boton que se estaba pulsando se suelta sin activarse. Al soltar, la
## lista sigue un poco con la inercia del dedo.
## Uso: TouchScroll.attach(scroll)

const DEADZONE_PX := 14.0
## Cuanto frena la inercia (por segundo).
const FRICTION := 5.0
const MIN_SPEED := 20.0

var _scroll: ScrollContainer
var _finger := -1
var _start := Vector2.ZERO
var _start_scroll := 0.0
var _last_y := 0.0
var _dragging := false
var _speed := 0.0
var _pos := 0.0


static func attach(scroll: ScrollContainer) -> TouchScroll:
	var ts := TouchScroll.new()
	ts._scroll = scroll
	# Que el arrastre propio de Godot no se sume al nuestro.
	scroll.scroll_deadzone = 1000000
	scroll.add_child(ts, false, Node.INTERNAL_MODE_BACK)
	return ts


func is_dragging() -> bool:
	return _dragging


func _input(event: InputEvent) -> void:
	if not _scroll.is_visible_in_tree():
		_finger = -1
		return
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed and _finger == -1 and _starts_here(t.position):
			_finger = t.index
			_start = t.position
			_last_y = t.position.y
			_start_scroll = _scroll.scroll_vertical
			_pos = _start_scroll
			_dragging = false
			_speed = 0.0
		elif not t.pressed and t.index == _finger:
			_finger = -1
			_dragging = false
	elif event is InputEventScreenDrag and (event as InputEventScreenDrag).index == _finger:
		var d := event as InputEventScreenDrag
		if not _dragging and absf(d.position.y - _start.y) > DEADZONE_PX:
			_dragging = true
			_cancel_presses()
		if _dragging:
			_pos = _start_scroll - (d.position.y - _start.y)
			_scroll.scroll_vertical = roundi(_pos)
			_speed = -d.velocity.y


func _process(delta: float) -> void:
	if _finger != -1 or absf(_speed) < MIN_SPEED:
		return
	_pos = clampf(_pos + _speed * delta, 0.0, _max_scroll())
	_scroll.scroll_vertical = roundi(_pos)
	_speed *= exp(-FRICTION * delta)
	if _pos <= 0.0 or _pos >= _max_scroll():
		_speed = 0.0


## Dentro de la lista, pero no en su barra (esa se arrastra sola).
func _starts_here(pos: Vector2) -> bool:
	if not _scroll.get_global_rect().has_point(pos):
		return false
	var bar := _scroll.get_v_scroll_bar()
	return not (bar.is_visible_in_tree() and bar.get_global_rect().has_point(pos))


func _max_scroll() -> float:
	var bar := _scroll.get_v_scroll_bar()
	return maxf(0.0, bar.max_value - bar.page)


## Suelta sin activar los botones de la lista: desactivarlos un momento borra
## el toque a medias, y al levantar el dedo ya no cuentan como clic.
func _cancel_presses() -> void:
	var stack: Array[Node] = [_scroll]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is BaseButton and not (n as BaseButton).disabled:
			(n as BaseButton).disabled = true
			(n as BaseButton).disabled = false
		stack.append_array(n.get_children())
