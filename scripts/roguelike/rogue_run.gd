class_name RogueRun
extends RefCounted

## Una partida del modo roguelike: las 10 canciones, el dinero, la ranura, las
## flechas mejoradas, los consumibles pendientes y la tienda.
##
## Todo lo aleatorio sale de `seed`: misma semilla, misma partida (mismos jefes,
## mismas canciones, mismas ofertas). Util para probar y para repetir una.

enum State { MAP, SHOP, WON, LOST }

const START_MONEY := 0

var seed := 0
var pool: RoguePool
var state := State.MAP
## Cancion actual (0..9).
var index := 0
var money := 0
## Mejora de ranura ("" = vacia).
var slot_id := ""
## Mejoras de flecha: carril -> {"id": String, "songs_left": int (-1 = siempre)}.
var arrows := {}
## Consumibles comprados para la siguiente cancion.
var pending: Array[String] = []
var bosses: Array[RogueBoss] = []
## Las 3 cajas de la tienda (izquierda, centro, derecha):
## {"kind": ItemKind, "id": String, "sold": bool}. Una caja sin nada que
## ofrecer (ya compraste todo lo de su tipo) tiene id "" y sale vendida.
var offers: Array[Dictionary] = []
## Todo lo comprado en la partida ("tipo:id"): no vuelve a salir en la tienda.
var purchased := {}
## Resultado de la ultima cancion: lo que devuelve finish_song() (pantalla de
## resultados y mapa).
var last_result := {}
## Jefes superados en esta partida.
var bosses_beaten := 0

var _rng := RandomNumberGenerator.new()


static func create(song_pool: RoguePool, run_seed: int = -1) -> RogueRun:
	var run := RogueRun.new()
	run.pool = song_pool
	run.seed = run_seed if run_seed >= 0 else randi()
	run._rng.seed = run.seed
	run.money = START_MONEY
	run._generate_bosses()
	return run


func current_boss() -> RogueBoss:
	return bosses[index] if index < bosses.size() else null


func is_over() -> bool:
	return state == State.WON or state == State.LOST


func songs_total() -> int:
	return RogueCatalog.SEQUENCE.size()


## Generador propio de la cancion `index`: no depende de cuantas veces se haya
## tirado el dado antes (comprar en la tienda no cambia al jefe siguiente).
func rng_for(purpose: String) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash("%d:%d:%s" % [seed, index, purpose])
	return r


# ---------------------------------------------------------------- Jefes

func _generate_bosses() -> void:
	bosses.clear()
	var used_abilities := {}
	var used_songs := {}
	# Solo jefes con cancion propia (los demas sonarian con la de prueba).
	var combos: Array = pool.own_combos() if pool != null else []
	if combos.is_empty():
		combos = RogueCatalog.FINAL_COMBOS.keys()
	for i in RogueCatalog.SEQUENCE.size():
		var boss := RogueBoss.new()
		boss.index = i
		boss.size = RogueCatalog.SEQUENCE[i]
		if boss.size == RogueCatalog.Size.FINAL:
			boss.combo_id = combos[_rng.randi_range(0, combos.size() - 1)]
			boss.abilities.assign(RogueCatalog.FINAL_COMBOS[boss.combo_id]["abilities"])
		else:
			boss.abilities.append(_pick_ability(boss.size, used_abilities))
		boss.song_id = _pick_song(boss.size, used_songs, boss.combo_id)
		# Los jefes pequenos y medianos se ven desde el principio; los grandes y
		# el final solo al empezar su cancion (o con un Setlist).
		boss.revealed = boss.size in RogueCatalog.VISIBLE_SIZES
		bosses.append(boss)


## Habilidad al azar de ese tamano, sin repetir mientras queden sin usar.
func _pick_ability(size: RogueCatalog.Size, used: Dictionary) -> String:
	var options := RogueCatalog.abilities_of_size(size)
	var fresh: Array[String] = []
	for a in options:
		if not used.has(a):
			fresh.append(a)
	if fresh.is_empty():
		fresh = options
	var pick := fresh[_rng.randi_range(0, fresh.size() - 1)]
	used[pick] = true
	return pick


