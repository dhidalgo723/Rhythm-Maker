class_name RogueBuilder
extends RefCounted

## Monta la cancion actual de una partida: corta el chart a la duracion del
## jefe y le aplica consumibles, flechas mejoradas, la ranura y las
## habilidades del jefe. El resultado es un RoguePrepared listo para jugar.

## Notas Pegajosas ocupan un tramo algo mas largo que el resto.
const STICKY_SEGMENT := 0.25


static func build(run: RogueRun) -> RoguePrepared:
	var boss := run.current_boss()
	if boss == null:
		return null
	var song := run.pool.find(boss.song_id) if run.pool != null else {}
	if song.is_empty():
		push_error("No hay cancion para el jefe %d (%s)" % [boss.index, boss.song_id])
		return null

	var p := RoguePrepared.new()
	p.boss = boss
	p.entry = song["entry"]
	p.stream = AudioLoader.load_stream(p.entry.audio_path())
	if p.stream == null:
		return null

	# --- Duracion del jefe ---
	var spec := boss.spec()
	p.length_ms = minf(RoguePool.song_length_ms(song, boss.size), p.stream.get_length() * 1000.0)
	p.chart = p.entry.chart.duplicate_chart()
	p.chart.end_ms = roundi(p.length_ms)
	var inside: Array[ChartNote] = []
	for n in p.chart.notes:
		if n.timestamp_ms < p.length_ms:
			n.duration_ms = mini(n.duration_ms, roundi(p.length_ms) - n.timestamp_ms)
			inside.append(n)
	p.chart.notes = inside

	p.rules = PlayRules.new()
	p.rules.travel_time_ms = RogueCatalog.travel_ms(boss.size)
	p.rules.miss_penalty_pct = RogueCatalog.MISS_PENALTY_PCT
	p.min_accuracy = RogueCatalog.min_accuracy_with(boss.size, run.pending)
	# Las monedas que llevas ensanchan la ventana de Perfecto.
	p.coin_window_bonus = run.money * RogueCatalog.PERFECT_PER_COIN
	p.rules.perfect_window_mult = 1.0 + p.coin_window_bonus
	prepare_chart(p)

	_apply_consumables(run, p)
	_apply_arrows(run, p)
	_apply_boss(run, p)

	p.notes = 0
	for n in p.chart.notes:
		if not n.decoy and not n.lane in p.rules.disabled_lanes:
			p.notes += 1
	return p


## Lo que piden los Ajustes del jugador, antes que nada: quitar los carriles
## que no tiene el modo de juego y ajustar las notas al tempo. Sobre p.chart,
## que ya es una copia.
static func prepare_chart(p: RoguePrepared) -> void:
	p.rules.hidden_lanes = Settings.hidden_lanes()
	ChartTransforms.drop_lanes(p.chart, p.rules.hidden_lanes)
	if Settings.snap_to_tempo:
		ChartTransforms.snap_to_beat(p.chart)


static func _first_note_ms(chart: Chart) -> float:
	for n in chart.notes:
		if not n.decoy:
			return float(n.timestamp_ms)
	return 0.0


static func _apply_consumables(run: RogueRun, p: RoguePrepared) -> void:
	var r := run.rng_for("consumables")
	for id in run.pending:
		var data: Dictionary = RogueCatalog.CONSUMABLE[id]
		match id:
			"cascos_rotos":
				# Siempre queda al menos una flecha (en Facil solo hay dos).
				var dirs: Array[int] = p.rules.direction_lanes()
				var off: Array[String] = []
				for i in mini(2, dirs.size() - 1):
					var lane: int = dirs.pop_at(r.randi_range(0, dirs.size() - 1))
					p.rules.disabled_lanes.append(lane)
					off.append(Lanes.lane_name(lane))
				if not off.is_empty():
					p.notices.append(Lang.t("Cascos Rotos: %s desactivadas") % Lang.t(" y ").join(off))
			"ensayo":
				# Desde la primera nota: el silencio del principio no cuenta.
				p.rules.risk_free_until_ms = _first_note_ms(p.chart) + p.length_ms * float(data["span"])
				p.notices.append(Lang.t("Ensayo: el primer 5% no cuenta"))
			"grabadora":
				p.slot_uses = 2
			"soborno":
				var active := p.boss.active_abilities()
				if not active.is_empty():
					p.boss.bribed = active[r.randi_range(0, active.size() - 1)]
					p.notices.append(Lang.t("Soborno: %s desactivada") % RogueCatalog.ability_name(p.boss.bribed))
			"contrato":
				p.money_mult *= float(data["money_mult"])
		p.consumed.append(id)


