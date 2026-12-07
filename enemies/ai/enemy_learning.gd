class_name EnemyLearning
extends Node

## Lecciones de un enemigo: las aprende en el servidor por lo que le pasa y nunca las olvida.

signal lesson_learned(lesson: Lesson)

## Lecciones que puede aprender.
@export var lessons: Array[Lesson] = []
## Lecciones que ya sabe al empezar.
@export var preloaded_lessons: Array[Lesson] = []
## Segundos entre revisiones de los disparadores.
@export var check_interval: float = 0.25
## Si imprime cada lección aprendida.
@export var debug_log: bool = false

@export_group("Nodos")
@export var enemy: Enemy
@export var brain: EnemyBrain

var _learned: Array[Lesson] = []
var _check_timer: float = 0.0


## Aprende las lecciones precargadas en el servidor.
func _ready() -> void:
	if not _is_server():
		return
	for lesson: Lesson in preloaded_lessons:
		learn(lesson)


## Revisa los disparadores cada [code]check_interval[/code], en el servidor.
func _physics_process(delta: float) -> void:
	if not _is_server() or not brain or not brain.active:
		return
	_check_timer -= delta
	if _check_timer > 0.0:
		return
	_check_timer = check_interval
	check_lessons()


## Aprende cada lección pendiente cuyo disparador se cumple ahora.
func check_lessons() -> void:
	for lesson: Lesson in lessons:
		if lesson and not has_learned(lesson) and lesson.trigger and lesson.trigger.is_met(brain):
			learn(lesson)


## Aprende [param lesson]: entrega sus transiciones al cerebro y aplica sus ajustes.
func learn(lesson: Lesson) -> void:
	if not lesson or has_learned(lesson):
		return
	_learned.append(lesson)
	if brain:
		brain.add_transitions(lesson.transitions)
	for effect: LessonEffect in lesson.effects:
		if effect:
			effect.apply(self)
	if debug_log:
		print("[%s] aprende %s" % [enemy.name if enemy else name, lesson.describe()])
	lesson_learned.emit(lesson)


## Devuelve [code]true[/code] si ya aprendió [param lesson].
func has_learned(lesson: Lesson) -> bool:
	return _learned.has(lesson)


## Devuelve [code]true[/code] si ya aprendió una lección con ese [param id].
func has_learned_id(id: StringName) -> bool:
	for lesson: Lesson in _learned:
		if lesson.id == id:
			return true
	return false


## Devuelve las lecciones aprendidas, en el orden en que las aprendió.
func get_learned() -> Array[Lesson]:
	return _learned.duplicate()


## Devuelve [code]true[/code] en el servidor o sin peer.
func _is_server() -> bool:
	return multiplayer.multiplayer_peer == null or multiplayer.is_server()
