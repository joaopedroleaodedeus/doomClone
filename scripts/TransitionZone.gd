@tool
class_name TransitionZone
extends Node3D
# Zona de transicao de fase: uma area ESCURA e redimensionavel (boca de caverna / tunel
# que termina em escuridao total). Quanto mais fundo o jogador entra, mais a tela escurece;
# ao chegar em "transition_at" da profundidade a tela ja esta 100% preta e o LevelManager
# troca de fase sem fade (a nova fase abre com fade-in a partir do preto) => sem corte visivel.
#
# Convencao local: a origem do no fica no CHAO, no centro da face de ENTRADA. A zona vai de
# z = 0 (entrada, olhando para +Z, de onde o jogador vem) ate z = -size.z (fundo).
# Largura em X, altura em Y. Tudo (area, paredes, casca em degrade, neblina, particulas) e criado por codigo,
# por instancia, e reconstruido ao vivo no editor quando "size" muda.

const WALL_THICKNESS := 1.0     # espessura dos colisores (evita atravessar a 15 m/s)
const SHELL_INSET := 0.02       # casca levemente para dentro (vence z-fight com paredes)
const FOG_ALPHA_MIN := 0.04     # alpha da neblina na entrada (bem fraca)
const FOG_ALPHA_MAX := 0.3      # alpha da camada mais funda
const DARKEN_START_FRACTION := 0.3  # a tela so comeca a escurecer apos 30% de fade_length
const STONE_TEX_SCALE := 2.5    # metros por repeticao da textura de pedra
const EXIT_EASE_TIME := 0.35    # tempo para a escuridao sumir ao sair da zona

@export_group("Destino")
@export_file("*.tscn") var target_level: String = "":
	set(value):
		target_level = value
		_refresh_warnings()
@export var target_spawn_id: String = "inicio"
@export var show_intermission: bool = true

@export_group("Area")
@export var size: Vector3 = Vector3(4, 4.5, 10):
	set(value):
		size = value
		_rebuild()
		_refresh_warnings()
## Fracao da profundidade em que a fase muda (a escuridao chega a 100% exatamente ali).
@export_range(0.1, 0.95, 0.01) var transition_at: float = 0.75:
	set(value):
		transition_at = value
		_refresh_warnings()
## Expoente da escuridao da tela: pow((prof. - inicio) / (limite - inicio), curva), com
## inicio = fade_length * 0.3 (as paredes escurecem primeiro, depois a tela).
@export_range(0.2, 5.0, 0.05) var darkness_curve: float = 1.6
## Gera colisores finos (esquerda, direita, teto, piso e fundo; NAO a entrada).
@export var solid_walls: bool = true:
	set(value):
		solid_walls = value
		_rebuild()
@export var arm_delay: float = 0.5
@export var player_group: StringName = &"Player"

@export_group("Visual")
## Casca em degrade: paredes de pedra iluminadas na entrada que escurecem ate o preto
## total em "fade_length" metros (com luz, mas sem brilho especular).
@export var black_shell: bool = true:
	set(value):
		black_shell = value
		_rebuild()
## Metros, a partir da entrada, ate tudo ficar preto.
@export_range(1.0, 30.0, 0.1) var fade_length: float = 5.0:
	set(value):
		fade_length = value
		_rebuild()
## Brilho da pedra na entrada da zona (multiplica o albedo).
@export_range(0.0, 2.0, 0.05) var wall_brightness: float = 0.6:
	set(value):
		wall_brightness = value
		_rebuild()
## Quads pretos translucidos empilhados ao longo de fade_length (neblina que engrossa).
@export_range(0, 16, 1) var entry_fog_layers: int = 6:
	set(value):
		entry_fog_layers = value
		_rebuild()
## Largura (em metros) do degrade nas bordas das camadas de neblina.
@export_range(0.05, 4.0, 0.05) var fog_edge_softness: float = 0.9:
	set(value):
		fog_edge_softness = value
		_rebuild()
