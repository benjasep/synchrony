class_name LightSense
extends Node

## Sentido "veo una linterna encendida" de un enemigo, en el servidor: ve la que lo ilumina y las
## que alumbran a su alcance, dentro de su cono y sin un muro de por medio, y guarda dónde está su
## portador como creencia.

const OCCLUSION_MASK: int = 1

## Si el sentido está encendido.
@export var enabled: bool = false
## Fuentes de las que toma las linternas que alumbran.
@export var sources: Array[ObserverSource] = []
## Metros desde sus ojos hasta los que ve una linterna.
@export var max_distance: float = 30.0
## Grados de semiángulo del cono, en planta, alrededor de hacia dónde mira.
@export_range(0.0, 180.0, 1.0) var half_angle_degrees: float = 90.0
## Segundos entre evaluaciones.
@export_range(0.05, 1.0, 0.05) var check_interval: float = 0.2
## Segundos que tarda en agotarse la certeza de la creencia.
@export var belief_lifetime: float = 10.0
## Certeza, de 0 a 1, que da ver una linterna.
@export_range(0.0, 1.0, 0.01) var certainty: float = 1.0

@export_group("Nodos")
@export var enemy: Enemy
@export var senses: EnemySenses
@export var memory: EnemyMemory
@export var lit_sense: ObservedSense

var _seen: Observer = null
var _check_left: float = 0.0


## Evalúa cada [code]check_interval[/code] mientras está encendido, en el servidor.
func _physics_process(delta: float) -> void:
	if not enabled or not enemy or not _is_server():
		return
	_check_left -= delta
	if _check_left > 0.0:
		return
	_check_left = check_interval
	refresh()


## Busca ahora una linterna y, si ve alguna, guarda la creencia sobre su portador.
func refresh() -> void:
	_seen = find_visible_flashlight()
	if not _seen or not memory:
		return
	memory.remember(EnemyMemory.BELIEF_FLASHLIGHT, get_carrier_position(_seen),
		EnemyBelief.Source.SIGHT, certainty, belief_lifetime, get_carrier(_seen))


## Devuelve la linterna que vio en la última evaluación, o [code]null[/code].
func get_seen() -> Observer:
	return _seen


## Devuelve la linterna que ve ahora: la que lo ilumina o, si no, la más cercana que ve.
func find_visible_flashlight() -> Observer:
	if not enemy or not enemy.is_inside_tree() or enemy.is_retreated or not senses:
		return null
	if lit_sense and lit_sense.is_observed() and lit_sense.get_observer():
		return lit_sense.get_observer()
	var eye: Vector3 = senses.get_eye_position()
	var best: Observer = null
	var best_distance: float = INF
	var observers: Array[Observer] = []
	for source: ObserverSource in sources:
		if source:
			source.collect(self, observers)
	for observer: Observer in observers:
		var distance: float = eye.distance_to(observer.origin)
		if distance < best_distance and can_see_point(observer.origin):
			best = observer
			best_distance = distance
	return best


## Devuelve [code]true[/code] si ve [param point]: a su alcance, en su cono y sin muro delante.
func can_see_point(point: Vector3) -> bool:
	if not senses or not enemy or not enemy.is_inside_tree():
		return false
	var eye: Vector3 = senses.get_eye_position()
	var offset: Vector3 = point - eye
	if offset.length() > max_distance:
		return false
	var flat: Vector3 = Vector3(offset.x, 0.0, offset.z)
	if flat.length_squared() > 0.0001 \
			and senses.get_facing().angle_to(flat.normalized()) > deg_to_rad(half_angle_degrees):
		return false
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(eye, point,
		OCCLUSION_MASK, [enemy.get_rid()])
	return enemy.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Devuelve quien lleva la linterna de [param observer], o [code]null[/code].
static func get_carrier(observer: Observer) -> Player:
	var item: Equipment = observer.source as Equipment if observer else null
	return item.wielder if item and is_instance_valid(item.wielder) else null


## Devuelve dónde está quien lleva la linterna de [param observer], o el origen del haz.
static func get_carrier_position(observer: Observer) -> Vector3:
	var carrier: Player = get_carrier(observer)
	return carrier.global_position if carrier else observer.origin


## Devuelve [code]true[/code] en el servidor o sin peer.
func _is_server() -> bool:
	return multiplayer.multiplayer_peer == null or multiplayer.is_server()
