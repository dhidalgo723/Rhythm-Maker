extends Node

## Autoload: Settings. Preferencias persistentes del usuario.

const CONFIG_PATH := "user://settings.cfg"

## Version del formato de settings.cfg. Sube cuando un cambio necesita migrar
## lo que ya hay guardado (ver load_settings).
##   1: original, 4 carriles
##   2: carril espacio y notas visibles con mas antelacion
##   3: idioma (las configs anteriores son de cuando solo habia espanol)
const SETTINGS_VERSION := 3

## Offset de calibracion, en ms.
## Positivo = los inputs del usuario llegan TARDE respecto al audio que oye.
## Se resta al timestamp del input, tanto al grabar como al juzgar hits.
var offset_ms := 0

## Cuanto tarda una nota en cruzar la pantalla, en ms (scroll speed).
## Mas alto = las notas aparecen antes y caen mas despacio.
const DEFAULT_TRAVEL_MS := 1500
## El valor por defecto hasta la version 1, para reconocerlo al migrar.
const OLD_DEFAULT_TRAVEL_MS := 1200
var travel_time_ms := DEFAULT_TRAVEL_MS

var last_audio_dir := "user://"

## Modo de juego: que carriles hay.
##   facil:   izquierda, espacio y derecha (sin arriba ni abajo)
##   normal:  las cuatro flechas (sin espacio)
##   dificil: los cinco carriles
const DIFFICULTIES: Array[String] = ["facil", "normal", "dificil"]
const DIFFICULTY_NAMES := {"facil": "Modo Fácil", "normal": "Modo Normal", "dificil": "Modo Difícil"}
const HIDDEN_LANES := {"facil": [1, 2], "normal": [4], "dificil": []}
var difficulty := "normal"

## Ajustar al pulso de la cancion las notas que caen casi en el (solo en las
## canciones que saben su tempo: las del roguelike y los jefes).
var snap_to_tempo := true

## Volumenes, de 0 a 1: el general (todo el juego), el de la musica de las
## canciones (al jugar, grabar y calibrar) y el del tema de los menus.
var master_volume := 1.0
var music_volume := 1.0
var menu_volume := 1.0

## Idioma de la interfaz ("es" / "en", ver Lang). Vacio hasta leer la config:
## sin config se elige segun el idioma del sistema.
var language := ""

# --- Teclas ---
#
# Cada carril tiene dos teclas: principal y secundaria, para poder jugar con
# flechas o con WASD sin pasar por Ajustes. La secundaria puede quedar sin
# asignar (0); la principal no, o el carril se quedaria muerto.
#
# Se guardan como PHYSICAL keycodes: identifican la POSICION de la tecla, no la
# letra impresa. Asi WASD sigue cayendo bajo los mismos dedos en un teclado
# AZERTY, donde esa posicion se llama ZQSD. Para mostrarlas por pantalla se
# traduce al nombre segun la distribucion del usuario (ver Lanes.key_name).

const SLOT_PRIMARY := 0
const SLOT_SECONDARY := 1
const SLOT_COUNT := 2
const SLOT_NAMES: Array[String] = ["Principal", "Secundaria"]

const NO_KEY := 0


static func slot_name(slot: int) -> String:
	return Lang.t(SLOT_NAMES[slot])


## Indice = id de carril: 0=izq, 1=abajo, 2=arriba, 3=derecha, 4=espacio
const DEFAULT_KEYS: Array[int] = [KEY_LEFT, KEY_DOWN, KEY_UP, KEY_RIGHT, KEY_SPACE]
const DEFAULT_KEYS_ALT: Array[int] = [KEY_A, KEY_S, KEY_W, KEY_D, NO_KEY]

## Carriles que cubren los presets: solo las direcciones. Un preset va de como
## colocas la mano en las flechas; si tambien pisara la tecla del espacio, elegir
## WASD te cambiaria el espacio sin avisar.
const DIRECTION_LANES: Array[int] = [0, 1, 2, 3]

## Teclas de los DIRECTION_LANES, en ese orden.
const PRESETS := {
	"Flechas": [KEY_LEFT, KEY_DOWN, KEY_UP, KEY_RIGHT],
	"WASD": [KEY_A, KEY_S, KEY_W, KEY_D],
	"DFJK": [KEY_D, KEY_F, KEY_J, KEY_K],
}