## Particulas de poeira/cinza claras flutuando nos primeiros metros (0 desliga).
@export_range(0, 200, 1) var dust_amount: int = 40:
	set(value):
		dust_amount = value
		_rebuild()
## Particulas de fumaca escura e bem transparente rente ao chao (0 desliga).
@export_range(0, 60, 1) var mist_amount: int = 12:
	set(value):
		mist_amount = value
		_rebuild()

@export_group("Transicao")
@export var fade_in_time: float = 0.8

var _ready_done := false
var _content: Node3D
var _area: Area3D
var _valid := false
var _armed := false
var _triggered := false
var _must_exit := false  # jogador ja estava dentro ao armar: so vale depois que sair
var _arm_left := 0.0
var _player: Node3D
var _dark_used := false

# cache compartilhado (criados uma vez; evita regerar o ruido a cada _rebuild)
static var _stone_tex: NoiseTexture2D
static var _soft_tex: GradientTexture2D


func _ready() -> void:
	_ready_done = true
	_rebuild()
	if Engine.is_editor_hint():
		set_physics_process(false)
		return
	_valid = not target_level.is_empty() and ResourceLoader.exists(target_level)
	if not _valid:
		push_error("TransitionZone '%s': target_level invalido ('%s'). Zona inerte." % [name, target_level])
		set_physics_process(false)
		return
	_arm_left = arm_delay


func _exit_tree() -> void:
	if Engine.is_editor_hint() or not _dark_used:
		return
	# recarregou a fase / morreu com o jogador dentro: nao deixa a tela escura para tras.
	# Durante uma troca de fase o proprio LevelManager zera a escuridao.
	if is_instance_valid(LevelManager) and not LevelManager.is_transitioning():
		LevelManager.set_darkness(0.0)


func _physics_process(delta: float) -> void:
	if not _armed:
		_arm_left -= delta
		if _arm_left > 0.0:
			return
		_armed = true
		# jogador ja dentro ao armar: so vale depois que sair e entrar de novo
		if _player != null and is_instance_valid(_player):
			_must_exit = true
		return
	if _triggered or _must_exit or _player == null:
		return
	if not is_instance_valid(_player):
		_player = null
		return
	if LevelManager.is_transitioning():
		return
	var depth := -to_local(_player.global_position).z
	var limit := maxf(size.z * transition_at, 0.01)
	if depth >= limit:
		_triggered = true
		_dark_used = true
		LevelManager.set_darkness(1.0)  # tela 100% preta no mesmo frame da troca
		LevelManager.change_level(target_level, target_spawn_id, show_intermission,
				0.0, fade_in_time)
		return
	# a tela so escurece depois que as paredes ja comecaram a sumir (start < limit)
	var start := clampf(fade_length * DARKEN_START_FRACTION, 0.0, limit - 0.01)
	var darkness := pow(clampf((depth - start) / (limit - start), 0.0, 1.0), darkness_curve)
	_dark_used = true
	LevelManager.set_darkness(darkness)


func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group(player_group):
		_player = body


func _on_body_exited(body: Node3D) -> void:
	if body != _player:
		return
	_player = null
	_must_exit = false
	if _triggered or not _valid:
		return
	if _dark_used and not LevelManager.is_transitioning():
		LevelManager.clear_darkness(EXIT_EASE_TIME)


func _refresh_warnings() -> void:
	if Engine.is_editor_hint() and is_inside_tree():
		update_configuration_warnings()


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if target_level.is_empty():
		warnings.append("Defina 'target_level' (a fase de destino). Sem isso a zona fica inerte.")
	elif not ResourceLoader.exists(target_level):
		warnings.append("O arquivo '%s' (target_level) nao existe." % target_level)
	if size.z * (1.0 - transition_at) < 1.0:
		warnings.append("Pouca folga entre 'transition_at' e o fundo (menos de 1 m): o jogador pode nao alcancar o ponto de troca. Aumente size.z ou reduza transition_at.")
	return warnings


# ---------------------------------------------------------------- construcao