## Cancion al azar de ese tamano, sin repetir mientras queden. El Jefe usa la
## de su combinacion si la tiene (ver RoguePool.songs_for_combo).
func _pick_song(size: RogueCatalog.Size, used: Dictionary, combo: String = "") -> String:
	if pool == null:
		return ""
	var options := pool.songs_for_combo(combo) if size == RogueCatalog.Size.FINAL \
		else pool.songs_of_size(RogueCatalog.SIZE_KEYS[size])
	if options.is_empty():
		return ""
	var fresh: Array[Dictionary] = []
	for s in options:
		if not used.has(s["id"]):
			fresh.append(s)
	if fresh.is_empty():
		fresh = options
	var pick: Dictionary = fresh[_rng.randi_range(0, fresh.size() - 1)]
	used[pick["id"]] = true
	return pick["id"]


# ---------------------------------------------------------------- Cancion

## Lo necesario para jugar la cancion actual (gasta los consumibles pendientes).
func prepare_song() -> RoguePrepared:
	var prepared := RogueBuilder.build(self)
	if prepared != null:
		current_boss().revealed = true
		pending.clear()
	return prepared


## Cierra la cancion actual. `result`: {score, misses, accuracy, lost (bool, al
## rendirse), coin_perfects (PackedInt32Array), perfects, max_combo}.
## Solo se pierde por acabar por debajo de la precision minima (o rendirse);
## Bis salva una vez y se gasta. Devuelve lo que paso: {passed, money, reason,
## bis} mas las cifras de la cancion para el mapa (boss_index, score, misses,
## accuracy, min_accuracy, perfects, max_combo).
func finish_song(prepared: RoguePrepared, result: Dictionary) -> Dictionary:
	var accuracy := float(result.get("accuracy", 0.0))
	var out := {
		"passed": false, "money": 0, "reason": "", "bis": false,
		"boss_index": index,
		"score": int(result.get("score", 0)), "misses": int(result.get("misses", 0)),
		"accuracy": accuracy, "min_accuracy": prepared.min_accuracy,
		"perfects": int(result.get("perfects", 0)), "max_combo": int(result.get("max_combo", 0)),
	}
	if bool(result.get("lost", false)):
		out["reason"] = Lang.t("Te rendiste")
	elif accuracy < prepared.min_accuracy and slot_id == "bis":
		slot_id = ""   # Bis: pasas esta vez y se gasta
		out["bis"] = true
		out["passed"] = true
	elif accuracy < prepared.min_accuracy:
		out["reason"] = Lang.t("Acabaste con un %s %% de precisión; hacía falta un %d %%") % [
			Lang.decimal(accuracy), roundi(prepared.min_accuracy)]
	else:
		out["passed"] = true

	if not out["passed"]:
		state = State.LOST
		last_result = out
		return out

	out["money"] = song_reward(prepared, result)
	money += out["money"]
	bosses_beaten += 1
	_age_arrows()
	index += 1
	if index >= songs_total():
		state = State.WON
	else:
		state = State.SHOP
		roll_offers()
	last_result = out
	return out


## Dinero por pasar la cancion: base + bono segun cuanto se supero la
## precision minima, mas las monedas de Flecha Hucha, x Contrato y menos el
## Impuesto.
func song_reward(prepared: RoguePrepared, result: Dictionary) -> int:
	var size := prepared.boss.size
	var room := maxf(1.0, 100.0 - prepared.min_accuracy)
	var spare := clampf((float(result.get("accuracy", 0.0)) - prepared.min_accuracy) / room, 0.0, 1.0)
	var coins := float(RogueCatalog.REWARD_BASE[size]) + roundf(RogueCatalog.REWARD_BONUS[size] * spare)

	var perfects: PackedInt32Array = result.get("coin_perfects", PackedInt32Array())
	var per_coin: int = RogueCatalog.ARROW["hucha"]["perfects_per_coin"]
	for lane in perfects.size():
		coins += perfects[lane] / per_coin

	coins = roundf(coins * prepared.money_mult)
	if prepared.tax > 0.0 and coins > 0.0:
		coins -= ceilf(coins * prepared.tax)   # al menos una moneda: si no, el 2,5% nunca se notaria
	return maxi(0, int(coins))


## Las mejoras de flecha con duracion (Dorada: 3 canciones) se gastan.
func _age_arrows() -> void:
	for lane in arrows.keys():
		var data: Dictionary = arrows[lane]
		if int(data["songs_left"]) > 0:
			data["songs_left"] = int(data["songs_left"]) - 1
			if int(data["songs_left"]) == 0:
				arrows.erase(lane)


# ---------------------------------------------------------------- Tienda

const _KIND_KEYS := {
	"slot": RogueCatalog.ItemKind.SLOT,
	"arrow": RogueCatalog.ItemKind.ARROW,
	"consumable": RogueCatalog.ItemKind.CONSUMABLE,
}


