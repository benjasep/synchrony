class_name PlayerEyesObserverSource
extends ObserverSource

## Los ojos de cada jugador vivo y libre como observador: desde su cámara, hacia donde mira su
## cabeza, con el semiángulo horizontal de su cámara y el alcance de su modo de visión.

## Metros de alcance cuando el modo de visión del jugador no lo limita.
@export var default_range: float = 25.0
## Ancho entre alto de la pantalla, para pasar el campo de visión vertical a horizontal.
@export var aspect_ratio: float = 16.0 / 9.0
## Grados de campo de visión vertical de un jugador sin cámara.
@export var fallback_fov: float = 75.0


## Añade un observador por cada jugador que puede ver ahora.
func collect(context: Node, observers: Array[Observer]) -> void:
	if not context or not context.is_inside_tree() or not PlayerSpawner.instance:
		return
	for value: Variant in PlayerSpawner.instance.players.values():
		if not is_instance_valid(value):
			continue
		var player: Player = value as Player
		if can_watch(player):
			observers.append(create_observer(player))


## Devuelve [code]true[/code] si [param player] puede mirar: está en el árbol, vivo y libre.
func can_watch(player: Player) -> bool:
	return is_instance_valid(player) and player.is_inside_tree() and player.head != null \
		and player.health != null and not player.health.is_dead and not player.is_captured()


## Devuelve el observador de los ojos de [param player].
func create_observer(player: Player) -> Observer:
	var origin: Vector3 = player.camera.global_position if player.camera \
		else player.head.global_position
	return Observer.create(origin, -player.head.global_basis.z, get_half_angle(player),
		get_range(player), player)


## Devuelve el semiángulo horizontal, en radianes, de la vista de [param player].
func get_half_angle(player: Player) -> float:
	var camera: Camera3D = player.camera if player else null
	var fov: float = deg_to_rad(camera.fov if camera else fallback_fov)
	if camera and camera.keep_aspect == Camera3D.KEEP_WIDTH:
		return fov * 0.5
	return atan(tan(fov * 0.5) * maxf(aspect_ratio, 0.01))


## Devuelve los metros que alcanza la vista de [param player], sacados de su modo de visión.
func get_range(player: Player) -> float:
	var vision: VisionMode = player.profile.vision_mode if player and player.profile else null
	if vision and vision.perception_radius > 0.0:
		return vision.perception_radius
	return default_range
