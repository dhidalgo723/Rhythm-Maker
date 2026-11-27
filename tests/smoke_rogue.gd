extends Node

## Modo roguelike: estructura de la partida, duraciones, dinero, tienda,
## consumibles, y que cada habilidad y mejora haga lo que dice.
## Correr: godot --headless --path . res://tests/smoke_rogue.tscn

const SEED := 1234
const Size := RogueCatalog.Size

var _failed := false
var _pool: RoguePool


func _ready() -> void:
	AudioServer.set_bus_mute(0, true)
	# Los numeros de abajo son con los 5 carriles y las notas tal cual.
	Settings.difficulty = "dificil"
	Settings.snap_to_tempo = false
	_pool = RoguePool.load_pool()

	_test_sequence()
	_test_pool_durations()
	_test_combo_songs()
	_test_determinism()
	_test_prepare()
	_test_consumables()
	_test_arrows()
	_test_money()
	_test_shop()
	_test_every_ability()
	await _test_every_slot()
	_test_modes()
	_test_snap()
	_test_full_run()
	_test_coins_and_penalty()

	print("SMOKE TEST %s" % ("FAIL" if _failed else "OK"))
	get_tree().quit(1 if _failed else 0)


## Solo salen jefes finales con cancion propia, y cada uno toca la suya: nunca
## la de prueba (Sin conexion).
func _test_combo_songs() -> void:
	_check(_pool.problems.is_empty(), "pool.json sin problemas: %s" % ", ".join(_pool.problems))
	var want := {"techno": "coleccionista", "rap": "saxbass", "salsa": "final_salsa", "dubstep": "final_dubstep",
		"experimental": "final_experimental"}
	var seen := {}
	for seed in 400:
		var run := RogueRun.create(_pool, seed)
		var final := run.bosses[-1]
		_check(want.has(final.combo_id), "jefe %s sin cancion propia no deberia salir" % final.combo_id)
		var expected: String = want.get(final.combo_id, "?")
		_check(final.song_id == expected, "jefe %s: toca %s (deberia %s)" % [final.combo_id, final.song_id, expected])
		seen[final.combo_id] = true
	_check(seen.size() == want.size(), "en 400 partidas salen los %d jefes con cancion (%s)" % [want.size(), str(seen.keys())])
	_check(_pool.own_combos() == RoguePool.own_combos_quick(), "own_combos y own_combos_quick coinciden")
	print("[canciones] solo jefes con cancion propia, cada uno con la suya")


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failed = true
		print("  FAIL: %s" % msg)
		push_error("FAIL: %s" % msg)


func _run() -> RogueRun:
	return RogueRun.create(_pool, SEED)


# ---------------------------------------------------------------- Estructura

func _test_sequence() -> void:
	var seq := RogueCatalog.SEQUENCE
	_check(seq == [Size.SMALL, Size.MEDIUM, Size.MEDIUM, Size.BIG, Size.BIG, Size.FINAL],
		"secuencia: Pequeno, Mediano, Mediano, Grande, Grande y Jefe")
	var mins := {Size.SMALL: 60.0, Size.MEDIUM: 65.0, Size.BIG: 70.0, Size.FINAL: 80.0}
	for size in mins:
		_check(is_equal_approx(RogueCatalog.min_accuracy_with(size, []), mins[size]),
			"%s: precision minima del %d%%" % [RogueCatalog.SIZE_NAMES[size], int(mins[size])])

	_check(is_equal_approx(RogueCatalog.MIN_ACCURACY, 70.0), "se pierde por debajo del 70% de precision")
	_check(is_equal_approx(RogueCatalog.min_accuracy_with(Size.FINAL, []), 80.0), "en el Jefe, por debajo del 80%")
	_check(is_equal_approx(RogueCatalog.min_accuracy_with(Size.FINAL, ["cuerdas"]), 70.0),
		"las Cuerdas tambien bajan la del Jefe")
	# Lo que se pidio para cada tamano: duracion, notas (de prueba) y velocidad.
	var asked := {
		Size.SMALL: [60000, 40, "rapida"],
		Size.MEDIUM: [60000, 60, "rapida"],
		Size.BIG: [120000, 180, "rapida"],
		Size.FINAL: [120000, 270, "rapida"],   # 135 por minuto
	}
	for size in asked:
		var spec: Dictionary = RogueCatalog.SIZE_SPECS[size]
		var want: Array = asked[size]
		_check(spec["duration_ms"] == want[0] and spec["notes"] == want[1] and spec["speed"] == want[2],
			"%s: %s" % [RogueCatalog.SIZE_NAMES[size], str(spec)])
	for size in RogueCatalog.SIZE_SPECS:
		_check(RogueCatalog.travel_ms(size) == 700, "%s: las notas aparecen 0,7 s antes" % RogueCatalog.SIZE_NAMES[size])
	print("[secuencia] P M M G + Jefe, precision minima %d %%" % int(RogueCatalog.MIN_ACCURACY))


