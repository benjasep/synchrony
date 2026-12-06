class_name CallReceivedCondition
extends EnemyCondition

## Tiene una llamada (un pulso, un apagón) más nueva que la última a la que acudió.

## Temas de creencia que cuentan como llamada.
@export var topics: Array[StringName] = [EnemyMemory.BELIEF_PULSE, EnemyMemory.BELIEF_BLACKOUT]
## Estado en el que acude a las llamadas.
@export var answer_state: StringName = &"Acudir"


## Devuelve [code]true[/code] si alguna llamada es más nueva que la última que atendió.
func is_met(brain: EnemyBrain) -> bool:
	if not brain.memory:
		return false
	var answering: AnswerCallState = brain.get_state(answer_state) as AnswerCallState
	var answered_usec: int = answering.get_answered_usec() if answering else 0
	for topic: StringName in topics:
		var belief: EnemyBelief = brain.memory.get_belief(topic)
		if belief and belief.updated_usec > answered_usec:
			return true
	return false
