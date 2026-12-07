class_name LessonLearnedCondition
extends EnemyCondition

## El enemigo ya aprendió una lección.

## Nombre de la lección.
@export var lesson_id: StringName = &""


## Devuelve [code]true[/code] si su aprendizaje ya tiene la lección [code]lesson_id[/code].
func is_met(brain: EnemyBrain) -> bool:
	return brain.learning != null and brain.learning.has_learned_id(lesson_id)
