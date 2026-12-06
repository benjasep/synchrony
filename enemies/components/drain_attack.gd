class_name DrainAttack
extends EnemyAttack

## Drenaje del etéreo: un golpe lento que no lo frena y que, si al acabar el aviso el objetivo
## sigue vivo y al alcance, le quita [code]damage[/code]. Lanza el clip del [MeleeRig] del modelo
## si lo hay; sin él funciona solo por tiempo.

signal drain_started(target: Player)
signal drain_event(event: StringName, target: Player)
signal drain_resolved(target: Player, hit: bool)

## Vida que quita cada drenaje que conecta.
@export var damage: float = 25.0
## Segundos de aviso entre el inicio del drenaje y el daño.
@export var windup: float = 1.2
## Segundos desde el daño hasta poder volver a drenar.
@export var cooldown: float = 1.0

var _is_busy: bool = false
var _cooldown_left: float = 0.0
var _serial: int = 0
var _rig: MeleeRig = null
var _target: Player = null


## Toma los valores de partida del drenaje: corto alcance y sin frenar al enemigo.
func _init() -> void:
	reach = 1.8
	moves_while_attacking = true


## Cancela el drenaje si el enemigo se retira y se engancha al rig de su modelo, si lo hay.
func _ready() -> void:
	if not enemy:
		return
	enemy.retreated.connect(_cancel)
	if enemy.is_node_ready():
		_bind_rig()
	else:
		enemy.ready.connect(_bind_rig, CONNECT_ONE_SHOT)


## Descuenta el enfriamiento.
func _process(delta: float) -> void:
	if _cooldown_left > 0.0:
		_cooldown_left = maxf(_cooldown_left - delta, 0.0)


## Devuelve [code]true[/code] mientras dura el aviso, en el servidor.
func is_busy() -> bool:
	return _is_busy


## Devuelve [code]true[/code] si el modelo trae un [MeleeRig] utilizable.
func has_rig() -> bool:
	return _rig != null and _rig.is_valid()


## Devuelve los segundos que faltan para poder volver a drenar.
func get_cooldown_left() -> float:
	return _cooldown_left


## Devuelve [code]damage[/code].
func get_damage(_target_player: Player) -> float:
	return damage


## Devuelve [code]true[/code] si ahora podría empezar a drenar a [param target].
func can_start(target: Player) -> bool:
	if _is_busy or _cooldown_left > 0.0 or not enemy or enemy.is_retreated:
		return false
	return TargetSelector.is_valid_prey(target) and is_in_reach(target)


## Solo servidor: empieza a drenar a [param target], lo avisa a todos y lo resuelve tras el aviso.
func start(target: Player) -> bool:
	if not multiplayer.is_server() or not can_start(target):
		return false
	_is_busy = true
	_serial += 1
	_announce_drain.rpc(target.get_path())
	_resolve_after_windup(target, _serial)
	return true


## Avisa en todos los peers de que empieza un drenaje y lanza el clip si hay rig.
@rpc("authority", "call_local", "reliable")
func _announce_drain(target_path: NodePath) -> void:
	_target = get_node_or_null(target_path) as Player
	if has_rig():
		_rig.play()
	drain_started.emit(_target)


## Espera el aviso y, si el drenaje sigue vigente, quita la vida si el objetivo sigue al alcance.
func _resolve_after_windup(target: Player, serial: int) -> void:
	await get_tree().create_timer(windup, false).timeout
	if serial != _serial or not is_inside_tree():
		return
	_is_busy = false
	_cooldown_left = cooldown
	var hit: bool = not enemy.is_retreated and TargetSelector.is_valid_prey(target) \
		and is_in_reach(target)
	if hit:
		target.health.apply_damage(damage, enemy)
	var resolved: Player = target if is_instance_valid(target) else null
	var killed: bool = hit and target.health.is_dead
	drain_resolved.emit(resolved, hit)
	attack_resolved.emit(resolved, hit, killed)


## Se engancha al [MeleeRig] que [Enemy] encontró en su modelo.
func _bind_rig() -> void:
	_rig = enemy.melee_rig
	if not _rig:
		return
	_rig.event_reached.connect(_on_rig_event)
	_rig.finished.connect(_on_rig_finished)


## Reemite cada evento del clip como [code]drain_event[/code].
func _on_rig_event(event: StringName) -> void:
	drain_event.emit(event, _target if is_instance_valid(_target) else null)


## Olvida al objetivo al acabar el clip.
func _on_rig_finished() -> void:
	_target = null


## Corta el drenaje en curso sin quitar vida.
func _cancel() -> void:
	if _rig:
		_rig.stop()
	_target = null
	if not _is_busy:
		return
	_is_busy = false
	_serial += 1
