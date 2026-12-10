class_name ReturnPointSelector
extends Resource

## Por dónde vuelve un enemigo retirado: un punto de su malla a una distancia razonable de los
## jugadores vivos, que ninguno ve, al que llega desde donde desapareció y del lado contrario a
## por donde se fue. Sin estado: la comparten todas las instancias de la escena.

const SIGHT_COLLISION_MASK: int = 1
const FLOOR_PROBE: float = 1.0

## Metros mínimos al jugador vivo más cercano.
@export var min_distance: float = 25.0
## Metros máximos al jugador vivo más cercano.
@export var max_distance: float = 45.0
## Puntos al azar de su malla que prueba, además de los marcadores [code]enemy_spawn[/code].
@export var samples: int = 64
## Alturas, en metros sobre el suelo, que ningún jugador debe ver.
@export var hidden_heights: PackedFloat32Array = PackedFloat32Array([0.6, 1.5])
## Puntos de volver justo del lado contrario; fuera de la distancia razonable se pagan además
## estos mismos puntos, así que cualquier candidato dentro gana a cualquiera fuera.
@export var side_weight: float = 15.0
## Puntos que cuesta que lo vea algún jugador.
@export var seen_cost: float = 40.0
## Candidatos, de mejor a peor, a los que comprueba si llega.
@export var max_reach_checks: int = 12


class Candidate:
	extends RefCounted
	var position: Vector3 = Vector3.ZERO
	var distance: float = INF
	var side: float = 0.5
	var seen: bool = false
	var score: float = 0.0


## Devuelve dónde vuelve [param enemy], mirando a los jugadores, o [code]null[/code] si no hay
## jugadores vivos o no llega a ningún candidato de los que comprueba.
func select(enemy: Enemy) -> Variant:
	var locomotion: EnemyLocomotion = find_locomotion(enemy)
	var checks: int = 0
	for candidate: Candidate in evaluate(enemy):
		if locomotion:
			if checks >= max_reach_checks:
				break
			checks += 1
			if not locomotion.can_reach(candidate.position):
				continue
		return Transform3D(_facing_basis(locomotion, candidate.position, get_players_centroid()),
			candidate.position)
	return null


## Devuelve los candidatos de [param enemy] puntuados, del mejor al peor; vacío sin jugadores vivos.
func evaluate(enemy: Enemy) -> Array[Candidate]:
	var candidates: Array[Candidate] = []
	if not enemy or not enemy.is_inside_tree():
		return candidates
	var players: Array[Player] = get_living_players()
	if players.is_empty():
		return candidates
	var centroid: Vector3 = get_players_centroid()
	var exit: Vector3 = _flat(enemy.get_vanish_position() - centroid)
	var space: PhysicsDirectSpaceState3D = enemy.get_world_3d().direct_space_state
	for point: Vector3 in _gather_points(enemy):
		var candidate: Candidate = Candidate.new()
		candidate.position = _snap_to_floor(space, point)
		candidate.distance = _nearest_player(candidate.position, players)
		candidate.side = _side_of(exit, _flat(candidate.position - centroid))
		candidate.seen = is_seen(space, candidate.position, players)
		candidate.score = side_weight * candidate.side - _band_cost(candidate.distance) \
			- (seen_cost if candidate.seen else 0.0)
		candidates.append(candidate)
	candidates.sort_custom(func(a: Candidate, b: Candidate) -> bool: return a.score > b.score)
	return candidates


## Devuelve los metros que [param distance] queda fuera de la distancia razonable; 0 dentro.
func get_band_gap(distance: float) -> float:
	if distance < min_distance:
		return min_distance - distance
	return maxf(distance - max_distance, 0.0)


## Devuelve [code]true[/code] si algún jugador de [param players] ve [param spot] a alguna de las
## alturas de [code]hidden_heights[/code].
func is_seen(space: PhysicsDirectSpaceState3D, spot: Vector3, players: Array[Player]) -> bool:
	for player: Player in players:
		var eye: Vector3 = get_eye(player)
		for height: float in hidden_heights:
			var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(eye,
				spot + Vector3.UP * height, SIGHT_COLLISION_MASK)
			if space.intersect_ray(query).is_empty():
				return true
	return false


