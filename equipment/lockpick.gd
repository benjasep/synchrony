class_name Lockpick
extends Equipment

## Ganzúa: en la mano y apuntando a una puerta con llave, el clic izquierdo empieza a forzarla y
## el ratón maneja la cerradura mientras el portador no se mueve ni mira; las teclas de moverse
## teclean la secuencia de un perno trabado y solo el clic derecho suelta. El minijuego corre en
## el dueño; el servidor valida lo que informa, hace el ruido y pone los pernos.

const SOURCE: StringName = &"ganzua"
const KEY_ACTIONS: Dictionary[StringName, int] = {
	&"move_forward": LockpickSession.Arrow.UP,
	&"move_left": LockpickSession.Arrow.LEFT,
	&"move_back": LockpickSession.Arrow.DOWN,
	&"move_right": LockpickSession.Arrow.RIGHT,
}
const DISTANCE_MARGIN: float = 0.5
const SPIN_PACE: float = 0.75
const PIN_PACE: float = 0.8
const SCRAPE_INTERVAL: float = 0.3
const MAX_REPORTED_SPEED: float = 10.0

@export var sounds: SoundBank

## Metros máximos desde los ojos del portador hasta la cerradura.
@export var max_distance: float = 2.0
## Segundos entre los informes de giro al servidor.
@export var report_interval: float = 0.4

@export_group("Minijuego")
## Constante de tiempo con la que el centro del círculo sigue a la mano, en segundos.
@export var center_time: float = 0.5
## Píxeles mínimos entre la mano y el centro de su círculo para que la ganzúa la siga.
@export var min_cursor_radius: float = 3.0
## Fracción del círculo que dibuja la mano por debajo de la que su giro no cuenta, de 0 a 1.
@export var min_reach_ratio: float = 0.25
## Grados máximos que puede girar la mano entre dos frames; un salto mayor no cuenta.
@export var max_step_turn: float = 100.0
## Vueltas por segundo por encima de las que el perno no sube más rápido.
@export var max_progress_speed: float = 3.0
## Vueltas netas que puede girar la mano con el perno trabado, pasada la reacción, sin raspar.
@export var bind_slack: float = 0.1
## Vueltas que pierde el perno al raspar.
@export var scrape_penalty: float = 0.5

var session: LockpickSession = LockpickSession.new()

var _door: Door = null
var _released: bool = false
var _report_left: float = 0.0
var _last_spin_msec: int = -1000000
var _last_pin_msec: int = -1000000
var _last_scrape_msec: int = -1000000


## Escucha las señales del minijuego.
func _ready() -> void:
	session.started.connect(_on_session_started)
	session.ended.connect(_on_session_ended)
	session.pin_set.connect(_on_pin_set)
	session.scraped.connect(_on_scraped)
	session.bound.connect(_on_bound)
	session.warned.connect(_on_warned)
	session.key_typed.connect(_on_key_typed)
	session.dropped.connect(_on_dropped)


## Devuelve el minijuego, que es lo que dibuja el HUD.
func get_hud_data() -> Object:
	return session


## Devuelve la puerta que está forzando, o [code]null[/code].
func get_door() -> Door:
	return _door if session.active else null


## Empieza a forzar la puerta con llave a la que apunta el portador, si está a su alcance.
func use() -> void:
	if not is_equipped() or session.active or not wielder.is_local_player():
		return
	var door: Door = _find_aimed_door()
	if not door or not door.is_locked() or not _is_within_reach(door, max_distance):
		return
	_door = door
	_released = false
	_apply_tuning()
	session.begin(door.pins, door.get_pins_set(), door.turns_per_pin,
		proficiency as LockpickProficiency)
	used.emit()


## Suelta la cerradura; los pernos puestos quedan en la puerta.
func alt_use() -> void:
	release()


## Deja de forzar si estaba forzando.
func release() -> void:
	if not session.active:
		return
	_released = true
	session.end()


## Suelta la cerradura al desequiparla.
func _on_unequipped() -> void:
	release()


## Gira la ganzúa con el ratón y convierte las teclas de moverse en flechas de la secuencia, sin
## dejarlas pasar a nada más.
func _unhandled_input(event: InputEvent) -> void:
	if not session.active or not wielder or not wielder.is_local_player():
		return
	for action: StringName in KEY_ACTIONS:
		if event.is_action(action):
			if event.is_action_pressed(action):
				session.feed_key(KEY_ACTIONS[action])
			get_viewport().set_input_as_handled()
			return
	var motion: InputEventMouseMotion = event as InputEventMouseMotion
	if motion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		session.feed_motion(motion.relative)


