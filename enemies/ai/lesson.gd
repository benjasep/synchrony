class_name Lesson
extends Resource

## Algo que un enemigo aprende por lo que le pasa: cuándo, qué transiciones agrega y qué ajusta.

## Nombre corto de la lección.
@export var id: StringName = &""
## Condición que la enseña; sin ella solo se aprende precargada.
@export var trigger: EnemyCondition
## Transiciones que agrega a la gráfica del cerebro.
@export var transitions: Array[EnemyTransition] = []
## Ajustes que aplica al enemigo.
@export var effects: Array[LessonEffect] = []


## Devuelve un nombre para depurar.
func describe() -> String:
	if id != &"":
		return str(id)
	return resource_path.get_file().get_basename() if resource_path != "" else "lección"
