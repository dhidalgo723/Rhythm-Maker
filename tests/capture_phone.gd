extends Node

## Capturas de la version movil con pantalla de movil (20:9): intro, menu con
## doble toque, Juego Libre (apartados y jefes), Ajustes > Juego e idioma y una
## cancion del roguelike con el circulo de la mejora y los porcentajes.
## Correr: godot --path . --disable-vsync res://tests/capture_phone.tscn -- --touch
## No guarda nada en settings.cfg: los cambios de Ajustes son solo en memoria.

const SEED := 7


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	AudioServer.set_bus_mute(0, true)
	Mobile.touch = true
	var win := get_tree().root
	win.content_scale_size = Mobile.BASE_SIZE
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	win.size = Vector2i(1440, 648)
	Settings.difficulty = "normal"
	Settings.travel_time_ms = 1500
	await _wait(0.3)

	var intro: Node = load("res://scenes/intro_scene.tscn").instantiate()
	intro.set("_done", true)   # que no cambie de escena por su cuenta
	add_child(intro)
	await _wait(1.6)
	await _shoot("phone_intro")
	intro.queue_free()

	var menu: Node = load("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	await _wait(0.4)
	(menu.get("_first") as Button).pressed.emit()   # primer toque: solo marca
	await _wait(0.2)
	await _shoot("phone_menu_marcado")
	menu.queue_free()

	Session.free_section = ""
	var free: Node = load("res://scenes/song_select.tscn").instantiate()
	add_child(free)
	await _wait(0.4)
	await _shoot("phone_libre_apartados")
	free.call("_show_section", "bosses")
	await _wait(0.4)
	await _shoot("phone_libre_jefes")
	free.call("_open_boss_choice", "techno", RoguePool.load_pool().find("coleccionista")["entry"])
	await _wait(0.3)
	await _shoot("phone_libre_jefe_eleccion")
	free.queue_free()

	var shop_run := RogueRun.create(RoguePool.load_pool(), SEED)
	shop_run.index = 1
	shop_run.money = 30
	shop_run.state = RogueRun.State.SHOP
	shop_run.roll_offers()
	Session.rogue_run = shop_run
	var shop: Node = load("res://scenes/rogue_shop.tscn").instantiate()
	add_child(shop)
	await _wait(0.4)
	(shop.get("_reroll_btn") as Button).grab_focus()
	await _wait(0.2)
	await _shoot("phone_tienda_recargar")
	shop.queue_free()

	var settings: Node = load("res://scenes/settings_scene.tscn").instantiate()
	add_child(settings)
	await _wait(0.3)
	settings.call("_on_tab_pressed", 1)
	await _wait(0.3)
	await _shoot("phone_ajustes_juego")
	settings.call("_on_tab_pressed", 2)
	await _wait(0.3)
	await _shoot("phone_ajustes_volumen")
	settings.queue_free()

	var run := RogueRun.create(RoguePool.load_pool(), SEED)
	run.slot_id = "metronomo"
	run.money = 25
	run.arrows = {3: {"id": "cristal", "songs_left": -1}}
	Session.rogue_run = run
	Session.rogue_prepared = run.prepare_song()
	var play: Control = load("res://scenes/play_scene.tscn").instantiate()
	add_child(play)
	await _wait(3.2)
	await _bot(play, 4.0)
	await _shoot("phone_partida")
	play._pm.stop()
	play.queue_free()

	# Jefe final: la precision empieza en 100 y baja con los fallos.
	run.index = RogueCatalog.SEQUENCE.size() - 1
	Session.rogue_prepared = run.prepare_song()
	var boss: Control = load("res://scenes/play_scene.tscn").instantiate()
	add_child(boss)
	await _wait(3.2)
	await _bot(boss, 2.0)
	for i in 6:
		boss._pm.judge_press(Lanes.COUNT - 1 if Settings.difficulty == "dificil" else 0, boss._pm.get_time_ms() + 9000.0)
	await _wait(0.3)
	await _shoot("phone_jefe_final")
	boss._pm.stop()
	boss.queue_free()
	Session.rogue_prepared = null

	# Juego Libre en modo Facil: 3 carriles.
	Settings.difficulty = "facil"
	Session.free_boss = ""
	Session.free_abilities = []
	Session.selected_song = RoguePool.load_pool().find("pequeno_trap")["entry"] as SongEntry
	var easy: Control = load("res://scenes/play_scene.tscn").instantiate()
	add_child(easy)
	await _wait(3.2)
	await _bot(easy, 3.0)
	await _shoot("phone_modo_facil")
	easy._pm.stop()
	easy.queue_free()

	# Notas Camufladas: se ven normales y grises a ratos.
	var run3 := RogueRun.create(RoguePool.load_pool(), SEED)
	run3.current_boss().abilities.assign(["camufladas"])
	Session.rogue_run = run3
	Session.rogue_prepared = run3.prepare_song()
	var camo: Control = load("res://scenes/play_scene.tscn").instantiate()
	add_child(camo)
	await _wait(3.2)
	await _bot(camo, 2.5)
	for want in [false, true]:
		var limit := Time.get_ticks_msec() + 15000
		while Time.get_ticks_msec() < limit and (PlayField.camouflaged_at(camo._pm.get_time_ms()) != want
				or _notes_on_screen(camo) < 2):
			await get_tree().process_frame
		print("camufladas %s: t=%.0f notas=%d activo=%s" % [want, camo._pm.get_time_ms(), _notes_on_screen(camo), camo._pm.is_active()])
		await _shoot("phone_camufladas_%s" % ("grises" if want else "normales"))
	camo._pm.stop()
	camo.queue_free()

	# iPhone: muesca / isla a los lados y barra de inicio abajo.
	Mobile.fake_safe_margins = Vector4(60, 0, 60, 24)
	Mobile.safe_margins = Mobile.fake_safe_margins
	Settings.difficulty = "dificil"
	var menu2: Control = load("res://scenes/main_menu.tscn").instantiate()
	add_child(menu2)
	Mobile.fit_to_safe_area(menu2)
	await _wait(0.4)
	await _shoot("phone_iphone_menu")
	menu2.queue_free()
	var run2 := RogueRun.create(RoguePool.load_pool(), SEED)
	Session.rogue_run = run2
	Session.rogue_prepared = run2.prepare_song()
	var ip: Control = load("res://scenes/play_scene.tscn").instantiate()
	add_child(ip)
	Mobile.fit_to_safe_area(ip)
	await _wait(3.2)
	await _bot(ip, 2.0)
	await _shoot("phone_iphone_partida")
	ip._pm.stop()
	ip.queue_free()
	Mobile.fake_safe_margins = null
	Mobile.safe_margins = Vector4.ZERO
	get_tree().quit()


## Notas pendientes que se ven cayendo ahora mismo.
func _notes_on_screen(scene: Control) -> int:
	var pm: PlaybackManager = scene._pm
	var t := pm.get_time_ms()
	var n := 0
	for lane in Lanes.COUNT:
		for pn: PlayNote in pm.lane_notes(lane):
			if pn.state == PlayNote.State.PENDING and pn.time_ms > t + 150 and pn.time_ms < t + pm.rules.travel_time_ms * 0.9:
				n += 1
	return n


## Toca las notas a su tiempo, sin senuelos, directamente en el manager.
func _bot(scene: Control, seconds: float) -> void:
	var pm: PlaybackManager = scene._pm
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame
		if not pm.is_active():
			continue
		var t := pm.get_time_ms()
		for lane in Lanes.COUNT:
			for pn: PlayNote in pm.lane_notes(lane):
				if pn.state == PlayNote.State.PENDING and not pn.note.decoy and pn.time_ms <= t:
					for i in pn.note.hits - pn.hits_done:
						pm.judge_press(lane, pn.time_ms)
				elif pn.state == PlayNote.State.HOLDING and pn.note.end_ms() <= t:
					pm.judge_release(lane, pn.note.end_ms())


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _shoot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var path := "res://tests/shot_%s.png" % shot_name
	var err := get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path(path))
	print("captura %s -> %s" % [path, error_string(err)])
