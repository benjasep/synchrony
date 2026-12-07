class_name FarthestFromFirearmTargetSelector
extends ClosestTargetSelector

## Elige como presa al candidato más lejano de quien lleve un arma de fuego; quien la lleva cuenta
## como distancia 0. Si nadie lleva arma, el más cercano al enemigo.

const TIE_DISTANCE: float = 0.01

## Metros de ventaja, alejado del arma, que necesita otro candidato para quitarle la presa actual.
@export var switch_margin: float = 2.0


## Devuelve el candidato válido más lejano del arma, sin cambiar de presa por menos del margen.
func choose(brain: EnemyBrain, candidates: Array[Player]) -> Player:
	var carriers: Array[Player] = get_firearm_carriers(brain)
	if carriers.is_empty() or not brain.enemy:
		return super.choose(brain, candidates)
	var origin: Vector3 = brain.enemy.global_position
	var best: Player = null
	var best_distance: float = -INF
	var best_closeness: float = INF
	for candidate: Player in candidates:
		if not is_valid_prey(candidate):
			continue
		var distance: float = get_distance_to_firearm(candidate, carriers)
		var closeness: float = origin.distance_squared_to(candidate.global_position)
		var tied: bool = absf(distance - best_distance) <= TIE_DISTANCE
		if (distance > best_distance and not tied) or (tied and closeness < best_closeness):
			best = candidate
			best_distance = distance
			best_closeness = closeness
	var current: Player = brain.memory.get_target() if brain.memory else null
	if best and current and current != best and candidates.has(current) \
			and is_valid_prey(current) \
			and get_distance_to_firearm(current, carriers) + switch_margin >= best_distance:
		return current
	return best


## Devuelve los jugadores vivos que llevan un arma de fuego en el inventario.
static func get_firearm_carriers(brain: EnemyBrain) -> Array[Player]:
	var carriers: Array[Player] = []
	if not PlayerSpawner.instance or not brain.is_inside_tree():
		return carriers
	for value: Variant in PlayerSpawner.instance.players.values():
		if not is_instance_valid(value):
			continue
		var player: Player = value as Player
		if player and player.is_inside_tree() and player.health and not player.health.is_dead \
				and player.inventory and player.inventory.has_tag(Statics.EquipmentTag.FIREARM):
			carriers.append(player)
	return carriers


## Devuelve los metros, en planta, de [param player] al portador de arma más cercano; 0 si es él.
static func get_distance_to_firearm(player: Player, carriers: Array[Player]) -> float:
	var nearest: float = INF
	for carrier: Player in carriers:
		var offset: Vector3 = carrier.global_position - player.global_position
		nearest = minf(nearest, Vector2(offset.x, offset.z).length())
	return nearest