## Lo que se pidio comprobar: que cada cancion dure lo de su jefe y tenga sus notas.
func _test_pool_durations() -> void:
	_check(_pool.problems.is_empty(), "pool.json con problemas: %s" % str(_pool.problems))
	_check(_pool.missing_sizes().is_empty(), "faltan canciones de: %s" % str(_pool.missing_sizes()))
	for song in _pool.songs:
		var entry: SongEntry = song["entry"]
		var size: Size = {"small": Size.SMALL, "medium": Size.MEDIUM, "big": Size.BIG,
			"boss": Size.FINAL}[song["size"]]
		var spec: Dictionary = RogueCatalog.SIZE_SPECS[size]
		var stream := AudioLoader.load_stream(entry.audio_path())
		_check(stream != null, "%s: no carga el audio" % song["id"])
		if stream == null:
			continue
		var audio_ms := stream.get_length() * 1000.0
		var length := RoguePool.song_length_ms(song, size)
		# Las de prueba se cortan a su tamano: su audio tiene que llegar. Las
		# grabadas se tocan enteras: su audio tiene que llegar a la ultima nota.
		var needed := length if bool(song["cut"]) else length - PlaybackManager.AFTER_LAST_NOTE_MS
		_check(audio_ms >= needed - 300.0, "%s: el audio (%.1f s) acaba antes que la cancion (%.1f s)" % [
			song["id"], audio_ms / 1000.0, needed / 1000.0])
		_check(bool(song["cut"]) == str(song["id"]).begins_with("prueba_"),
			"%s: solo las de prueba se cortan a su tamano" % song["id"])
		# Las que van al pulso (Polirritmia, Zoom) necesitan el tempo en el chart.
		_check(entry.chart.bpm > 0.0, "%s: el chart no tiene bpm (tools/detect_bpm.py)" % song["id"])
		var count := entry.chart.notes.size()
		var last := entry.chart.notes[-1].end_ms()
		# Las notas exactas solo se exigen a los charts de prueba. Las canciones
		# grabadas tienen las que se grabaron, y se cortan a la duracion del jefe
		# al jugarlas.
		if str(song["id"]).begins_with("prueba_"):
			_check(count == spec["notes"], "%s: tiene %d notas, el jefe pide %d" % [song["id"], count, spec["notes"]])
			_check(last < spec["duration_ms"], "%s: hay notas despues de %d s" % [song["id"], spec["duration_ms"] / 1000])
		var per_min := float(count) / (length / 60000.0)
		print("  %-18s %-6s audio %6.1f s | se juega %5.1f s | %3d notas (%.0f/min)" % [
			song["id"], song["size"], audio_ms / 1000.0, length / 1000.0, count, per_min])
	print("[duraciones] cada cancion de prueba cumple la duracion y las notas de su jefe")


func _test_determinism() -> void:
	var a := _run()
	var b := _run()
	for i in a.bosses.size():
		_check(a.bosses[i].abilities == b.bosses[i].abilities and a.bosses[i].song_id == b.bosses[i].song_id,
			"misma semilla, mismo jefe %d" % i)
		_check(a.bosses[i].size == RogueCatalog.SEQUENCE[i], "el jefe %d tiene el tamano de la secuencia" % i)
		if a.bosses[i].size == Size.FINAL:
			_check(a.bosses[i].combo_id != "", "el jefe final tiene una combinacion")
		else:
			_check(a.bosses[i].abilities.size() == 1 and
				RogueCatalog.ABILITY[a.bosses[i].abilities[0]]["size"] == a.bosses[i].size,
				"el jefe %d tiene una habilidad de su tamano" % i)
		var visible := a.bosses[i].size in RogueCatalog.VISIBLE_SIZES
		_check(a.bosses[i].revealed == visible,
			"jefe %d: pequenos y medianos se ven, grandes y final empiezan ocultos" % i)
	print("[semilla] la misma semilla da la misma partida")


# ---------------------------------------------------------------- Cancion

