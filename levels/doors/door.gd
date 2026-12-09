class_name Door
extends Node3D

## Puerta del mapa: con llave hasta que alguien pone todos sus pernos con una ganzúa, y desde
## entonces cualquiera la abre y la cierra. El servidor manda en su estado y cada peer anima la
## hoja por su cuenta; cerrada, ningún enemigo cruza su [Passage].

signal state_changed

const GROUP: StringName = &"door"
const SPIN_EVENT: StringName = &"girando"
const SPIN_HOLD: float = 0.6
const LEAF_THICKNESS: float = 0.06
const LEAF_GAP: float = 0.02
const LOCK_EDGE_INSET: float = 0.15
const DOORWAY_MARGIN: float = 0.1
const INTERACT_MARGIN: float = 0.1

## Ancho y alto del vano, en metros.
@export var size: Vector2 = Vector2(2.0, 2.4):
	set(value):
		size = value
		if is_node_ready():
			_apply_size()
## Metros de grosor del muro donde va.
@export var wall_depth: float = 0.3:
	set(value):
		wall_depth = value
		if is_node_ready():
			_apply_size()
## Si empieza cerrada con llave.
@export var locked: bool = true
## Pernos que hay que poner para quitarle la llave.
@export var pins: int = 3
## Vueltas de ganzúa que pide cada perno.
@export var turns_per_pin: float = 1.5
## Si se abre sola al poner el último perno; si no, queda cerrada sin llave.
@export var opens_on_unlock: bool = false
## Si empieza abierta; no aplica con llave.
@export var start_open: bool = false
## Grados que gira la hoja al abrirse.
@export var open_angle: float = 100.0
## Si la hoja se abre hacia su +Z local; si no, hacia −Z.
@export var opens_toward_positive_z: bool = true
## Segundos que tarda en abrirse o cerrarse.
@export var open_time: float = 0.6

@export_group("Nodos")
@export var hinge: Node3D
@export var leaf: AnimatableBody3D
@export var leaf_shape: CollisionShape3D
@export var leaf_box: MeshInstance3D
@export var model: Node3D
@export var passage: Passage
@export var lock_point: Marker3D
@export var doorway: Area3D
@export var doorway_shape: CollisionShape3D
@export var interact: DoorInteractable
@export var interact_shape: CollisionShape3D
@export var sounds: SoundBank

var _locked: bool = true
var _pins_set: int = 0
var _open: bool = false
var _swing: Tween = null
var _spin_hold_left: float = 0.0


## Toma el estado inicial, ajusta las piezas al vano y, en el servidor, atiende a quien carga tarde.
func _ready() -> void:
	add_to_group(GROUP)
	_locked = locked
	_open = start_open and not locked
	_apply_size()
	_update_placeholder()
	if interact:
		interact.door = self
	if leaf:
		leaf.add_to_group(LevelNavigation.EXCLUDED_GROUP)
	if doorway:
		doorway.body_entered.connect(_on_doorway_entered)
	if model:
		model.child_entered_tree.connect(_on_model_changed.unbind(1))
		model.child_exiting_tree.connect(_on_model_changed.unbind(1))
	_apply_state(_locked, _pins_set, _open, false)
	if _is_server() and PlayerSpawner.instance:
		PlayerSpawner.instance.peer_level_loaded.connect(_on_peer_level_loaded)


## Apaga el bucle de giro si nadie lo renueva.
func _process(delta: float) -> void:
	if _spin_hold_left <= 0.0:
		return
	_spin_hold_left -= delta
	if _spin_hold_left <= 0.0 and sounds:
		sounds.set_level(SPIN_EVENT, 0.0)


## Devuelve [code]true[/code] si está cerrada con llave.
func is_locked() -> bool:
	return _locked


## Devuelve [code]true[/code] si está abierta.
func is_open() -> bool:
	return _open


## Devuelve cuántos pernos tiene puestos.
func get_pins_set() -> int:
	return _pins_set


## Devuelve la posición global de la cerradura.
func get_lock_position() -> Vector3:
	return lock_point.global_position if lock_point else global_position


## Devuelve [code]true[/code] si algún jugador o enemigo está en el vano.
func is_doorway_occupied() -> bool:
	return doorway != null and not doorway.get_overlapping_bodies().is_empty()


