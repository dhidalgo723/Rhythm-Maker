class_name UpgradeCircle
extends Control

## Circulo morado con el icono de la mejora de la ranura (vacio si no hay).
## En el movil se toca dos veces para usarla: el primer toque la "arma" (aro
## amarillo) y el segundo, si llega a tiempo, la activa.

const FILL := Color(0.42, 0.18, 0.69, 0.88)
const BORDER := Color("b48cff")
const ARMED := Color("ffd23f")
## Fraccion del diametro que ocupa el icono.
const ICON_PORTION := 0.62

var icon: Texture2D:
	set(value):
		icon = value
		_icon_rect.texture = value
## Usos que quedan (se ensena si hay mas de uno).
var uses := 0:
	set(value):
		uses = value
		_uses_label.text = "x%d" % value if value > 1 else ""
## Apagado: sin usos, bloqueado o pasivo.
var dim := false:
	set(value):
		dim = value
		_icon_rect.modulate = Color(1, 1, 1, 0.35) if value else Color.WHITE
		queue_redraw()
var armed := false:
	set(value):
		armed = value
		queue_redraw()

var _icon_rect: TextureRect
var _uses_label: Label


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon_rect = TextureRect.new()
	_icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Anclado en proporcion: se coloca solo sea cual sea el tamano del circulo.
	var m := (1.0 - ICON_PORTION) * 0.5
	_icon_rect.anchor_left = m
	_icon_rect.anchor_top = m
	_icon_rect.anchor_right = 1.0 - m
	_icon_rect.anchor_bottom = 1.0 - m
	add_child(_icon_rect)
	_uses_label = Label.new()
	_uses_label.add_theme_font_size_override("font_size", 16)
	_uses_label.add_theme_color_override("font_color", ARMED)
	_uses_label.add_theme_constant_override("outline_size", 5)
	_uses_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_uses_label.anchor_left = 0.68
	_uses_label.anchor_top = 0.72
	add_child(_uses_label)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5 - 4.0
	var fill := FILL
	if dim:
		fill.a *= 0.5
	draw_circle(c, r, fill)
	draw_arc(c, r, 0.0, TAU, 64, ARMED if armed else BORDER, 6.0 if armed else 4.0, true)
