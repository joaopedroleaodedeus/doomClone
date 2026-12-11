extends Node # LevelManager
# Autoload: UNICO lugar que troca de fase. Faz fade para preto, tela simples de fase
# concluida (inimigos abatidos + "aperte o botao de tiro"), carregamento em thread da proxima fase,
# posicionamento do jogador no SpawnPoint e autosave. Roda com a arvore pausada
# (process_mode = ALWAYS e tweens com TWEEN_PAUSE_PROCESS).

const FIRST_LEVEL := "res://scenes/levels/fase_01.tscn"
const MAIN_MENU := "res://scenes/user interface/MainMenu.tscn"

const FONT = preload("res://resources/fonts/Greengoth Expanded.ttf")

const DEFAULT_FADE := 0.8
const MENU_FADE := 0.5
const LOAD_FRAME_CAP := 60  # frames esperando a nova cena virar current_scene
const CONFIRM_IGNORE_TIME := 0.4  # presses nos primeiros 0.4 s da tela de fase concluida sao ignorados

# Verdadeiro durante toda a troca de fase (TransitionZone / menu / continuar).
var _busy := false
# Verdadeiro entre o inicio da troca e o jogador estar posicionado no destino.
# O Player.gd le isso no _ready para nao zerar vida/municao.
var arriving := false
var pending_spawn_id := ""

var _layer: CanvasLayer
var _fade: ColorRect
var _dark_layer: CanvasLayer
var _dark_rect: ColorRect
var _dark_tween: Tween
var _inter: Control
var _title_label: Label
var _kills_label: Label
var _prompt_label: Label


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()


func is_transitioning() -> bool:
	return _busy


# Escuridao progressiva da TransitionZone: um retangulo preto SOB o HUD e o menu de pausa
# (CanvasLayer 0). Ignorada durante a troca de fase. Tambem abafa a musica (Music.set_depth_dim).
func set_darkness(a: float) -> void:
	if _busy:
		return
	_kill_dark_tween()
	_apply_darkness(a)
	Music.set_depth_dim(a)


# Faz a escuridao voltar a 0 suavemente (jogador saiu da zona sem trocar de fase).
func clear_darkness(time: float = 0.35) -> void:
	if _busy:
		return
	_kill_dark_tween()
	if time <= 0.0 or not _dark_rect.visible:
		_apply_darkness(0.0)
		Music.set_depth_dim(0.0)
		return
	_dark_tween = create_tween()
	_dark_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_dark_tween.tween_method(_apply_darkness, _dark_rect.color.a, 0.0, time)
	Music.set_depth_dim(0.0, time)


# ---------------------------------------------------------------- API publica

# Novo jogo vindo do menu: zera tudo e entra na primeira fase (sem intermissao,
# sem autosave para nao sobrescrever um save existente).
func start_new_game() -> void:
	if _busy:
		return
	Global.reset_all()
	await _change(FIRST_LEVEL, "", false, false, false, MENU_FADE, MENU_FADE)


# Continuar / tecla C: le o save e vai para a fase em que ele foi gravado.
# O posicionamento vem de Global.hasLoadedGame (Player._ready), como antes.
func continue_game() -> void:
	if _busy:
		return
	if not SaveSystem.read_save():
		return
	var path: String = Global.currentLevel
	if path.is_empty() or not ResourceLoader.exists(path):
		path = FIRST_LEVEL
	await _change(path, "", false, true, false, MENU_FADE, MENU_FADE)


func go_to_main_menu() -> void:
	if _busy:
		return
	get_tree().paused = false
	await _change(MAIN_MENU, "", false, false, false, MENU_FADE, MENU_FADE)


# Troca de fase (TransitionZone). spawn_id = SpawnPoint de destino (vazio = "inicio").
func change_level(path: String, spawn_id: String = "", show_intermission: bool = true,
		fade_out_time: float = DEFAULT_FADE, fade_in_time: float = DEFAULT_FADE) -> void:
	await _change(path, spawn_id, show_intermission, false, true, fade_out_time, fade_in_time)


# ---------------------------------------------------------------- nucleo

