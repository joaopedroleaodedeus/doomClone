@tool
class_name SpawnPoint
extends Marker3D
# Ponto de chegada do jogador numa fase. O LevelManager procura o SpawnPoint cujo
# spawn_id e igual ao "target_spawn_id" da TransitionZone de origem. A seta (so no editor)
# mostra para onde o jogador vai olhar (-Z do no).

@export var spawn_id: String = "inicio"


func _ready() -> void:
	add_to_group("spawn_points")
	if Engine.is_editor_hint():
		_add_editor_arrow()


func _add_editor_arrow() -> void:
	if get_node_or_null("EditorArrow") != null:
		return
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.3
	cone.height = 0.9
	cone.radial_segments = 8
	cone.rings = 1
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1, 1, 1, 1)
	cone.material = mat
	var arrow := MeshInstance3D.new()
	arrow.name = "EditorArrow"
	arrow.mesh = cone
	# cone com a ponta (+Y) girada para -Z; sem owner => nunca e salvo na cena
	arrow.rotation_degrees = Vector3(-90, 0, 0)
	arrow.position = Vector3(0, 0, -0.7)
	add_child(arrow)
