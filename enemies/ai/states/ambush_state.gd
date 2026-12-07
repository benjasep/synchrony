class_name AmbushState
extends EnemyState

## Emboscada: supone por dónde pasará su presa y espera cerca, escondida de la vista de todos los
## jugadores; si no tiene dónde esconderse se aparta de ellos y espera allí lo que dura la hipótesis,
## y cuando deja de creerla se aparta y termina.

signal phase_changed(phase: Phase)
signal site_chosen(site: Vector3)

enum Phase {
	GOING,
	WAITING,
	RELOCATING,
	GIVING_UP,
	ASIDE,
}

@export_group("Hipótesis")
## Segundos hacia delante a los que supone que habrá llegado su presa.
@export var hypothesis_horizon: float = 5.0
## Metros que, como mucho, adelanta la hipótesis sobre su presa.
@export var hypothesis_max_distance: float = 12.0
## Segundos que dura la hipótesis; nada la renueva.
@export var hypothesis_lifetime: float = 25.0
## Segundos entre actualizaciones de la hipótesis mientras percibe a su presa.
@export var hypothesis_refresh: float = 1.0

@export_group("Sitio")
## Metros, en planta, alrededor de la hipótesis en los que busca dónde esperar.
@export var site_radius: float = 10.0
## Metros entre anillos y entre muestras de la consulta.
@export var site_spacing: float = 1.5
## Metros, en planta, a los que tiene que quedar el sitio de cualquier jugador.
@export var min_player_distance: float = 5.0
## Metros sobre el suelo de los puntos de su cuerpo que tienen que quedar ocultos.
@export var hidden_heights: PackedFloat32Array = PackedFloat32Array([0.6, 1.5])
## Metros alrededor del camino predicho de la presa dentro de los que un sitio puntúa.
@export var path_radius: float = 6.0
## Peso de la consulta para los sitios cerca del camino predicho.
@export var path_weight: float = 1.0
## Peso de la consulta para los sitios cerca de la hipótesis.
@export var proximity_weight: float = 0.5
## Peso de la consulta contra los caminos que pasan a la vista de algún jugador.
@export var exposure_weight: float = 1.5
## Metros, en planta, a los que el camino hasta el sitio prefiere no acercarse a ningún jugador.
@export var route_clearance: float = 5.0
## Sitios alcanzables entre los que elige el de camino menos expuesto.
@export var site_choices: int = 4
## Metros de camino que, como mucho, puede costar llegar al sitio.
@export var max_path_length: float = 40.0
## Metros que se aparta el centro de la consulta de respaldo hacia el lado contrario a los
## jugadores.
@export var fallback_offset: float = 8.0
## Metros, en planta, de la consulta de respaldo.
@export var fallback_radius: float = 14.0
## Peso de la consulta de respaldo hacia el lado contrario a los jugadores.
@export var fallback_direction_weight: float = 1.0

@export_group("Espera")
## Metros, en planta, por encima de los cuales va corriendo al sitio.
@export var run_distance: float = 8.0
## Metros, en planta, a los que da por alcanzado el sitio o el punto al que se aparta.
@export var arrive_distance: float = 1.0
## Segundos seguidos que tienen que verla esperando para que cambie de sitio.
@export var seen_seconds: float = 1.5
## Segundos entre órdenes de movimiento hacia el sitio.
@export var move_interval: float = 0.5

@export_group("Retirada")
## Metros, en planta, a los que se aparta de todos los jugadores al rendirse.
@export var withdraw_distance: float = 14.0
## Segundos que, como mucho, dura la retirada.
@export var withdraw_timeout: float = 12.0
## Metros, en planta, alrededor de ella en los que busca adónde apartarse.
@export var withdraw_radius: float = 24.0
## Metros entre anillos y entre muestras de la consulta de retirada.
@export var withdraw_spacing: float = 2.0
## Peso de la consulta de retirada para los puntos ocultos de los jugadores.
@export var withdraw_hidden_weight: float = 0.5
## Peso de la consulta de retirada hacia el lado contrario a los jugadores.
@export var withdraw_direction_weight: float = 1.0
## Puntos de la consulta de retirada, de mejor a peor, a los que comprueba si llega.
@export var withdraw_reach_checks: int = 48
## Peso de la consulta de respaldo de la retirada para los puntos lejos de los jugadores.
@export var withdraw_far_weight: float = 1.0

@export_group("Nodos")
@export var watched: ObservedSense