## Teclas que no se pueden asignar: romperian la navegacion de menus.
const RESERVED: Array[int] = [KEY_ESCAPE]

var key_bindings: Array[int] = DEFAULT_KEYS.duplicate()
var key_bindings_alt: Array[int] = DEFAULT_KEYS_ALT.duplicate()

signal bindings_changed()


func _ready() -> void:
	load_settings()
	if language not in Lang.CODES:
		language = Lang.system_default()
	Lang.apply(_cmdline_language())
	apply_bindings()
	apply_volumes()


## Aplica los volumenes: el general al bus Master, el de la musica al bus de
## las canciones y el de los menus al tema (Music).
func apply_volumes() -> void:
	AudioServer.set_bus_volume_db(0, volume_db(master_volume))
	var music_bus := AudioServer.get_bus_index(SongClock.ensure_music_bus())
	AudioServer.set_bus_volume_db(music_bus, volume_db(music_volume))
	var music := get_node_or_null("/root/Music")
	if music != null and music.has_method("apply_volume"):
		music.apply_volume()


## 0..1 a decibelios; 0 es silencio total (-80 dB, sin silenciar el bus: el
## Silencio de los jefes usa el mute del bus de musica).
static func volume_db(linear: float) -> float:
	return -80.0 if linear <= 0.001 else linear_to_db(linear)


## "godot ... -- --lang=en" arranca en ese idioma sin guardarlo (para probar
## y sacar capturas sin tocar la eleccion del jugador).
func _cmdline_language() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--lang=") and arg.trim_prefix("--lang=") in Lang.CODES:
			return arg.trim_prefix("--lang=")
	return language


## Carriles que el modo de juego quita.
func hidden_lanes() -> Array[int]:
	var out: Array[int] = []
	out.assign(HIDDEN_LANES.get(difficulty, []))
	return out


static func difficulty_name(id: String) -> String:
	return Lang.t(DIFFICULTY_NAMES.get(id, id))


func set_language(code: String) -> void:
	language = code
	Lang.apply(code)
	save_settings()


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) != OK:
		return
	var version := int(cfg.get_value("meta", "version", 1))
	offset_ms = int(cfg.get_value("timing", "offset_ms", offset_ms))
	travel_time_ms = int(cfg.get_value("gameplay", "travel_time_ms", travel_time_ms))
	difficulty = str(cfg.get_value("gameplay", "difficulty", difficulty))
	if not difficulty in DIFFICULTIES:
		difficulty = "normal"
	snap_to_tempo = bool(cfg.get_value("gameplay", "snap_to_tempo", snap_to_tempo))
	master_volume = clampf(float(cfg.get_value("audio", "master_volume", master_volume)), 0.0, 1.0)
	music_volume = clampf(float(cfg.get_value("audio", "music_volume", music_volume)), 0.0, 1.0)
	menu_volume = clampf(float(cfg.get_value("audio", "menu_volume", menu_volume)), 0.0, 1.0)
	last_audio_dir = str(cfg.get_value("paths", "last_audio_dir", last_audio_dir))
	language = str(cfg.get_value("general", "language", language))
	if language == "" and version < 3:
		language = "es"

	# "key_bindings" es la clave que ya usaban los settings de una sola tecla,
	# asi que una config antigua se lee sola y hereda la secundaria por defecto.
	var raw_primary: Variant = cfg.get_value("input", "key_bindings", DEFAULT_KEYS)
	var raw_secondary: Variant = cfg.get_value("input", "key_bindings_alt", DEFAULT_KEYS_ALT)
	if version < 2:
		raw_primary = _add_space_lane(raw_primary, KEY_SPACE)
		raw_secondary = _add_space_lane(raw_secondary, NO_KEY)
		# Solo se toca si seguia en el valor por defecto antiguo: si el jugador
		# lo habia cambiado a mano, su eleccion manda.
		if travel_time_ms == OLD_DEFAULT_TRAVEL_MS:
			travel_time_ms = DEFAULT_TRAVEL_MS

	var primary := _sanitize_slot(raw_primary, false)
	if primary.is_empty():
		primary = DEFAULT_KEYS.duplicate()
	var secondary := _sanitize_slot(raw_secondary, true)
	if secondary.is_empty():
		secondary = DEFAULT_KEYS_ALT.duplicate()

	# Ante una colision entre slots cede la secundaria: la principal manda.
	for lane in secondary.size():
		if secondary[lane] in primary:
			secondary[lane] = NO_KEY

	key_bindings = primary
	key_bindings_alt = secondary

	# Dejar la migracion escrita para no repetirla en cada arranque.
	if version < SETTINGS_VERSION:
		save_settings()


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", SETTINGS_VERSION)
	cfg.set_value("timing", "offset_ms", offset_ms)
	cfg.set_value("gameplay", "travel_time_ms", travel_time_ms)
	cfg.set_value("gameplay", "difficulty", difficulty)
	cfg.set_value("gameplay", "snap_to_tempo", snap_to_tempo)
	cfg.set_value("audio", "master_volume", master_volume)
	cfg.set_value("audio", "music_volume", music_volume)
	cfg.set_value("audio", "menu_volume", menu_volume)
	cfg.set_value("paths", "last_audio_dir", last_audio_dir)
	cfg.set_value("general", "language", language)
	cfg.set_value("input", "key_bindings", key_bindings)
	cfg.set_value("input", "key_bindings_alt", key_bindings_alt)
	cfg.save(CONFIG_PATH)


