extends Control
# Creditos finais: texto subindo sobre fundo preto, estilo DOOM. Qualquer tecla / clique
# (depois de 1 s) ou o fim da rolagem volta ao menu inicial pelo LevelManager.

const MENU_MUSIC = preload("res://audio/music_menu.wav")
const FONT = preload("res://resources/fonts/Greengoth Expanded.ttf")

const SCROLL_SPEED := 70.0  # pixels por segundo
const INPUT_DELAY := 1.0
const END_HOLD := 3.5  # tempo parado na ultima linha antes de voltar ao menu

# [texto, tamanho da fonte, brilho (0-1)]; texto vazio = espaco
const LINES := [
	["DOOM CLONE", 84, 1.0],
	["", 30, 0.0],
	["VOCÊ ESCAPOU DA ESCURIDÃO", 40, 0.85],
	["", 90, 0.0],
	["— EQUIPE —", 44, 1.0],
	["", 20, 0.0],
	["João Pedro Fernandes", 34, 0.9],
	["Gustavo Bortolotto", 34, 0.9],
	["Gilberto Gonçalves", 34, 0.9],
	["Aurélio Antonio", 34, 0.9],
	["", 90, 0.0],
	["— FERRAMENTAS —", 44, 1.0],
	["", 20, 0.0],
	["Godot Engine 4.5", 34, 0.9],
	["Modular Cave Kit — Kenney (CC0)", 34, 0.9],
	["Fonte Greengoth", 34, 0.9],
	["", 120, 0.0],
	["OBRIGADO POR JOGAR", 60, 1.0],
]

@onready var _crawl: Control = $Crawl
@onready var _list: VBoxContainer = $Crawl/List
@onready var _ash: CPUParticles2D = $Ash

var _elapsed := 0.0
var _hold := 0.0
var _leaving := false


func _ready() -> void:
	get_tree().paused = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	Music.play_track(MENU_MUSIC)
	_build_lines()
	var vp := get_viewport_rect().size
	_list.position.y = vp.y  # comeca logo abaixo da tela
	# cinzas claras subindo devagar pelo fundo
	_ash.position = Vector2(vp.x * 0.5, vp.y + 10.0)
	_ash.emission_rect_extents = Vector2(vp.x * 0.5, 4.0)


func _build_lines() -> void:
	for entry in LINES:
		var l := Label.new()
		l.text = entry[0]
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.add_theme_font_override("font", FONT)
		l.add_theme_font_size_override("font_size", entry[1])
		var b: float = entry[2]
		l.add_theme_color_override("font_color", Color(b, b, b, 1))
		l.add_theme_color_override("font_outline_color", Color.BLACK)
		l.add_theme_constant_override("outline_size", 8)
		if entry[0] == "":
			l.custom_minimum_size = Vector2(0, entry[1])
		_list.add_child(l)


func _process(delta: float) -> void:
	_elapsed += delta
	if _leaving:
		return
	var vp_h := get_viewport_rect().size.y
	# para quando a ultima linha chega perto do centro da tela
	var stop_y := vp_h * 0.5 - _list.size.y + 60.0
	if _list.position.y > stop_y:
		_list.position.y -= SCROLL_SPEED * delta
	else:
		_hold += delta
		if _hold >= END_HOLD:
			_leave()


func _unhandled_input(event: InputEvent) -> void:
	if _leaving or _elapsed < INPUT_DELAY:
		return
	var pressed := false
	if event is InputEventKey and event.pressed and not event.echo:
		pressed = true
	elif event is InputEventMouseButton and event.pressed:
		pressed = true
	if pressed:
		get_viewport().set_input_as_handled()
		_leave()


func _leave() -> void:
	# Enquanto o LevelManager ainda faz o fade de entrada, ignora (senao _leaving
	# ficaria true sem a troca acontecer e os creditos travariam).
	if _leaving or LevelManager.is_transitioning():
		return
	_leaving = true
	LevelManager.go_to_main_menu()
