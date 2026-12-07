class_name SpotQuery
extends RefCounted

## Consulta de sitios: genera candidatos sobre la malla de un enemigo alrededor de un centro, los
## puntúa y devuelve los mejores a los que llega.

const MAX_VERTICAL_SNAP: float = 1.0
const MIN_RING_SAMPLES: int = 6
const SIGHT_COLLISION_MASK: int = 1


## Un sitio candidato con su puntuación y lo que se sabe de él.
class Candidate:
	extends RefCounted

	var position: Vector3 = Vector3.ZERO
	var score: float = 0.0
	var hidden: float = 0.0
	var index: int = 0
	var checked: bool = false
	var reachable: bool = false
	var path_length: float = INF
	var exposure: float = 0.0
	var route_clear: bool = true


var center: Vector3 = Vector3.ZERO
var radius: float = 8.0
var ring_spacing: float = 1.5
var sample_spacing: float = 1.5
var rotation: float = 0.0
var snap_tolerance: float = 0.5
var duplicate_distance: float = 0.75

var proximity_weight: float = 0.0
var direction: Vector3 = Vector3.ZERO
var direction_weight: float = 0.0
var avoid_points: PackedVector3Array = PackedVector3Array()
var avoid_radius: float = 2.0
var avoid_weight: float = 0.0
var far_points: PackedVector3Array = PackedVector3Array()
var far_distance: float = 10.0
var far_weight: float = 0.0
var observers: PackedVector3Array = PackedVector3Array()
var observer_range: float = INF
var target_height: float = 0.5
var hidden_weight: float = 0.0
var prefer_hidden: bool = true
var observer_cones: Array[Observer] = []
var target_offsets: PackedVector3Array = PackedVector3Array()
var min_hidden: float = 0.0

var path_points: PackedVector3Array = PackedVector3Array()
var path_radius: float = 4.0
var path_weight: float = 0.0
var route_exposure_weight: float = 0.0
var route_sample_spacing: float = 1.5
var route_avoid_points: PackedVector3Array = PackedVector3Array()
var route_clearance: float = 0.0

var min_distance: float = 0.0
var boundary_point: Vector3 = Vector3.ZERO
var boundary_normal: Vector3 = Vector3.ZERO

var require_reachable: bool = true
var allow_squeeze: bool = true
var max_path_length: float = INF
var max_results: int = 1
var max_reach_checks: int = 16

var _candidates: Array[Candidate] = []
var _results: Array[Candidate] = []


## Genera, filtra y puntúa los candidatos y comprueba si [param locomotion] llega a los mejores.
func run(locomotion: EnemyLocomotion) -> Array[Candidate]:
	_candidates.clear()
	_results.clear()
	var enemy: Enemy = locomotion.enemy if locomotion else null
	var space: PhysicsDirectSpaceState3D = null
	if enemy and enemy.is_inside_tree():
		space = enemy.get_world_3d().direct_space_state
	var index: int = 0
	for sample: Vector3 in generate_samples():
		var spot: Vector3 = sample
		if locomotion:
			spot = locomotion.get_nearest_reachable_point(sample)
		if not _passes_filters(sample, spot, enemy):
			continue
		var candidate: Candidate = Candidate.new()
		candidate.position = spot
		candidate.index = index
		index += 1
		_score(candidate, space, enemy)
		_candidates.append(candidate)
	_candidates.sort_custom(_is_better)
	var checks: int = 0
	for candidate: Candidate in _candidates:
		if _results.size() >= max_results:
			break
		if not _is_hidden_enough(candidate):
			continue
		if not require_reachable or not locomotion:
			_results.append(candidate)
			continue
		if checks >= max_reach_checks:
			break
		checks += 1
		candidate.checked = true
		candidate.path_length = locomotion.measure_path(candidate.position, allow_squeeze)
		candidate.reachable = not is_inf(candidate.path_length) \
			and candidate.path_length <= max_path_length
		if candidate.reachable and _checks_route():
			var path: PackedVector3Array = locomotion.find_path(candidate.position, allow_squeeze)
			candidate.route_clear = _keeps_clear(path, enemy)
			if _weighs_exposure():
				candidate.exposure = _route_exposure(candidate, path, space, enemy)
				candidate.score -= route_exposure_weight * candidate.exposure
		if candidate.reachable and candidate.route_clear:
			_results.append(candidate)
	if _weighs_exposure():
		_results.sort_custom(_is_better)
		_candidates.sort_custom(_is_better)
	return _results.duplicate()


## Devuelve las muestras sin llevar a la malla: el centro y luego los anillos de dentro hacia fuera.
func generate_samples() -> PackedVector3Array:
	var samples: PackedVector3Array = PackedVector3Array([center])
	if ring_spacing <= 0.0 or sample_spacing <= 0.0:
		return samples
	var ring: int = 1
	while ring_spacing * ring <= radius + 0.001:
		var ring_radius: float = ring_spacing * ring
		var count: int = maxi(MIN_RING_SAMPLES, ceili(TAU * ring_radius / sample_spacing))
		var step: float = TAU / count
		var offset: float = rotation + (step * 0.5 if ring % 2 == 1 else 0.0)
		for i: int in count:
			var angle: float = offset + step * i
			samples.append(center + Vector3(cos(angle), 0.0, sin(angle)) * ring_radius)
		ring += 1
	return samples


