class_name PursueState
extends EnemyState

## Perseguir: va hacia su presa sin pararse y la ataca en cuanto la tiene al alcance, sin dejar de
## seguirla; termina cuando deja de percibirla y no tiene un ataque en curso.

signal attack_launched(target: Player)

## Si corre en vez de andar.
@export var run: bool = true
## Metros, en planta, a los que deja de acercarse a su presa.
@export var close_distance: float = 0.8
## Segundos entre órdenes de persecución.
@export var chase_interval: float = 0.1

var _chase_left: float = 0.0


## Se asegura una presa entre los jugadores que percibe y sale hacia ella; sin presa, termina.
func enter() -> void:
	_chase_left = 0.0
	_ensure_target()
	var target: Player = memory.get_target()
	if not target:
		finish()
		return
	_chase(target)


## Sigue a su presa, la ataca en cuanto puede y termina cuando la pierde.
func tick(delta: float) -> void:
	_ensure_target()
	var target: Player = memory.get_target()
	if not target or not senses.can_perceive(target):
		if target:
			_follow(memory.get_trail_goal() if memory.has_trail() else memory.last_seen_position)
		if not combat.is_busy():
			finish()
		return
	if combat.can_attack(target) and combat.attack(target):
		attack_launched.emit(target)
	_chase_left -= delta
	if _chase_left > 0.0 and locomotion.is_moving:
		return
	_chase_left = chase_interval
	_chase(target)


## Va hacia [param target] hasta quedar a [code]close_distance[/code].
func _chase(target: Player) -> void:
	_follow(target.global_position)


## Va hacia [param point] o se detiene si ya está a [code]close_distance[/code].
func _follow(point: Vector3) -> void:
	if locomotion.get_flat_distance_to(point) <= close_distance:
		locomotion.stop()
		return
	locomotion.move_to(point, locomotion.run_speed if run else locomotion.walk_speed)


## Conserva la presa si sigue siendo válida o elige otra entre las que percibe.
func _ensure_target() -> void:
	var current: Player = memory.get_target()
	if current and TargetSelector.is_valid_prey(current):
		return
	memory.set_target(brain.choose_target(senses.get_perceived_players()))