func _test_prepare() -> void:
	for i in [0, 1, 3, 4]:
		var run := _run()
		run.index = i
		var boss := run.current_boss()
		boss.abilities.clear()   # sin jefe, para medir la cancion tal cual
		var p := run.prepare_song()
		_check(p != null, "la cancion %d se prepara" % i)
		if p == null:
			continue
		var spec := boss.spec()
		var audio_ms := p.stream.get_length() * 1000.0
		var expected_ms := minf(RoguePool.song_length_ms(_pool.find(boss.song_id), boss.size), audio_ms)
		_check(is_equal_approx(p.length_ms, expected_ms),
			"cancion %d: dura %.0f ms, deberia %.0f" % [i, p.length_ms, expected_ms])
		_check(p.chart.end_ms == roundi(p.length_ms), "cancion %d: el chart acaba donde la cancion" % i)
		# Las notas de cada tamano son las que se piden a los charts de prueba;
		# las canciones grabadas tienen las que se grabaron.
		if boss.song_id.begins_with("prueba_"):
			_check(p.notes == spec["notes"], "cancion %d: %d notas jugables (pide %d)" % [i, p.notes, spec["notes"]])
		var want: float = RogueCatalog.SIZE_MIN_ACCURACY[boss.size]
		_check(is_equal_approx(p.min_accuracy, want), "cancion %d: precision minima del %d%%" % [i, int(want)])
		_check(p.rules.miss_limit == 0, "cancion %d: sin limite de fallos (solo cuenta la precision)" % i)
		_check(p.rules.travel_time_ms == RogueCatalog.travel_ms(boss.size), "cancion %d: velocidad del jefe" % i)
		_check(boss.revealed, "al empezar, el jefe se revela")
		_check(p.chart != p.entry.chart and p.entry.chart.end_ms != -1, "se juega una copia, no el chart guardado")
	print("[preparar] duracion, notas, precision minima y sin limite de fallos")


func _test_consumables() -> void:
	var run := _run()
	run.current_boss().abilities.assign(["ventana_estrecha"])
	run.pending.assign(["cuerdas", "contrato", "ensayo", "grabadora", "cascos_rotos", "soborno"])
	var p := run.prepare_song()
	_check(is_equal_approx(p.min_accuracy, 60.0 - 10.0 + 5.0),
		"Cuerdas -10%% y Contrato +5%% a la precision minima (%.1f)" % p.min_accuracy)
	_check(is_equal_approx(p.money_mult, 2.0), "Contrato: dinero x2")
	var first_note := INF
	for n in p.chart.notes:
		first_note = minf(first_note, n.timestamp_ms)
	_check(is_equal_approx(p.rules.risk_free_until_ms, first_note + p.length_ms * 0.05),
		"Ensayo: el primer 5%% sin riesgo (%.0f ms)" % p.rules.risk_free_until_ms)
	_check(p.slot_uses == 2, "Grabadora: 2 usos")
	_check(p.rules.disabled_lanes.size() == 2, "Cascos Rotos: 2 flechas desactivadas")
	for lane in p.rules.disabled_lanes:
		_check(lane in Settings.DIRECTION_LANES, "Cascos Rotos desactiva flechas, no el espacio")
	_check(p.boss.bribed == "ventana_estrecha", "Soborno: desactiva la habilidad del jefe")
	_check(is_equal_approx(p.rules.perfect_window_mult, 1.0), "la habilidad sobornada no se aplica")
	_check(run.pending.is_empty(), "los consumibles se gastan al empezar la cancion")
	print("[consumibles] Cuerdas, Contrato, Ensayo, Grabadora, Cascos Rotos, Soborno")


func _test_arrows() -> void:
	var run := _run()
	run.current_boss().abilities.clear()
	run.arrows = {
		0: {"id": "dorada", "songs_left": 3},
		1: {"id": "cristal", "songs_left": -1},
		4: {"id": "gemela", "songs_left": -1},   # el espacio esta junto a Abajo
		2: {"id": "iman", "songs_left": -1},
		3: {"id": "hucha", "songs_left": -1},
	}
	var p := run.prepare_song()
	var r := p.rules
	_check(is_equal_approx(r.lane_score_mult[0], 1.75), "Dorada x1.75")
	_check(is_equal_approx(r.lane_score_mult[1], 3.0) and r.lane_miss_weight[1] == 2, "Cristal x3 y fallo doble")
	_check(r.fragile_lanes.has(1) and int(r.fragile_lanes[1]["every"]) == 25, "Cristal: puede romperse cada 25 aciertos")
	_check(RogueBuilder.twin_source(Lanes.SPACE) == 1, "la Gemela del espacio copia a Abajo (su izquierda)")
	_check(is_equal_approx(r.lane_score_mult[Lanes.SPACE], 3.0), "Gemela copia el x3 de su vecina")
	_check(is_equal_approx(r.lane_window_mult[2], 1.5), "Iman ventana x1.5")
	_check(is_equal_approx(r.lane_score_mult[3], 0.75) and 3 in r.coin_lanes, "Hucha x0.75 y da monedas")

	run = _run()
	run.current_boss().abilities.clear()
	run.arrows = {0: {"id": "escudo", "songs_left": -1}, 1: {"id": "maldita", "songs_left": -1},
		2: {"id": "hielo", "songs_left": -1}}
	r = run.prepare_song().rules
	_check(0 in r.shield_lanes and r.shield_misses == 3, "Escudo: 3 fallos")
	_check(1 in r.cursed_lanes and is_equal_approx(r.lane_score_mult[1], 5.0) and r.lane_miss_weight[1] == 5,
		"Maldita x5, invisible al final y fallo x5")
	_check(2 in r.unbreakable_hold_lanes, "Hielo")
	print("[flechas] las 8 mejoras de flecha llegan a las reglas")


