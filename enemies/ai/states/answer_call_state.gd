class_name AnswerCallState
extends EnemyState

## Acudir: va a la llamada más reciente, un pulso o un apagón. Se hunde y emerge en un anillo
## alrededor de ella si le sale más barato que ir flotando, y termina al llegar.

signal decided(sink: bool, float_time: float, sink_time: float)

enum Method {
	NONE,
	FLOAT,
	SINK,
}

## Temas de creencia que lo llaman.
@export var call_topics: Array[StringName] = [EnemyMemory.BELIEF_PULSE,
	EnemyMemory.BELIEF_BLACKOUT]
## Velocidad, en m/s, a la que flota hacia una llamada.
@export var float_speed: float = 1.8
## Metros de los radios interior y exterior del anillo de emergencia sin [EtherealAttunement].
@export var default_ring: Vector2 = Vector2(4.0, 9.0)
## Intentos de sorteo del punto de emergencia.
@export var emerge_attempts: int = 24
## Metros que puede apartarse un punto sorteado al llevarlo a la malla de los jugadores.
@export var emerge_snap_tolerance: float = 0.75
## Metros de altura que puede separarse el punto de emergencia de la llamada.
@export var emerge_max_height: float = 1.5
## Segundos entre órdenes mientras flota.
@export var move_interval: float = 0.25
@export var attunement: EtherealAttunement

var last_method: Method = Method.NONE
var last_float_time: float = 0.0
var last_sink_time: float = 0.0
var last_sink_blocked: bool = false
var last_redirected: bool = false

var _answered_usec: int = 0
var _call_usec: int = 0
var _call_topic: StringName = &""
var _center: Vector3 = Vector3.ZERO
var _ring_inner: float = 0.0
var _ring_outer: float = 0.0
var _emerge_point: Vector3 = Vector3.ZERO
var _has_emerge_point: bool = false
var _method: Method = Method.NONE
var _pending: bool = false
var _move_left: float = 0.0

var ethereal: EtherealLocomotion:
	get:
		return locomotion as EtherealLocomotion


## Suelta la presa y acude a la llamada más reciente; sin ninguna, termina.
func enter() -> void:
	memory.clear_target()
	_method = Method.NONE
	_pending = false
	_move_left = 0.0
	var latest: EnemyBelief = _pick_call()
	if not latest:
		finish()
		return
	_answer(latest)


## Atiende una llamada más nueva, o la deja para cuando termine de emerger, y espera a llegar.
func tick(delta: float) -> void:
	if is_finished:
		return
	var latest: EnemyBelief = _pick_call()
	if latest and latest.updated_usec > _call_usec:
		if _is_emerging():
			_pending = true
		else:
			_answer(latest)
			return
	match _method:
		Method.SINK:
			_tick_sinking(delta)
		Method.FLOAT:
			_tick_floating(delta)


## Devuelve los segundos que tarda flotando a [param speed] m/s hasta su anillo de [param radius] m.
static func get_float_time(distance: float, radius: float, speed: float) -> float:
	if speed <= 0.0:
		return INF
	return maxf(0.0, distance - radius) / speed


## Devuelve [code]true[/code] si hundirse le sale más barato que flotar.
static func prefers_sinking(float_time: float, sink_time: float) -> bool:
	return sink_time < float_time


## Devuelve el instante, en microsegundos, de la llamada más nueva que atendió.
func get_answered_usec() -> int:
	return _answered_usec


## Devuelve dónde se hizo la llamada que atiende.
func get_call_center() -> Vector3:
	return _center


## Devuelve el tema de la llamada que atiende.
func get_call_topic() -> StringName:
	return _call_topic


## Devuelve el radio interior del anillo de emergencia de la llamada que atiende.
func get_ring_inner() -> float:
	return _ring_inner


## Devuelve el radio exterior del anillo de emergencia de la llamada que atiende.
func get_ring_outer() -> float:
	return _ring_outer


## Devuelve [code]true[/code] si eligió un punto de emergencia para la llamada que atiende.
func has_emerge_point() -> bool:
	return _has_emerge_point


## Devuelve el punto de emergencia elegido.
func get_emerge_point() -> Vector3:
	return _emerge_point


## Devuelve cómo va a la llamada que atiende.
func get_method() -> Method:
	return _method


## Sortea un punto del anillo de [param center] sobre la malla de los jugadores y lejos de todos.
func pick_emerge_point(center: Vector3) -> Vector3:
	var players: Array[Vector3] = _get_living_player_positions()
	var inner: float = _ring_inner
	var outer: float = maxf(_ring_outer, _ring_inner)
	var best: Vector3 = center
	var best_clearance: float = -INF
	var fallback: Vector3 = center
	var fallback_clearance: float = -INF
	for i: int in maxi(emerge_attempts, 1):
		var angle: float = randf() * TAU
		var radius: float = sqrt(lerpf(inner * inner, outer * outer, randf()))
		var sample: Vector3 = center + Vector3(cos(angle), 0.0, sin(angle)) * radius
		var sample_clearance: float = _get_clearance(sample, players)
		if sample_clearance > fallback_clearance:
			fallback = sample
			fallback_clearance = sample_clearance
		var spot: Vector3 = locomotion.get_nearest_reachable_point(sample)
		var from_center: float = _flat(spot - center).length()
		if _flat(spot - sample).length() > emerge_snap_tolerance \
				or absf(spot.y - center.y) > emerge_max_height \
				or from_center < inner or from_center > outer:
			continue
		var clearance: float = _get_clearance(spot, players)
		if clearance > inner:
			return spot
		if clearance > best_clearance:
			best = spot
			best_clearance = clearance
	return best if best_clearance > -INF else fallback


