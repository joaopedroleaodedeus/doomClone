extends Node # Music
# Autoload de musica de fundo. Um unico AudioStreamPlayer criado por codigo, que continua
# tocando entre trocas de cena e durante a pausa (process_mode = ALWAYS).

const NORMAL_VOLUME_DB := -8.0
const PAUSED_VOLUME_DB := -16.0  # volume abafado enquanto o jogo esta pausado
const DEPTH_DIM_DB := -18.0  # atenuacao extra maxima da TransitionZone (depth_dim = 1)

var _player: AudioStreamPlayer
var _dimmed := false
var _depth_dim := 0.0
var _dim_tween: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_player = AudioStreamPlayer.new()
	_player.name = "MusicPlayer"
	_player.volume_db = NORMAL_VOLUME_DB
	add_child(_player)
	# Loop: os .wav nao tem ponto de loop configurado no import, entao recomeca ao terminar.
	_player.finished.connect(_on_finished)


# Toca a faixa em loop. Se essa mesma faixa ja esta tocando, nao reinicia.
func play_track(stream: AudioStream) -> void:
	if stream == null:
		return
	if _player.stream == stream and _player.playing:
		return
	_player.stream = stream
	_player.play()


func stop() -> void:
	_player.stop()


# Abaixa (true) ou restaura (false) o volume; usado pelo menu de pausa.
func set_dimmed(dimmed: bool) -> void:
	_dimmed = dimmed
	_apply_volume()


# Atenuacao extra (0..1 -> ate DEPTH_DIM_DB) somada a da pausa; usada pela TransitionZone
# conforme o jogador entra no escuro. ramp > 0: transicao suave em segundos.
func set_depth_dim(f: float, ramp: float = 0.0) -> void:
	if _dim_tween != null and _dim_tween.is_valid():
		_dim_tween.kill()
	f = clampf(f, 0.0, 1.0)
	if ramp <= 0.0 or is_equal_approx(f, _depth_dim):
		_set_depth_dim_value(f)
		return
	_dim_tween = create_tween()
	_dim_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_dim_tween.tween_method(_set_depth_dim_value, _depth_dim, f, ramp)


func _set_depth_dim_value(f: float) -> void:
	_depth_dim = f
	_apply_volume()


func _apply_volume() -> void:
	var base := PAUSED_VOLUME_DB if _dimmed else NORMAL_VOLUME_DB
	_player.volume_db = base + DEPTH_DIM_DB * _depth_dim


func _on_finished() -> void:
	_player.play()
