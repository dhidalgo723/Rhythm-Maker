class_name RogueHud
extends Control

## Informacion del roguelike durante la cancion. A la derecha de los carriles:
## jefe, ranura, efectos y avisos. Arriba a la izquierda, la precision que hace
## falta para pasar (amarillo) y la que llevas asegurada (roja hasta que la
## supera, luego verde). Abajo a la derecha, el circulo de la mejora.

const COLUMN_W := 262.0
const NOTICE_S := 2.4
## Diametro del circulo de la mejora y tiempo para el segundo toque.
const CIRCLE_PX := 116.0
const ARM_S := 2.0
const NEED_COLOR := Color("ffd23f")
const BELOW_COLOR := Color("f9393f")
const ABOVE_COLOR := Color("2ee6a8")

## Nombre visible de cada efecto activo.
const EFFECT_NAMES := {
	TimedEffect.ALWAYS_GOOD: "Púa de Guitarra",
	TimedEffect.ALWAYS_PERFECT: "Metrónomo",
	TimedEffect.ANY_KEY_PERFECT: "Beat Drop",
	TimedEffect.WINDOW_X2: "Afinador",
	TimedEffect.SUSTAIN: "Pedal de Sustain",
	TimedEffect.SLOT_BLOCKED: "Acoplamiento",
	TimedEffect.TEMPO: "Tempo",
	TimedEffect.SILENCE: "Silencio",
	TimedEffect.SCROLL: "Velocidad",
	TimedEffect.INVERT: "Inversión",
	TimedEffect.SHUFFLE_NOTES: "Teclas Mezcladas",
	TimedEffect.REVERSE: "Pista Invertida",
}

var runtime: RogueRuntime
var prepared: RoguePrepared
var pm: PlaybackManager

var _boss_label: Label
var _need_label: Label
var _have_label: Label
## Circulo de la mejora (abajo a la derecha).
var upgrade_circle: UpgradeCircle
var _armed_left := 0.0
var _slot_label: Label
var _slot_hint: Label
var _effects_label: Label
var _abilities_label: Label
var _notice_label: Label
var _notice_left := 0.0


func setup(rt: RogueRuntime, prep: RoguePrepared, manager: PlaybackManager) -> void:
	runtime = rt
	prepared = prep
	pm = manager
	rt.notice.connect(show_notice)
	manager.message.connect(show_notice)
	rt.slot_changed.connect(_refresh_slot)
	_build()
	_refresh_slot()


func _build() -> void:
	# Anclas Y margenes: este nodo ya esta en el arbol, y set_anchors_preset a
	# secas conservaria su tamano actual (0x0) en vez de ocupar la pantalla.
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	col.offset_left = -COLUMN_W - 8
	col.offset_right = -8
	col.offset_top = 84
	col.offset_bottom = -40
	col.add_theme_constant_override("separation", 6)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(col)

	_boss_label = _label(prepared.boss.title(), 18, GuiTheme.TEXT_FOCUS)
	col.add_child(_boss_label)
	col.add_child(_label(Lang.t("Canción %d de %d") % [prepared.boss.index + 1, RogueCatalog.SEQUENCE.size()],
		13, GuiTheme.TEXT_DIM))

	# Arriba a la izquierda: lo que hace falta y lo que llevas.
	var target := VBoxContainer.new()
	target.set_anchors_preset(Control.PRESET_TOP_LEFT)
	target.offset_left = 16
	target.offset_top = 92
	target.offset_right = 16 + COLUMN_W
	target.add_theme_constant_override("separation", 2)
	target.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(target)
	_need_label = _label(Lang.t("Necesitas: %d %%") % roundi(prepared.min_accuracy), 22, NEED_COLOR)
	_need_label.add_theme_constant_override("outline_size", 5)
	target.add_child(_need_label)
	_have_label = _label("", 22, BELOW_COLOR)
	_have_label.add_theme_constant_override("outline_size", 5)
	target.add_child(_have_label)

	upgrade_circle = UpgradeCircle.new()
	upgrade_circle.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	upgrade_circle.offset_left = -CIRCLE_PX - 36
	upgrade_circle.offset_right = -36
	upgrade_circle.offset_top = -CIRCLE_PX - 40
	upgrade_circle.offset_bottom = -40
	add_child(upgrade_circle)

	col.add_child(_spacer(6))
	_slot_label = _label("", 15, GuiTheme.TEXT)
	col.add_child(_slot_label)
	_slot_hint = _label("", 12, GuiTheme.TEXT_DIM)
	col.add_child(_slot_hint)

	col.add_child(_spacer(6))
	_effects_label = _label("", 14, Color("4de8ff"))
	col.add_child(_effects_label)

	col.add_child(_spacer(6))
	var abilities: Array[String] = []
	for id in prepared.boss.active_abilities():
		abilities.append("• " + RogueCatalog.ability_name(id))
	if prepared.boss.bribed != "":
		abilities.append(Lang.t("• %s (sobornada)") % RogueCatalog.ability_name(prepared.boss.bribed))
	_abilities_label = _label(Lang.t("Habilidades del jefe:\n") + "\n".join(abilities), 13, Color("ff9f43"))
	col.add_child(_abilities_label)

	# Avisos: centrados sobre los carriles, arriba.
	_notice_label = _label("", 24, GuiTheme.TEXT_FOCUS)
	_notice_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_notice_label.offset_left = -300
	_notice_label.offset_right = 300
	_notice_label.offset_top = 96
	_notice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_notice_label)


