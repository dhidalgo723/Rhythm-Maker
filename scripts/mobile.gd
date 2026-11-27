extends Node

## Autoload: Mobile. Lo que cambia al jugar en el movil:
##   - la interfaz se escala a la pantalla: todo esta pensado para 1152x648 y
##     un movil tiene muchos mas pixeles (en el PC no se toca, la ventana ya
##     mide eso)
##   - el gesto / boton "atras" de Android hace lo mismo que Esc
##   - `touch` dice a las escenas que pongan controles tactiles y textos para
##     dedos en vez de teclas
##   - zona segura: en un iPhone (o un Android con muesca) la muesca / isla
##     dinamica y la barra de inicio tapan los bordes. Cada escena se encoge a
##     la zona segura; lo que queda fuera se pinta del color de fondo.
##   - `ios`: en el iPhone no hay boton "atras" ni se puede cerrar la app
##     desde dentro (el menu no ensena SALIR)
##
## Para probarlo en el PC: godot --path . -- --touch (con
## input_devices/pointing/emulate_touch_from_mouse el raton hace de dedo).
## Una muesca de mentira: -- --touch --safe-area=60,0,60,24 (izquierda,
## arriba, derecha, abajo, en unidades de la interfaz de 1152x648). Con --ios
## se comporta como en un iPhone.

const BASE_SIZE := Vector2i(1152, 648)

var touch := false
var ios := false
## Margen de la zona segura en unidades de la interfaz: x izquierda, y arriba,
## z derecha, w abajo.
var safe_margins := Vector4.ZERO
## Muesca de mentira para probar en el PC (o en las pruebas). null = la real.
var fake_safe_margins: Variant = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	ios = OS.has_feature("ios") or "--ios" in OS.get_cmdline_user_args()
	touch = OS.has_feature("mobile") or "--touch" in OS.get_cmdline_user_args()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--safe-area="):
			var parts := arg.trim_prefix("--safe-area=").split_floats(",")
			if parts.size() == 4:
				fake_safe_margins = Vector4(parts[0], parts[1], parts[2], parts[3])
	if touch:
		var win := get_tree().root
		win.content_scale_size = BASE_SIZE
		win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		# EXPAND: en un movil alargado (20:9) sobra ancho, no se ponen bandas.
		win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		# Lo que queda fuera de la zona segura, del color de fondo del juego.
		RenderingServer.set_default_clear_color(GuiTheme.BG)
		get_tree().scene_changed.connect(apply_safe_area)
		# Al girar el movil la muesca cambia de lado.
		win.size_changed.connect(apply_safe_area)
		apply_safe_area.call_deferred()


## Encoge la escena actual a la zona segura.
func apply_safe_area() -> void:
	safe_margins = _compute_safe_margins()
	var scene := get_tree().current_scene
	if scene is Control:
		fit_to_safe_area(scene as Control)


## Ocupa la pantalla menos los margenes de la zona segura.
func fit_to_safe_area(c: Control) -> void:
	c.anchor_left = 0.0
	c.anchor_top = 0.0
	c.anchor_right = 1.0
	c.anchor_bottom = 1.0
	c.offset_left = safe_margins.x
	c.offset_top = safe_margins.y
	c.offset_right = -safe_margins.z
	c.offset_bottom = -safe_margins.w


func _compute_safe_margins() -> Vector4:
	if fake_safe_margins != null:
		return fake_safe_margins
	# En el PC la "zona segura" es la pantalla sin la barra de tareas: no vale.
	if not OS.has_feature("mobile"):
		return Vector4.ZERO
	var win_size := Vector2(DisplayServer.window_get_size())
	if win_size.x <= 0.0 or win_size.y <= 0.0:
		return Vector4.ZERO
	var safe := Rect2(DisplayServer.get_display_safe_area())
	if safe.size.x <= 0.0 or safe.size.y <= 0.0:
		return Vector4.ZERO
	# De pixeles de la pantalla a unidades de la interfaz.
	var k := get_tree().root.get_visible_rect().size / win_size
	return Vector4(
		maxf(0.0, safe.position.x) * k.x,
		maxf(0.0, safe.position.y) * k.y,
		maxf(0.0, win_size.x - safe.end.x) * k.x,
		maxf(0.0, win_size.y - safe.end.y) * k.y)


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