# from_save: a posicao/estado vem do save (nao aplica spawn, reset por fase nem autosave).
# autosave: grava o jogo depois de posicionar o jogador (so zonas de transicao).
func _change(path: String, spawn_id: String, show_inter: bool, from_save: bool,
		autosave: bool, fade_out: float, fade_in: float) -> void:
	if _busy:
		push_warning("LevelManager: troca de fase ja em andamento.")
		return
	if path.is_empty() or not ResourceLoader.exists(path):
		push_error("LevelManager: fase inexistente: '%s'" % path)
		_end_darkness(0.0)
		if from_save:
			Global.hasLoadedGame = false
		return
	_busy = true
	var tree := get_tree()
	tree.paused = true

	var old_scene := tree.current_scene
	var old_id := 0
	if old_scene != null:
		old_id = old_scene.get_instance_id()
	var do_inter := show_inter and old_scene != null \
			and tree.get_first_node_in_group("Player") != null
	# estatisticas ANTES de sair da fase
	var stats := {}
	if do_inter:
		stats = _compute_stats(old_scene)

	# Handoff sem corte: o fade principal (layer 100) assume exatamente o preto que ja esta na
	# tela (escuridao da zona, ou preto total se fade_out <= 0) ANTES de zerar a escuridao.
	var dark_a := _dark_rect.color.a if _dark_rect.visible else 0.0
	if dark_a > 0.0 or fade_out <= 0.0:
		_fade.visible = true
		_fade.color.a = 1.0 if fade_out <= 0.0 else dark_a
		_kill_dark_tween()
		_apply_darkness(0.0)

	# carrega em paralelo com o fade / intermissao
	ResourceLoader.load_threaded_request(path)
	await _fade_to(1.0, fade_out)

	var packed: PackedScene
	if do_inter:
		# tela estatica: espera a fase carregar E um NOVO aperto do botao de tiro
		_show_intermission(stats)
		packed = await _wait_loaded_and_confirm(path)
	else:
		packed = await _wait_loaded(path)
	if packed == null:
		push_error("LevelManager: falha ao carregar '%s'" % path)
		_hide_intermission()
		_end_darkness(fade_in)
		if from_save:
			Global.hasLoadedGame = false
		await _fade_to(0.0, fade_in)
		tree.paused = false
		_busy = false
		return

	# reset por fase: chaves e cronometro nao passam de fase (vida/municao sim)
	if not from_save and path != MAIN_MENU:
		Global.reset_keys_and_gates()
		Global.reset_level_time()
		Global.currentLevel = path
		arriving = true
		pending_spawn_id = spawn_id

	tree.change_scene_to_packed(packed)

	# espera a cena nova virar current_scene (a antiga e removida na hora)
	var frames := 0
	while frames < LOAD_FRAME_CAP:
		await tree.process_frame
		frames += 1
		var cs := tree.current_scene
		if cs != null and cs.get_instance_id() != old_id:
			break

	var player := tree.get_first_node_in_group("Player") as Node3D
	if not from_save and player != null:
		_place_player(player, pending_spawn_id)
	arriving = false
	pending_spawn_id = ""

	if not from_save and autosave and player != null:
		if SaveSystem.savegame():
			Global.show_message("Jogo salvo")

	_hide_intermission()
	if player == null:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_end_darkness(fade_in)
	await _fade_to(0.0, fade_in)
	# o aperto que confirmou a tela de fase concluida nao pode virar tiro na fase nova
	while Input.is_action_pressed("shoot"):
		await tree.process_frame
	tree.paused = false
	_busy = false


func _apply_darkness(a: float) -> void:
	a = clampf(a, 0.0, 1.0)
	_dark_rect.color.a = a
	_dark_rect.visible = a > 0.0


func _kill_dark_tween() -> void:
	if _dark_tween != null and _dark_tween.is_valid():
		_dark_tween.kill()
	_dark_tween = null


# Fim de TODO caminho de _change: escuridao em 0 e musica de volta ao normal.
func _end_darkness(music_ramp: float) -> void:
	_kill_dark_tween()
	_apply_darkness(0.0)
	Music.set_depth_dim(0.0, music_ramp)


func _wait_loaded(path: String) -> PackedScene:
	while true:
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			return ResourceLoader.load_threaded_get(path) as PackedScene
		if status == ResourceLoader.THREAD_LOAD_FAILED \
				or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			return null
		await get_tree().process_frame
	return null


func _place_player(player: Node3D, spawn_id: String) -> void:
	var wanted := spawn_id if spawn_id != "" else "inicio"
	var spawn: Node3D = null
	for n in get_tree().get_nodes_in_group("spawn_points"):
		if n is SpawnPoint and n.spawn_id == wanted:
			spawn = n
			break
	if spawn == null:
		# fase sem "inicio" (ex.: fase_01): o jogador fica onde a cena o colocou
		if spawn_id != "":
			push_warning("LevelManager: SpawnPoint '%s' nao encontrado; jogador fica onde esta." % spawn_id)
		return
	player.global_position = spawn.global_position
	player.rotation.y = spawn.global_rotation.y
	# evita um "passo" falso do Player por causa do salto de posicao
	player.set("_last_position", player.global_position)