func _test_money() -> void:
	var run := _run()
	run.current_boss().abilities.clear()
	var p := run.prepare_song()
	var perfect_run := run.song_reward(p, {"accuracy": 100.0})
	var just := run.song_reward(p, {"accuracy": 60.0})
	_check(perfect_run == RogueCatalog.REWARD_BASE[Size.SMALL] + RogueCatalog.REWARD_BONUS[Size.SMALL],
		"con un 100%% se cobra todo (%d)" % perfect_run)
	_check(just == RogueCatalog.REWARD_BASE[Size.SMALL], "justo en el 60%% solo la base (%d)" % just)
	_check(perfect_run > run.song_reward(p, {"accuracy": 85.0}), "mas precision da mas dinero")

	var coins := PackedInt32Array([0, 0, 0, 25, 0])
	_check(run.song_reward(p, {"accuracy": 100.0, "coin_perfects": coins}) == perfect_run + 2,
		"Hucha: 25 perfectos = 2 monedas extra")
	p.money_mult = 2.0
	_check(run.song_reward(p, {"accuracy": 100.0}) == perfect_run * 2, "Contrato: x2")
	p.money_mult = 1.0
	p.tax = 0.025
	_check(run.song_reward(p, {"accuracy": 100.0}) == perfect_run - 1, "Impuesto: se queda al menos 1 moneda")

	# Pasar y no pasar: solo cuenta la precision, no los fallos ni la puntuacion.
	p.tax = 0.0
	var out := run.finish_song(p, {"score": 0, "misses": 40, "accuracy": 100.0})
	_check(out["passed"] and run.money == perfect_run and run.index == 1,
		"con un 100%% se pasa aunque la puntuacion sea 0 y haya fallos")
	_check(run.state == RogueRun.State.SHOP and run.offers.size() == 3, "y abre la venta de garaje (3 cajas)")

	run = _run()
	p = run.prepare_song()
	out = run.finish_song(p, {"score": 999999, "misses": 1, "accuracy": 59.9})
	_check(not out["passed"] and run.state == RogueRun.State.LOST, "por debajo del 60% se pierde (Pequeno)")
	_check(out["boss_index"] == 0 and out["score"] == 999999 and is_equal_approx(out["min_accuracy"], 60.0),
		"el resultado guarda las cifras de la cancion para el mapa")
	_check(run.bosses_beaten == 0, "perder no suma jefes superados")

	run = _run()
	p = run.prepare_song()
	out = run.finish_song(p, {"accuracy": 90.0, "lost": true})
	_check(not out["passed"] and run.state == RogueRun.State.LOST, "rendirse pierde")

	# Bis: salva una vez por debajo del minimo y se gasta.
	run = _run()
	run.slot_id = "bis"
	p = run.prepare_song()
	out = run.finish_song(p, {"accuracy": 50.0})
	_check(out["passed"] and out["bis"] and run.slot_id == "", "Bis: pasas con un 50% y se gasta")
	print("[dinero] base + bono por precision, Hucha, Contrato, Impuesto; pasar, perder y Bis")


func _test_shop() -> void:
	for kind in [RogueCatalog.ItemKind.SLOT, RogueCatalog.ItemKind.CONSUMABLE]:
		for id in RogueCatalog.table(kind):
			_check(RogueArt.image_path(kind, id) != "", "%s no tiene imagen" % id)
			_check(RogueArt.item_texture(kind, id, 64) != null, "la imagen de %s no se carga" % id)
	var run := _run()
	run.state = RogueRun.State.SHOP
	run.money = 100
	run.index = 3   # jefe grande: el unico que un Setlist tiene que revelar
	run.offers.assign([
		{"kind": RogueCatalog.ItemKind.SLOT, "id": "metronomo", "sold": false},
		{"kind": RogueCatalog.ItemKind.SLOT, "id": "pausa", "sold": false},
		{"kind": RogueCatalog.ItemKind.ARROW, "id": "dorada", "sold": false},
		{"kind": RogueCatalog.ItemKind.CONSUMABLE, "id": "cuerdas", "sold": false},
		{"kind": RogueCatalog.ItemKind.CONSUMABLE, "id": "setlist", "sold": false},
	])
	_check(run.buy(0) == "" and run.slot_id == "metronomo", "comprar una mejora de ranura")
	_check(run.buy(0) != "", "no se compra dos veces")
	_check(run.buy(1) == "" and run.slot_id == "pausa", "una ranura: la nueva sustituye a la anterior")
	_check(run.buy(2) != "", "una flecha sin elegir carril no se compra")
	_check(run.buy(2, 3) == "" and run.arrow_on(3) == "dorada", "la flecha se pone en el carril elegido")
	_check(run.buy(3) == "" and "cuerdas" in run.pending, "los consumibles quedan para la siguiente")
	var money_before := run.money
	_check(run.buy(4) == "" and run.current_boss().revealed, "Setlist revela el siguiente jefe")
	_check(run.money == money_before - 2, "Setlist cuesta 2")
	_check(run.offers.size() == 3 and not run.offers[0]["sold"], "y renueva las 3 cajas")

	run.money = 0
	_check(run.buy(0) == "No tienes dinero suficiente", "sin dinero no se compra")

	# La Dorada dura 3 canciones.
	for i in 3:
		run._age_arrows()
	_check(run.arrow_on(3) == "", "la Flecha Dorada se gasta tras 3 canciones")
	print("[tienda] ranura unica, flechas por carril, consumibles, Setlist, dinero")
	_test_shop_boxes()


