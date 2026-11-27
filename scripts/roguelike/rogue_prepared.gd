class_name RoguePrepared
extends RefCounted

## Una cancion del roguelike lista para jugarse: el chart ya transformado por
## el jefe, las reglas con flechas y consumibles aplicados, y lo necesario para
## calcular el dinero al terminar.

var boss: RogueBoss
var entry: SongEntry
var stream: AudioStream
var chart: Chart
var rules: PlayRules
## Duracion jugable (la del jefe, o la del audio si es mas corto).
var length_ms := 0.0
## Notas reales que se pueden tocar (sin senuelos ni carriles desactivados).
var notes := 0
## Precision con la que hay que acabar (segun el tamano, mas o menos segun
## consumibles).
var min_accuracy := RogueCatalog.MIN_ACCURACY
## Cuanto se ensancha Perfecto por las monedas (0.06 = +6 %).
var coin_window_bonus := 0.0
## Usos de la mejora de ranura en esta cancion (2 con Grabadora).
var slot_uses := 1
var money_mult := 1.0
var tax := 0.0
## Consumibles que se han gastado en esta cancion.
var consumed: Array[String] = []
## Avisos para mostrar al empezar ("Cuerda Rota: carril Abajo"...).
var notices: Array[String] = []