func _rebuild() -> void:
	if not _ready_done:
		return
	if _content != null and is_instance_valid(_content):
		remove_child(_content)
		_content.queue_free()
	_area = null
	_player = null
	_content = Node3D.new()
	_content.name = "Gerado"  # sem owner: nunca e salvo na cena
	add_child(_content)

	var w := maxf(size.x, 0.5)
	var h := maxf(size.y, 0.5)
	var d := maxf(size.z, 0.5)
	_build_trigger(w, h, d)
	if solid_walls:
		_build_walls(w, h, d)
	if black_shell:
		_build_shell(w, h, d)
	_build_fog(w, h, d)
	_build_particles(w, h, d)


func _build_trigger(w: float, h: float, d: float) -> void:
	_area = Area3D.new()
	_area.name = "Gatilho"
	_area.collision_layer = 0
	_area.collision_mask = 1
	_area.monitorable = false
	_area.position = Vector3(0, h * 0.5, -d * 0.5)
	var box := BoxShape3D.new()
	box.size = Vector3(w, h, d)
	var shape := CollisionShape3D.new()
	shape.shape = box
	_area.add_child(shape)
	_content.add_child(_area)
	if not Engine.is_editor_hint():
		_area.body_entered.connect(_on_body_entered)
		_area.body_exited.connect(_on_body_exited)


func _build_walls(w: float, h: float, d: float) -> void:
	var t := WALL_THICKNESS
	var long_z := d + t
	var mid_z := -long_z * 0.5
	_add_wall("ParedeEsquerda", Vector3(-(w + t) * 0.5, h * 0.5, mid_z), Vector3(t, h + 2.0 * t, long_z))
	_add_wall("ParedeDireita", Vector3((w + t) * 0.5, h * 0.5, mid_z), Vector3(t, h + 2.0 * t, long_z))
	_add_wall("Teto", Vector3(0, h + t * 0.5, mid_z), Vector3(w, t, long_z))
	_add_wall("Piso", Vector3(0, -t * 0.5, mid_z), Vector3(w, t, long_z))
	_add_wall("Fundo", Vector3(0, h * 0.5, -d - t * 0.5), Vector3(w, h, t))


func _add_wall(wall_name: String, center: Vector3, box_size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.name = wall_name
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = center
	var box := BoxShape3D.new()
	box.size = box_size
	var shape := CollisionShape3D.new()
	shape.shape = box
	body.add_child(shape)
	_content.add_child(body)


func _build_shell(w: float, h: float, d: float) -> void:
	var e := SHELL_INSET
	var x := w * 0.5 - e
	var y0 := e
	var y1 := h - e
	var z1 := -d + e
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	# esquerda, direita, teto, piso e fundo (sem face frontal); normais apontam PARA DENTRO
	_add_quad(verts, norms, idx, Vector3.RIGHT, Vector3(-x, y0, 0), Vector3(-x, y1, 0), Vector3(-x, y1, z1), Vector3(-x, y0, z1))
	_add_quad(verts, norms, idx, Vector3.LEFT, Vector3(x, y0, 0), Vector3(x, y1, 0), Vector3(x, y1, z1), Vector3(x, y0, z1))
	_add_quad(verts, norms, idx, Vector3.DOWN, Vector3(-x, y1, 0), Vector3(x, y1, 0), Vector3(x, y1, z1), Vector3(-x, y1, z1))
	_add_quad(verts, norms, idx, Vector3.UP, Vector3(-x, y0, 0), Vector3(x, y0, 0), Vector3(x, y0, z1), Vector3(-x, y0, z1))
	_add_quad(verts, norms, idx, Vector3.BACK, Vector3(-x, y0, z1), Vector3(x, y0, z1), Vector3(x, y1, z1), Vector3(-x, y1, z1))

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var shader := Shader.new()
	shader.code = _shell_shader_code()
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("stone_tex", _get_stone_tex())
	mat.set_shader_parameter("fade_length", maxf(fade_length, 0.1))
	mat.set_shader_parameter("brightness", wall_brightness)
	mat.set_shader_parameter("tex_scale", STONE_TEX_SCALE)
	mesh.surface_set_material(0, mat)

	var mi := MeshInstance3D.new()
	mi.name = "CascaDegrade"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_content.add_child(mi)


# n = normal desejada (para dentro). A ordem dos vertices e ajustada para a face ficar
# "frontal" (no Godot, frontal = sentido horario visto de quem olha) do lado de dentro.
func _add_quad(verts: PackedVector3Array, norms: PackedVector3Array, idx: PackedInt32Array,
		n: Vector3, a: Vector3, b: Vector3, c: Vector3, e: Vector3) -> void:
	var base := verts.size()
	verts.append(a)
	verts.append(b)
	verts.append(c)
	verts.append(e)
	for k in 4:
		norms.append(n)
	if (b - a).cross(c - a).dot(n) > 0.0:
		idx.append_array(PackedInt32Array([base, base + 2, base + 1, base, base + 3, base + 2]))
	else:
		idx.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))