## Devuelve los jugadores vivos y libres.
static func get_living_players() -> Array[Player]:
	var players: Array[Player] = []
	if not PlayerSpawner.instance:
		return players
	for value: Variant in PlayerSpawner.instance.players.values():
		if not is_instance_valid(value):
			continue
		var player: Player = value as Player
		if player and player.is_inside_tree() and player.health and not player.health.is_dead \
				and not player.is_captured():
			players.append(player)
	return players


## Devuelve el centro, en planta, de los jugadores vivos y libres.
static func get_players_centroid() -> Vector3:
	var players: Array[Player] = get_living_players()
	var sum: Vector3 = Vector3.ZERO
	for player: Player in players:
		sum += player.global_position
	return sum / maxi(players.size(), 1)


## Devuelve desde dónde mira [param player].
static func get_eye(player: Player) -> Vector3:
	if player.camera:
		return player.camera.global_position
	return player.head.global_position if player.head else player.global_position


## Devuelve la [EnemyLocomotion] hija de [param enemy], o [code]null[/code].
static func find_locomotion(enemy: Enemy) -> EnemyLocomotion:
	if not enemy:
		return null
	for child: Node in enemy.get_children():
		var locomotion: EnemyLocomotion = child as EnemyLocomotion
		if locomotion:
			return locomotion
	return null


## Devuelve los marcadores de regreso y los puntos al azar de la malla de [param enemy].
func _gather_points(enemy: Enemy) -> PackedVector3Array:
	var points: PackedVector3Array = PackedVector3Array()
	for node: Node in enemy.get_tree().get_nodes_in_group(Enemy.SPAWN_POINT_GROUP):
		var marker: Node3D = node as Node3D
		if marker:
			points.append(marker.global_position)
	var locomotion: EnemyLocomotion = find_locomotion(enemy)
	if locomotion:
		points.append_array(locomotion.sample_points(samples))
	return points


## Devuelve el suelo bajo [param point], o el mismo punto si no lo encuentra.
func _snap_to_floor(space: PhysicsDirectSpaceState3D, point: Vector3) -> Vector3:
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		point + Vector3.UP * FLOOR_PROBE, point + Vector3.DOWN * FLOOR_PROBE, SIGHT_COLLISION_MASK)
	var hit: Dictionary = space.intersect_ray(query)
	return hit["position"] if not hit.is_empty() else point


## Devuelve los metros, en planta, de [param spot] al jugador más cercano de [param players].
func _nearest_player(spot: Vector3, players: Array[Player]) -> float:
	var nearest: float = INF
	for player: Player in players:
		nearest = minf(nearest, _flat(player.global_position - spot).length())
	return nearest


## Devuelve lo que cuesta quedar a [param distance]: nada dentro de la distancia razonable; fuera,
## los metros que se sale más [code]side_weight[/code].
func _band_cost(distance: float) -> float:
	var gap: float = get_band_gap(distance)
	return gap + side_weight if gap > 0.0 else 0.0


## Devuelve de 0 (por donde se fue) a 1 (justo enfrente) cuánto se aparta [param offset] de
## [param exit], vistos desde los jugadores; 0,5 si alguno es nulo.
func _side_of(exit: Vector3, offset: Vector3) -> float:
	if exit.length_squared() < 0.01 or offset.length_squared() < 0.01:
		return 0.5
	return (1.0 - exit.normalized().dot(offset.normalized())) * 0.5


## Devuelve el giro que deja el frente de [param locomotion] en [param at] mirando a
## [param target].
func _facing_basis(locomotion: EnemyLocomotion, at: Vector3, target: Vector3) -> Basis:
	var wanted: Vector3 = _flat(target - at)
	var forward: Vector3 = _flat(locomotion.forward if locomotion else Vector3.FORWARD)
	if wanted.length_squared() < 0.0001 or forward.length_squared() < 0.0001:
		return Basis.IDENTITY
	return Basis(Vector3.UP, forward.normalized().signed_angle_to(wanted.normalized(), Vector3.UP))


## Devuelve [param vector] sin componente vertical.
static func _flat(vector: Vector3) -> Vector3:
	return Vector3(vector.x, 0.0, vector.z)