## Pone un perno; con el último le quita la llave y, si toca, la abre. Solo en el servidor.
func server_add_pin() -> bool:
	if not _is_server() or not _locked:
		return false
	var pins_now: int = mini(_pins_set + 1, maxi(pins, 1))
	var unlocking: bool = pins_now >= maxi(pins, 1)
	_broadcast_state(not unlocking, pins_now, unlocking and opens_on_unlock)
	server_play(&"perno")
	if unlocking:
		server_play(&"desbloqueo")
		if _open:
			server_play(&"abrir")
	return true


## Abre o cierra la puerta si se puede; devuelve [code]true[/code] si quedó como se pidió.
func server_try_set_open(open: bool) -> bool:
	if not _is_server():
		return false
	if open == _open:
		return true
	if open and _locked:
		return false
	if not open and is_doorway_occupied():
		return false
	_broadcast_state(_locked, _pins_set, open)
	server_play(&"abrir" if open else &"cerrar")
	return true


## Hace sonar [param event] en todos los peers menos [param except_peer]. Solo en el servidor.
func server_play(event: StringName, radius: float = 0.0, except_peer: int = 0) -> void:
	if not _is_server():
		return
	if except_peer != multiplayer.get_unique_id():
		play_local(event, radius)
	for peer: int in _get_remote_audience(except_peer):
		_play_sound.rpc_id(peer, event, radius)


## Lleva el bucle de giro a [param level] en todos los peers menos [param except_peer].
func server_set_spin_level(level: float, except_peer: int = 0) -> void:
	if not _is_server():
		return
	if except_peer != multiplayer.get_unique_id():
		set_spin_level_local(level)
	for peer: int in _get_remote_audience(except_peer):
		_apply_spin_level.rpc_id(peer, level)


## Hace sonar [param event] solo en este peer.
func play_local(event: StringName, radius: float = 0.0) -> void:
	if sounds:
		sounds.play(event, radius)


## Lleva el bucle de giro a [param level] solo en este peer; se apaga solo si no se renueva.
func set_spin_level_local(level: float) -> void:
	if level > 0.0 and not _locked:
		return
	_spin_hold_left = SPIN_HOLD if level > 0.0 else 0.0
	if sounds:
		sounds.set_level(SPIN_EVENT, level)


## Aplica el estado que manda el servidor y mueve la hoja, animada o de golpe.
@rpc("authority", "call_local", "reliable")
func _apply_state(locked_now: bool, pins_now: int, open_now: bool, animate: bool) -> void:
	_locked = locked_now
	_pins_set = pins_now
	_open = open_now
	if not _locked and _spin_hold_left > 0.0:
		set_spin_level_local(0.0)
	if passage:
		passage.closed = not _open
	_move_leaf(animate)
	state_changed.emit()


## Reproduce un sonido que manda el servidor.
@rpc("authority", "call_local", "reliable")
func _play_sound(event: StringName, radius: float) -> void:
	play_local(event, radius)


## Aplica el nivel del bucle de giro que manda el servidor.
@rpc("authority", "call_local", "unreliable")
func _apply_spin_level(level: float) -> void:
	set_spin_level_local(level)


## Aplica un estado nuevo aquí y lo manda a cada peer que ya tiene el nivel.
func _broadcast_state(locked_now: bool, pins_now: int, open_now: bool) -> void:
	_apply_state(locked_now, pins_now, open_now, true)
	for peer: int in _get_remote_audience(0):
		_apply_state.rpc_id(peer, locked_now, pins_now, open_now, true)


## Reenvía el estado actual, sin animar, a [param peer_id], que acaba de cargar el nivel.
func _on_peer_level_loaded(peer_id: int) -> void:
	if peer_id == multiplayer.get_unique_id() or not is_inside_tree():
		return
	_apply_state.rpc_id(peer_id, _locked, _pins_set, _open, false)


## Devuelve los peers remotos con el nivel cargado, sin [param except_peer].
func _get_remote_audience(except_peer: int) -> Array[int]:
	var audience: Array[int] = []
	if not multiplayer.has_multiplayer_peer():
		return audience
	for peer: int in multiplayer.get_peers():
		if peer == except_peer:
			continue
		if PlayerSpawner.instance and not PlayerSpawner.instance.has_peer_loaded_level(peer):
			continue
		audience.append(peer)
	return audience