func _get_stone_tex() -> NoiseTexture2D:
	if _stone_tex == null:
		var noise := FastNoiseLite.new()
		noise.noise_type = FastNoiseLite.TYPE_CELLULAR
		noise.frequency = 0.03
		noise.seed = 7
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 1.0])
		g.colors = PackedColorArray([Color(0.18, 0.18, 0.18, 1), Color(0.85, 0.85, 0.85, 1)])
		var tex := NoiseTexture2D.new()
		tex.noise = noise
		tex.color_ramp = g
		tex.seamless = true
		tex.width = 256
		tex.height = 256
		_stone_tex = tex
	return _stone_tex


func _get_soft_tex() -> GradientTexture2D:
	if _soft_tex == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.6), Color(1, 1, 1, 0)])
		var tex := GradientTexture2D.new()
		tex.gradient = g
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(1.0, 0.5)
		tex.width = 64
		tex.height = 64
		_soft_tex = tex
	return _soft_tex


# Pedra (projecao triplanar pela normal) multiplicada por (1 - d), d = smoothstep(0, fade, prof.).
# Iluminada (tochas / lanterna acendem os primeiros metros), sem especular; alem de fade_length
# o albedo e 0 => preto mesmo com luz.
func _shell_shader_code() -> String:
	var lines := PackedStringArray([
		"shader_type spatial;",
		"render_mode cull_disabled;",
		"uniform sampler2D stone_tex : source_color, filter_linear_mipmap, repeat_enable;",
		"uniform float fade_length = 5.0;",
		"uniform float brightness = 0.6;",
		"uniform float tex_scale = 2.5;",
		"varying float v_depth;",
		"varying vec3 v_pos;",
		"varying vec3 v_nrm;",
		"void vertex() {",
		"	v_depth = -VERTEX.z;",
		"	v_pos = VERTEX;",
		"	v_nrm = abs(NORMAL);",
		"}",
		"void fragment() {",
		"	vec2 uv;",
		"	if (v_nrm.x > 0.5) {",
		"		uv = v_pos.zy;",
		"	} else if (v_nrm.y > 0.5) {",
		"		uv = v_pos.xz;",
		"	} else {",
		"		uv = v_pos.xy;",
		"	}",
		"	float tone = texture(stone_tex, uv / tex_scale).r;",
		"	float k = 1.0 - smoothstep(0.0, fade_length, v_depth);",
		"	ALBEDO = vec3(tone) * brightness * k;",
		"	ROUGHNESS = 1.0;",
		"	SPECULAR = 0.0;",
		"	METALLIC = 0.0;",
		"}",
	])
	return "\n".join(lines)


func _build_fog(w: float, h: float, d: float) -> void:
	var n := maxi(entry_fog_layers, 0)
	if n == 0:
		return
	var shader := Shader.new()
	shader.code = _fog_shader_code()
	var quad := QuadMesh.new()
	quad.size = Vector2(w, h)
	var soft := clampf(fog_edge_softness, 0.01, minf(w, h) * 0.5)
	var span := minf(maxf(fade_length, 0.1), d)  # a neblina engrossa ao longo de fade_length
	for i in n:
		var t := 0.0 if n == 1 else float(i) / float(n - 1)
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("fog_alpha", lerpf(FOG_ALPHA_MIN, FOG_ALPHA_MAX, t))
		mat.set_shader_parameter("quad_size", Vector2(w, h))
		mat.set_shader_parameter("edge_soft", soft)
		var mi := MeshInstance3D.new()
		mi.name = "Neblina%d" % (i + 1)
		mi.mesh = quad
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3(0, h * 0.5, -span * float(i + 1) / float(n))
		_content.add_child(mi)


