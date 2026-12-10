class_name PlayerPerceivedCondition
extends EnemyCondition

## Percibe ahora a algún jugador que podría ser presa; si se pide, solo a los que alcanza.

## Si solo cuentan los jugadores a los que llega su locomoción, colándose solo si ya sabe.
@export var reachable_only: bool = false


## Devuelve [code]true[/code] si alguno de los jugadores que percibe puede ser presa.
func is_met(brain: EnemyBrain) -> bool:
	if not brain.senses:
		return false
	for player: Player in brain.senses.get_perceived_players():
		if not TargetSelector.is_valid_prey(player):
			continue
		if reachable_only and (not brain.locomotion \
				or not brain.locomotion.can_reach(player.global_position)):
			continue
		return true
	return false
