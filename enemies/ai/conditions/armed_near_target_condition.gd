class_name ArmedNearTargetCondition
extends EnemyCondition

## Algún jugador vivo y libre lleva un arma cerca de su presa, ella incluida.

## Metros, en planta, entre el arma y la presa.
@export var radius: float = 12.0
## Familia de equipo que cuenta como arma.
@export var tag: Statics.EquipmentTag = Statics.EquipmentTag.FIREARM


## Devuelve [code]true[/code] si algún jugador armado está a [code]radius[/code] de su presa.
func is_met(brain: EnemyBrain) -> bool:
	if not brain.memory or not brain.memory.has_target() or not PlayerSpawner.instance:
		return false
	var prey_point: Vector3 = get_prey_point(brain)
	for value: Variant in PlayerSpawner.instance.players.values():
		if not is_instance_valid(value):
			continue
		var player: Player = value as Player
		if not is_armed(player):
			continue
		var offset: Vector3 = player.global_position - prey_point
		offset.y = 0.0
		if offset.length() <= radius:
			return true
	return false


## Devuelve dónde cree que está su presa: donde la percibe, su rastro o donde la vio por última vez.
func get_prey_point(brain: EnemyBrain) -> Vector3:
	var prey: Player = brain.memory.get_target()
	if brain.senses and brain.senses.can_perceive(prey):
		return prey.global_position
	if brain.memory.has_trail():
		return brain.memory.get_trail().position
	return brain.memory.last_seen_position


## Devuelve [code]true[/code] si [param player] está vivo, libre y lleva un item de [code]tag[/code].
func is_armed(player: Player) -> bool:
	return is_instance_valid(player) and player.is_inside_tree() and player.health != null \
		and not player.health.is_dead and not player.is_captured() and player.inventory != null \
		and player.inventory.has_tag(tag)