## Lo que sale en cada caja: izquierda solo consumibles, centro 90% ranura,
## derecha 70% flecha. Se tira muchas veces y se mira la proporcion.
func _test_shop_boxes() -> void:
	var run := _run()
	var tally := [{}, {}, {}]
	var rolls := 2000
	for i in rolls:
		run.offers.clear()
		run.seed = i   # otra semilla, otras cajas
		run.roll_offers()
		var ids := {}
		for b in 3:
			var kind: int = run.offers[b]["kind"]
			tally[b][kind] = int(tally[b].get(kind, 0)) + 1
			_check(not ids.has(run.offers[b]["id"]), "una caja no repite el objeto de otra")
			ids[run.offers[b]["id"]] = true
	var K := RogueCatalog.ItemKind
	_check(tally[0].get(K.CONSUMABLE, 0) == rolls, "caja izquierda: siempre consumible")
	var center_slot := float(tally[1].get(K.SLOT, 0)) / rolls
	var right_arrow := float(tally[2].get(K.ARROW, 0)) / rolls
	_check(absf(center_slot - 0.9) < 0.04, "caja central: ~90%% ranura (%.0f%%)" % (center_slot * 100))
	_check(absf(right_arrow - 0.7) < 0.04, "caja derecha: ~70%% flecha (%.0f%%)" % (right_arrow * 100))
	_check(tally[1].get(K.CONSUMABLE, 0) == 0 and tally[2].get(K.CONSUMABLE, 0) == 0,
		"los consumibles solo salen en la izquierda")
	print("[cajas] izquierda consumible 100%%, centro ranura %.0f%%, derecha flecha %.0f%%" % [
		center_slot * 100, right_arrow * 100])

	# Lo comprado no vuelve a salir; sin consumibles por comprar, la caja
	# izquierda queda vacia.
	run = _run()
	for id in RogueCatalog.CONSUMABLE:
		if id != "setlist":
			run.purchased[RogueRun.item_key(K.CONSUMABLE, id)] = true
	run.purchased[RogueRun.item_key(K.SLOT, "metronomo")] = true
	for i in 200:
		run.seed = 5000 + i
		run.roll_offers()
		_check(run.offers[0]["id"] == "setlist", "solo queda el Setlist por comprar")
		_check(run.offers[1]["id"] != "metronomo" and run.offers[2]["id"] != "metronomo",
			"lo comprado no vuelve a salir")
	run.money = 100
	_check(run.buy(0) == "", "comprar el ultimo consumible")
	_check(run.offers[0]["id"] == "" and run.offers[0]["sold"],
		"sin nada que ofrecer, la caja izquierda queda vacia")
	print("[cajas] lo comprado no vuelve a salir")


# ---------------------------------------------------------------- Jefes

func _prepare_with(abilities: Array, index: int = 3) -> RoguePrepared:
	var run := _run()
	run.index = index
	run.current_boss().abilities.assign(abilities)
	return run.prepare_song()


