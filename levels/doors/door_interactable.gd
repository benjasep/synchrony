class_name DoorInteractable
extends Interactable

## Lo que el jugador apunta en una [Door]: con E la abre o la cierra si no tiene llave, y con
## una ganzúa en la mano avisa de que se puede forzar.

var door: Door = null


## Mientras [param player] fuerza esta cerradura, E no hace nada.
func can_interact(player: Player) -> bool:
	if not super(player):
		return false
	var lockpick: Lockpick = player.inventory.active_item as Lockpick if player.inventory else null
	return not (lockpick and lockpick.session.active)


## Devuelve el aviso según el estado de la puerta y lo que empuña [param player].
func get_prompt(player: Player) -> String:
	if not door:
		return prompt
	if door.is_locked():
		if _holds_lockpick(player):
			return "{use_item} Forzar cerradura"
		return "Cerrada con llave"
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
