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
	free.queue_free()

	var settings: Node = load("res://scenes/settings_scene.tscn").instantiate()
	add_child(settings)
	await _wait(0.3)
	settings.call("_on_tab_pressed", 1)
	await _wait(0.3)
	await _shoot("phone_ajustes_juego")
	settings.queue_free()

	var run := RogueRun.create(RoguePool.load_pool(), SEED)
	run.slot_id = "metronomo"
	run.arrows = {3: {"id": "cristal", "songs_left": -1}}
	Session.rogue_run = run
	Session.rogue_prepared = run.prepare_song()
	var play: Control = load("res://scenes/play_scene.tscn").instantiate()
	add_child(play)
	await _wait(3.2)
	await _bot(play, 4.0)
	await _shoot("phone_partida")
	play._rogue_hud.tap_upgrade()
	await _wait(0.2)
	await _shoot("phone_partida_mejora_armada")
	play._pm.stop()
	play.queue_free()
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
	get_tree().quit()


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