var _phase: Phase = Phase.GOING
var _hypothesis: Vector3 = Vector3.ZERO
var _path_origin: Vector3 = Vector3.ZERO
var _site: Vector3 = Vector3.ZERO
var _has_site: bool = false
var _used_fallback: bool = false
var _tried_fallback: bool = false
var _abandoned: PackedVector3Array = PackedVector3Array()
var _relocations: int = 0
var _seen_mark: float = 0.0
var _refresh_left: float = 0.0
var _move_left: float = 0.0
var _last_query: SpotQuery = null
var _withdraw_point: Vector3 = Vector3.ZERO
var _has_withdraw_point: bool = false
var _withdraw_left: float = 0.0
var _waits_aside: bool = false


## Forma la hipótesis sobre su presa y elige dónde esperar; sin presa o sin sitio, se rinde.
func enter() -> void:
	_phase = Phase.GOING
	_has_site = false
	_used_fallback = false
	_tried_fallback = false
	_abandoned.clear()
	_relocations = 0
	_seen_mark = 0.0
	_refresh_left = hypothesis_refresh
	_move_left = 0.0
	_last_query = null
	_has_withdraw_point = false
	_withdraw_point = enemy.global_position
	_withdraw_left = 0.0
	_waits_aside = false
	var prey: Player = memory.get_target()
	if not TargetSelector.is_valid_prey(prey):
		_quit()
		return
	_form_hypothesis(prey)
	locomotion.blocked.connect(_on_blocked)
	if not _choose_site():
		_give_up()
		return
	phase_changed.emit(_phase)


## Deja de escuchar los atascos y olvida la hipótesis.
func exit() -> void:
	if locomotion.blocked.is_connected(_on_blocked):
		locomotion.blocked.disconnect(_on_blocked)
	memory.forget(EnemyMemory.BELIEF_AMBUSH)


## Se cambia de sitio si la ven esperando, sigue a su presa con la hipótesis, va al sitio o espera
## en él, y al rendirse se aparta.
func tick(delta: float) -> void:
	if is_finished:
		return
	var prey: Player = memory.get_target()
	if not TargetSelector.is_valid_prey(prey):
		_quit()
		return
	if _phase == Phase.ASIDE:
		_tick_aside(prey, delta)
		return
	if _phase == Phase.GIVING_UP:
		_tick_withdrawing(delta)
		return
	if _is_hypothesis_spent():
		_give_up()
		return
	if _check_seen():
		return
	_refresh_hypothesis(prey, delta)
	if is_finished or _phase == Phase.GIVING_UP:
		return
	if _phase == Phase.WAITING:
		_tick_waiting(prey, delta)
	else:
		_tick_going(delta)


## Devuelve la fase actual.
func get_phase() -> Phase:
	return _phase


## Devuelve el nombre de la fase actual.
func get_phase_name() -> String:
	return get_phase_label(_phase)


## Devuelve el nombre de [param phase].
static func get_phase_label(phase: Phase) -> String:
	match phase:
		Phase.WAITING:
			return "esperando"
		Phase.RELOCATING:
			return "reubicándose"
		Phase.GIVING_UP:
			return "rindiéndose"
		Phase.ASIDE:
			return "apartada"
	return "yendo"


## Devuelve dónde cree que pasará su presa.
func get_hypothesis() -> Vector3:
	return _hypothesis


## Devuelve desde dónde predijo el camino de su presa hasta la hipótesis.
func get_path_origin() -> Vector3:
	return _path_origin


## Devuelve [code]true[/code] si tiene un sitio en el que esperar.
func has_site() -> bool:
	return _has_site


## Devuelve el sitio en el que espera o al que va.
func get_site() -> Vector3:
	return _site


## Devuelve una copia de los sitios que dejó porque la vieron o no llegaba.
func get_abandoned_sites() -> PackedVector3Array:
	return _abandoned.duplicate()


## Devuelve cuántas veces se cambió de sitio porque la vieron.
func get_relocations() -> int:
	return _relocations


## Devuelve [code]true[/code] si el sitio actual salió de la consulta de respaldo.
func used_fallback() -> bool:
	return _used_fallback


## Devuelve [code]true[/code] si la última elección tuvo que probar la consulta de respaldo.
func tried_fallback() -> bool:
	return _tried_fallback


## Devuelve la última consulta de sitios que lanzó, o [code]null[/code].
func get_last_query() -> SpotQuery:
	return _last_query


## Devuelve [code]true[/code] si al rendirse eligió adónde apartarse.
func has_withdraw_point() -> bool:
	return _has_withdraw_point


## Devuelve adónde se aparta al rendirse.
func get_withdraw_point() -> Vector3:
	return _withdraw_point


