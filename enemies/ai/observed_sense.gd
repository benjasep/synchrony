class_name ObservedSense
extends Node

## Sentido "me observan" de un enemigo, en el servidor: lo observan si algún observador de sus
## fuentes (un haz de linterna, unos ojos) tiene algún punto de su cuerpo dentro de su cono y su
## alcance, sin un muro de por medio.

signal observed_changed(observed: bool)

const OCCLUSION_MASK: int = 1

@export var enemy: Enemy
## Fuentes de las que toma los observadores.
@export var sources: Array[ObserverSource] = []
## Puntos del cuerpo, en el espacio local del enemigo, que pueden quedar a la vista.
@export var body_points: PackedVector3Array = PackedVector3Array([Vector3(0.0, 0.5, 0.0),
	Vector3(0.0, 1.5, 0.0)])
## Segundos entre evaluaciones.
@export_range(0.02, 1.0, 0.01) var check_interval: float = 0.1

var _observed: bool = false
var _observer: Observer = null
var _seen_point: Vector3 = Vector3.ZERO
var _observed_seconds: float = 0.0
var _check_left: float = 0.0


## Cuenta el tiempo observado y evalúa cada [code]check_interval[/code], en el servidor.
func _physics_process(delta: float) -> void:
	if not enemy or not _is_server():
		return
	if _observed:
		_observed_seconds += delta
	_check_left -= delta
	if _check_left > 0.0:
		return
	_check_left = check_interval
	refresh()


## Evalúa ahora si lo observan y emite [code]observed_changed[/code] si cambia.
func refresh() -> void:
	var found: Observer = null
	var point: Vector3 = Vector3.ZERO
	if enemy and enemy.is_inside_tree() and not enemy.is_retreated:
		var points: PackedVector3Array = get_body_points()
		for observer: Observer in _order_by_previous(collect_observers()):
			var index: int = find_visible_point(observer, points)
			if index >= 0:
				found = observer
				point = points[index]
				break
	_observer = found
	_seen_point = point
	var observed: bool = found != null
	if observed == _observed:
		return
	_observed = observed
	if not observed:
		_observed_seconds = 0.0
	observed_changed.emit(observed)


## Devuelve [code]true[/code] si en la última evaluación lo observaba alguien.
func is_observed() -> bool:
	return _observed


## Devuelve el observador que lo vio en la última evaluación, o [code]null[/code].
func get_observer() -> Observer:
	return _observer


## Devuelve el punto de su cuerpo que vio ese observador, en global.
func get_seen_point() -> Vector3:
	return _seen_point


## Devuelve los segundos seguidos que lleva observado; 0 si no lo observan.
func get_observed_seconds() -> float:
	return _observed_seconds if _observed else 0.0


## Devuelve los puntos de su cuerpo en global.
func get_body_points() -> PackedVector3Array:
	var points: PackedVector3Array = PackedVector3Array()
	if not enemy:
		return points
	var frame: Transform3D = enemy.global_transform
	for local_point: Vector3 in body_points:
		points.append(frame * local_point)
	return points


## Devuelve los observadores que dan ahora sus fuentes.
func collect_observers() -> Array[Observer]:
	var observers: Array[Observer] = []
	for source: ObserverSource in sources:
		if source:
			source.collect(self, observers)
	return observers


## Devuelve [code]true[/code] si [param observer] ve ahora algún punto de su cuerpo.
func is_seen_by(observer: Observer) -> bool:
	return find_visible_point(observer, get_body_points()) >= 0


## Devuelve el índice del primer punto de [param points] que ve [param observer], o -1.
func find_visible_point(observer: Observer, points: PackedVector3Array) -> int:
	if not observer or not enemy or not enemy.is_inside_tree():
		return -1
	var space: PhysicsDirectSpaceState3D = enemy.get_world_3d().direct_space_state
	for i: int in points.size():
		if not observer.covers(points[i]):
			continue
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			observer.origin, points[i], OCCLUSION_MASK, [enemy.get_rid()])
		if space.intersect_ray(query).is_empty():
			return i
	return -1


## Devuelve [param observers] con el de la misma fuente que el último que lo vio delante.
func _order_by_previous(observers: Array[Observer]) -> Array[Observer]:
	if not _observer or not is_instance_valid(_observer.source):
		return observers
	for i: int in observers.size():
		if observers[i].source == _observer.source:
			var ordered: Array[Observer] = [observers[i]]
			for j: int in observers.size():
				if j != i:
					ordered.append(observers[j])
			return ordered
	return observers


## Devuelve [code]true[/code] en el servidor o sin peer.
func _is_server() -> bool:
	return multiplayer.multiplayer_peer == null or multiplayer.is_server()
