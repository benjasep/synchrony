class_name DoorInteractable
extends Interactable

## Lo que el jugador apunta en una [Door]: con E la abre o la cierra si no tiene llave, y con
## una ganzúa en la mano avisa de que se puede forzar.

const WORLD_COLLISION_LAYER: int = 1

var door: Door = null


## Mientras [param player] fuerza esta cerradura, E no hace nada.
func can_interact(player: Player) -> bool:
	if not super(player) or not door or not _is_aimed_at(player):
		return false
	var lockpick: Lockpick = player.inventory.active_item as Lockpick if player.inventory else null
	return not (lockpick and lockpick.session.active)


## Comprueba que el rayo llega a la hoja sin cruzar una pared.
func _is_aimed_at(player: Player) -> bool:
	if not player.interaction or not player.interaction.ray:
		return false
	var ray: RayCast3D = player.interaction.ray
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			ray.global_position, ray.to_global(ray.target_position),
			WORLD_COLLISION_LAYER | INTERACTION_LAYER)
	query.collide_with_areas = true
	return get_world_3d().direct_space_state.intersect_ray(query).get("collider") == self


## Devuelve el aviso según el estado de la puerta y lo que empuña [param player].
func get_prompt(player: Player) -> String:
	if not door:
		return prompt
	if door.is_locked():
		if _holds_lockpick(player):
			return "{use_item} Forzar cerradura"
		return "Cerrada con llave"
	if door.is_open() and door.is_doorway_occupied():
		return "Paso ocupado"
	return "{interact} Cerrar" if door.is_open() else "{interact} Abrir"


## Con llave suena trabada; sin llave la abre o la cierra. Solo en el servidor.
func perform(player: Player) -> void:
	super(player)
	if not door:
		return
	if door.is_locked():
		door.server_play(&"trabada")
		return
	door.server_try_set_open(not door.is_open())


## Devuelve [code]true[/code] si [param player] empuña una ganzúa.
func _holds_lockpick(player: Player) -> bool:
	if not player or not player.inventory or not player.inventory.active_item:
		return false
	return player.inventory.active_item.tag == Statics.EquipmentTag.LOCKPICK