## Las teclas de un slot. Se devuelve el array vivo: para leer, no para trastear.
func slot_keys(slot: int) -> Array[int]:
	return key_bindings_alt if slot == SLOT_SECONDARY else key_bindings


func binding(slot: int, lane: int) -> int:
	return slot_keys(slot)[lane]


## Vuelca las teclas al InputMap. El resto del juego solo usa las acciones
## lane_N, asi que con esto basta para que grabacion y juego usen las teclas
## nuevas sin tocar nada mas.
func apply_bindings() -> void:
	for lane in Lanes.COUNT:
		var action: String = Lanes.ACTIONS[lane]
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		InputMap.action_erase_events(action)
		for slot in SLOT_COUNT:
			var keycode := binding(slot, lane)
			if keycode == NO_KEY:
				continue
			var ev := InputEventKey.new()
			ev.physical_keycode = keycode
			InputMap.action_add_event(action, ev)
	bindings_changed.emit()


## Donde vive una tecla ahora mismo: [slot, lane], o [] si esta libre.
func find_key(physical_keycode: int) -> Array[int]:
	if physical_keycode == NO_KEY:
		return []
	for slot in SLOT_COUNT:
		var lane := slot_keys(slot).find(physical_keycode)
		if lane != -1:
			return [slot, lane]
	return []


## Asigna una tecla. Si ya la tenia otro hueco, se intercambian, que es lo que
## espera cualquiera que este reasignando teclas de una en una.
## Devuelve "" si fue bien, o el motivo del rechazo.
func set_binding(slot: int, lane: int, physical_keycode: int) -> String:
	if physical_keycode == NO_KEY:
		return clear_binding(slot, lane)
	if physical_keycode in RESERVED:
		return Lang.t("Esa tecla está reservada, elige otra")

	var previous := binding(slot, lane)
	var owner := find_key(physical_keycode)
	if not owner.is_empty():
		if owner[0] == slot and owner[1] == lane:
			return ""
		# Intercambiar dejaria sin tecla al otro hueco. La secundaria puede
		# quedarse vacia; la principal no, o ese carril deja de responder.
		if owner[0] == SLOT_PRIMARY and previous == NO_KEY:
			return Lang.t("Esa tecla es la principal de %s, cámbiala allí primero") % Lanes.lane_name(owner[1])
		slot_keys(owner[0])[owner[1]] = previous

	slot_keys(slot)[lane] = physical_keycode
	apply_bindings()
	save_settings()
	return ""


## Quita la tecla de un hueco. Solo la secundaria puede quedarse vacia.
func clear_binding(slot: int, lane: int) -> String:
	if slot == SLOT_PRIMARY:
		return Lang.t("La tecla principal no se puede quitar")
	key_bindings_alt[lane] = NO_KEY
	apply_bindings()
	save_settings()
	return ""