static func _apply_arrows(run: RogueRun, p: RoguePrepared) -> void:
	var twins: Array[int] = []
	for lane in run.arrows:
		var id: String = run.arrows[lane]["id"]
		var data: Dictionary = RogueCatalog.ARROW[id]
		match id:
			"dorada":
				p.rules.lane_score_mult[lane] *= float(data["mult"])
			"cristal":
				p.rules.lane_score_mult[lane] *= float(data["mult"])
				p.rules.lane_miss_weight[lane] = int(data["miss_weight"])
				p.rules.fragile_lanes[lane] = {"every": int(data["break_every"]),
					"chance": float(data["break_chance"])}
			"iman":
				p.rules.lane_window_mult[lane] *= float(data["window"])
			"escudo":
				p.rules.shield_lanes.append(lane)
				p.rules.shield_misses = int(data["misses"])
			"hucha":
				p.rules.lane_score_mult[lane] *= float(data["mult"])
				p.rules.coin_lanes.append(lane)
			"maldita":
				curse(p.rules, lane)
			"hielo":
				p.rules.unbreakable_hold_lanes.append(lane)
			"gemela":
				twins.append(lane)
	# Gemela al final: copia el multiplicador ya calculado de su vecina.
	for lane in twins:
		p.rules.lane_score_mult[lane] = p.rules.lane_score_mult[twin_source(lane, p.rules.lane_order())]


## Flecha Maldita (comprada o por la Maldicion del jefe): puntua x5, sus notas
## no se ven al final del recorrido y cada fallo en ella cuenta x5.
static func curse(rules: PlayRules, lane: int) -> void:
	var data: Dictionary = RogueCatalog.ARROW["maldita"]
	if not lane in rules.cursed_lanes:
		rules.cursed_lanes.append(lane)
	rules.lane_score_mult[lane] *= float(data["mult"])
	rules.lane_miss_weight[lane] = maxi(rules.lane_miss_weight[lane], int(data["miss_weight"]))


## La flecha de la que copia una Gemela: la de su izquierda en pantalla, o la
## de su derecha si esta en el borde.
static func twin_source(lane: int, order: Array[int] = Lanes.DISPLAY_ORDER) -> int:
	var slot := order.find(lane)
	if slot == -1:
		return lane
	var neighbor := slot - 1 if slot > 0 else slot + 1
	return order[neighbor] if neighbor < order.size() else lane


static func _apply_boss(run: RogueRun, p: RoguePrepared) -> void:
	apply_abilities(p.boss.active_abilities(), p, run.rng_for("boss"))