## Gira la bisagra y deja libre el vano hasta que la hoja termine de cerrar.
func _move_leaf(animate: bool) -> void:
	if not hinge:
		_set_leaf_blocking(not _open)
		return
	var target: float = 0.0
	if _open:
		target = deg_to_rad(open_angle) * (-1.0 if opens_toward_positive_z else 1.0)
	if _swing:
		_swing.kill()
		_swing = null
	if not animate or open_time <= 0.0 or is_equal_approx(hinge.rotation.y, target):
		hinge.rotation.y = target
		_set_leaf_blocking(not _open)
		return
	_set_leaf_blocking(false)
	_swing = create_tween()
	_swing.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_swing.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_swing.tween_property(hinge, ^"rotation:y", target, open_time)
	_swing.finished.connect(_on_swing_finished)


func _set_leaf_blocking(blocking: bool) -> void:
	if leaf_shape:
		leaf_shape.set_deferred(&"disabled", not blocking)


func _on_swing_finished() -> void:
	_swing = null
	if not _open and _is_server() and is_doorway_occupied():
		server_try_set_open(true)
		return
	_set_leaf_blocking(not _open)


## Si alguien entra mientras se cierra, el servidor vuelve a abrirla.
func _on_doorway_entered(_body: Node3D) -> void:
	if not _open and _swing and _swing.is_running() and _is_server():
		server_try_set_open(true)


## Ajusta la hoja, el hueco, la cerradura y las áreas al tamaño del vano.
func _apply_size() -> void:
	var depth: float = maxf(wall_depth, 0.0)
	var side: float = 1.0 if opens_toward_positive_z else -1.0
	if hinge:
		hinge.position = Vector3(-size.x * 0.5, 0.0, side * depth * 0.5)
	if leaf:
		leaf.position = Vector3(size.x * 0.5, size.y * 0.5, -side * LEAF_THICKNESS * 0.5)
	var leaf_size: Vector3 = Vector3(maxf(size.x - LEAF_GAP * 2.0, 0.05),
		maxf(size.y - LEAF_GAP * 2.0, 0.05), LEAF_THICKNESS)
	if leaf_shape:
		var leaf_collision: BoxShape3D = BoxShape3D.new()
		leaf_collision.size = leaf_size
		leaf_shape.shape = leaf_collision
	if leaf_box:
		var box: BoxMesh = BoxMesh.new()
		box.size = leaf_size
		var previous: BoxMesh = leaf_box.mesh as BoxMesh
		if previous:
			box.material = previous.material
		leaf_box.mesh = box
	if passage:
		passage.size = size
		passage.depth = depth
	if lock_point:
		lock_point.position.x = size.x * 0.5 - LOCK_EDGE_INSET
		if sounds:
			sounds.position = lock_point.position
	_set_box(doorway_shape, Vector3(size.x, size.y, depth + DOORWAY_MARGIN * 2.0),
			Vector3(0.0, size.y * 0.5, 0.0))
	_set_box(interact_shape, Vector3(leaf_size.x, leaf_size.y,
			leaf_size.z + INTERACT_MARGIN * 2.0), Vector3.ZERO)


## Le pone a [param holder] una caja nueva de [param box_size], centrada en el vano.
func _set_box(holder: CollisionShape3D, box_size: Vector3, center: Vector3) -> void:
	if not holder:
		return
	var box: BoxShape3D = BoxShape3D.new()
	box.size = box_size
	holder.shape = box
	holder.position = center


## Muestra la caja provisoria solo mientras no cuelgue un modelo de verdad.
func _update_placeholder() -> void:
	if leaf_box:
		leaf_box.visible = model == null or model.get_child_count() == 0


## Revisa la caja provisoria cuando el modelo gana o pierde hijos.
func _on_model_changed() -> void:
	_update_placeholder.call_deferred()


## Devuelve [code]true[/code] en el servidor o sin red.
func _is_server() -> bool:
	return not multiplayer.has_multiplayer_peer() or multiplayer.is_server()
