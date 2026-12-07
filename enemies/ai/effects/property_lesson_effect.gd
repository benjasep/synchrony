class_name PropertyLessonEffect
extends LessonEffect

## Cambia propiedades de un nodo del enemigo.

## Nodo que ajusta, relativo a la raíz del enemigo.
@export var node: NodePath = NodePath("")
## Propiedades y los valores que toman.
@export var properties: Dictionary[StringName, Variant] = {}


## Fija cada propiedad en el nodo, avisando si el nodo o la propiedad no existen.
func apply(learning: EnemyLearning) -> void:
	var target: Node = learning.enemy.get_node_or_null(node) if learning.enemy else null
	if not target:
		push_warning("PropertyLessonEffect: no existe el nodo %s" % node)
		return
	for property: StringName in properties:
		if not property in target:
			push_warning("PropertyLessonEffect: %s no tiene la propiedad %s" % [target.name, property])
			continue
		target.set(property, properties[property])