## Aplica habilidades de jefe al chart y las reglas de `p` (solo necesita chart,
## rules y length_ms). La usa el roguelike con las del jefe y Juego Libre con
## las que elige el jugador. Deja en p.notices los avisos para el jugador (que
## carril se rompe, cual va en tresillos...) y en p.tax el Impuesto.
static func apply_abilities(active: Array[String], p: RoguePrepared, r: RandomNumberGenerator) -> void:
	var rules := p.rules
	var length := p.length_ms

	# Primero lo que mueve notas de carril, luego lo que las marca: asi un Doble
	# Golpe no cae en una nota que luego desaparece.
	# Rasgueo despues de Pegajosas, para partir tambien sus largas. Teclas
	# Mezcladas la ultima: reparte columnas a las notas que ya hay.
	var order := ["cuerda_rota", "polirritmia", "carril_minado", "pegajosas", "rasgueo"]
	var sorted: Array[String] = []
	for id in order:
		if id in active:
			sorted.append(id)
	for id in active:
		if not id in sorted and id != "teclas_mezcladas":
			sorted.append(id)
	if "teclas_mezcladas" in active:
		sorted.append("teclas_mezcladas")

	for id in sorted:
		var data: Dictionary = RogueCatalog.ABILITY[id]
		match id:
			"inversion":
				var seg := ChartTransforms.random_segment(r, length, RogueCatalog.BOSS_SEGMENT)
				rules.add_effect(TimedEffect.INVERT, seg.x, seg.y)
			"crescendo":
				rules.crescendo_to = float(data["scroll_to"])
			"ondulada":
				rules.wave = true
			"zoom":
				rules.zoom = true
			"zoom_invertido":
				# Las dos a la vez, en el mismo tramo.
				var seg := ChartTransforms.random_segment(r, length, RogueCatalog.BOSS_SEGMENT)
				rules.add_effect(TimedEffect.REVERSE, seg.x, seg.y)
				rules.add_effect(TimedEffect.ZOOM, seg.x, seg.y)
			"ritardando":
				rules.add_effect(TimedEffect.TEMPO, length * 0.5, INF, {"tempo": float(data["tempo"])})
			"doble_golpe":
				ChartTransforms.double_hits(p.chart, r, float(data["fraction"]))
			"impuesto":
				p.tax = float(data["tax"])
			"senuelos":
				ChartTransforms.add_decoys(p.chart, r, float(data["fraction"]), 0.0, INF, rules.lane_order())
			"abucheo":
				rules.scroll_per_miss = float(data["scroll_per_miss"])
			"acoplamiento":
				var seg := ChartTransforms.random_segment(r, length, float(data["span"]))
				rules.add_effect(TimedEffect.SLOT_BLOCKED, seg.x, seg.y)
			"pista_invertida":
				var seg := ChartTransforms.random_segment(r, length, RogueCatalog.BOSS_SEGMENT)
				rules.add_effect(TimedEffect.REVERSE, seg.x, seg.y)
			"camufladas":
				rules.camouflage = true
			"silencio":
				var seg := ChartTransforms.random_segment(r, length, float(data["span"]))
				rules.add_effect(TimedEffect.SILENCE, seg.x, seg.y)
			"cuerda_rota":
				# Nunca la ultima flecha que queda (en Facil solo hay dos).
				var dirs := rules.direction_lanes()
				var lane := -1
				if dirs.size() > 1:
					var targets: Array[int] = []
					for l in rules.lane_order():
						if not l in rules.disabled_lanes:
							targets.append(l)
					lane = ChartTransforms.break_string(p.chart, r, dirs, targets)
				if lane != -1:
					rules.disabled_lanes.append(lane)
					p.notices.append(Lang.t("Cuerda Rota: %s no funciona") % Lanes.lane_name(lane))
			"escudo_jefe":
				rules.boss_shield_perfects = int(data["perfects"])
				rules.boss_shield_regen_ms = float(data["regen_s"]) * 1000.0
			"ventana_estrecha":
				rules.perfect_window_mult *= float(data["perfect_mult"])
			"saqueador":
				rules.steal_after_misses = int(data["misses"])
			"carril_minado":
				var seg := ChartTransforms.random_segment(r, length, RogueCatalog.BOSS_SEGMENT)
				var lane := ChartTransforms.minefield(p.chart, seg.x, seg.y)
				if lane != -1:
					p.notices.append(Lang.t("Carril Minado: %s") % Lanes.lane_name(lane))
			"fantasma":
				rules.ghost = true
			"teclas_mezcladas":
				# 3 s con un 70% menos de notas, y las que quedan, mezcladas.
				var span := minf(float(data["seconds"]) * 1000.0 / maxf(length, 1.0), 0.5)
				var seg := ChartTransforms.random_segment(r, length, span)
				ChartTransforms.thin_out(p.chart, seg.x, seg.y, float(data["remove"]), r)
				ChartTransforms.shuffle_columns(p.chart, seg.x, seg.y, r, rules.unplayable_lanes())
				rules.add_effect(TimedEffect.SHUFFLE_NOTES, seg.x, seg.y)
			"rasgueo":
				ChartTransforms.strum(p.chart, r, int(data["min_ms"]), int(data["gap_ms"]))
			"polirritmia":
				var lane := ChartTransforms.polyrhythm(p.chart, r, rules.direction_lanes())
				if lane != -1:
					p.notices.append(Lang.t("Polirritmia: %s va en tresillos") % Lanes.lane_name(lane))
			"pegajosas":
				var seg := ChartTransforms.random_segment(r, length, STICKY_SEGMENT)
				ChartTransforms.sticky_notes(p.chart, seg.x, seg.y)
			"maldicion":
				var options: Array[int] = []
				for lane in rules.direction_lanes():
					if not lane in rules.cursed_lanes:
						options.append(lane)
				if not options.is_empty():
					var lane := options[r.randi_range(0, options.size() - 1)]
					curse(rules, lane)
					p.notices.append(Lang.t("Maldición: %s es Maldita") % Lanes.lane_name(lane))
