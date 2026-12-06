class_name EnemyAttack
extends Node

## Base de los ataques de un enemigo: lo que [EnemyCombat] necesita para elegirlos y lanzarlos
## sin saber cuáles son. Cada uno se resuelve en el servidor y emite entonces, una sola vez,
## [code]attack_resolved[/code]: si hizo daño al objetivo y si lo mató.

signal attack_resolved(target: Player, hit: bool, killed: bool)

@export var enemy: Enemy
## Metros desde el origen del enemigo hasta los pies del objetivo.
@export var reach: float = 2.2
## Si el enemigo puede seguir moviéndose mientras el ataque está en curso.
@export var moves_while_attacking: bool = false


## Devuelve [code]true[/code] mientras el ataque está en curso.
func is_busy() -> bool:
	return false


## Devuelve [code]true[/code] si ahora mismo podría empezar contra [param _target].
func can_start(_target: Player) -> bool:
	return false


## Solo servidor: empieza el ataque contra [param _target] y devuelve si empezó.
func start(_target: Player) -> bool:
	return false


## Devuelve el daño que le haría a [param _target] si conectara.
func get_damage(_target: Player) -> float:
	return 0.0


## Devuelve [code]true[/code] si está en curso y no deja moverse al enemigo.
func blocks_movement() -> bool:
	return is_busy() and not moves_while_attacking


## Devuelve [code]true[/code] si [param target] está al alcance del enemigo.
func is_in_reach(target: Player) -> bool:
	return enemy != null and target != null \
		and enemy.global_position.distance_to(target.global_position) <= reach
