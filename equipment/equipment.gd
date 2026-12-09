class_name Equipment
extends Node3D

## Objeto que un jugador empuña, suelta y recoge (linterna, arma). No es una feature de rol:
## si muere su dueño otro lo recoge y el nivel no se bloquea. Nunca consulta
## [code]Statics.Role[/code]; declara su [code]tag[/code] y lee todo parámetro de manejo de su
## [ProficiencyProfile], no de constantes.

signal equipped(player: Player)
signal unequipped(player: Player)
signal used
## Carga restante (0..1) mientras el item está en mano. La base solo la declara: la emiten las
## subclases con estado ([Flashlight]) y la consume el HUD, que se conecta al item empuñado.
@warning_ignore("unused_signal")
signal charge_changed(ratio: float)

@export var tag: Statics.EquipmentTag = Statics.EquipmentTag.NONE
@export var display_name: String = ""
@export var icon: Texture2D
@export var model: Node3D
## Marcador hijo de [member model] en la parte que sujeta la mano. Su frente es -Z.
@export var grip: Marker3D
## El arma y la linterna siguen apuntando con la vista mientras la palma fija su posición.
@export var follows_aim: bool = false
## Widget del HUD que se muestra mientras el item está en la mano; vacío, ninguno.
@export var hud_scene: PackedScene

var wielder: Player = null
var proficiency: ProficiencyProfile = null
var _model_rest: Transform3D = Transform3D.IDENTITY
var _model_from_grip: Transform3D = Transform3D.IDENTITY
const GRAVITY: float = 9.8
var velocity_y: float = 0.0



## Comprueba si el rol de [param player] puede empuñar este item según su competencia.
## Devuelve: [code]false[/code] si no hay jugador, perfil o competencia, o si esta no es
## [code]usable[/code].
func can_be_equipped_by(player: Player) -> bool:
	if not player or not player.profile:
		return false
	var candidate: ProficiencyProfile = player.profile.get_proficiency(tag)
	return candidate != null and candidate.usable


## Empuña el item, muestra el modelo en la mano, aplica la competencia del portador y
## emite [code]equipped[/code]. Cada peer usa la capa visual correspondiente a su vista.
## [param player] lo empuña y [param play_sound] permite el sonido si cambia de portador.
## Devuelve: [code]false[/code], sin efectos, si [param player] no puede equiparlo.
func equip(player: Player, play_sound: bool = true) -> bool:
	if not can_be_equipped_by(player):
		return false
	var was_equipped: bool = wielder == player
	wielder = player
	proficiency = player.profile.get_proficiency(tag)
	if model:
		if not was_equipped:
			_model_rest = model.transform
		_model_from_grip = grip.transform.affine_inverse() if grip else _model_rest
		var layer: int = (Statics.VIEWMODEL_VISUAL_LAYER if player.is_local_player()
				else Statics.BODY_VISUAL_LAYER)
		Statics.force_visual_layer(model, layer)
		update_held_model()
	_on_equipped()
	if play_sound and not was_equipped:
		_play_equip_sound()
	equipped.emit(player)
	return true


## Deja de empuñar el item: llama a [code]_on_unequipped()[/code], oculta el modelo, olvida
## portador y competencia y emite [code]unequipped[/code] con el portador anterior. No hace
## nada si no estaba empuñado.
func unequip() -> void:
	if not wielder:
		return
	var previous: Player = wielder
	_on_unequipped()
	if model:
		model.hide()
		model.transform = _model_rest
	wielder = null
	proficiency = null
	unequipped.emit(previous)


## Mantiene el nodo de inventario en su ruta de RPC y actualiza solo el modelo.
func update_held_model() -> void:
	if not model or not wielder:
		return
	var local: bool = wielder.is_local_player()
	var separated: bool = wielder.capture != null and wielder.capture.has_remains()
	model.visible = not separated and (local or not wielder.body or wielder.body.visible)
	model.global_transform = _get_grip_transform() * _model_from_grip


func _get_grip_transform() -> Transform3D:
	var camera_grip: Transform3D = global_transform
	var cat: PlayerBody = wielder.player_body
	if wielder.is_local_player() or not cat:
		return camera_grip
	var hand: Transform3D = cat.get_item_grip_transform(camera_grip)
	if follows_aim:
		hand.basis = camera_grip.basis
	return hand


## Oculta el modelo sin desequipar el item; el inventario lo llama al añadirlo.
func stow() -> void:
	if model:
		model.hide()


## Devuelve [code]true[/code] si alguien empuña el item.
func is_equipped() -> bool:
	return wielder != null


## Indica si el rol del portador declara una competencia propia para este [code]tag[/code]
## en vez de caer al default "sin entrenamiento". Pensado para HUD y feedback.
## Devuelve: [code]false[/code] también si no hay portador.
func is_wielder_proficient() -> bool:
	if not wielder or not wielder.profile:
		return false
	for profile: ProficiencyProfile in wielder.profile.proficiencies:
		if profile and profile.tag == tag:
			return true
	return false


## Estado que debe sobrevivir a soltar y recoger el item (munición, batería). Las subclases
## con estado lo sobrescriben junto con [code]set_state()[/code].
## Devuelve: un diccionario serializable; vacío en la base.
func get_state() -> Dictionary:
	return {}


## Restaura el estado guardado con [code]get_state()[/code]; en la base no hace nada. Se llama
## después de entrar al árbol, porque el [code]_ready()[/code] del item lo reinicializa.
## Recibe: [param _state] — el diccionario que devolvió [code]get_state()[/code].
func set_state(_state: Dictionary) -> void:
	pass

func get_charge_ratio() -> float:
	return -1.0

## Datos que recibe el widget de [code]hud_scene[/code]; [code]null[/code] en la base.
func get_hud_data() -> Object:
	return null

## Poder disponible mientras este objeto está en mano, si lo tiene.
func get_ability() -> PlayerAbility:
	return null

## Acción principal (clic izquierdo). La base solo emite [code]used[/code]; las subclases la
## sobrescriben.
func use() -> void:
	used.emit()


## Acción secundaria (clic derecho). No hace nada en la base.
func alt_use() -> void:
	pass


## Gancho para subclases, llamado por [code]equip()[/code] con portador y competencia ya
## asignados y antes de emitir [code]equipped[/code].
func _on_equipped() -> void:
	pass


## Gancho para el sonido de empuñar. La recogida puede equipar el item con su propio sonido.
func _play_equip_sound() -> void:
	pass


## Gancho para subclases, llamado por [code]unequip()[/code] cuando el portador aún está
## asignado, para poder quitarle los modificadores que le aplicó el item.
func _on_unequipped() -> void:
	pass
	

func _physics_process(delta: float) -> void:
	# Aplicar gravedad
	velocity_y -= GRAVITY * delta
	position.y += velocity_y * delta
	# Límite: no bajar de 0
	if position.y <= 0.0:
		position.y = 0.0
		velocity_y = 0.0
