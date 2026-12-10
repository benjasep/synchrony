class_name StalkState
extends EnemyState

## Acecho: ronda a su presa a cierta distancia y sigue su rastro cuando la pierde.

## Metros, en planta, a los que ronda a la presa.
@export var stalk_distance: float = 6.0
## Metros de holgura alrededor de [code]stalk_distance[/code] en los que se queda quieta.
@export var distance_tolerance: float = 1.0
## Velocidad, en m/s, a la que retrocede mirando a la presa cuando la tiene demasiado cerca.
@export var back_off_speed: float = 1.3
## Metros por debajo de la distancia a la que retrocede: si la presa los cruza después de haberle
## dejado sitio, se le está echando encima y carga en vez de retroceder otra vez.
@export var press_margin: float = 1.5
## Velocidad, en m/s, a la que la presa viene hacia ella demasiado cerca para echársele encima.
@export var press_speed: float = 0.8
## Segundos que la presa tiene que venir hacia ella demasiado cerca para echársele encima.
@export var press_time: float = 0.4
## Segundos entre órdenes de movimiento.
@export var move_interval: float = 0.25
## Segundos de antigüedad del rastro por debajo de los que corre en vez de andar.
@export var run_below_age: float = 3.0
## Metros, en planta, a la presa o al rastro por encima de los que corre aunque la pista sea vieja.
@export var run_beyond_distance: float = 10.0
## Segundos que sostiene el rastro sin acercarse a él.
@export var follow_patience: float = 4.0

var _move_left: float = 0.0
var _backing_off: bool = false
var _had_room: bool = false
var _pressed: bool = false
var _closing_time: float = 0.0
var _following: bool = false
var _progress: FollowProgress = FollowProgress.new()


## Se asegura una presa entre los jugadores que percibe.
func enter() -> void:
	_move_left = 0.0
	_backing_off = false
	_had_room = false
	_pressed = false
	_closing_time = 0.0
	_following = false
	var current: Player = memory.get_target()
	var current_seen: bool = current != null and senses.can_perceive(current)
	if not current_seen or not locomotion.can_reach(current.global_position):
		var perceived: Array[Player] = senses.get_perceived_players()
		var chosen: Player = brain.choose_target(_filter_reachable(perceived))
		if not chosen and not current_seen:
			chosen = brain.choose_target(perceived)
		if chosen:
			memory.set_target(chosen)
	_ensure_target()


## Deja de apartarse y de seguir el rastro.
func exit() -> void:
	_backing_off = false
	_following = false


## Mantiene la distancia a la presa mirándola o, si no la percibe, sigue su rastro.
func tick(delta: float) -> void:
	_ensure_target()
	var target: Player = memory.get_target()
	if not target:
		locomotion.stop()
		return
	var perceived: bool = senses.can_perceive(target)
	_note_pressure(target, perceived, delta)
	if _backing_off:
		if locomotion.is_moving:
			locomotion.set_look_point(target.global_position if perceived \
				else memory.last_seen_position)
			return
		_backing_off = false
	if not perceived:
		_follow_trail(delta)
		return
	_following = false
	var focus: Vector3 = target.global_position
	var distance: float = locomotion.get_flat_distance_to(focus)
	var close_enough: bool = distance <= stalk_distance + distance_tolerance
	var too_close: bool = distance < stalk_distance - distance_tolerance
	if _pressed or (close_enough and not too_close):
		locomotion.stop()
		locomotion.face_towards(focus, delta)
		return
	if not locomotion.is_moving:
		locomotion.face_towards(focus, delta)
	_move_left -= delta
	if _move_left > 0.0:
		return
	_move_left = move_interval
	if not close_enough:
		locomotion.move_to(focus, locomotion.run_speed if distance > run_beyond_distance \
			else locomotion.walk_speed)
		return
	_back_off_from(focus)


## Devuelve [code]true[/code] si está dentro de la holgura de acecho de su presa.
func is_holding_distance() -> bool:
	var target: Player = memory.get_target()
	if not target:
		return false
	return absf(locomotion.get_flat_distance_to(target.global_position) - stalk_distance) \
		<= distance_tolerance


