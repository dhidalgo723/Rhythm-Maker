extends Node

## Verifica los controles tactiles del movil:
##   1. TouchControls: columnas, varios dedos, botones por encima de carriles
##   2. partida: un dedo en una columna llega al PlaybackManager como su carril,
##      y el boton II pausa y reanuda
##   3. roguelike: el circulo de la mejora, con un toque, manda use_upgrade
##   4. grabacion: tocar un pad graba en su carril
##   5. calibracion: cualquier toque cuenta, Volver no
##   8. Ajustes > Volumen: los tres deslizadores llegan al audio
##   7. iPhone: la escena se encoge a la zona segura y el menu no tiene SALIR
##   6. Juego Libre > Jefes: la lista se arrastra con el dedo (sin entrar en un
##      jefe) y tiene barra a la derecha
## Correr: godot --headless --path . res://tests/smoke_touch.tscn

var _failed := false
## Acciones que han llegado: ["lane_0", true], ["lane_0", false]...
var _seen: Array = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	AudioServer.set_bus_mute(0, true)
	Mobile.touch = true
	Settings.difficulty = "dificil"   # las columnas de abajo son las 5
	# Headless arranca con una ventana de 64x64: los carriles no caben.
	get_tree().root.size = Mobile.BASE_SIZE
	await _wait()

	await _test_controls()
	await _test_play()
	await _test_upgrade()
	await _test_recording()
	await _test_calibration()
	await _test_scaled()
	await _test_slide()
	await _test_normal_mode()
	await _test_list_scroll()
	await _test_iphone()
	await _test_volume()

	print("SMOKE TEST %s" % ("FAIL" if _failed else "OK"))
	get_tree().quit(1 if _failed else 0)


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failed = true
		print("  FAIL: %s" % msg)
		push_error("FAIL: %s" % msg)


func _wait(frames: int = 3) -> void:
	for i in frames:
		await get_tree().process_frame


func _input(event: InputEvent) -> void:
	if event is InputEventAction:
		var a := event as InputEventAction
		_seen.append([String(a.action), a.pressed])


