class_name PlayRules
extends RefCounted

## Reglas de una partida. Los valores por defecto son el juego normal; el modo
## roguelike los cambia segun el jefe, las flechas mejoradas y los consumibles.
##
## PlaybackManager las consulta al juzgar; PlayField, al dibujar. Asi ninguno de
## los dos tiene que saber nada de jefes ni de tiendas.

## Fallos permitidos: al superarlos se pierde. 0 = sin limite (Juego Libre: solo
## se cuentan); el roguelike pone el del jefe.
var miss_limit := 0
## Tiempo que tarda una nota en cruzar la pantalla. 0 = el de los Ajustes del
## jugador; el roguelike lo fija segun el tamano del jefe.
var travel_time_ms := 0

# --- Por carril (indice = id de carril) ---
var lane_score_mult := PackedFloat32Array()   ## Dorada x1.75, Cristal x2.5, Hucha x0.75...
var lane_miss_weight := PackedInt32Array()    ## Cristal: cada fallo cuenta 2, Maldita 5
var lane_window_mult := PackedFloat32Array()  ## Iman: ventana x1.5
var shield_lanes: Array[int] = []             ## Escudo: los primeros fallos no cuentan
var shield_misses := 3                        ## ...cuantos (por cancion y carril)
var unbreakable_hold_lanes: Array[int] = []   ## Hielo: las largas no se rompen
var coin_lanes: Array[int] = []               ## Hucha: los perfectos dan monedas
var cursed_lanes: Array[int] = []             ## Maldita: invisibles al final del recorrido
var disabled_lanes: Array[int] = []           ## Cascos Rotos / Cuerda Rota: sin notas
## Modo de juego (Ajustes): carriles que ni se dibujan ni tienen notas.
var hidden_lanes: Array[int] = []
## Flecha de Cristal: carril -> {"every": aciertos, "chance": 0..1}.
var fragile_lanes := {}

# --- Ventanas ---
var perfect_window_mult := 1.0                ## Ventana Estrecha: x0.5; monedas: +0,2% cada una

# --- Precision ---
## Si es > 0, la precision empieza en 100 y cada nota fallada resta este % (las
## acertadas a medias, su parte). Es la del roguelike. Si es 0, la normal:
## aciertos contra notas juzgadas.
var miss_penalty_pct := 0.0

# --- Riesgo ---
var risk_free_until_ms := 0.0                 ## Ensayo: los fallos antes de esto no cuentan

# --- Jefes ---
var boss_shield_perfects := 0                 ## Escudo del Jefe: perfectos seguidos para romperlo
var boss_shield_regen_ms := 20000.0
var steal_after_misses := 0                   ## Saqueador: fallos seguidos para robar
var scroll_per_miss := 0.0                    ## Abucheo: velocidad extra por fallo
var crescendo_to := 1.0                       ## Crescendo: velocidad al final de la cancion

# --- Visuales de toda la cancion ---
var wave := false                             ## Pista Ondulada
var zoom := false                             ## Zoom de Camara
var camouflage := false                       ## Notas Camufladas: parpadean grises y sin flecha
var ghost := false                            ## Notas Fantasma

## Tramos con efecto (ver TimedEffect).
var effects: Array[TimedEffect] = []


func _init() -> void:
	lane_score_mult.resize(Lanes.COUNT)
	lane_score_mult.fill(1.0)
	lane_miss_weight.resize(Lanes.COUNT)
	lane_miss_weight.fill(1)
	lane_window_mult.resize(Lanes.COUNT)
	lane_window_mult.fill(1.0)


## Carriles en pantalla, de izquierda a derecha (sin los que quita el modo).
func lane_order() -> Array[int]:
	var out: Array[int] = []
	for lane in Lanes.DISPLAY_ORDER:
		if not lane in hidden_lanes:
			out.append(lane)
	return out


## Flechas de direccion que existen en este modo (y no estan rotas).
func direction_lanes() -> Array[int]:
	var out: Array[int] = []
	for lane in Settings.DIRECTION_LANES:
		if not lane in hidden_lanes and not lane in disabled_lanes:
			out.append(lane)
	return out


## Lo que no se puede tocar: carriles quitados por el modo o desactivados.
func unplayable_lanes() -> Array[int]:
	var out: Array[int] = hidden_lanes.duplicate()
	for lane in disabled_lanes:
		if not lane in out:
			out.append(lane)
	return out


func add_effect(id: String, from_ms: float, to_ms: float, data: Dictionary = {}) -> TimedEffect:
	var e := TimedEffect.new(id, from_ms, to_ms, data)
	effects.append(e)
	return e