## Devuelve [code]true[/code] mientras se aparta de la presa.
func is_backing_off() -> bool:
	return _backing_off


## Devuelve [code]true[/code] si la presa se le echa encima después de haberle dejado sitio.
func is_pressed() -> bool:
	return _pressed


## Devuelve [code]true[/code] mientras retrocede: deja de verla a propósito y sabe dónde la dejó.
func is_keeping_target() -> bool:
	return _backing_off


## Devuelve los metros a los que la presa, si se acerca más, se le echa encima.
func get_press_distance() -> float:
	return stalk_distance - distance_tolerance - press_margin


## Devuelve [code]true[/code] mientras sigue el rastro de la presa.
func is_following_trail() -> bool:
	return _following


## Va al sitio del rastro de la presa y lo sostiene mientras se acerca.
func _follow_trail(delta: float) -> void:
	var trail: EnemyBelief = memory.get_trail()
	var goal: Vector3 = memory.get_trail_goal() if trail else memory.last_seen_position
	var was_following: bool = _following
	_following = true
	if not was_following:
		_progress.patience = follow_patience
		_progress.reset()
	var arrived: bool = not locomotion.is_moving \
		and locomotion.get_flat_distance_to(goal) <= locomotion.arrive_distance * 2.0
	_move_left -= delta
	if not arrived and (not was_following or _move_left <= 0.0 or not locomotion.is_moving):
		_move_left = move_interval
		var age: float = trail.age if trail else INF
		var far: bool = locomotion.get_flat_distance_to(goal) > run_beyond_distance
		var speed: float = locomotion.run_speed if age < run_below_age or far \
			else locomotion.walk_speed
		locomotion.move_to(goal, speed)
	if trail and _progress.update(locomotion, goal, delta):
		memory.hold(EnemyMemory.BELIEF_TRAIL)


## Conserva la presa si sigue siendo válida o elige otra entre las que percibe.
func _ensure_target() -> void:
	var current: Player = memory.get_target()
	if current and TargetSelector.is_valid_prey(current):
		return
	if current and current.is_captured():
		return
	memory.set_target(brain.choose_target(senses.get_perceived_players()))


## Devuelve los jugadores de [param players] a los que llega su locomoción.
func _filter_reachable(players: Array[Player]) -> Array[Player]:
	var reachable: Array[Player] = []
	for player: Player in players:
		if locomotion.can_reach(player.global_position):
			reachable.append(player)
	return reachable


## Se aparta de [param focus] hasta [code]stalk_distance[/code].
func _back_off_from(focus: Vector3) -> void:
	var away: Vector3 = enemy.global_position - focus
	away.y = 0.0
	if away.length_squared() < 0.0001:
		away = -locomotion.get_facing()
	var spot: Vector3 = focus + away.normalized() * stalk_distance
	spot.y = enemy.global_position.y
	_backing_off = locomotion.back_away_to(spot, focus, back_off_speed)
	if not _backing_off:
		locomotion.stop()


## Apunta si [param target] se le echa encima: vuelve a meterse cerca después de haberle dejado
## sitio, o viene hacia ella demasiado cerca. Sin percibirla, nunca.
func _note_pressure(target: Player, perceived: bool, delta: float) -> void:
	if not perceived:
		_closing_time = 0.0
		_pressed = false
		return
	var distance: float = locomotion.get_flat_distance_to(target.global_position)
	var press: float = get_press_distance()
	if distance >= press:
		_had_room = true
	if distance < stalk_distance - distance_tolerance and _get_closing_speed(target) >= press_speed:
		_closing_time += delta
	else:
		_closing_time = 0.0
	_pressed = (_had_room and distance < press) or _closing_time >= press_time


## Devuelve los m/s a los que cree que [param target] viene hacia ella, por la velocidad de su rastro.
func _get_closing_speed(target: Player) -> float:
	var trail: EnemyBelief = memory.get_trail()
	if not trail or trail.subject != target:
		return 0.0
	var toward: Vector3 = enemy.global_position - target.global_position
	toward.y = 0.0
	if toward.length_squared() < 0.0001:
		return 0.0
	return trail.velocity.dot(toward.normalized())
