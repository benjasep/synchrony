class_name StalkPressedCondition
extends EnemyCondition

## La presa se le echa encima mientras acecha, después de haberle dejado sitio.


## Devuelve [code]true[/code] si el estado actual es un acecho y su presa se le echa encima.
func is_met(brain: EnemyBrain) -> bool:
	var stalk: StalkState = brain.current_state as StalkState
	return stalk != null and stalk.is_pressed()
