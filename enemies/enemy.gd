class_name Enemy
extends CharacterBody3D

## Enemigo físico o etéreo: una sola clase concreta, la diferencia es [code]is_ethereal[/code].

signal retreated
signal vanished
signal returned

const SPAWN_POINT_GROUP: StringName = &"enemy_spawn"
const ENEMY_COLLISION_LAYER: int = 8

## Si es etéreo: solo lo ve el vidente y solo le hace daño lo etéreo.
@export var is_ethereal: bool = false
## Escena del modelo; sin ella es un cubo de referencia.
@export var model_scene: PackedScene

@export_group("Huida")
## Si al retirarse huye a la vista y solo desaparece cuando la pierden de vista; la guía el estado
## Retirada de su cerebro. Si no, desaparece en el acto.
@export var flees: bool = false
## Segundos de huida tras los que desaparece aunque la sigan viendo.
@export var max_flight_time: float = 30.0

@export_group("Regreso")
## Si vuelve tras retirarse.
@export var respawns: bool = true
## Segundos que tarda en volver desde que desaparece.
@export var respawn_delay: float = 10.0
## Cómo elige por dónde volver; sin él, el marcador [code]enemy_spawn[/code] más lejos de los
## jugadores.
@export var return_selector: ReturnPointSelector

@export_group("Nodos")
@export var model: Node3D
@export var model_placeholder: MeshInstance3D
@export var collision: CollisionShape3D
@export var squeeze_collision: CollisionShape3D
@export var health: HealthComponent
@export var synchronizer: MultiplayerSynchronizer

var hitboxes: Array[Hitbox] = []
var grab_rig: GrabRig = null
var melee_rig: MeleeRig = null
var hit_reaction_rig: HitReactionRig = null
var is_retreated: bool = false
var is_hidden: bool = false
var is_squeezing: bool = false

var _initial_transform: Transform3D = Transform3D.IDENTITY
var _retreat_episode: int = 0
var _vanish_position: Vector3 = Vector3.ZERO


## Prepara la colisión, el modelo, las hitboxes, los rigs, la salud y el filtro de réplica.
func _ready() -> void:
	collision_layer = ENEMY_COLLISION_LAYER
	_initial_transform = global_transform
	_spawn_model()
	Statics.force_visual_layer(model, get_visual_layer())
	_wire_hitboxes()
	if model:
		_find_rigs(model)
	if health:
		health.configure(null)
		health.died.connect(_handle_died)
	if synchronizer:
		synchronizer.add_visibility_filter(can_sync_to)


## Devuelve [code]true[/code] si el servidor puede sincronizar con [param peer_id].
func can_sync_to(peer_id: int) -> bool:
	var spawner: PlayerSpawner = PlayerSpawner.instance
	return spawner == null or spawner.has_peer_loaded_level(peer_id)


## Devuelve la capa visual del modelo.
func get_visual_layer() -> int:
	return Statics.ETHEREAL_VISUAL_LAYER if is_ethereal else Statics.PHYSICAL_ENEMY_VISUAL_LAYER


## Devuelve los tipos de daño ([enum Statics.DamageType]) que le afectan.
func get_damage_types() -> int:
	return Statics.DamageType.ETHEREAL if is_ethereal else Statics.DamageType.PHYSICAL


## Instancia [code]model_scene[/code] y oculta el cubo de referencia con sus hitboxes.
func _spawn_model() -> void:
	if not model or not model_scene:
		return
	var instance: Node3D = model_scene.instantiate() as Node3D
	if not instance:
		push_error("model_scene de %s no es un Node3D" % name)
		return
	model.add_child(instance)
	if model_placeholder:
		model_placeholder.hide()
		var cube_hitboxes: Array[Hitbox] = []
		_find_hitboxes(model_placeholder, cube_hitboxes)
		for hitbox: Hitbox in cube_hitboxes:
			hitbox.free()


## Asigna la salud y los tipos de daño a todas sus [Hitbox].
func _wire_hitboxes() -> void:
	hitboxes.clear()
	_find_hitboxes(self, hitboxes)
	for hitbox: Hitbox in hitboxes:
		hitbox.health = health
		hitbox.accepted_damage_types = get_damage_types()


## Añade a [param found] las [Hitbox] de [param node] y de su descendencia.
func _find_hitboxes(node: Node, found: Array[Hitbox]) -> void:
	var hitbox: Hitbox = node as Hitbox
	if hitbox:
		found.append(hitbox)
	for child: Node in node.get_children():
		_find_hitboxes(child, found)


## Busca en [param node] y su descendencia los rigs de anatomía del modelo.
func _find_rigs(node: Node) -> void:
	if not grab_rig:
		grab_rig = node as GrabRig
	if not melee_rig:
		melee_rig = node as MeleeRig
	if not hit_reaction_rig:
		hit_reaction_rig = node as HitReactionRig
	for child: Node in node.get_children():
		_find_rigs(child)


## Cambia entre la caja de movimiento normal y la de colarse.
func set_squeezing(active: bool) -> void:
	if is_squeezing == active:
		return
	is_squeezing = active
	_update_collision()


