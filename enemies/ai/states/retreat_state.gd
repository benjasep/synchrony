class_name RetreatState
extends EnemyState

## Retirada: si el enemigo huye, corre lejos de los jugadores hasta que ninguno lo ve ni lo tiene
## cerca y entonces desaparece; oculto, no hace nada hasta que vuelve.

## Sentido de "me ven" que decide cuándo puede desaparecer; sin él, nadie lo ve.
@export var watched: ObservedSense
## Metros a todo jugador vivo desde los que puede desaparecer.
@export var vanish_distance: float = 12.0
## Segundos seguidos sin que lo vean para desaparecer.
@export var vanish_unseen_time: float = 0.75
## Metros a todo jugador vivo que busca poner al huir.
@export var flee_distance: float = 25.0
## Metros alrededor de él donde busca adónde huir.
@export var flee_radius: float = 30.0
## Metros entre anillos y entre muestras de esa búsqueda.
@export var flee_spacing: float = 3.0
## Metros mínimos de cada tramo de huida.
@export var min_flee_step: float = 6.0
## Metros que su camino deja libres alrededor de cada jugador.
@export var route_clearance: float = 4.0
## Peso de huir en sentido contrario a los jugadores.
@export var direction_weight: float = 1.0
## Peso de quedar lejos de los jugadores.
@export var far_weight: float = 1.0
## Peso de quedar oculto de los jugadores.
@export var hidden_weight: float = 0.5
## Alturas, en metros sobre el suelo, que mira para saber si un sitio queda oculto.
@export var hidden_heights: PackedFloat32Array = PackedFloat32Array([0.6, 1.5])
## Candidatos a los que comprueba si llega.
@export var reach_checks: int = 24
## Segundos que espera para volver a buscar si no encontró adónde huir.
@export var retry_interval: float = 0.5
## Metros que retrocede al atascarse, antes de buscar otro sitio cuyo camino no vuelva por allí.
@export var unstick_distance: float = 2.5

var _destination: Vector3 = Vector3.ZERO
var _has_destination: bool = false
var _unseen: float = 0.0
var _retry_left: float = 0.0
var _last_query: SpotQuery = null
var _stuck: PackedVector3Array = PackedVector3Array()
var _unsticking: bool = false


## Se detiene en el acto, escucha los atascos y retira al enemigo si sigue en la pelea.
func enter() -> void:
	locomotion.halt()
	_has_destination = false
	_unseen = 0.0
	_retry_left = 0.0
	_stuck.clear()
	_unsticking = false
	if not locomotion.blocked.is_connected(_on_blocked):
		locomotion.blocked.connect(_on_blocked)
	if not enemy.is_retreated:
		enemy.retreat()


## Deja de escuchar los atascos.
func exit() -> void:
	if locomotion.blocked.is_connected(_on_blocked):
		locomotion.blocked.disconnect(_on_blocked)


## Mientras huye, cuenta el tiempo sin que lo vean, desaparece cuando puede y si no sigue huyendo.
func tick(delta: float) -> void:
	if not enemy.is_fleeing():
		return
	_unseen = 0.0 if is_seen() else _unseen + delta
	if _unseen >= vanish_unseen_time and get_nearest_player_distance() >= vanish_distance:
		enemy.vanish()
		return
	_retry_left -= delta
	if locomotion.is_moving or _retry_left > 0.0:
		return
	_unsticking = false
	if not _choose_destination() or not locomotion.run_to(_destination):
		_has_destination = false
		_retry_left = retry_interval


## Devuelve [code]true[/code] si algún jugador lo ve ahora.
func is_seen() -> bool:
	return watched != null and watched.is_observed()


## Devuelve los segundos seguidos que lleva huyendo sin que lo vean.
func get_unseen_seconds() -> float:
	return _unseen


## Devuelve [code]true[/code] si tiene adónde huir.
func has_destination() -> bool:
	return _has_destination


## Devuelve adónde huye.
func get_destination() -> Vector3:
	return _destination


## Devuelve la última consulta con la que buscó adónde huir, o [code]null[/code].
func get_last_query() -> SpotQuery:
	return _last_query