func _test_every_ability() -> void:
	var original := _prepare_with([])
	var real_notes := original.notes

	for id in RogueCatalog.ABILITY:
		var p := _prepare_with([id])
		_check(p != null, "%s: la cancion se prepara" % id)
		if p == null:
			continue
		var r := p.rules
		var decoys := 0
		var doubles := 0
		var holds := 0
		for n in p.chart.notes:
			decoys += 1 if n.decoy else 0
			doubles += 1 if n.hits > 1 else 0
			holds += 1 if n.is_hold() else 0
		var base_holds := 0
		for n in original.chart.notes:
			base_holds += 1 if n.is_hold() else 0
		match id:
			"inversion":
				_check(_has_effect(r, TimedEffect.INVERT), "Inversion: tramo invertido")
			"crescendo":
				_check(r.crescendo_to > 1.0, "Crescendo: acelera")
			"ondulada":
				_check(r.wave, "Pista Ondulada")
			"zoom":
				_check(r.zoom, "Zoom de Camara")
			"zoom_invertido":
				var rev := _effect(r, TimedEffect.REVERSE)
				var zo := _effect(r, TimedEffect.ZOOM)
				_check(rev != null and zo != null and is_equal_approx(rev.start_ms, zo.start_ms)
					and is_equal_approx(rev.end_ms, zo.end_ms) and not r.zoom,
					"Zoom + Pista Invertida: las dos en el mismo tramo")
			"ritardando":
				var e := _effect(r, TimedEffect.TEMPO)
				_check(e != null and is_equal_approx(e.start_ms, p.length_ms * 0.5) and float(e.data["tempo"]) < 1.0,
					"Ritardando: el tempo baja a mitad de cancion")
			"doble_golpe":
				_check(doubles > 0, "Doble Golpe: hay notas de 2 golpes (%d)" % doubles)
			"impuesto":
				_check(p.tax > 0.0, "Impuesto")
			"senuelos":
				_check(decoys > 0 and p.notes == real_notes, "Senuelos: %d senuelos y las notas reales intactas" % decoys)
			"abucheo":
				_check(r.scroll_per_miss > 0.0, "Abucheo")
			"acoplamiento":
				var e := _effect(r, TimedEffect.SLOT_BLOCKED)
				_check(e != null and is_equal_approx(e.end_ms - e.start_ms, p.length_ms * 0.2), "Acoplamiento: 20% bloqueado")
			"pista_invertida":
				_check(_has_effect(r, TimedEffect.REVERSE), "Pista Invertida")
			"camufladas":
				_check(r.camouflage, "Notas Camufladas")
				var seen := {}
				for ms in range(0, 2000, 25):
					seen[PlayField.camouflaged_at(ms)] = true
				_check(seen.size() == 2, "Notas Camufladas: parpadean (a ratos normales, a ratos grises)")
			"silencio":
				_check(_has_effect(r, TimedEffect.SILENCE), "Silencio")
			"cuerda_rota":
				_check(r.disabled_lanes.size() == 1, "Cuerda Rota: un carril roto")
				var broken := r.disabled_lanes[0]
				var left := 0
				for n in p.chart.notes:
					left += 1 if n.lane == broken else 0
				_check(left == 0, "Cuerda Rota: el carril roto no tiene notas")
				_check(p.notes >= real_notes - 5, "Cuerda Rota: las notas se reparten, casi no se pierden (%d de %d)" % [p.notes, real_notes])
			"escudo_jefe":
				_check(r.boss_shield_perfects == 5, "Escudo del Jefe: 5 perfectos")
			"ventana_estrecha":
				_check(is_equal_approx(r.perfect_window_mult, 0.5), "Ventana Estrecha: perfecto a la mitad")
			"saqueador":
				_check(r.steal_after_misses == 5, "Saqueador: 5 fallos seguidos")
			"carril_minado":
				_check(decoys > 0 and p.notes < real_notes, "Carril Minado: notas convertidas en senuelos (%d)" % decoys)
			"fantasma":
				_check(r.ghost, "Notas Fantasma")
			"teclas_mezcladas":
				var e := _effect(r, TimedEffect.SHUFFLE_NOTES)
				_check(e != null and is_equal_approx(e.end_ms - e.start_ms, 3000.0),
					"Teclas Mezcladas: un tramo de 3 s")
				if e != null:
					var before := 0
					for n in p.entry.chart.notes:
						if n.timestamp_ms >= e.start_ms and n.timestamp_ms < e.end_ms:
							before += 1
					var after := 0
					for n in p.chart.notes:
						if e.is_active(n.timestamp_ms):
							after += 1
					_check(after == before - roundi(before * 0.7),
						"Teclas Mezcladas: un 70%% menos de notas en el tramo (%d de %d)" % [after, before])
				if e != null:
					var inside := 0
					var moved := 0
					var outside_moved := 0
					for n in p.chart.notes:
						if e.is_active(n.timestamp_ms):
							inside += 1
							if n.show_lane >= 0 and n.show_lane != n.lane:
								moved += 1
						elif n.show_lane >= 0:
							outside_moved += 1
					_check(inside > 0 and moved >= inside * 0.8,
						"Teclas Mezcladas: las notas del tramo caen por otra columna (%d de %d)" % [moved, inside])
					_check(outside_moved == 0, "Teclas Mezcladas: fuera del tramo, cada nota por su carril")
					# Las que caen a la vez, por columnas distintas.
					var at := {}
					for n in p.chart.notes:
						if n.show_lane >= 0:
							var k := "%d:%d" % [n.timestamp_ms, n.show_lane]
							_check(not at.has(k), "Teclas Mezcladas: dos notas a la vez por la misma columna")
							at[k] = true
			"rasgueo":
				_check(holds > base_holds and p.notes > real_notes,
					"Rasgueo: las largas se parten en trozos (%d largas, antes %d)" % [holds, base_holds])
			"polirritmia":
				_check(_has_triplets(p.chart), "Polirritmia: un carril en tresillos")
			"pegajosas":
				_check(holds > base_holds + 3, "Notas Pegajosas: muchas largas (%d, antes %d)" % [holds, base_holds])
			"maldicion":
				_check(r.cursed_lanes.size() == 1, "Maldicion: una flecha maldita")
	# El jefe final combina las suyas.
	for combo in RogueCatalog.FINAL_COMBOS:
		var abilities: Array = RogueCatalog.FINAL_COMBOS[combo]["abilities"]
		var p := _prepare_with(abilities, 4)
		_check(p != null and p.boss.active_abilities().size() == abilities.size(),
			"jefe final %s: %d habilidades" % [combo, abilities.size()])
	print("[jefes] las %d habilidades y los %d jefes finales se aplican" % [
		RogueCatalog.ABILITY.size(), RogueCatalog.FINAL_COMBOS.size()])