## Aplica un preset a las flechas de un slot. "" vacia la secundaria entera.
## El carril espacio no lo toca un preset (ver DIRECTION_LANES).
## Devuelve "" si fue bien, o el motivo del rechazo.
func apply_preset(slot: int, preset_name: String) -> String:
	var candidate: Array[int] = slot_keys(slot).duplicate()
	if preset_name == "":
		if slot == SLOT_PRIMARY:
			return Lang.t("La tecla principal no se puede quitar")
		candidate.fill(NO_KEY)
	elif PRESETS.has(preset_name):
		var keys: Array = PRESETS[preset_name]
		for i in DIRECTION_LANES.size():
			candidate[DIRECTION_LANES[i]] = keys[i]
	else:
		return Lang.t("Preset desconocido")

	# Dentro de la ranura: si el espacio tenia una tecla que el preset reparte a
	# una flecha, el espacio la suelta (o, si es la principal, se rechaza: no
	# puede quedarse vacio).
	var space_key := candidate[Lanes.SPACE]
	if space_key != NO_KEY and candidate.count(space_key) > 1:
		if slot == SLOT_PRIMARY:
			return Lang.t("El espacio usa %s, cámbialo primero") % Lanes.key_name(space_key)
		candidate[Lanes.SPACE] = NO_KEY

	var other := SLOT_SECONDARY if slot == SLOT_PRIMARY else SLOT_PRIMARY
	var other_keys := slot_keys(other)
	if other == SLOT_PRIMARY:
		# La principal no puede vaciarse para dejar sitio a la secundaria.
		for k in candidate:
			if k != NO_KEY and k in other_keys:
				return Lang.t("Esas teclas ya son las principales, cámbialas primero")
	else:
		# La secundaria si cede: se le quitan las teclas que pasan a la principal.
		for k in candidate:
			var collision := other_keys.find(k) if k != NO_KEY else -1
			if collision != -1:
				other_keys[collision] = NO_KEY

	if slot == SLOT_SECONDARY:
		key_bindings_alt = candidate
	else:
		key_bindings = candidate
	apply_bindings()
	save_settings()
	return ""


## Nombre del preset que coincide con las flechas del slot, o "" si es a medida.
func current_preset(slot: int) -> String:
	var keys := slot_keys(slot)
	for preset_name in PRESETS:
		var preset: Array = PRESETS[preset_name]
		var matches := true
		for i in DIRECTION_LANES.size():
			if keys[DIRECTION_LANES[i]] != preset[i]:
				matches = false
				break
		if matches:
			return preset_name
	return ""


func slot_is_empty(slot: int) -> bool:
	for k in slot_keys(slot):
		if k != NO_KEY:
			return false
	return true


## Las configs de antes del carril espacio guardaban 4 teclas por ranura: se
## completa con la tecla por defecto del espacio. Si ya estaba usada en otro
## carril, se deja vacia y el saneado posterior decide (la principal no puede
## quedarse sin tecla, asi que en ese caso vuelve a los valores por defecto).
static func _add_space_lane(raw: Variant, space_key: int) -> Variant:
	if raw is Array and (raw as Array).size() == Lanes.COUNT - 1:
		var upgraded := (raw as Array).duplicate()
		upgraded.append(space_key if not space_key in upgraded else NO_KEY)
		return upgraded
	return raw


## Un slot valido tiene exactamente COUNT teclas y ninguna repetida. Solo la
## secundaria admite huecos vacios. Devuelve [] si la entrada no sirve, para
## que quien llame decida el fallback en vez de arrancar con carriles mudos.
static func _sanitize_slot(raw: Variant, allow_empty: bool) -> Array[int]:
	var out: Array[int] = []
	if not (raw is Array) or (raw as Array).size() != Lanes.COUNT:
		return out
	var seen := {}
	for v in raw as Array:
		var k := int(v)
		if k == NO_KEY:
			if not allow_empty:
				return []
		elif seen.has(k):
			return []
		else:
			seen[k] = true
		out.append(k)
	return out