## Devuelve los segundos seguidos que la ven desde que espera en su sitio; 0 si no espera o nadie
## la ve.
func get_seen_seconds() -> float:
	if _phase != Phase.WAITING:
		return 0.0
	return maxf(_get_observed_seconds() - _seen_mark, 0.0)


## Devuelve los observadores de los ojos de los jugadores que pueden mirar ahora.
func collect_eyes() -> Array[Observer]:
	if watched:
		return watched.collect_observers()
	var none: Array[Observer] = []
	return none


## Supone dónde estará su presa siguiendo su rastro y lo guarda como creencia que no se renueva.
func _form_hypothesis(prey: Player) -> void:
	var trail: EnemyBelief = memory.get_trail()
	if trail:
		_path_origin = trail.position
		_hypothesis = memory.project_belief(trail, hypothesis_horizon, hypothesis_max_distance)
	else:
		_path_origin = prey.global_position
		_hypothesis = locomotion.get_nearest_reachable_point(prey.global_position)
	var source: EnemyBelief.Source = trail.source if trail else EnemyBelief.Source.SIGHT
	var belief: EnemyBelief = memory.remember(EnemyMemory.BELIEF_AMBUSH, _hypothesis, source, 1.0,
		hypothesis_lifetime, prey)
	belief.renewable = false


## Mientras percibe a su presa, mueve la hipótesis y busca otro sitio si el suyo quedó lejos.
func _refresh_hypothesis(prey: Player, delta: float) -> void:
	_refresh_left -= delta
	if _refresh_left > 0.0 or not senses.can_perceive(prey):
		return
	_refresh_left = hypothesis_refresh
	var trail: EnemyBelief = memory.get_trail()
	if not trail:
		return
	_path_origin = trail.position
	_hypothesis = memory.project_belief(trail, hypothesis_horizon, hypothesis_max_distance)
	memory.relocate(EnemyMemory.BELIEF_AMBUSH, _hypothesis, Vector3.ZERO)
	if _has_site and _flat(_site - _hypothesis).length() <= site_radius:
		return
	if _choose_site():
		_set_phase(Phase.RELOCATING)
	else:
		_give_up()


## Si la ven [code]seen_seconds[/code] seguidos mientras espera, deja su sitio y busca otro.
func _check_seen() -> bool:
	if _phase != Phase.WAITING:
		return false
	var observed: float = _get_observed_seconds()
	if observed <= 0.0:
		_seen_mark = 0.0
		return false
	if observed - _seen_mark < seen_seconds:
		return false
	_relocations += 1
	if _has_site:
		_abandoned.append(_site)
	if _choose_site():
		_set_phase(Phase.RELOCATING)
	else:
		_give_up()
	return true


## Va hacia el sitio, corriendo si está lejos, y al llegar se queda esperando.
func _tick_going(delta: float) -> void:
	if not _has_site:
		_give_up()
		return
	var distance: float = locomotion.get_flat_distance_to(_site)
	if distance <= arrive_distance:
		locomotion.stop()
		_seen_mark = _get_observed_seconds()
		_set_phase(Phase.WAITING)
		return
	_move_left -= delta
	if _move_left > 0.0 and locomotion.is_moving:
		return
	_move_left = move_interval
	var speed: float = locomotion.run_speed if distance > run_distance else locomotion.walk_speed
	if locomotion.move_to(_site, speed):
		return
	_abandoned.append(_site)
	if not _choose_site():
		_give_up()


## Espera quieta mirando a su presa si la percibe o, si no, a la hipótesis.
func _tick_waiting(prey: Player, delta: float) -> void:
	if locomotion.get_flat_distance_to(_site) > arrive_distance * 2.0:
		_set_phase(Phase.GOING)
		return
	var focus: Vector3 = prey.global_position if senses.can_perceive(prey) else _hypothesis
	locomotion.face_towards(focus, delta)


## Elige dónde esperar: oculto de todos cerca de la hipótesis o, si no hay, más lejos y del lado
## contrario a los jugadores; solo si no hay ninguno así deja que el camino pase cerca de ellos.
func _choose_site() -> bool:
	var eyes: Array[Observer] = collect_eyes()
	_tried_fallback = false
	_used_fallback = false
	var results: Array[SpotQuery.Candidate] = _search_sites(eyes, route_clearance)
	if results.is_empty() and route_clearance > 0.0:
		results = _search_sites(eyes, 0.0)
	if results.is_empty():
		_has_site = false
		return false
	_site = results[0].position
	_has_site = true
	_move_left = 0.0
	site_chosen.emit(_site)
	return true