## Devuelve los candidatos de la última consulta, del mejor al peor.
func get_candidates() -> Array[Candidate]:
	return _candidates.duplicate()


## Devuelve el resultado de la última consulta.
func get_results() -> Array[Candidate]:
	return _results.duplicate()


## Devuelve la puntuación más alta posible con los pesos actuales.
func get_max_score() -> float:
	var total: float = maxf(proximity_weight, 0.0) + maxf(avoid_weight, 0.0) \
		+ maxf(hidden_weight, 0.0)
	if not path_points.is_empty():
		total += maxf(path_weight, 0.0)
	if not far_points.is_empty():
		total += maxf(far_weight, 0.0)
	if _flat(direction).length_squared() > 0.000001:
		total += maxf(direction_weight, 0.0)
	return total


## Devuelve [code]true[/code] si [param spot] pasa los filtros para ser candidato.
func _passes_filters(sample: Vector3, spot: Vector3, enemy: Enemy) -> bool:
	if _flat(spot - sample).length() > snap_tolerance \
			or absf(spot.y - sample.y) > MAX_VERTICAL_SNAP:
		return false
	if _flat(spot - center).length() > radius:
		return false
	for other: Candidate in _candidates:
		if _flat(other.position - spot).length() < duplicate_distance:
			return false
	for point: Vector3 in avoid_points:
		if _flat(point - spot).length() < avoid_radius:
			return false
	if enemy and min_distance > 0.0 \
			and _flat(spot - enemy.global_position).length() < min_distance:
		return false
	var normal: Vector3 = _flat(boundary_normal)
	if normal.length_squared() > 0.000001 \
			and (spot - boundary_point).dot(normal.normalized()) > 0.0:
		return false
	return true


## Puntúa [param candidate] con los criterios que tienen peso.
func _score(candidate: Candidate, space: PhysicsDirectSpaceState3D, enemy: Enemy) -> void:
	var offset: Vector3 = _flat(candidate.position - center)
	var score: float = 0.0
	if proximity_weight != 0.0 and radius > 0.0:
		score += proximity_weight * (1.0 - clampf(offset.length() / radius, 0.0, 1.0))
	var wanted: Vector3 = _flat(direction)
	if direction_weight != 0.0 and wanted.length_squared() > 0.000001 and radius > 0.0:
		var along: float = offset.dot(wanted.normalized()) / radius
		score += direction_weight * (clampf(along, -1.0, 1.0) * 0.5 + 0.5)
	if avoid_weight != 0.0 and not avoid_points.is_empty() and avoid_radius > 0.0:
		var nearest: float = INF
		for point: Vector3 in avoid_points:
			nearest = minf(nearest, _flat(point - candidate.position).length())
		score += avoid_weight * clampf((nearest - avoid_radius) / avoid_radius, 0.0, 1.0)
	if far_weight != 0.0 and not far_points.is_empty() and far_distance > 0.0:
		var closest: float = INF
		for point: Vector3 in far_points:
			closest = minf(closest, _flat(point - candidate.position).length())
		score += far_weight * clampf(closest / far_distance, 0.0, 1.0)
	if path_weight != 0.0 and not path_points.is_empty() and path_radius > 0.0:
		score += path_weight * (1.0 - clampf(get_path_distance(candidate.position) / path_radius,
			0.0, 1.0))
	if _has_observers():
		candidate.hidden = _hidden_fraction(candidate.position, space, enemy)
		if hidden_weight != 0.0:
			score += hidden_weight * (candidate.hidden if prefer_hidden else 1.0 - candidate.hidden)
	candidate.score = score


## Devuelve la fracción de los observadores para los que [param spot] está oculto.
func _hidden_fraction(spot: Vector3, space: PhysicsDirectSpaceState3D, enemy: Enemy) -> float:
	var targets: PackedVector3Array = get_targets(spot)
	var hidden: int = 0
	for eye: Vector3 in observers:
		if _flat(spot - eye).length() > observer_range:
			hidden += 1
			continue
		if _is_hidden_from(eye, null, targets, space, enemy):
			hidden += 1
	for cone: Observer in observer_cones:
		if cone and _is_hidden_from(cone.origin, cone, targets, space, enemy):
			hidden += 1
	return float(hidden) / (observers.size() + observer_cones.size())


## Devuelve los puntos que tienen que quedar ocultos para que [param spot] lo esté.
func get_targets(spot: Vector3) -> PackedVector3Array:
	if target_offsets.is_empty():
		return PackedVector3Array([spot + Vector3.UP * target_height])
	var targets: PackedVector3Array = PackedVector3Array()
	for offset: Vector3 in target_offsets:
		targets.append(spot + offset)
	return targets


