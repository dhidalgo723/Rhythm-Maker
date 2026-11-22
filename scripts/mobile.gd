extends Node

## Autoload: Mobile. Lo que cambia al jugar en el movil:
##   - la interfaz se escala a la pantalla: todo esta pensado para 1152x648 y
##     un movil tiene muchos mas pixeles (en el PC no se toca, la ventana ya
##     mide eso)
##   - el gesto / boton "atras" de Android hace lo mismo que Esc
##   - `touch` dice a las escenas que pongan controles tactiles y textos para
##     dedos en vez de teclas
##
## Para probarlo en el PC: godot --path . -- --touch (con
## input_devices/pointing/emulate_touch_from_mouse el raton hace de dedo).

const BASE_SIZE := Vector2i(1152, 648)

var touch := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	touch = OS.has_feature("mobile") or "--touch" in OS.get_cmdline_user_args()
	if touch:
		var win := get_tree().root
		win.content_scale_size = BASE_SIZE
		win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		# EXPAND: en un movil alargado (20:9) sobra ancho, no se ponen bandas.
		win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND


func _notification(what: int) -> void:
	# Requiere application/config/quit_on_go_back = false, o Android cerraria
	# el juego en vez de avisar.
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		press_escape()


## Simula pulsar y soltar Esc. Todas las escenas escuchan ui_cancel en
## _unhandled_key_input, que solo recibe teclas: por eso una tecla y no una
## InputEventAction.
static func press_escape() -> void:
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.physical_keycode = KEY_ESCAPE
	ev.pressed = true
	Input.parse_input_event(ev)
	var up := ev.duplicate() as InputEventKey
	up.pressed = false
	Input.parse_input_event(up)
