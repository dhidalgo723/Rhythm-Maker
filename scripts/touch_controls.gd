class_name TouchControls
extends Control

## Controles tactiles. No juzga nada: cada dedo se convierte en la misma accion
## que una tecla (lane_N, calibrate_tap, use_upgrade...) y se mete en Input, asi
## que partida, grabacion y calibracion funcionan igual que con teclado.
##
## Zonas: columnas verticales, una por carril, en el orden de pantalla de
## Lanes.DISPLAY_ORDER. Las fronteras caen a medio camino entre carriles y las
## de los extremos llegan al borde de la pantalla. Las columnas NO siguen a los
## carriles cuando un jefe los mueve (Inversion): igual que con las teclas, la
## columna izquierda es siempre el carril izquierdo.
##
## Varios dedos a la vez: cada uno recuerda su carril hasta que se levanta, y
## un carril solo se suelta cuando no queda ningun dedo encima.
##
## Deslizar: un dedo que pasa de una columna a otra suelta la que deja y pulsa
## la nueva, asi que barriendo se tocan todas las teclas por las que pasa. Esas
## pulsaciones llegan con SLIDE_STRENGTH: si en la columna no hay nota, el
## PlaybackManager no lo cuenta como fallo.

## Carril especial: un toque de calibracion (cualquier sitio de la pantalla).
const TAP := -2
## Dedo que cayo en un boton: al levantarlo no se suelta ningun carril.
const ON_BUTTON := -3
## Margen extra alrededor de los botones: un dedo es menos preciso que el raton.
const BUTTON_SLOP := 10.0
## Fuerza de la accion de un toque normal y de un dedo que entra deslizando.
const TAP_STRENGTH := 1.0
const SLIDE_STRENGTH := 0.5

## Centro x (global) de cada posicion en pantalla, de izquierda a derecha.
var columns: Callable
## Carril (id) de cada columna, en el mismo orden que `columns`.
var order: Array[int] = Lanes.DISPLAY_ORDER.duplicate()
## Por encima de esta y (global) no hay carriles: ahi va el HUD.
var top_y := 0.0
## Toda la pantalla es un toque de calibracion.
var tap_anywhere := false
## Si devuelve false, los dedos no tocan carriles (cuenta atras, resultados...).
var active: Callable = func() -> bool: return true
## Dibujar las columnas y encender la que se esta pulsando.
var show_guides := true

var _fingers := {}                     # indice del dedo -> carril, TAP u ON_BUTTON
var _held := PackedInt32Array()        # dedos encima de cada carril
var _buttons: Array[Dictionary] = []   # {"control": Control, "action": Callable}


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_held.resize(Lanes.COUNT)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Un boton que se pulsa a traves de este nodo y no con el raton emulado: el
## raton emulado solo sigue al primer dedo, y con otro dedo manteniendo un
## carril el boton no se enteraria.
func add_button(control: Control, action: Callable) -> void:
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	control.focus_mode = Control.FOCUS_NONE
	_buttons.append({"control": control, "action": action})


## Carril (id) bajo una posicion global, TAP, o -1 si no hay.
func lane_at(pos: Vector2) -> int:
	if tap_anywhere:
		return TAP
	if pos.y < top_y or not columns.is_valid():
		return -1
	var xs: Array = columns.call()
	for i in xs.size():
		var right := INF if i == xs.size() - 1 else (float(xs[i]) + float(xs[i + 1])) * 0.5
		if pos.x < right:
			return order[i] if i < order.size() else -1
	return -1


func is_held(lane: int) -> bool:
	return _held[lane] > 0


func _input(event: InputEvent) -> void:
	if event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		_finger_moved(d.index, d.position)
		return
	if not (event is InputEventScreenTouch):
		return
	var t := event as InputEventScreenTouch
	if t.pressed:
		_finger_down(t.index, t.position)
	else:
		_finger_up(t.index)


func _finger_down(index: int, pos: Vector2) -> void:
	_finger_up(index)   # por si se perdio el "levantar" de este dedo
	for b in _buttons:
		var c: Control = b["control"]
		if not is_instance_valid(c) or not c.is_visible_in_tree():
			continue
		if c is BaseButton and (c as BaseButton).disabled:
			continue
		if c.get_global_rect().grow(BUTTON_SLOP).has_point(pos):
			_fingers[index] = ON_BUTTON
			get_viewport().set_input_as_handled()
			(b["action"] as Callable).call()
			return

	if not is_visible_in_tree() or not active.call():
		return
	var lane := lane_at(pos)
	if lane == -1:
		return
	get_viewport().set_input_as_handled()
	if lane == TAP:
		# La calibracion solo mira el instante de pulsar.
		send_action("calibrate_tap", true)
		send_action("calibrate_tap", false)
		return
	_fingers[index] = lane
	_held[lane] += 1
	if _held[lane] == 1:
		send_action(Lanes.ACTIONS[lane], true)
		queue_redraw()


## Un dedo que se mueve a otra columna suelta la suya y pulsa la nueva.
func _finger_moved(index: int, pos: Vector2) -> void:
	if not _fingers.has(index):
		return
	var from: int = _fingers[index]
	if from < 0 or not active.call():
		return
	var to := lane_at(pos)
	if to < 0 or to == from:
		return
	get_viewport().set_input_as_handled()
	_fingers[index] = to
	_held[from] = maxi(0, _held[from] - 1)
	if _held[from] == 0:
		send_action(Lanes.ACTIONS[from], false)
	_held[to] += 1
	if _held[to] == 1:
		send_action(Lanes.ACTIONS[to], true, SLIDE_STRENGTH)
	queue_redraw()


func _finger_up(index: int) -> void:
	if not _fingers.has(index):
		return
	var lane: int = _fingers[index]
	_fingers.erase(index)
	if lane < 0:
		return
	_held[lane] = maxi(0, _held[lane] - 1)
	if _held[lane] == 0:
		send_action(Lanes.ACTIONS[lane], false)
		queue_redraw()


## Suelta todo lo que siga pulsado (al salir de la escena, o al pausar).
func release_all() -> void:
	for index in _fingers.keys():
		_finger_up(index)
	_fingers.clear()


func _exit_tree() -> void:
	release_all()


static func send_action(action: String, pressed: bool, strength: float = TAP_STRENGTH) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = pressed
	ev.strength = strength if pressed else 0.0
	Input.parse_input_event(ev)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


func _draw() -> void:
	if not show_guides or tap_anywhere or not columns.is_valid():
		return
	var xs: Array = columns.call()
	if xs.is_empty():
		return
	var origin := get_global_rect().position
	var top := top_y - origin.y
	var left := 0.0
	for i in xs.size():
		var right := size.x if i == xs.size() - 1 else (float(xs[i]) + float(xs[i + 1])) * 0.5 - origin.x
		var lane: int = order[i] if i < order.size() else -1
		if lane >= 0 and _held[lane] > 0:
			draw_rect(Rect2(left, top, right - left, size.y - top), Color(Lanes.COLORS[lane], 0.10))
		if i < xs.size() - 1:
			draw_line(Vector2(right, top), Vector2(right, size.y), Color(1, 1, 1, 0.06), 2.0)
		left = right