## Lo saca de la pelea en todos los peers: huye a la vista si [code]flees[/code], si no
## desaparece en el acto; solo en el servidor.
func retreat() -> bool:
	if not multiplayer.is_server() or is_retreated:
		return false
	_retreat_episode += 1
	_retreat.rpc(flees)
	if flees:
		_vanish_after_flight(_retreat_episode)
	else:
		_after_vanishing()
	return true


## Hace desaparecer en todos los peers al enemigo que huye; solo en el servidor.
func vanish() -> bool:
	if not multiplayer.is_server() or not is_fleeing():
		return false
	_vanish.rpc()
	_after_vanishing()
	return true


## Devuelve [code]true[/code] si está retirado pero aún a la vista, huyendo.
func is_fleeing() -> bool:
	return is_retreated and not is_hidden


## Devuelve dónde desapareció la última vez.
func get_vanish_position() -> Vector3:
	return _vanish_position


## Se retira al quedarse sin vida.
func _handle_died() -> void:
	retreat()


## Apunta dónde desapareció y programa su regreso.
func _after_vanishing() -> void:
	_vanish_position = global_position
	if respawns:
		_return_after_delay(_retreat_episode)


## Si a los [code]max_flight_time[/code] sigue huyendo en la misma retirada, desaparece.
func _vanish_after_flight(episode: int) -> void:
	await get_tree().create_timer(max_flight_time, false, true).timeout
	if is_inside_tree() and episode == _retreat_episode:
		vanish()


## Espera [code]respawn_delay[/code], le llena la vida y lo hace reaparecer en todos los peers.
func _return_after_delay(episode: int) -> void:
	await get_tree().create_timer(respawn_delay, false, true).timeout
	if not is_inside_tree() or not is_retreated or episode != _retreat_episode:
		return
	var spawn_transform: Transform3D = _choose_return_transform()
	if health:
		if health.is_dead:
			health.revive()
		else:
			health.heal(health.max_health)
	_return_at.rpc(spawn_transform)


## Elige dónde reaparecer: lo que diga [code]return_selector[/code] o, si no da nada, el punto de
## regreso más lejos de los jugadores vivos.
func _choose_return_transform() -> Transform3D:
	if return_selector:
		var chosen: Variant = return_selector.select(self)
		if chosen is Transform3D:
			return chosen
	var points: Array[Node3D] = []
	for node: Node in get_tree().get_nodes_in_group(SPAWN_POINT_GROUP):
		var point: Node3D = node as Node3D
		if point:
			points.append(point)
	if points.is_empty():
		return _initial_transform
	if points.size() > 1:
		points.erase(_get_closest_point(points, global_position))

	var player_positions: Array[Vector3] = _get_living_player_positions()
	var best: Node3D = points[0]
	var best_distance: float = -INF
	for point: Node3D in points:
		var distance: float = _get_distance_to_closest(point.global_position, player_positions)
		if distance > best_distance:
			best = point
			best_distance = distance
	return best.global_transform.orthonormalized()


## Devuelve el punto de [param points] más cercano a [param target].
func _get_closest_point(points: Array[Node3D], target: Vector3) -> Node3D:
	var closest: Node3D = points[0]
	for point: Node3D in points:
		if point.global_position.distance_squared_to(target) \
				< closest.global_position.distance_squared_to(target):
			closest = point
	return closest


## Devuelve la distancia de [param target] a la más cercana de [param positions].
func _get_distance_to_closest(target: Vector3, positions: Array[Vector3]) -> float:
	var closest: float = INF
	for candidate: Vector3 in positions:
		closest = minf(closest, target.distance_to(candidate))
	return closest


## Devuelve la posición global de cada jugador vivo.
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


## Lo saca de la pelea en este peer y emite [code]retreated[/code]; si no huye, también lo oculta.
@rpc("authority", "call_local", "reliable")
func _retreat(flee: bool) -> void:
	is_retreated = true
	if flee:
		retreated.emit()
		return
	_set_present(false)
	retreated.emit()
	vanished.emit()


## Oculta en este peer al enemigo que huía y emite [code]vanished[/code].
@rpc("authority", "call_local", "reliable")
func _vanish() -> void:
	_set_present(false)
	vanished.emit()


## Hace reaparecer al enemigo en [param spawn_transform] y emite [code]returned[/code].
@rpc("authority", "call_local", "reliable")
func _return_at(spawn_transform: Transform3D) -> void:
	global_transform = spawn_transform
	is_squeezing = false
	is_retreated = false
	_set_present(true)
	returned.emit()


## Muestra u oculta el modelo y activa o desactiva la colisión y las hitboxes.
func _set_present(present: bool) -> void:
	is_hidden = not present
	if model:
		model.visible = present
	_update_collision()
	for hitbox: Hitbox in hitboxes:
		hitbox.set_active(present)


## Activa la caja de movimiento que corresponde: ninguna, la de colarse o la normal.
func _update_collision() -> void:
	var squeezed: bool = is_squeezing and squeeze_collision != null
	if collision:
		collision.set_deferred(&"disabled", is_hidden or squeezed)
	if squeeze_collision:
		squeeze_collision.set_deferred(&"disabled", is_hidden or not squeezed)