## Devuelve los metros, en planta, de [param point] a la línea de [code]path_points[/code].
func get_path_distance(point: Vector3) -> float:
	if path_points.is_empty():
		return INF
	var flat: Vector3 = _flat(point)
	var nearest: float = _flat(path_points[0]).distance_to(flat)
	for i: int in range(1, path_points.size()):
		var closest: Vector3 = Geometry3D.get_closest_point_to_segment(flat,
			_flat(path_points[i - 1]), _flat(path_points[i]))
		nearest = minf(nearest, closest.distance_to(flat))
	return nearest


## Devuelve [code]true[/code] si ningún punto de [param targets] queda a la vista desde
## [param origin], dentro del cono de [param cone] si lo hay.
func _is_hidden_from(origin: Vector3, cone: Observer, targets: PackedVector3Array,
		space: PhysicsDirectSpaceState3D, enemy: Enemy) -> bool:
	for target: Vector3 in targets:
		if cone and not cone.covers(target):
			continue
		if not space or origin.is_equal_approx(target):
			return false
		var exclude: Array[RID] = []
		if enemy:
			exclude.append(enemy.get_rid())
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin,
			target, SIGHT_COLLISION_MASK, exclude)
		if space.intersect_ray(query).is_empty():
			return false
	return true


## Devuelve la fracción de [param path], el camino hasta [param candidate], que queda a la vista
## de algún observador.
func _route_exposure(candidate: Candidate, path: PackedVector3Array,
		space: PhysicsDirectSpaceState3D, enemy: Enemy) -> float:
	if path.is_empty() or not enemy:
		return 0.0
	var counted: int = 0
	var seen: int = 0
	for sample: Vector3 in _sample_route(path, enemy.global_position):
		if _flat(sample - candidate.position).length() < duplicate_distance:
			continue
		counted += 1
		if _hidden_fraction(sample, space, enemy) < 1.0:
			seen += 1
	return float(seen) / counted if counted > 0 else 0.0


## Devuelve [code]true[/code] si [param path] no se acerca a ningún punto de
## [code]route_avoid_points[/code] a menos de [code]route_clearance[/code], salvo lo que ya lo
## esté desde donde sale.
func _keeps_clear(path: PackedVector3Array, enemy: Enemy) -> bool:
	if route_clearance <= 0.0 or route_avoid_points.is_empty() or path.is_empty() or not enemy:
		return true
	var start: Vector3 = enemy.global_position
	for point: Vector3 in route_avoid_points:
		var limit: float = minf(route_clearance, _flat(point - start).length() - 0.01)
		var from: Vector3 = _flat(start)
		for step: Vector3 in path:
			var closest: Vector3 = Geometry3D.get_closest_point_to_segment(_flat(point), from,
				_flat(step))
			if closest.distance_to(_flat(point)) < limit:
				return false
			from = _flat(step)
	return true


## Devuelve puntos de [param path], desde [param start], cada [code]route_sample_spacing[/code].
func _sample_route(path: PackedVector3Array, start: Vector3) -> PackedVector3Array:
	var samples: PackedVector3Array = PackedVector3Array()
	var from: Vector3 = start
	var carry: float = 0.0
	for point: Vector3 in path:
		var length: float = from.distance_to(point)
		var along: float = carry
		while along < length:
			samples.append(from.lerp(point, along / length))
			along += maxf(route_sample_spacing, 0.1)
		carry = along - length
		from = point
	return samples


## Devuelve [code]true[/code] si hay que mirar el camino hasta cada candidato alcanzable.
func _checks_route() -> bool:
	return _weighs_exposure() or (route_clearance > 0.0 and not route_avoid_points.is_empty())


## Devuelve [code]true[/code] si lo expuesto del camino resta puntos.
func _weighs_exposure() -> bool:
	return route_exposure_weight != 0.0 and _has_observers()


## Devuelve [code]true[/code] si hay ojos u observadores con cono.
func _has_observers() -> bool:
	return not observers.is_empty() or not observer_cones.is_empty()


## Devuelve [code]true[/code] si [param candidate] queda oculto para al menos
## [code]min_hidden[/code] de los observadores.
func _is_hidden_enough(candidate: Candidate) -> bool:
	return min_hidden <= 0.0 or not _has_observers() or candidate.hidden >= min_hidden - 0.0001


## Devuelve [code]true[/code] si [param a] va antes que [param b]: más puntuación o generado antes.
static func _is_better(a: Candidate, b: Candidate) -> bool:
	if not is_equal_approx(a.score, b.score):
		return a.score > b.score
	return a.index < b.index


## Devuelve [param vector] sin componente vertical.
static func _flat(vector: Vector3) -> Vector3:
	return Vector3(vector.x, 0.0, vector.z)