## Devuelve dónde se atascó en esta huida.
func get_stuck_points() -> PackedVector3Array:
	return _stuck


## Devuelve los metros, en planta, al jugador vivo y libre más cercano.
func get_nearest_player_distance() -> float:
	var nearest: float = INF
	for player: Player in ReturnPointSelector.get_living_players():
		nearest = minf(nearest, _flat(player.global_position - enemy.global_position).length())
	return nearest


## Elige adónde huir: a [code]flee_distance[/code] de todos sin pasar cerca de nadie; si no hay,
## lo más lejos posible sin pasar cerca; y si tampoco, lo más lejos posible, alejándose de donde
## se atascó si lo hizo. Nunca por un camino que vuelva a donde se atascó.
func _choose_destination() -> bool:
	var players: PackedVector3Array = PackedVector3Array()
	var eyes: PackedVector3Array = PackedVector3Array()
	for player: Player in ReturnPointSelector.get_living_players():
		players.append(player.global_position)
		eyes.append(ReturnPointSelector.get_eye(player))
	var results: Array[SpotQuery.Candidate] = []
	for attempt: int in 3:
		var query: SpotQuery = _build_query(players, eyes)
		if attempt == 0:
			query.avoid_points = players
			query.avoid_radius = flee_distance
			query.avoid_weight = far_weight
		else:
			query.far_points = players
			query.far_distance = flee_distance
			query.far_weight = far_weight
		var avoid: PackedVector3Array = _stuck.duplicate()
		if attempt < 2:
			avoid.append_array(players)
		elif not _stuck.is_empty():
			query.direction = _flat(enemy.global_position - _stuck[_stuck.size() - 1]).normalized()
			query.max_reach_checks *= 2
		query.route_avoid_points = avoid
		query.route_clearance = route_clearance
		_last_query = query
		results = query.run(locomotion)
		if not results.is_empty():
			break
	_has_destination = not results.is_empty()
	if _has_destination:
		_destination = results[0].position
	return _has_destination


## Al atascarse huyendo apunta dónde y retrocede un poco; si se atasca retrocediendo, lo deja y
## busca otro sitio desde donde está.
func _on_blocked() -> void:
	if not enemy.is_fleeing():
		return
	if _unsticking:
		_unsticking = false
		return
	_stuck.append(enemy.global_position)
	_has_destination = false
	var facing: Vector3 = locomotion.get_facing()
	var back: Vector3 = locomotion.get_nearest_reachable_point(
		enemy.global_position - facing * unstick_distance)
	_unsticking = locomotion.back_away_to(back, enemy.global_position + facing * unstick_distance,
		locomotion.walk_speed)


## Devuelve la consulta base: alrededor de él, alcanzable, hacia el lado contrario a
## [param players] y mejor oculta de [param eyes].
func _build_query(players: PackedVector3Array, eyes: PackedVector3Array) -> SpotQuery:
	var query: SpotQuery = SpotQuery.new()
	query.center = enemy.global_position
	query.radius = flee_radius
	query.ring_spacing = flee_spacing
	query.sample_spacing = flee_spacing
	query.direction = _away_from(players)
	query.direction_weight = direction_weight
	query.observers = eyes
	var offsets: PackedVector3Array = PackedVector3Array()
	for height: float in hidden_heights:
		offsets.append(Vector3.UP * height)
	query.target_offsets = offsets
	query.hidden_weight = hidden_weight
	query.min_distance = min_flee_step
	query.max_results = 1
	query.max_reach_checks = maxi(reach_checks, 1)
	return query


## Devuelve, en planta, la dirección que lo aleja de [param players]; sin ellos, hacia donde mira.
func _away_from(players: PackedVector3Array) -> Vector3:
	var away: Vector3 = Vector3.ZERO
	if not players.is_empty():
		var centroid: Vector3 = Vector3.ZERO
		for point: Vector3 in players:
			centroid += point
		away = _flat(enemy.global_position - centroid / players.size())
	if away.length_squared() < 0.0001:
		away = locomotion.get_facing()
	return away.normalized()


## Devuelve [param vector] sin componente vertical.
static func _flat(vector: Vector3) -> Vector3:
	return Vector3(vector.x, 0.0, vector.z)