static func _label(text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func _spacer(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


func show_notice(text: String) -> void:
	_notice_label.text = text
	_notice_label.modulate.a = 1.0
	_notice_left = NOTICE_S


## Toque en el circulo de la mejora: el primero la arma, el segundo la usa.
func tap_upgrade() -> void:
	var run := runtime.run
	if run.slot_id == "":
		show_notice(Lang.t("No tienes mejora en la ranura"))
		return
	if RogueRuntime._is_passive(run.slot_id):
		show_notice(Lang.t("%s se activa solo") % runtime.slot_name())
		return
	if _armed_left <= 0.0:
		_set_armed(ARM_S)
		show_notice(Lang.t("Toca otra vez para usar %s") % runtime.slot_name())
		return
	_set_armed(0.0)
	TouchControls.send_action(RogueRuntime.ACTION, true)
	TouchControls.send_action(RogueRuntime.ACTION, false)


func _set_armed(seconds: float) -> void:
	_armed_left = seconds
	upgrade_circle.armed = seconds > 0.0


func _refresh_slot() -> void:
	if runtime == null:
		return
	var run := runtime.run
	var id := run.slot_id
	var icon_px := roundi(CIRCLE_PX * UpgradeCircle.ICON_PORTION)
	upgrade_circle.icon = RogueArt.item_texture(RogueCatalog.ItemKind.SLOT, id, icon_px) if id != "" else null
	upgrade_circle.uses = runtime.uses_left
	upgrade_circle.dim = id != "" and (RogueRuntime._is_passive(id) or runtime.uses_left <= 0)
	if id == "" or runtime.uses_left <= 0:
		_set_armed(0.0)
	if run.slot_id == "":
		_slot_label.text = Lang.t("Ranura: vacía")
		_slot_hint.text = ""
	elif RogueRuntime._is_passive(run.slot_id):
		_slot_label.text = Lang.t("Ranura: %s") % runtime.slot_name()
		_slot_hint.text = Lang.t("Se activa solo")
	else:
		_slot_label.text = Lang.t("Ranura: %s") % runtime.slot_name()
		_slot_hint.text = _use_hint()


## Como se activa la ranura y cuantos usos quedan.
func _use_hint() -> String:
	if Mobile.touch:
		return Lang.t("Toca 2 veces el círculo — %d uso(s)") % runtime.uses_left
	return Lang.t("Intro o Shift izq. — %d uso(s)") % runtime.uses_left


func _process(delta: float) -> void:
	if pm == null:
		return
	# Precision asegurada contra la minima: en rojo mientras no llega.
	var have := pm.secured_accuracy() if pm.is_active() or pm.judged() > 0 else 0.0
	_have_label.text = Lang.t("Llevas: %s %%") % Lang.decimal(have)
	_have_label.add_theme_color_override("font_color",
		ABOVE_COLOR if have >= prepared.min_accuracy else BELOW_COLOR)
	if _armed_left > 0.0:
		_armed_left -= delta
		if _armed_left <= 0.0:
			_set_armed(0.0)

	var t := pm.get_time_ms()
	var lines: Array[String] = []
	if runtime.pause_seconds_left() > 0.0:
		lines.append(Lang.t("Pausa: %.1f s") % runtime.pause_seconds_left())
	for e in pm.rules.effects:
		if not e.is_active(t) or not EFFECT_NAMES.has(e.id):
			continue
		var left := (e.end_ms - t) / 1000.0
		var effect_name := Lang.t(EFFECT_NAMES[e.id])
		lines.append(effect_name if is_inf(left) else "%s %.0f s" % [effect_name, left])
	if pm.boss_shield_up():
		lines.append(Lang.t("Escudo del jefe activo"))
	_effects_label.text = "\n".join(lines)
	if runtime.run.slot_id != "" and not RogueRuntime._is_passive(runtime.run.slot_id):
		var blocked := runtime.slot_blocked()
		_slot_hint.text = Lang.t("¡Bloqueada!") if blocked else _use_hint()
		upgrade_circle.dim = blocked or runtime.uses_left <= 0

	if _notice_left > 0.0:
		_notice_left -= delta
		_notice_label.modulate.a = clampf(_notice_left / 0.5, 0.0, 1.0)
