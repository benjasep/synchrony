class_name DamageFromOnePlayerCondition
extends EnemyCondition

## Un mismo jugador le ha hecho, en total, al menos [code]min_damage[/code] de daño.

## Daño total mínimo de un solo jugador.
@export var min_damage: float = 75.0


## Devuelve [code]true[/code] si algún jugador le hizo [code]min_damage[/code] o más.
func is_met(brain: EnemyBrain) -> bool:
	if not brain.memory:
		return false
	for damage: float in brain.memory.damage_by_player.values():
		if damage >= min_damage:
			return true
	return false
