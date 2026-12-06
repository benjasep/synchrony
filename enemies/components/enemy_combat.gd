class_name EnemyCombat
extends Node

## API de ataque de un enemigo: dice si puede atacar a un jugador y lanza el que toca, el normal
## o el remate, sin saber qué ataques son. Reemite el [code]attack_resolved[/code] de los dos.

signal attack_resolved(target: Player, hit: bool, killed: bool)

@export var enemy: Enemy
@export var basic_attack: EnemyAttack
@export var finisher: EnemyAttack
## Vida por encima del daño del ataque normal con la que aún remata en vez de atacar.
@export var finisher_margin: float = 0.0


## Escucha la resolución de sus ataques.
func _ready() -> void:
	for attack_node: EnemyAttack in get_attacks():
		attack_node.attack_resolved.connect(_on_attack_resolved)


## Devuelve sus ataques: el normal y el remate, los que tenga.
func get_attacks() -> Array[EnemyAttack]:
	var attacks: Array[EnemyAttack] = []
	if basic_attack:
		attacks.append(basic_attack)
	if finisher and finisher != basic_attack:
		attacks.append(finisher)
	return attacks


## Devuelve [code]true[/code] si alguno de sus ataques está en curso.
func is_busy() -> bool:
	for attack_node: EnemyAttack in get_attacks():
		if attack_node.is_busy():
			return true
	return false


## Devuelve [code]true[/code] si un ataque en curso no deja moverse al enemigo.
func blocks_movement() -> bool:
	for attack_node: EnemyAttack in get_attacks():
		if attack_node.blocks_movement():
			return true
	return false


## Devuelve [code]true[/code] si a [param target] le toca el remate en vez del ataque normal.
func wants_finisher(target: Player) -> bool:
	if not finisher or not is_instance_valid(target) or not target.health:
		return false
	if not basic_attack:
		return true
	return target.health.current_health <= basic_attack.get_damage(target) + finisher_margin


## Devuelve [code]true[/code] si ahora puede lanzar contra [param target] el ataque que le toca.
func can_attack(target: Player) -> bool:
	if is_busy() or not is_instance_valid(target):
		return false
	if enemy and enemy.is_squeezing:
		return false
	if wants_finisher(target):
		return finisher.can_start(target)
	return basic_attack != null and basic_attack.can_start(target)


## Lanza contra [param target] el ataque que le toca; solo en el servidor.
func attack(target: Player) -> bool:
	if not multiplayer.is_server() or not can_attack(target):
		return false
	if wants_finisher(target):
		return finisher.start(target)
	return basic_attack.start(target)


## Reemite la resolución de uno de sus ataques.
func _on_attack_resolved(target: Player, hit: bool, killed: bool) -> void:
	attack_resolved.emit(target, hit, killed)