# ---------------------------------------------------------------- estatisticas

func _compute_stats(scene: Node) -> Dictionary:
	var prefix := String(scene.name) + "-"
	var killed := 0
	for k in Global.enemyDeadDict.keys():
		if String(k).begins_with(prefix):
			killed += 1
	var alive := 0
	for z in get_tree().get_nodes_in_group("zombies"):
		if not is_instance_valid(z) or z.is_queued_for_deletion():
			continue
		var id = z.get("myName")
		if id == null or not Global.is_enemy_dead(String(id)):
			alive += 1
	return {
		"name": String(scene.name).to_upper(),
		"kills": killed,
		"total": killed + alive,
	}


# ---------------------------------------------------------------- UI

func _build_ui() -> void:
	# escuridao da TransitionZone: abaixo do HUD do Player (layer 1) e do PauseMenu (10)
	_dark_layer = CanvasLayer.new()
	_dark_layer.name = "DarknessLayer"
	_dark_layer.layer = 0
	add_child(_dark_layer)

	_dark_rect = ColorRect.new()
	_dark_rect.name = "Darkness"
	_dark_rect.color = Color(0, 0, 0, 0)
	_dark_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dark_rect.visible = false
	_dark_layer.add_child(_dark_rect)
	_dark_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_layer = CanvasLayer.new()
	_layer.name = "FadeLayer"
	_layer.layer = 100
	add_child(_layer)

	_fade = ColorRect.new()
	_fade.name = "Fade"
	_fade.color = Color(0, 0, 0, 0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.visible = false
	_layer.add_child(_fade)
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_inter = Control.new()
	_inter.name = "Intermission"
	_inter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_inter.visible = false
	_layer.add_child(_inter)
	_inter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_inter.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	center.add_child(box)

	_title_label = _make_label(64, "")
	box.add_child(_title_label)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 28)
	box.add_child(spacer)

	_kills_label = _make_label(44, "")
	box.add_child(_kills_label)

	# texto fixo no rodape da tela
	_prompt_label = _make_label(32, "Aperte o botão de tiro para continuar")
	_inter.add_child(_prompt_label)
	_prompt_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE,
			Control.PRESET_MODE_MINSIZE, 70)
	_prompt_label.grow_vertical = Control.GROW_DIRECTION_BEGIN


func _make_label(font_size: int, text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", FONT)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", Color.WHITE)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 8)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _fade_to(alpha: float, time: float) -> void:
	_fade.visible = true
	if time <= 0.0:
		_fade.color.a = alpha
	else:
		var tw := create_tween()
		tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		tw.tween_property(_fade, "color:a", alpha, time)
		await tw.finished
	if alpha <= 0.0:
		_fade.visible = false


func _show_intermission(stats: Dictionary) -> void:
	_title_label.text = "%s CONCLUÍDA" % stats["name"]
	_kills_label.text = "INIMIGOS ABATIDOS: %d / %d" % [stats["kills"], stats["total"]]
	_inter.visible = true


# Espera a fase carregar E o jogador apertar o tiro (ou ui_accept). So conta aperto NOVO
# (is_action_just_pressed) depois de CONFIRM_IGNORE_TIME; um aperto antes do fim do
# carregamento fica registrado. Retorna null se o carregamento falhar.
func _wait_loaded_and_confirm(path: String) -> PackedScene:
	var tree := get_tree()
	var elapsed := 0.0
	var confirmed := false
	var packed: PackedScene = null
	while true:
		await tree.process_frame
		elapsed += get_process_delta_time()
		if packed == null:
			var status := ResourceLoader.load_threaded_get_status(path)
			if status == ResourceLoader.THREAD_LOAD_LOADED:
				packed = ResourceLoader.load_threaded_get(path) as PackedScene
				if packed == null:
					return null
			elif status == ResourceLoader.THREAD_LOAD_FAILED \
					or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
				return null
		if elapsed >= CONFIRM_IGNORE_TIME and (Input.is_action_just_pressed("shoot") \
				or Input.is_action_just_pressed("ui_accept")):
			confirmed = true
		if confirmed and packed != null:
			return packed
	return null


func _hide_intermission() -> void:
	_inter.visible = false
