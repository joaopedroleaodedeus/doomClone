extends OmniLight3D
class_name FlickerLight
# Tocha tremulante: varia a energia da luz a cada frame (so em runtime).

@export var base_energy: float = 2.0
@export var flicker_strength: float = 0.35  # 0 = fixa, 1 = oscila ate zero
@export var speed: float = 9.0

var _t := 0.0
var _seed := 0.0
var _noise := FastNoiseLite.new()


func _ready() -> void:
	if Engine.is_editor_hint():
		set_process(false)
		return
	_seed = randf() * 1000.0
	_noise.seed = randi()
	_noise.frequency = 1.0
	light_energy = base_energy


func _process(delta: float) -> void:
	_t += delta * speed
	var n := _noise.get_noise_2d(_t, _seed)  # -1..1
	var jitter := randf_range(-0.25, 0.25)  # tremida rapida por cima do ruido suave
	var k := 1.0 + (n + jitter) * flicker_strength
	light_energy = maxf(base_energy * k, 0.0)
