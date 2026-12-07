class_name TargetWithinCondition
extends EnemyCondition

## Percibe a su presa a cierta distancia o menos.

## Metros, en planta, a los que tiene que estar la presa.
@export var distance: float = 4.0


## Devuelve [code]true[/code] si percibe a su presa a [code]distance[/code] metros o menos.
func is_met(brain: EnemyBrain) -> bool:
	if not brain.memory or not brain.senses or not brain.enemy or not brain.memory.has_target():
		return false
	var prey: Player = brain.memory.get_target()
	if not brain.senses.can_perceive(prey):
		return false
	var offset: Vector3 = prey.global_position - brain.enemy.global_position
	offset.y = 0.0
	return offset.length() <= distance