## Avanza el minijuego, lleva el bucle de giro y le informa al servidor la velocidad pico.
func _process(delta: float) -> void:
	if not session.active:
		return
	if _should_release():
		release()
		return
	if _door.get_pins_set() > session.pins_set:
		session.sync_pins(_door.get_pins_set())
		if not session.active:
			return
	session.tick(delta)
	if not session.active:
		return
	_door.set_spin_level_local(session.get_noise_level())
	_report_left -= delta
	if _report_left > 0.0:
		return
	_report_left = report_interval
	var peak: float = session.take_peak_speed()
	if peak > LockpickProficiency.MIN_AUDIBLE_SPEED:
		_request_spin.rpc_id(Statics.SERVER_ID, _door.get_path(), peak)


## Devuelve [code]true[/code] si tiene que soltar la cerradura por algo ajeno al jugador.
func _should_release() -> bool:
	if not is_equipped() or not is_instance_valid(_door) or not _door.is_locked():
		return true
	if wielder.health and wielder.health.is_dead:
		return true
	if wielder.is_captured():
		return true
	return not _is_within_reach(_door, max_distance + DISTANCE_MARGIN)


## Devuelve la puerta a la que apunta el portador, o [code]null[/code].
func _find_aimed_door() -> Door:
	if not wielder.interaction:
		return null
	var target: DoorInteractable = wielder.interaction.current_target as DoorInteractable
	return target.door if target else null


## Devuelve [code]true[/code] si la cerradura de [param door] está a [param reach] m de los ojos.
func _is_within_reach(door: Door, reach: float) -> bool:
	return wielder.get_aim_origin().distance_to(door.get_lock_position()) <= reach


## Copia al minijuego los valores de ajuste.
func _apply_tuning() -> void:
	session.center_time = center_time
	session.min_cursor_radius = min_cursor_radius
	session.min_reach_ratio = min_reach_ratio
	session.max_step_turn = deg_to_rad(max_step_turn)
	session.max_progress_speed = max_progress_speed
	session.bind_slack = bind_slack
	session.scrape_penalty = scrape_penalty


## Inmoviliza al portador y suena la inserción.
func _on_session_started() -> void:
	_report_left = report_interval
	if wielder and wielder.movement:
		var still: MovementModifier = MovementModifier.new()
		still.speed_multiplier = 0.0
		still.jump_multiplier = 0.0
		still.allows_sprint = false
		wielder.movement.add_modifier(SOURCE, still)
	if wielder and wielder.view:
		var fixed: ViewModifier = ViewModifier.new()
		fixed.sensitivity_multiplier = 0.0
		wielder.view.add_modifier(SOURCE, fixed)
	if sounds:
		sounds.play(&"insertar")


## Le devuelve el control al portador, apaga el bucle y, si soltó, suena la retirada.
func _on_session_ended() -> void:
	if wielder and wielder.movement:
		wielder.movement.remove_modifier(SOURCE)
	if wielder and wielder.view:
		wielder.view.remove_modifier(SOURCE)
	if is_instance_valid(_door):
		_door.set_spin_level_local(0.0)
	if _released and sounds:
		sounds.play(&"retirar")
	_released = false


## Le avisa al servidor del perno puesto.
func _on_pin_set(_index: int) -> void:
	if is_instance_valid(_door):
		_request_pin.rpc_id(Statics.SERVER_ID, _door.get_path())


## Suena el raspón al instante y se lo avisa al servidor.
func _on_scraped() -> void:
	if not is_instance_valid(_door):
		return
	var handling: LockpickProficiency = proficiency as LockpickProficiency
	_door.play_local(&"raspon", handling.get_scrape_radius() if handling else 0.0)
	_request_scrape.rpc_id(Statics.SERVER_ID, _door.get_path())


## Suena la traba del perno, solo para quien fuerza.
func _on_bound() -> void:
	if sounds:
		sounds.play(&"traba")


## Suena el roce al acercarse a un punto sensible, solo para quien fuerza.
func _on_warned() -> void:
	if sounds:
		sounds.play(&"roce")


## Suena una tecla acertada de la secuencia, solo para quien fuerza.
func _on_key_typed(_index: int) -> void:
	if sounds:
		sounds.play(&"tecla")