## Busca sitio cerca de la hipótesis y, si no hay, en el respaldo, con caminos que guardan
## [param clearance] metros de los jugadores.
func _search_sites(eyes: Array[Observer], clearance: float) -> Array[SpotQuery.Candidate]:
	var results: Array[SpotQuery.Candidate] = _run_query(
		_build_query(_hypothesis, site_radius, eyes, clearance))
	if not results.is_empty():
		_used_fallback = false
		return results
	_tried_fallback = true
	var away: Vector3 = _away_from_players(_hypothesis, eyes)
	var fallback: SpotQuery = _build_query(_hypothesis + away * fallback_offset,
		fallback_radius, eyes, clearance)
	fallback.direction = away
	fallback.direction_weight = fallback_direction_weight
	results = _run_query(fallback)
	_used_fallback = not results.is_empty()
	return results


## Devuelve la consulta de sitios alrededor de [param center] oculta de [param eyes].
func _build_query(center: Vector3, radius: float, eyes: Array[Observer],
		clearance: float) -> SpotQuery:
	var query: SpotQuery = SpotQuery.new()
	query.center = center
	query.radius = radius
	query.ring_spacing = site_spacing
	query.sample_spacing = site_spacing
	query.proximity_weight = proximity_weight
	query.observer_cones = eyes
	var offsets: PackedVector3Array = PackedVector3Array()
	for height: float in hidden_heights:
		offsets.append(Vector3.UP * height)
	query.target_offsets = offsets
	query.min_hidden = 1.0
	var avoid: PackedVector3Array = _abandoned.duplicate()
	var players: PackedVector3Array = PackedVector3Array()
	for eye: Observer in eyes:
		avoid.append(eye.origin)
		players.append(eye.origin)
	query.avoid_points = avoid
	query.avoid_radius = min_player_distance
	query.route_avoid_points = players
	query.route_clearance = clearance
	query.path_points = PackedVector3Array([_path_origin, _hypothesis])
	query.path_radius = path_radius
	query.path_weight = path_weight
	query.route_exposure_weight = exposure_weight
	query.max_path_length = max_path_length
	query.max_results = maxi(site_choices, 1)
	query.max_reach_checks = maxi(site_choices * 6, 16)
	return query


## Lanza [param query] y la guarda como la última.
func _run_query(query: SpotQuery) -> Array[SpotQuery.Candidate]:
	_last_query = query
	return query.run(locomotion)


## Devuelve, en planta, la dirección hacia [param point] desde los jugadores que alcanzan a verlo.
func _away_from_players(point: Vector3, eyes: Array[Observer]) -> Vector3:
	var away: Vector3 = Vector3.ZERO
	var centroid: Vector3 = Vector3.ZERO
	var count: int = 0
	for eye: Observer in eyes:
		if eye.origin.distance_to(point) <= eye.max_range:
			centroid += eye.origin
			count += 1
	if count > 0:
		away = _flat(point - centroid / count)
	if away.length_squared() < 0.0001:
		away = _flat(point - enemy.global_position)
	if away.length_squared() < 0.0001:
		away = locomotion.get_facing()
	return away.normalized()


## Si se atasca yendo al sitio, lo deja y busca otro; si se atasca apartándose, se queda donde
## está.
func _on_blocked() -> void:
	if is_finished or _phase == Phase.WAITING or _phase == Phase.ASIDE:
		return
	if _phase == Phase.GIVING_UP:
		_stop_withdrawing()
		return
	if _has_site:
		_abandoned.append(_site)
	if _choose_site():
		_set_phase(Phase.RELOCATING)
	else:
		_give_up()


## Se rinde apartándose de los jugadores: si la hipótesis sigue en pie, para esperar allí a que se
## agote; si ya se agotó, para terminar al quedar lejos de ellos.
func _give_up() -> void:
	_set_phase(Phase.GIVING_UP)
	_waits_aside = not _is_hypothesis_spent()
	_withdraw_left = withdraw_timeout
	_move_left = 0.0
	if not _choose_withdrawal():
		_stop_withdrawing()


## Se rinde sin apartarse.
func _quit() -> void:
	_set_phase(Phase.GIVING_UP)
	finish()


