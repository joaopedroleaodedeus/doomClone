
extends Node # SaveSystem

const SAVE_DIR = "DoomClone"
const SAVE_FILE = "savegame.txt"

var savePath: String


func _ready():
	var documentsPath = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	savePath = documentsPath.path_join(SAVE_DIR).path_join(SAVE_FILE)


# Retorna true se o save foi gravado com sucesso (usado pelo SavePoint).
func savegame() -> bool:
	var player = get_tree().get_first_node_in_group("Player")

	if player == null:
		push_error("SaveSystem: Jogador não encontrado no grupo Player.")
		return false

	# Cria o diretório caso não exista
	var directory = savePath.get_base_dir()
	var error = DirAccess.make_dir_recursive_absolute(directory)

	if error != OK and error != ERR_ALREADY_EXISTS:
		push_error("SaveSystem: Não foi possível criar o diretório.")
		return false

	# Atualiza a posição e a fase atual no Global
	Global.playerPosition = player.global_position
	var scene := get_tree().current_scene
	if scene != null and scene.scene_file_path != "":
		Global.currentLevel = scene.scene_file_path

	# Organiza os dados
	var saveData = {
		"life": Global.life,
		"ammo": Global.ammo,
		"enemyDeadDict": Global.get_dead_enemies(),
		"collectedPickups": Global.get_collected_pickups(),
		"keys": Global.get_keys(),
		"openedGates": Global.get_opened_gates(),
		"collectedKeyPickups": Global.get_collected_key_pickups(),
		"levelTime": Global.levelTime,
		"currentLevel": Global.currentLevel,
		"playerPosition": _vector3_to_array(Global.playerPosition)
	}

	# Abre o arquivo em modo de escrita (sobrescreve)
	var file = FileAccess.open(savePath, FileAccess.WRITE)

	if file == null:
		push_error("SaveSystem: Erro ao abrir arquivo para escrita.")
		return false

	file.store_string(JSON.stringify(saveData, "\t"))
	file.close()

	print("Save realizado com sucesso!")
	return true


# True se existe um arquivo de save (usado pelo botao "Continuar" do menu inicial).
func has_save() -> bool:
	return FileAccess.file_exists(savePath)


# Carrega o save e vai para a fase em que ele foi gravado (tecla C dentro do jogo).
func loadGame():
	if LevelManager.is_transitioning():
		return
	LevelManager.continue_game()


# Le o arquivo de save e preenche o Global (marca hasLoadedGame). Nao troca de cena:
# quem chama decide (reload da fase atual ou change_scene_to_file a partir do menu).
# Retorna true se o save foi lido com sucesso.
func read_save() -> bool:
	# Verifica se o arquivo existe
	if not FileAccess.file_exists(savePath):
		push_error("SaveSystem: Nenhum arquivo de save encontrado.")
		return false

	var file = FileAccess.open(savePath, FileAccess.READ)

	if file == null:
		push_error("SaveSystem: Erro ao abrir arquivo para leitura.")
		return false

	var content = file.get_as_text()
	file.close()

	# Converte o JSON
	var json = JSON.new()
	var error = json.parse(content)

	if error != OK:
		push_error("SaveSystem: Arquivo de save inválido.")
		return false

	var saveData = json.data

	if typeof(saveData) != TYPE_DICTIONARY:
		push_error("SaveSystem: Estrutura de save inválida.")
		return false

	# Recupera os dados no Global
	Global.life = int(saveData.get("life", Global.initialLife))
	Global.ammo = int(saveData.get("ammo", Global.initialAmmo))
	Global.set_dead_enemies(saveData.get("enemyDeadDict", {}))
	Global.set_collected_pickups(saveData.get("collectedPickups", {}))
	# saves antigos nao tem chaves/portoes: usa valores padrao
	Global.set_keys(saveData.get("keys", []))
	Global.set_opened_gates(saveData.get("openedGates", {}))
	Global.set_collected_key_pickups(saveData.get("collectedKeyPickups", {}))
	# saves antigos nao tem cronometro: comeca de 0
	Global.levelTime = float(saveData.get("levelTime", 0.0))
	# saves antigos nao tem a fase: assume a primeira
	Global.currentLevel = str(saveData.get("currentLevel", "res://scenes/levels/fase_01.tscn"))

	# Recupera a posição do jogador
	var positionData = saveData.get("playerPosition", [])

	if typeof(positionData) != TYPE_ARRAY or positionData.size() != 3:
		push_error("SaveSystem: Posição do jogador inválida.")
		return false

	Global.playerPosition = _array_to_vector3(positionData)

	Global.hasLoadedGame = true

	print("Save carregado com sucesso!")
	return true


func _vector3_to_array(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


func _array_to_vector3(values: Array) -> Vector3:
	return Vector3(
		float(values[0]),
		float(values[1]),
		float(values[2])
	)
