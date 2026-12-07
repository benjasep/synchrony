class_name EventCountCondition
extends EnemyCondition

## La suma de unos contadores de [EnemyMemory] llega a un mínimo.

## Contadores que suma.
@export var events: Array[StringName] = []
## Mínimo que tiene que alcanzar la suma.
@export var min_count: int = 1


## Devuelve [code]true[/code] si la suma de sus contadores llega a [code]min_count[/code].
func is_met(brain: EnemyBrain) -> bool:
	if not brain.memory:
		return false
	var total: int = 0
	for event: StringName in events:
		total += brain.memory.count(event)
	return total >= min_count