# Quad preto, sem luz, translucido, com alpha caindo a zero nas 4 bordas (degrade em metros)
# e um pouco mais denso perto do chao (neblina rasteira).
func _fog_shader_code() -> String:
	var lines := PackedStringArray([
		"shader_type spatial;",
		"render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;",
		"uniform float fog_alpha = 0.2;",
		"uniform vec2 quad_size = vec2(4.0, 4.5);",
		"uniform float edge_soft = 0.9;",
		"void fragment() {",
		"	vec2 p = UV * quad_size;",
		"	vec2 e = min(p, quad_size - p);",
		"	float k = smoothstep(0.0, edge_soft, min(e.x, e.y));",
		"	ALBEDO = vec3(0.0);",
		"	ALPHA = fog_alpha * k * mix(0.7, 1.4, UV.y);",  # UV.y = 1 no chao
		"}",
	])
	return "\n".join(lines)


# Poeira clara (CPUParticles3D, sem luz) e, opcionalmente, fumaca escura rente ao chao.
func _build_particles(w: float, h: float, d: float) -> void:
	var span := minf(maxf(fade_length, 0.1) * 0.8, d)
	var half_w := maxf(w * 0.5 - 0.1, 0.1)
	if dust_amount > 0:
		var dust := _make_particles("Poeira", dust_amount, 6.0, 0.06, Color(0.82, 0.82, 0.82),
				0.7, true)
		dust.position = Vector3(0, h * 0.5, -span * 0.5)
		dust.emission_box_extents = Vector3(half_w, h * 0.5, span * 0.5)
		dust.initial_velocity_min = 0.04
		dust.initial_velocity_max = 0.15
		dust.scale_amount_min = 0.7
		dust.scale_amount_max = 1.3
		dust.radial_accel_min = -0.04
		dust.radial_accel_max = 0.04
		dust.tangential_accel_min = -0.08
		dust.tangential_accel_max = 0.08
		_content.add_child(dust)
	if mist_amount > 0:
		var mist := _make_particles("Fumaca", mist_amount, 8.0, 1.2, Color(0.0, 0.0, 0.0),
				0.12, false)
		mist.position = Vector3(0, 0.4, -span * 0.5)
		mist.emission_box_extents = Vector3(half_w, 0.4, span * 0.5)
		mist.initial_velocity_min = 0.03
		mist.initial_velocity_max = 0.1
		mist.scale_amount_min = 0.7
		mist.scale_amount_max = 1.5
		mist.tangential_accel_min = -0.03
		mist.tangential_accel_max = 0.03
		_content.add_child(mist)


func _make_particles(node_name: String, amount: int, life: float, quad_size: float,
		color: Color, peak_alpha: float, no_fog: bool) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = node_name
	p.amount = amount
	p.lifetime = life
	p.preprocess = life
	p.lifetime_randomness = 0.3
	p.local_coords = true
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.direction = Vector3(0, 0, -1)  # leve deriva para a escuridao
	p.spread = 70.0
	p.gravity = Vector3.ZERO

	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	ramp.colors = PackedColorArray([
		Color(color.r, color.g, color.b, 0.0),
		Color(color.r, color.g, color.b, peak_alpha),
		Color(color.r, color.g, color.b, 0.0)])
	p.color_ramp = ramp

	var quad := QuadMesh.new()
	quad.size = Vector2(quad_size, quad_size)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _get_soft_tex()
	mat.disable_fog = no_fog  # poeira clara nao e engolida pela neblina do ambiente
	quad.material = mat
	p.mesh = quad
	return p
