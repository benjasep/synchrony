class_name SearchState
extends EnemyState

## Buscar: recorre sin pararse puntos alrededor de lo último que cree, sesgados hacia donde iba,
## durante el tiempo que le da su sintonía; al acabar lo olvida y termina.

signal search_point_reached(point: Vector3)

## Temas de creencia en los que puede centrar la búsqueda.
@export var focus_topics: Array[StringName] = [EnemyMemory.BELIEF_TRAIL, EnemyMemory.BELIEF_PULSE,
	EnemyMemory.BELIEF_BLACKOUT]
## Segundos que busca sin [EtherealAttunement].
@export var default_duration: float = 12.0
## Velocidad, en m/s, a la que busca.
@export var speed: float = 1.2
## Metros, en planta, hasta los que busca alrededor del centro.
@export var search_radius: float = 8.0
## Metros entre anillos y entre muestras de la consulta.
@export var search_spacing: float = 1.5
## Metros, en planta, a los que da por alcanzado un punto de búsqueda.
@export var reach_distance: float = 1.0
## Metros, en planta, a los que tiene que quedar el siguiente punto de donde está.
@export var min_distance: float = 2.5
## Metros alrededor de un punto visitado en los que no vuelve a buscar.
@export var visited_radius: float = 2.0
## Peso de la consulta hacia donde iba lo que busca.
@export var direction_weight: float = 1.5
## Peso de la consulta para los puntos cerca del centro.
@export var proximity_weight: float = 1.0
## Peso de la consulta para alejarse de lo visitado.
@export var avoid_weight: float = 0.5
@export var attunement: EtherealAttunement

var _duration: float = 0.0
var _focus_topic: StringName = &""
var _center: Vector3 = Vector3.ZERO
var _direction: Vector3 = Vector3.ZERO
var _search_point: Vector3 = Vector3.ZERO
var _has_search_point: bool = false
var _visited: PackedVector3Array = PackedVector3Array()
var _last_query: SpotQuery = null


## Toma la creencia más reciente como centro, fija cuánto busca y pide el primer punto.
func enter() -> void:
	_duration = attunement.get_search_time() if attunement else default_duration
	_has_search_point = false
	_visited.clear()
	_last_query = null
	_focus_topic = &""
	var focus: EnemyBelief = _pick_focus()
	if not focus:
		finish()
		return
	_take(focus)
	_next_point()


## Olvida el punto de búsqueda.
func exit() -> void:
	_has_search_point = false


## Recorre los puntos de búsqueda hasta que se le acaba el tiempo.
func tick(_delta: float) -> void:
	if is_finished:
		return
	if time_in_state >= _duration:
		memory.forget(_focus_topic)
		finish()
		return
	var focus: EnemyBelief = memory.get_belief(_focus_topic)
	if focus:
		memory.hold(_focus_topic)
		if not focus.get_direction().is_equal_approx(_direction) \
				or not focus.position.is_equal_approx(_center):
			_take(focus)
			_next_point()
			return
	if not _has_search_point:
		_next_point()
		return
	if locomotion.get_flat_distance_to(_search_point) <= reach_distance:
		_visited.append(_search_point)
		_has_search_point = false
		search_point_reached.emit(_search_point)
		_next_point()
		return
	if not locomotion.is_moving:
		locomotion.move_to(_search_point, speed)


## Devuelve los segundos que dura esta búsqueda.
func get_duration() -> float:
	return _duration


## Devuelve el tema de la creencia en la que centra la búsqueda.
func get_focus_topic() -> StringName:
	return _focus_topic


## Devuelve el centro de la búsqueda.
func get_center() -> Vector3:
	return _center


## Devuelve hacia dónde sesga la búsqueda, en planta; cero si no hay rumbo.
func get_direction() -> Vector3:
	return _direction


## Devuelve [code]true[/code] si va hacia un punto de búsqueda.
func has_search_point() -> bool:
	return _has_search_point


## Devuelve el punto de búsqueda hacia el que va.
func get_search_point() -> Vector3:
	return _search_point


## Devuelve una copia de los puntos que ya visitó.
func get_visited_points() -> PackedVector3Array:
	return _visited.duplicate()


## Devuelve la última consulta de sitios que lanzó, o [code]null[/code].
func get_last_query() -> SpotQuery:
	return _last_query


## Devuelve la creencia de [code]focus_topics[/code] con la evidencia más reciente.
func _pick_focus() -> EnemyBelief:
	var best: EnemyBelief = null
	for topic: StringName in focus_topics:
		var belief: EnemyBelief = memory.get_belief(topic)
		if belief and (not best or belief.updated_usec > best.updated_usec):
			best = belief
	return best


## Centra la búsqueda en [param focus] y la sesga hacia donde iba.
func _take(focus: EnemyBelief) -> void:
	_focus_topic = focus.topic
	_center = focus.position
	_direction = focus.get_direction()


## Pide a la consulta el siguiente punto y va hacia él sin frenar.
func _next_point() -> void:
	var results: Array[SpotQuery.Candidate] = _run_query()
	if results.is_empty() and _visited.size() > 1:
		_visited = PackedVector3Array([_visited[_visited.size() - 1]])
		results = _run_query()
	if results.is_empty():
		_search_point = _center
	else:
		_search_point = results[0].position
	_has_search_point = locomotion.move_to(_search_point, speed)


## Lanza la consulta de búsqueda y la guarda.
func _run_query() -> Array[SpotQuery.Candidate]:
	var query: SpotQuery = SpotQuery.new()
	query.center = _center
	query.radius = search_radius
	query.ring_spacing = search_spacing
	query.sample_spacing = search_spacing
	query.rotation = randf() * TAU
	query.proximity_weight = proximity_weight
	query.direction = _direction
	query.direction_weight = direction_weight
	query.avoid_points = _visited
	query.avoid_radius = visited_radius
	query.avoid_weight = avoid_weight
	query.min_distance = min_distance
	_last_query = query
	return query.run(locomotion)