func _touch(index: int, pos: Vector2, pressed: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = index
	ev.position = pos
	ev.pressed = pressed
	Input.parse_input_event(ev)
	await _wait(1)


func _tap(index: int, pos: Vector2) -> void:
	await _touch(index, pos, true)
	await _touch(index, pos, false)


# --- 1 ---
func _test_controls() -> void:
	var tc := TouchControls.new()
	tc.columns = func() -> Array[float]: return [100.0, 200.0, 300.0, 400.0, 500.0]
	tc.top_y = 50.0
	add_child(tc)
	var btn := Button.new()
	btn.position = Vector2(560, 100)
	btn.size = Vector2(60, 40)
	add_child(btn)
	var presses := [0]
	tc.add_button(btn, func() -> void: presses[0] += 1)
	await _wait()

	# Posiciones de pantalla -> carril (id), segun Lanes.DISPLAY_ORDER.
	_check(tc.lane_at(Vector2(0, 300)) == Lanes.DISPLAY_ORDER[0], "el borde izquierdo es la primera columna")
	_check(tc.lane_at(Vector2(260, 300)) == Lanes.DISPLAY_ORDER[2], "x=260 cae en la columna del medio (espacio)")
	_check(tc.lane_at(Vector2(2000, 300)) == Lanes.DISPLAY_ORDER[4], "el borde derecho es la ultima columna")
	_check(tc.lane_at(Vector2(260, 20)) == -1, "por encima de top_y no hay carriles")

	_seen.clear()
	await _touch(0, Vector2(100, 300), true)
	await _touch(1, Vector2(130, 300), true)    # segundo dedo, mismo carril
	await _touch(2, Vector2(400, 300), true)
	await _touch(0, Vector2(100, 300), false)
	_check(tc.is_held(0), "con otro dedo encima, el carril izquierdo sigue pulsado")
	await _touch(1, Vector2(130, 300), false)
	await _touch(2, Vector2(400, 300), false)
	var expected := [["lane_0", true], ["lane_2", true], ["lane_0", false], ["lane_2", false]]
	_check(_seen == expected, "varios dedos: se esperaba %s y llego %s" % [str(expected), str(_seen)])

	_seen.clear()
	await _tap(0, Vector2(590, 120))
	_check(presses[0] == 1, "tocar el boton deberia pulsarlo (pulsado %d veces)" % presses[0])
	_check(_seen.is_empty(), "tocar un boton no deberia pulsar ningun carril (llego %s)" % str(_seen))

	tc.active = func() -> bool: return false
	_seen.clear()
	await _tap(0, Vector2(100, 300))
	_check(_seen.is_empty(), "inactivo, los dedos no deberian tocar carriles")

	tc.queue_free()
	btn.queue_free()
	await _wait()
	print("[controles] columnas, varios dedos, botones e inactivo")


# --- 2 ---
func _tone_entry() -> SongEntry:
	var e := SongEntry.new()
	e.slug = "tono"
	e.dir = ProjectSettings.globalize_path("res://tests")
	e.chart = Chart.new()
	e.chart.title = "tono"
	e.chart.song_path = "test_tone.wav"
	e.chart.add_note(60000, 2)
	return e


func _test_play() -> void:
	Session.rogue_prepared = null
	Session.free_abilities = []
	Session.selected_song = _tone_entry()
	var scene: Control = load("res://scenes/play_scene.tscn").instantiate()
	add_child(scene)
	await get_tree().create_timer(3.4).timeout
	_check(scene._touch != null, "en el movil la partida deberia tener controles tactiles")
	_check(scene._started, "la partida deberia haber empezado")

	var pressed: Array[int] = []
	var released: Array[int] = []
	scene._pm.lane_pressed.connect(func(l: int) -> void: pressed.append(l))
	scene._pm.lane_released.connect(func(l: int) -> void: released.append(l))
	var xs: Array[float] = scene._field.base_columns()
	var y: float = scene.size.y - 150.0
	for i in Lanes.COUNT:
		await _tap(0, Vector2(xs[i], y))
	_check(pressed == Lanes.DISPLAY_ORDER, "cada columna deberia ser su carril: %s" % str(pressed))
	_check(released == Lanes.DISPLAY_ORDER, "al levantar el dedo se suelta el carril: %s" % str(released))

	var pause: Button = scene._pause_btn
	await _tap(0, pause.get_global_rect().get_center())
	_check(scene._paused, "el boton II deberia pausar")
	await _tap(0, pause.get_global_rect().get_center())
	_check(not scene._paused, "otra vez II deberia reanudar")

	Mobile.press_escape()   # el gesto "atras" de Android
	await _wait(2)
	_check(scene._paused, "el gesto atras deberia pausar, como Esc")
	scene._set_paused(false)

	scene._pm.stop()
	scene.queue_free()
	get_tree().paused = false
	await _wait()
	print("[partida] columnas -> carriles; II y atras pausan")


# --- 3 ---
func _test_upgrade() -> void:
	var run := RogueRun.create(RoguePool.load_pool(), 7)
	run.slot_id = "pua"
	var prepared := run.prepare_song()
	_check(prepared != null, "deberia prepararse una cancion del roguelike")
	if prepared == null:
		return
	Session.rogue_run = run
	Session.rogue_prepared = prepared
	var scene: Control = load("res://scenes/play_scene.tscn").instantiate()
	add_child(scene)
	await get_tree().create_timer(3.4).timeout
	var circle: UpgradeCircle = scene._rogue_hud.upgrade_circle
	_check(circle != null and circle.icon != null, "con una mejora en la ranura, el circulo lleva su icono")
	if circle != null:
		var uses: int = scene._rogue.uses_left
		_seen.clear()
		await _tap(1, circle.get_global_rect().get_center())
		_check(["use_upgrade", true] in _seen, "un toque manda use_upgrade (llego %s)" % str(_seen))
		_check(scene._rogue.uses_left == uses - 1, "un toque gasta un uso")

	scene._pm.stop()
	scene.queue_free()
	Session.rogue_prepared = null
	Session.rogue_run = null
	await _wait()
	print("[roguelike] el circulo de la mejora se usa con un toque")


# --- 4 ---
func _test_recording() -> void:
	Session.recording_title = "tactil"
	Session.set_audio(ProjectSettings.globalize_path("res://tests/test_tone.wav"))
	var scene: Node = load("res://scenes/recording_scene.tscn").instantiate()
	add_child(scene)
	await get_tree().create_timer(3.3).timeout
	var lanes: Array[int] = []
	scene._rec.lane_pressed.connect(func(l: int) -> void: lanes.append(l))
	var lane: int = Lanes.DISPLAY_ORDER[0]
	await _tap(0, (scene._pads[lane] as Control).get_global_rect().get_center())
	_check(lanes == [lane], "tocar el primer pad deberia grabar en su carril (llego %s)" % str(lanes))
	scene._saved = true   # antes de parar: al parar se guardaria en la biblioteca
	scene._rec.stop()
	scene.queue_free()
	await _wait()
	print("[grabacion] tocar un pad graba en su carril")


# --- 5 ---
func _test_calibration() -> void:
	var scene: Node = load("res://scenes/calibration_scene.tscn").instantiate()
	add_child(scene)
	await _wait(4)
	scene._on_start()
	await _wait(2)
	_seen.clear()
	await _tap(0, Vector2(50, 50))
	_check(["calibrate_tap", true] in _seen, "midiendo, cualquier toque deberia contar (llego %s)" % str(_seen))
	scene._cal.stop()
	scene.queue_free()
	await _wait()
	print("[calibracion] cualquier toque cuenta")


# --- 7 ---
## Deslizar: el dedo suelta la columna que deja y pulsa la nueva, con la
## fuerza de "deslizando".
func _test_slide() -> void:
	var tc := TouchControls.new()
	tc.columns = func() -> Array[float]: return [100.0, 200.0, 300.0, 400.0, 500.0]
	add_child(tc)
	await _wait()
	var strengths: Array[float] = []
	var grab := func(ev: InputEvent) -> void:
		if ev is InputEventAction and ev.pressed:
			strengths.append((ev as InputEventAction).strength)
	_seen.clear()
	await _touch(0, Vector2(100, 300), true)
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	for x in [150.0, 210.0, 320.0]:
		drag.position = Vector2(x, 300)
		Input.parse_input_event(drag)
		await _wait(1)
	await _touch(0, Vector2(320, 300), false)
	var a := Lanes.ACTIONS
	var o := Lanes.DISPLAY_ORDER
	var expected := [[a[o[0]], true], [a[o[0]], false], [a[o[1]], true], [a[o[1]], false], [a[o[2]], true],
		[a[o[2]], false]]
	_check(_seen == expected, "deslizar: se esperaba %s y llego %s" % [str(expected), str(_seen)])
	_check(PlaybackManager.is_slide(_slide_event()), "una pulsacion al deslizar se reconoce como tal")
	tc.queue_free()
	await _wait()
	print("[deslizar] el dedo pulsa las columnas por las que pasa")


func _slide_event() -> InputEventAction:
	var ev := InputEventAction.new()
	ev.action = "lane_0"
	ev.pressed = true
	ev.strength = TouchControls.SLIDE_STRENGTH
	return ev


# --- 8 ---
## Modo Normal (sin espacio): 4 columnas en la partida.
func _test_normal_mode() -> void:
	Settings.difficulty = "normal"
	Session.rogue_prepared = null
	Session.free_abilities = []
	Session.free_boss = ""
	Session.selected_song = _tone_entry()
	var scene: Control = load("res://scenes/play_scene.tscn").instantiate()
	add_child(scene)
	await _wait(3)
	var cols: Array[float] = scene._field.base_columns()
	_check(cols.size() == 4, "modo Normal: 4 columnas (hay %d)" % cols.size())
	_check(not Lanes.SPACE in scene._touch.order, "modo Normal: sin columna de espacio")
	scene.queue_free()
	Settings.difficulty = "dificil"
	await _wait()
	print("[modos] Normal tiene 4 columnas")


# --- 6 ---
## Como en un movil: la pantalla tiene el doble de pixeles y la interfaz se
## escala. Los dedos llegan en pixeles de pantalla y deben caer igual.
func _test_scaled() -> void:
	var win := get_tree().root
	win.content_scale_size = Mobile.BASE_SIZE
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	win.size = Mobile.BASE_SIZE * 2
	await _wait()
	var tc := TouchControls.new()
	tc.columns = func() -> Array[float]: return [100.0, 200.0, 300.0, 400.0, 500.0]
	add_child(tc)
	await _wait()
	_seen.clear()
	await _tap(0, Vector2(400, 300) * 2.0)   # x=400 en la interfaz: cuarta columna
	var lane := Lanes.ACTIONS[Lanes.DISPLAY_ORDER[3]]
	_check(_seen == [[lane, true], [lane, false]],
		"escalado x2, x=800 en pantalla deberia ser %s (llego %s)" % [lane, str(_seen)])
	tc.queue_free()
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	win.size = Mobile.BASE_SIZE
	await _wait()
	print("[escalado] los toques caen en su columna con la interfaz escalada")


func _test_list_scroll() -> void:
	Settings.difficulty = "normal"
	Session.free_section = "bosses"
	var scene: Control = load("res://scenes/song_select.tscn").instantiate()
	add_child(scene)
	await _wait(5)
	var scroll: ScrollContainer = scene._scroll
	var list: VBoxContainer = scene._list
	var own := RoguePool.load_pool().own_combos()
	_check(list.get_child_count() == own.size(), "jefes: uno por jefe con cancion (%d de %d)" % [
		list.get_child_count(), own.size()])
	var started := [0]
	for b in list.get_children():
		_check(not "Sin conexi" in (b as Button).text, "jefes: no sale la cancion de prueba (%s)" % (b as Button).text)
		(b as Button).pressed.connect(func() -> void: started[0] += 1, CONNECT_DEFERRED)
		# Que un toque no cambie de escena durante la prueba.
		for c in (b as Button).pressed.get_connections():
			if c["callable"].get_method() == "_open_boss_choice":
				(b as Button).pressed.disconnect(c["callable"])
	var bar := scroll.get_v_scroll_bar()
	_check(bar.visible and bar.size.x >= 12.0, "jefes: barra de scroll visible a la derecha (%s)" % str(bar.size))
	_check(bar.get_global_rect().position.x > list.get_global_rect().end.x - 1.0, "jefes: la barra va a la derecha de la lista")

	# Relleno para que haya que desplazar seguro, sea cual sea la pantalla.
	for i in 8:
		var filler := Button.new()
		filler.custom_minimum_size = Vector2(0, 70)
		filler.pressed.connect(func() -> void: started[0] += 1)
		list.add_child(filler)
	await _wait(3)
	var p := (list.get_child(0) as Control).get_global_rect().get_center()
	await _touch(0, p, true)
	for i in 12:
		var d := InputEventScreenDrag.new()
		d.index = 0
		d.relative = Vector2(0, -20)
		d.velocity = Vector2(0, -600)
		p += d.relative
		d.position = p
		Input.parse_input_event(d)
		await _wait(1)
	await _touch(0, p, false)
	await _wait(3)
	_check(scroll.scroll_vertical > 0, "jefes: arrastrar hacia arriba baja la lista (%d)" % scroll.scroll_vertical)
	_check(started[0] == 0, "jefes: arrastrar no entra en ningun jefe")

	# Un toque sin arrastrar si pulsa el boton.
	await _wait(30)
	var target := Vector2.ZERO
	for c: Control in list.get_children():
		if scroll.get_global_rect().has_point(c.get_global_rect().get_center()):
			target = c.get_global_rect().get_center()
			break
	await _tap(0, target)
	await _wait(2)
	_check(started[0] == 1, "jefes: un toque sin arrastrar entra en el jefe (%d)" % started[0])
	scene.queue_free()
	Session.free_section = ""
	await _wait()
	print("[juego libre] lista de jefes con barra y arrastre")


func _test_iphone() -> void:
	var was_ios := Mobile.ios
	Mobile.fake_safe_margins = Vector4(60, 0, 50, 24)
	Mobile.ios = true
	var menu: Control = load("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	Mobile.apply_safe_area()
	Mobile.fit_to_safe_area(menu)
	await _wait(3)
	var view := get_viewport().get_visible_rect()
	var r := menu.get_global_rect()
	_check(is_equal_approx(r.position.x, 60.0) and is_equal_approx(r.end.x, view.size.x - 50.0)
		and is_equal_approx(r.end.y, view.size.y - 24.0), "iPhone: la escena cabe en la zona segura (%s)" % str(r))
	var salir := false
	var stack: Array[Node] = [menu]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Button and (n as Button).text == Lang.t("SALIR"):
			salir = true
		stack.append_array(n.get_children())
	_check(not salir, "iPhone: el menu no ensena SALIR")
	menu.queue_free()
	Mobile.fake_safe_margins = null
	Mobile.ios = was_ios
	Mobile.apply_safe_area()
	await _wait()
	print("[iphone] zona segura y sin SALIR")


func _test_volume() -> void:
	var saved := [Settings.master_volume, Settings.music_volume, Settings.menu_volume]
	var scene: Control = load("res://scenes/settings_scene.tscn").instantiate()
	add_child(scene)
	await _wait(3)
	scene._on_tab_pressed(scene.Tab.VOLUME)
	await _wait(2)
	var sliders: Dictionary = scene._volume_sliders
	_check(sliders.size() == 3, "Volumen: tres deslizadores (%d)" % sliders.size())
	(sliders["master_volume"] as HSlider).value = 50
	(sliders["music_volume"] as HSlider).value = 0
	(sliders["menu_volume"] as HSlider).value = 25
	_check(is_equal_approx(Settings.master_volume, 0.5), "Volumen General al 50 %%")
	_check(absf(AudioServer.get_bus_volume_db(0) - linear_to_db(0.5)) < 0.01, "el bus Master baja a la mitad")
	var music_bus := AudioServer.get_bus_index(SongClock.MUSIC_BUS)
	_check(AudioServer.get_bus_volume_db(music_bus) <= -79.0, "Musica al 0 %%: el bus de musica en silencio")
	_check(is_equal_approx(Settings.menu_volume, 0.25), "Musica de inicio al 25 %%")
	scene.queue_free()
	Settings.master_volume = saved[0]
	Settings.music_volume = saved[1]
	Settings.menu_volume = saved[2]
	Settings.apply_volumes()
	Settings.save_settings()
	await _wait()
	print("[ajustes] volumen general, musica y musica de inicio")
