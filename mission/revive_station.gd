class_name ReviveStation
extends Interactable

## Baño químico: un jugador vivo que lleve la [PlayerHead] de un muerto la entrega aquí con E y
## ese jugador revive. Es un [Interactable], así que lo valida y lo ejecuta el servidor, igual
## que recoger un item. Necesita un [CollisionShape3D] hijo para que el rayo de interacción lo
## detecte. Los jugadores revividos reaparecen en [code]respawn_point[/code].

const GROUP: StringName = &"revive_station"

## Dónde reaparece quien revive; sin él, en la posición de la propia estación.
@export var respawn_point: Marker3D
## Vida con la que vuelve; 0 o menos = vida llena.
@export var revive_health: float = 0.0


## Se mete en el grupo [code]revive_station[/code], donde la busca [Player], y fija el prompt.
func _ready() -> void:
	super()
	add_to_group(GROUP)
	if prompt == "Interactuar":
		prompt = "Revivir"


## Devuelve el punto global donde reaparecen los revividos.
func get_respawn_position() -> Vector3:
	return respawn_point.global_position if respawn_point else global_position


## Comprueba si [param player] lleva la cabeza de alguien que siga muerto.
func can_interact(player: Player) -> bool:
	return super(player) and _find_head_index(player) != -1


## Solo servidor: gasta la cabeza del inventario de [param player] y revive a su dueño.
## Recibe: [param player] — quien entrega la cabeza.
func perform(player: Player) -> void:
	if not multiplayer.is_server():
		return
	var index: int = _find_head_index(player)
	if index == -1:
		return
	var head: PlayerHead = player.inventory.items[index] as PlayerHead
	var target: Player = head.get_owner_player()
	player.inventory.consume_item(index)
	target.health.revive(revive_health)
	interacted.emit(player)


## Devuelve el índice de la primera cabeza revivible del inventario de [param player], o
## [code]-1[/code] si no lleva ninguna.
func _find_head_index(player: Player) -> int:
	if not player or not player.inventory:
		return -1
	for i: int in player.inventory.items.size():
		var head: PlayerHead = player.inventory.items[i] as PlayerHead
		if head and head.is_revivable():
			return i
	return -1