## Atiende [param call_belief]: se hunde o flota hacia ella según lo que le salga más barato.
func _answer(call_belief: EnemyBelief) -> void:
	if _is_emerging():
		_pending = true
		_method = Method.SINK
		return
	_call_usec = call_belief.updated_usec
	_answered_usec = maxi(_answered_usec, call_belief.updated_usec)
	_call_topic = call_belief.topic
	_center = call_belief.position
	_refresh_ring()
	var walker: EtherealLocomotion = ethereal
	last_float_time = get_float_time(locomotion.get_flat_distance_to(_center), _ring_outer,
		float_speed)
	last_sink_time = walker.get_sink_duration() if walker else INF
	last_redirected = false
	last_sink_blocked = false
	if walker and walker.is_sinking():
		_emerge_point = pick_emerge_point(_center)
		_has_emerge_point = walker.sink_and_emerge(_emerge_point)
		_method = Method.SINK
		last_method = Method.SINK
		last_redirected = true
		decided.emit(true, last_float_time, last_sink_time)
		return
	if prefers_sinking(last_float_time, last_sink_time):
		if walker.can_sink():
			_emerge_point = pick_emerge_point(_center)
			if walker.sink_and_emerge(_emerge_point):
				_has_emerge_point = true
				_method = Method.SINK
				last_method = Method.SINK
				decided.emit(true, last_float_time, last_sink_time)
				return
		last_sink_blocked = true
	_has_emerge_point = false
	_method = Method.FLOAT
	last_method = Method.FLOAT
	_move_left = move_interval
	decided.emit(false, last_float_time, last_sink_time)
	if last_float_time <= 0.0:
		finish()
		return
	locomotion.move_to(_center, float_speed)


## Espera a terminar de emerger, mirando a la llamada, y atiende la que quedó pendiente.
func _tick_sinking(delta: float) -> void:
	var walker: EtherealLocomotion = ethereal
	if walker and walker.is_sinking():
		if walker.get_sink_phase() == EtherealLocomotion.SinkPhase.EMERGING:
			locomotion.face_towards(_center, delta)
		return
	if _pending:
		_pending = false
		var latest: EnemyBelief = _pick_call()
		if latest and latest.updated_usec > _call_usec:
			_answer(latest)
			return
	finish()


## Flota hacia la llamada y termina al entrar en su anillo; si flotaba porque no podía hundirse
## y ya puede, vuelve a decidir.
func _tick_floating(delta: float) -> void:
	if locomotion.get_flat_distance_to(_center) <= _ring_outer:
		finish()
		return
	_move_left -= delta
	if _move_left > 0.0 and locomotion.is_moving:
		return
	_move_left = move_interval
	var walker: EtherealLocomotion = ethereal
	if last_sink_blocked and walker and walker.can_sink():
		var latest: EnemyBelief = _pick_call()
		if latest:
			_answer(latest)
			return
	locomotion.move_to(_center, float_speed)


## Toma los radios del anillo de emergencia de la sintonía actual.
func _refresh_ring() -> void:
	if attunement:
		_ring_inner = attunement.get_inner_radius()
		_ring_outer = attunement.get_outer_radius()
		return
	_ring_inner = default_ring.x
	_ring_outer = maxf(default_ring.y, default_ring.x)


## Devuelve [code]true[/code] mientras emerge.
func _is_emerging() -> bool:
	var walker: EtherealLocomotion = ethereal
	return walker != null and walker.get_sink_phase() == EtherealLocomotion.SinkPhase.EMERGING


## Devuelve la llamada de [code]call_topics[/code] más reciente.
func _pick_call() -> EnemyBelief:
	var best: EnemyBelief = null
	for topic: StringName in call_topics:
		var belief: EnemyBelief = memory.get_belief(topic)
		if belief and (not best or belief.updated_usec > best.updated_usec):
			best = belief
	return best


## Devuelve la distancia en planta de [param point] al jugador más cercano.
func _get_clearance(point: Vector3, players: Array[Vector3]) -> float:
	var nearest: float = INF
	for player_position: Vector3 in players:
		nearest = minf(nearest, _flat(player_position - point).length())
	return nearest


## Devuelve la posición de cada jugador vivo.
func _get_living_player_positions() -> Array[Vector3]:
	var positions: Array[Vector3] = []
	if not PlayerSpawner.instance:
		return positions
	for value: Variant in PlayerSpawner.instance.players.values():
		if not is_instance_valid(value):
			continue
		var player: Player = value as Player
		if player and player.is_inside_tree() and player.health and not player.health.is_dead:
			positions.append(player.global_position)
	return positions


## Devuelve [param vector] sin componente vertical.
static func _flat(vector: Vector3) -> Vector3:
	return Vector3(vector.x, 0.0, vector.z)