## Elige adónde apartarse: alcanzable, a [code]withdraw_distance[/code] de todos los jugadores y mejor
## oculto de ellos y del lado contrario; si no hay, el alcanzable más lejos de ellos que encuentre.
func _choose_withdrawal() -> bool:
	var eyes: Array[Observer] = collect_eyes()
	var players: PackedVector3Array = PackedVector3Array()
	for eye: Observer in eyes:
		players.append(eye.origin)
	var query: SpotQuery = _build_withdrawal_query(eyes)
	query.direction = _away_from_players(enemy.global_position, eyes)
	query.direction_weight = withdraw_direction_weight
	query.avoid_points = players
	query.avoid_radius = withdraw_distance + locomotion.arrive_distance
	var results: Array[SpotQuery.Candidate] = _run_query(query)
	if results.is_empty():
		var far: SpotQuery = _build_withdrawal_query(eyes)
		far.far_points = players
		far.far_distance = withdraw_distance
		far.far_weight = withdraw_far_weight
		results = _run_query(far)
	_has_withdraw_point = not results.is_empty()
	if _has_withdraw_point:
		_withdraw_point = results[0].position
	return _has_withdraw_point


## Devuelve la consulta de retirada alrededor de ella, alcanzable y mejor oculta de [param eyes].
func _build_withdrawal_query(eyes: Array[Observer]) -> SpotQuery:
	var query: SpotQuery = SpotQuery.new()
	query.center = enemy.global_position
	query.radius = withdraw_radius
	query.ring_spacing = withdraw_spacing
	query.sample_spacing = withdraw_spacing
	query.observer_cones = eyes
	var offsets: PackedVector3Array = PackedVector3Array()
	for height: float in hidden_heights:
		offsets.append(Vector3.UP * height)
	query.target_offsets = offsets
	query.hidden_weight = withdraw_hidden_weight
	query.max_path_length = max_path_length
	query.max_results = 1
	query.max_reach_checks = maxi(withdraw_reach_checks, 1)
	return query


## Se aparta andando. Si espera a que se agote la hipótesis, al llegar o al agotar
## [code]withdraw_timeout[/code] se queda apartada; si no, termina al llegar, al quedar lejos de
## todos sin percibir a nadie o al agotar [code]withdraw_timeout[/code].
func _tick_withdrawing(delta: float) -> void:
	if _waits_aside and _is_hypothesis_spent():
		_waits_aside = false
	_withdraw_left -= delta
	var arrived: bool = not _has_withdraw_point or (not locomotion.is_moving \
		and locomotion.get_flat_distance_to(_withdraw_point) <= arrive_distance)
	if _withdraw_left <= 0.0 or arrived:
		_stop_withdrawing()
		return
	if not _waits_aside and _is_clear_of_players() and senses.get_perceived_players().is_empty():
		finish()
		return
	_move_left -= delta
	if _move_left > 0.0 and locomotion.is_moving:
		return
	_move_left = move_interval
	if not locomotion.move_to(_withdraw_point, locomotion.walk_speed):
		_stop_withdrawing()


## Deja de apartarse: se queda apartada donde está si espera a que se agote la hipótesis; si no,
## termina.
func _stop_withdrawing() -> void:
	if not _waits_aside:
		finish()
		return
	locomotion.stop()
	_set_phase(Phase.ASIDE)


## Espera apartada, quieta y mirando a su presa si la percibe o, si no, a la hipótesis, hasta que la
## hipótesis se agota.
func _tick_aside(prey: Player, delta: float) -> void:
	if _is_hypothesis_spent():
		finish()
		return
	var focus: Vector3 = prey.global_position if senses.can_perceive(prey) else _hypothesis
	locomotion.face_towards(focus, delta)


## Devuelve [code]true[/code] si la hipótesis se agotó o lleva en el estado lo que dura.
func _is_hypothesis_spent() -> bool:
	return not memory.get_belief(EnemyMemory.BELIEF_AMBUSH) or time_in_state >= hypothesis_lifetime


## Devuelve [code]true[/code] si está, en planta, a [code]withdraw_distance[/code] o más de todos
## los jugadores que pueden mirar.
func _is_clear_of_players() -> bool:
	for eye: Observer in collect_eyes():
		if _flat(eye.origin - enemy.global_position).length() < withdraw_distance:
			return false
	return true


## Devuelve los segundos seguidos que la ve algún jugador.
func _get_observed_seconds() -> float:
	return watched.get_observed_seconds() if watched else 0.0


## Cambia de fase y emite [code]phase_changed[/code].
func _set_phase(phase: Phase) -> void:
	if phase == _phase:
		return
	_phase = phase
	phase_changed.emit(phase)


## Devuelve [param vector] sin componente vertical.
static func _flat(vector: Vector3) -> Vector3:
	return Vector3(vector.x, 0.0, vector.z)