## Rellena las 3 cajas: el tipo de cada una sale de su probabilidad en
## RogueCatalog.SHOP_BOXES. Nunca se repite un objeto entre cajas, ni sale
## nada que ya compraste en la partida. Si del tipo que toca no queda nada, la
## caja prueba con los otros tipos que admite; si tampoco, queda vacia.
func roll_offers() -> void:
	var r := rng_for("shop:%d" % hash(offers))
	offers.clear()
	# Tampoco la mejora que llevas en la ranura, aunque no la compraras aqui.
	var taken := {item_key(RogueCatalog.ItemKind.SLOT, slot_id): true}
	# Sin carril espacio (modo Normal) el Pad de DJ no tiene donde llevar las notas.
	if Lanes.SPACE in Settings.hidden_lanes():
		taken[item_key(RogueCatalog.ItemKind.SLOT, "pad_dj")] = true
	for box: Dictionary in RogueCatalog.SHOP_BOXES:
		var kinds: Array[RogueCatalog.ItemKind] = [_roll_kind(r, box)]
		for key in box:
			if not _KIND_KEYS[key] in kinds:
				kinds.append(_KIND_KEYS[key])
		var offer := {"kind": kinds[0], "id": "", "sold": true}
		for kind in kinds:
			var ids: Array[String] = []
			for id: String in RogueCatalog.table(kind):
				var key := item_key(kind, id)
				if not taken.has(key) and not purchased.has(key):
					ids.append(id)
			if not ids.is_empty():
				var id := ids[r.randi_range(0, ids.size() - 1)]
				taken[item_key(kind, id)] = true
				offer = {"kind": kind, "id": id, "sold": false}
				break
		offers.append(offer)


static func item_key(kind: RogueCatalog.ItemKind, id: String) -> String:
	return "%d:%s" % [kind, id]


static func _roll_kind(r: RandomNumberGenerator, box: Dictionary) -> RogueCatalog.ItemKind:
	var roll := r.randf()
	var acc := 0.0
	var last := ""
	for key in box:
		acc += float(box[key])
		last = key
		if roll < acc:
			return _KIND_KEYS[key]
	return _KIND_KEYS[last]


func price(offer: Dictionary) -> int:
	return int(RogueCatalog.item(offer["kind"], offer["id"]).get("price", 0))


## Compra una oferta. `lane` solo para mejoras de flecha. Devuelve "" si fue
## bien o el motivo por el que no.
func buy(offer_index: int, lane: int = -1) -> String:
	if offer_index < 0 or offer_index >= offers.size():
		return Lang.t("Esa oferta no existe")
	var offer := offers[offer_index]
	if offer["sold"]:
		return Lang.t("Ya lo compraste")
	var cost := price(offer)
	if cost > money:
		return Lang.t("No tienes dinero suficiente")
	var kind: RogueCatalog.ItemKind = offer["kind"]
	var id: String = offer["id"]
	if kind == RogueCatalog.ItemKind.ARROW and (lane < 0 or lane >= Lanes.COUNT):
		return Lang.t("Elige en qué flecha ponerla")

	money -= cost
	offer["sold"] = true
	purchased[item_key(kind, id)] = true
	match kind:
		RogueCatalog.ItemKind.SLOT:
			slot_id = id   # solo hay una ranura: sustituye a la anterior
		RogueCatalog.ItemKind.ARROW:
			arrows[lane] = {"id": id, "songs_left": int(RogueCatalog.ARROW[id]["songs"])}
		RogueCatalog.ItemKind.CONSUMABLE:
			if id == "setlist":
				_use_setlist()
			else:
				pending.append(id)
	return ""


## Recargar la tienda: cambia las tres cajas por otras nuevas, por
## RogueCatalog.REROLL_PRICE monedas. Devuelve "" si fue bien o el motivo.
func reroll() -> String:
	if money < RogueCatalog.REROLL_PRICE:
		return Lang.t("No tienes dinero suficiente")
	money -= RogueCatalog.REROLL_PRICE
	roll_offers()
	return ""


## Setlist: al momento. Revela el siguiente jefe y renueva la tienda.
func _use_setlist() -> void:
	var boss := current_boss()
	if boss != null:
		boss.revealed = true
	roll_offers()


func arrow_on(lane: int) -> String:
	return str(arrows[lane]["id"]) if arrows.has(lane) else ""