## Suena la caída del perno al acabarse el tiempo, solo para quien fuerza; no llega al servidor.
func _on_dropped(_lost_ratio: float) -> void:
	if sounds:
		sounds.play(&"caida")


## Recibe en el servidor la velocidad pico de giro y hace el ruido que le toca.
@rpc("any_peer", "call_local", "reliable")
func _request_spin(door_path: NodePath, speed: float) -> void:
	server_spin(door_path, speed, multiplayer.get_remote_sender_id())


## Recibe en el servidor un perno puesto.
@rpc("any_peer", "call_local", "reliable")
func _request_pin(door_path: NodePath) -> void:
	server_pin(door_path, multiplayer.get_remote_sender_id())


## Recibe en el servidor un raspón.
@rpc("any_peer", "call_local", "reliable")
func _request_scrape(door_path: NodePath) -> void:
	server_scrape(door_path, multiplayer.get_remote_sender_id())


## Valida un giro informado por [param sender] y emite su ruido; devuelve si lo aceptó.
func server_spin(door_path: NodePath, speed: float, sender: int) -> bool:
	var door: Door = _validate_request(door_path, sender)
	if not door or not _paced(_last_spin_msec, SPIN_PACE * report_interval):
		return false
	_last_spin_msec = Time.get_ticks_msec()
	var handling: LockpickProficiency = proficiency as LockpickProficiency
	var clamped: float = clampf(speed, 0.0, MAX_REPORTED_SPEED)
	var radius: float = handling.get_noise_radius(clamped)
	if radius <= 0.0:
		return true
	StimulusBus.broadcast(Statics.StimulusKind.NOISE, Stimulus.CAUSE_LOCKPICK,
		door.get_lock_position(), radius, wielder)
	door.server_set_spin_level(clampf(clamped / maxf(handling.loud_speed, 0.01), 0.0, 1.0),
		_get_listener_id(sender))
	return true


## Valida un perno informado por [param sender] y lo pone en la puerta; devuelve si lo aceptó.
func server_pin(door_path: NodePath, sender: int) -> bool:
	var door: Door = _validate_request(door_path, sender)
	if not door:
		return false
	var handling: LockpickProficiency = proficiency as LockpickProficiency
	var turns: float = door.turns_per_pin * handling.turns_multiplier
	if not _paced(_last_pin_msec, PIN_PACE * turns / maxf(max_progress_speed, 0.01)):
		return false
	_last_pin_msec = Time.get_ticks_msec()
	return door.server_add_pin()


## Valida un raspón informado por [param sender] y hace su ruido; devuelve si lo aceptó.
func server_scrape(door_path: NodePath, sender: int) -> bool:
	var door: Door = _validate_request(door_path, sender)
	if not door or not _paced(_last_scrape_msec, SCRAPE_INTERVAL):
		return false
	_last_scrape_msec = Time.get_ticks_msec()
	var radius: float = (proficiency as LockpickProficiency).get_scrape_radius()
	StimulusBus.broadcast(Statics.StimulusKind.NOISE, Stimulus.CAUSE_LOCKPICK,
		door.get_lock_position(), radius, wielder)
	door.server_play(&"raspon", radius, _get_listener_id(sender))
	return true


## Devuelve la puerta de [param door_path] si [param sender] puede forzarla ahora, o null.
func _validate_request(door_path: NodePath, sender: int) -> Door:
	if not multiplayer.is_server() or not wielder or not wielder.data:
		return null
	if sender != 0 and sender != wielder.data.id:
		return null
	if wielder.health and wielder.health.is_dead:
		return null
	if wielder.is_captured() or not wielder.inventory or wielder.inventory.active_item != self:
		return null
	if not (proficiency is LockpickProficiency):
		return null
	var door: Door = get_node_or_null(door_path) as Door
	if not door or not door.is_locked():
		return null
	if not _is_within_reach(door, max_distance + DISTANCE_MARGIN):
		return null
	return door


## Devuelve [code]true[/code] si pasaron al menos [param seconds] desde [param last_msec].
func _paced(last_msec: int, seconds: float) -> bool:
	return Time.get_ticks_msec() - last_msec >= int(seconds * 1000.0)


## Devuelve el peer que ya oyó el sonido en local: el emisor o, sin emisor, este.
func _get_listener_id(sender: int) -> int:
	return sender if sender != 0 else multiplayer.get_unique_id()