func _has_effect(r: PlayRules, id: String) -> bool:
	return _effect(r, id) != null


func _effect(r: PlayRules, id: String) -> TimedEffect:
	for e in r.effects:
		if e.id == id:
			return e
	return null


## Hay notas fuera de la rejilla de negras, en tercios de beat?
func _has_triplets(chart: Chart) -> bool:
	var third := chart.beat_ms() / 3.0
	for n in chart.notes:
		var k := (n.timestamp_ms - chart.beat_offset_ms) / third
		if absf(k - roundf(k)) < 0.05 and int(roundf(k)) % 3 != 0:
			return true
	return false


# ---------------------------------------------------------------- Ranura

## Cada mejora de ranura se activa en una partida real y hace su efecto.
func _test_every_slot() -> void:
	for id in RogueCatalog.SLOT:
		var run := _run()
		run.current_boss().abilities.clear()
		run.slot_id = id
		var p := run.prepare_song()
		var pm := PlaybackManager.new()
		add_child(pm)
		var rt := RogueRuntime.new()
		add_child(rt)
		rt.setup(run, p, pm)
		pm.start(p.stream, p.chart, p.rules)
		await get_tree().create_timer(0.3).timeout

		var t := pm.get_time_ms()
		var effects_before := pm.rules.effects.size()
		var why := rt.activate()
		if id == "bis":
			_check(why != "", "Bis no se activa a mano: actua al acabar la cancion")
		else:
			_check(why == "", "%s deberia activarse (%s)" % [id, why])
			_check(rt.uses_left == 0, "%s gasta su uso" % id)
			_check(rt.activate() != "", "%s no se puede usar dos veces" % id)
		match id:
			"fast_forward":
				_check(pm.get_time_ms() > t + p.length_ms * 0.04, "Fast Forward adelanta un 5%")
			"pausa":
				_check(pm.clock.is_paused(), "Pausa para la cancion")
			"casete":
				_check(pm.get_time_ms() < t + 50.0, "Cinta rebobina")
			"pad_dj", "arreglo", "bis":
				pass
			_:
				_check(pm.rules.effects.size() > effects_before, "%s anade su efecto" % id)
		pm.stop()
		pm.queue_free()
		rt.queue_free()
		await get_tree().process_frame

	# Grabadora: 2 usos. Acoplamiento: bloqueada.
	var run2 := _run()
	run2.current_boss().abilities.clear()
	run2.slot_id = "afinador"
	run2.pending.assign(["grabadora"])
	var p2 := run2.prepare_song()
	var pm2 := PlaybackManager.new()
	add_child(pm2)
	var rt2 := RogueRuntime.new()
	add_child(rt2)
	rt2.setup(run2, p2, pm2)
	pm2.start(p2.stream, p2.chart, p2.rules)
	await get_tree().create_timer(0.2).timeout
	_check(rt2.activate() == "" and rt2.activate() == "", "Grabadora: dos usos")
	_check(rt2.activate() != "", "y no un tercero")
	pm2.add_effect(TimedEffect.SLOT_BLOCKED, 0.0, 999999.0)
	rt2.uses_left = 1
	_check(rt2.activate().contains("bloqueada"), "Acoplamiento bloquea la ranura")
	pm2.slot_stolen.emit()
	_check(run2.slot_id == "", "Saqueador: la mejora desaparece de la partida")
	pm2.stop()
	pm2.queue_free()
	rt2.queue_free()
	print("[ranura] las %d mejoras se activan una vez; Grabadora, Acoplamiento y Saqueador" % RogueCatalog.SLOT.size())


# ---------------------------------------------------------------- Partida

