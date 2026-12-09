class_name PlayerHead
extends Equipment

## Cabeza de un jugador muerto. Es un [Equipment] más: se recoge con E (la recoge un
## [EquipmentPickup]), ocupa un hueco del inventario y, si quien la lleva muere, cae al suelo
## con el resto. Recuerda de quién es en [code]owner_peer_id[/code] a través de
## [code]get_state()[/code] / [code]set_state()[/code], que es lo que sobrevive a soltarla y
## recogerla. Para revivir, se entrega en una [ReviveStation].

## Id de peer del jugador al que pertenece (la clave de [code]PlayerSpawner.players[/code]).
@export var owner_peer_id: int = 0
## Nombre de sesión del jugador, solo para mostrar.
@export var owner_name: String = ""


## Fija el tag propio: no pasa por ninguna competencia de rol, cae al [code]fallback[/code] de
## [ProficiencyDatabase], que la deja usable para todos.
func _init() -> void:
	tag = Statics.EquipmentTag.REMAINS


## Devuelve de quién es, para que sobreviva a soltarla y recogerla.
func get_state() -> Dictionary:
	return {"owner_id": owner_peer_id, "owner_name": owner_name}


## Restaura de quién es y actualiza el nombre que se muestra.
## Recibe: [param state] — lo que devolvió [code]get_state()[/code].
func set_state(state: Dictionary) -> void:
	owner_peer_id = int(state.get("owner_id", 0))
	owner_name = String(state.get("owner_name", ""))
	if not owner_name.is_empty():
		display_name = "Cabeza de %s" % owner_name


## Devuelve el [Player] al que pertenece, o [code]null[/code] si ya no existe.
func get_owner_player() -> Player:
	if not PlayerSpawner.instance:
		return null
	return PlayerSpawner.instance.get_player(owner_peer_id)


## Devuelve [code]true[/code] si su dueño existe y está muerto, es decir, si tiene sentido revivirlo.
func is_revivable() -> bool:
	var target: Player = get_owner_player()
	return target != null and target.health != null and target.health.is_dead