## Modo de juego de los Ajustes: Facil quita arriba y abajo, Normal el espacio.
func _test_modes() -> void:
	for mode in ["facil", "normal"]:
		Settings.difficulty = mode
		var hidden := Settings.hidden_lanes()
		var run := _run()
		run.current_boss().abilities.assign(["cuerda_rota", "polirritmia", "teclas_mezcladas"])
		run.pending.assign(["cascos_rotos"])
		var p := run.prepare_song()
		_check(p.rules.hidden_lanes == hidden, "%s: carriles quitados %s" % [mode, str(p.rules.hidden_lanes)])
		var bad := 0
		for n in p.chart.notes:
			if n.lane in hidden or n.show_lane in hidden:
				bad += 1
		_check(bad == 0, "%s: ninguna nota en un carril quitado (%d)" % [mode, bad])
		_check(not p.rules.direction_lanes().is_empty(), "%s: siempre queda alguna flecha" % mode)
		for lane in p.rules.disabled_lanes:
			_check(not lane in hidden, "%s: no se rompe un carril que no existe" % mode)
		if mode == "normal":
			var shop := _run()
			for i in 30:
				shop.roll_offers()
				for o in shop.offers:
					_check(o["id"] != "pad_dj", "normal: sin espacio no se vende el Pad de DJ")
	Settings.difficulty = "dificil"
	print("[modos] Facil y Normal quitan sus carriles")


## Ajustar al tempo: las notas casi en el pulso caen justo en el.
func _test_snap() -> void:
	var c := Chart.new()
	c.bpm = 120.0           # 500 ms por beat, semicorchea de 125
	c.beat_offset_ms = 100
	c.add_note(620, 0)      # 20 ms tarde de 600 -> 600
	c.add_note(1080, 1)     # 20 ms pronto de 1100 -> 1100
	c.add_note(1250, 2)     # a 25 de 1225 y a 17 del tresillo 1267 -> 1267
	c.add_note(1162, 3)     # a mas de 60 de las dos rejillas -> se queda
	ChartTransforms.snap_to_beat(c)
	var got: Array[int] = []
	for n in c.notes:
		got.append(n.timestamp_ms)
	_check(got == [600, 1100, 1162, 1267], "Ajustar al tempo: %s" % str(got))
	var none := Chart.new()
	none.add_note(123, 0)
	_check(ChartTransforms.snap_to_beat(none) == 0, "sin bpm no se toca nada")
	print("[tempo] las notas se ajustan a la rejilla")


func _test_full_run() -> void:
	var run := _run()
	var visited_shops := 0
	var total := run.songs_total()
	for i in total:
		var p := run.prepare_song()
		_check(p != null, "la cancion %d se prepara" % (i + 1))
		if p == null:
			return
		run.finish_song(p, {"score": 0, "misses": 0, "accuracy": 95.0})
		if run.state == RogueRun.State.SHOP:
			visited_shops += 1
			run.state = RogueRun.State.MAP
	_check(total == 6, "una partida son 6 canciones")
	_check(run.state == RogueRun.State.WON, "tras %d canciones superadas se gana" % total)
	_check(visited_shops == total - 1, "hay venta de garaje entre cancion y cancion (%d)" % visited_shops)
	print("[partida] %d canciones superadas = victoria, con %d visitas a la tienda" % [total, visited_shops])


## Fallos al 0,2 %, ventana de Perfecto por monedas y Recargar la tienda.
func _test_coins_and_penalty() -> void:
	var run := _run()
	run.current_boss().abilities.clear()
	run.money = 0
	var p := run.prepare_song()
	_check(is_equal_approx(p.rules.miss_penalty_pct, 0.2), "roguelike: cada fallo resta 0,2 %")
	_check(is_equal_approx(p.rules.perfect_window_mult, 1.0), "sin monedas, Perfecto normal")
	run.money = 30
	p = run.prepare_song()
	_check(is_equal_approx(p.rules.perfect_window_mult, 1.06), "30 monedas: Perfecto +6%% (%.3f)" % p.rules.perfect_window_mult)
	_check(is_equal_approx(p.coin_window_bonus, 0.06), "el HUD sabe el bonus de las monedas")
	run.current_boss().abilities.assign(["ventana_estrecha"])
	p = run.prepare_song()
	_check(is_equal_approx(p.rules.perfect_window_mult, 1.06 * 0.5), "Ventana Estrecha se suma al bonus (%.3f)" % p.rules.perfect_window_mult)

	# Recargar: 2 monedas y cajas nuevas.
	run = _run()
	run.state = RogueRun.State.SHOP
	run.money = 3
	run.roll_offers()
	var before := str(run.offers)
	var changed := false
	_check(run.reroll() == "", "con 3 monedas se puede recargar")
	_check(run.money == 1, "recargar cuesta 2 monedas (quedan %d)" % run.money)
	changed = str(run.offers) != before
	_check(run.reroll() != "" and run.money == 1, "con 1 moneda no se puede recargar")
	for i in 10:
		run.money = 2
		run.reroll()
		changed = changed or str(run.offers) != before
	_check(changed, "recargar cambia las cajas")
	_check(run.offers.size() == 3, "siguen siendo 3 cajas")
	print("[monedas] fallos al 0,2 %, Perfecto por monedas y Recargar")
