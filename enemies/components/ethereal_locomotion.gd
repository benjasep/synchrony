class_name EtherealLocomotion
extends EnemyLocomotion

## Locomoción del etéreo: flota en línea recta atravesando muros a ras del suelo que pisa, y se
## hunde bajo el suelo para emerger en otro sitio. Bajo el haz de una linterna avanza según su
## sintonía y no puede hundirse. El servidor simula el movimiento y replica la posición y el
## avance de la animación del suelo.

signal sink_started(point: Vector3)
signal emerge_started(point: Vector3)
signal emerged(point: Vector3)

enum SinkPhase {
	NONE,
	SINKING,
	SUNK,
	EMERGING,
}

const GROUND_COLLISION_MASK: int = 1

@export var attunement: EtherealAttunement
@export var beam: ObservedSense
## Agente de [LevelNavigation] cuya malla toma como el suelo por el que andan los jugadores.
@export var navigation_agent: StringName = LevelNavigation.PLAYER_AGENT

@export_group("Suelo")
## Metros sobre sus pies desde los que busca el suelo.
@export var step_height: float = 0.6
## Metros bajo sus pies hasta los que busca el suelo.
@export var ground_probe_depth: float = 6.0
## Velocidad, en m/s, con que sube o baja hasta el suelo que pisa.
@export var height_speed: float = 3.0

@export_group("Giro")
## Fracción de la velocidad que conserva mientras gira de espaldas a donde va.
@export_range(0.0, 1.0, 0.05) var min_turn_factor: float = 0.5

@export_group("Hundirse")
## Segundos que tarda en hundirse.
@export var sink_time: float = 0.5
## Segundos que pasa bajo el suelo antes de emerger.
@export var sunk_time: float = 0.0
## Metros que baja bajo el suelo; más que su alto, para quedar entero debajo.
@export var sink_depth: float = 3.3
## Metros de alto del cuerpo: mientras queda entero bajo el suelo no tiene hitboxes.
@export var body_height: float = 3.1
## Segundos que tarda en emerger si no tiene sintonía que lo diga.
@export var default_emerge_time: float = 2.0

## Fase y avance normalizado para que cada peer reproduzca la pose junto a la posición.
@export_storage var ground_animation: Vector2 = Vector2.ZERO

var _phase: SinkPhase = SinkPhase.NONE
var _phase_time: float = 0.0
var _phase_duration: float = 0.0
var _surface_y: float = 0.0
var _emerge_point: Vector3 = Vector3.ZERO
var _emerge_y: float = 0.0
var _buried: bool = false


## Abandona la hundida en curso si el enemigo se retira o reaparece.
func _ready() -> void:
	super()
	if enemy:
		enemy.retreated.connect(_abort_sink)
		enemy.returned.connect(_abort_sink)


## Se hunde donde está y emerge en [param point]; hundiéndose, solo cambia dónde emerge.
func sink_and_emerge(point: Vector3) -> bool:
	if not _is_server() or not enemy:
		return false
	match _phase:
		SinkPhase.SINKING, SinkPhase.SUNK:
			_emerge_point = point
			return true
		SinkPhase.EMERGING:
			return false
	if not can_sink():
		return false
	halt()
	enemy.velocity = Vector3.ZERO
	_emerge_point = point
	_surface_y = enemy.global_position.y
	_set_phase(SinkPhase.SINKING, sink_time)
	sink_started.emit(point)
	return true


## Devuelve [code]true[/code] si ahora puede empezar a hundirse: nunca mientras lo iluminan.
func can_sink() -> bool:
	if not enemy or enemy.is_retreated or _phase != SinkPhase.NONE or is_lit():
		return false
	return combat == null or not combat.is_busy()


## Devuelve [code]true[/code] mientras lo ilumina una linterna.
func is_lit() -> bool:
	return beam != null and beam.is_observed()


## Devuelve la fracción de su velocidad con la que se mueve ahora: 1 sin luz.
func get_speed_multiplier() -> float:
	if not is_lit():
		return 1.0
	return attunement.get_beam_speed_multiplier() if attunement else 0.0


## Devuelve la fase de la hundida en curso.
func get_sink_phase() -> SinkPhase:
	return _phase


## Devuelve el nombre de la fase de la hundida en curso.
func get_sink_phase_name() -> String:
	match _phase:
		SinkPhase.SINKING:
			return "hundiéndose"
		SinkPhase.SUNK:
			return "hundido"
		SinkPhase.EMERGING:
			return "emergiendo"
	return "a flote"


## Devuelve [code]true[/code] mientras se hunde, está hundido o emerge.
func is_sinking() -> bool:
	return _phase != SinkPhase.NONE


## Devuelve [code]true[/code] mientras tiene el cuerpo entero bajo el suelo.
func is_underground() -> bool:
	return _buried


## Devuelve cuánto lleva de la fase en curso, de 0 a 1.
func get_phase_progress() -> float:
	if _phase == SinkPhase.NONE:
		return 0.0
	if _phase_duration <= 0.0:
		return 1.0
	return clampf(_phase_time / _phase_duration, 0.0, 1.0)


## Devuelve dónde emergerá o emergió la última vez.
func get_emerge_point() -> Vector3:
	return _emerge_point


## Devuelve los segundos que tarda en emerger.
func get_emerge_time() -> float:
	return attunement.get_emerge_time() if attunement else default_emerge_time


## Devuelve los segundos que tarda una hundida entera, de hundirse a terminar de emerger.
func get_sink_duration() -> float:
	return sink_time + sunk_time + get_emerge_time()


## Devuelve la altura del suelo bajo [param point], o la de [param point] si no lo encuentra.
func find_ground_height(point: Vector3) -> float:
	var hit: Dictionary = _probe_ground(point)
	return (hit["position"] as Vector3).y if not hit.is_empty() else point.y


## Devuelve el punto de la malla de los jugadores más cercano a [param target].
func get_nearest_reachable_point(target: Vector3) -> Vector3:
	var region: LevelNavigation = LevelNavigation.find(navigation_agent)
	if not region or not region.is_baked or region.get_polygon_count() == 0:
		return target
	return NavigationServer3D.map_get_closest_point(region.get_navigation_map(), target)


## Devuelve el punto de la malla de los jugadores más cercano a [param target]: llega a todos.
func get_closest_reachable_point(target: Vector3, _squeeze_allowed: bool = true) -> Vector3:
	return get_nearest_reachable_point(target)


## Avanza la hundida en curso o flota hacia el destino, sin pararse al llegar.
func _advance(delta: float) -> void:
	if _phase != SinkPhase.NONE:
		_advance_sink(delta)
		return
	if not is_moving:
		return
	var to_target: Vector3 = _target - enemy.global_position
	to_target.y = 0.0
	var distance: float = to_target.length()
	if distance <= arrive_distance:
		_slide(enemy.velocity, delta)
		_finish_arrived()
		return
	var pace: float = get_speed_multiplier()
	_glide_towards(to_target / distance, _speed * pace, delta, pace)


## Frena flotando hasta pararse, o avanza la hundida en curso.
func _brake(delta: float) -> void:
	if _phase != SinkPhase.NONE:
		_braking = false
		_advance_sink(delta)
		return
	var flat: Vector2 = Vector2(enemy.velocity.x, enemy.velocity.z).move_toward(Vector2.ZERO,
		braking * delta)
	_slide(Vector3(flat.x, 0.0, flat.y), delta)
	if flat.length_squared() < 0.0001:
		_braking = false
		enemy.velocity = Vector3.ZERO


## No planea nada: va en línea recta a cualquier sitio.
func _plan(_target_point: Vector3) -> bool:
	return true


## Llega a cualquier sitio.
func _can_reach(_target_point: Vector3, _squeeze_allowed: bool) -> bool:
	return true


## Gira hacia [param direction] a [param turn_scale] de su giro y avanza hacia donde mira, más
## lento cuanto más le falta girar.
func _glide_towards(direction: Vector3, speed: float, delta: float,
		turn_scale: float = 1.0) -> void:
	_turn_towards(direction, delta * turn_scale)
	var facing: Vector3 = get_facing()
	var factor: float = lerpf(min_turn_factor, 1.0, clampf(facing.dot(direction), 0.0, 1.0))
	var current: float = Vector2(enemy.velocity.x, enemy.velocity.z).length()
	var wanted: float = speed * factor
	var rate: float = acceleration if wanted > current else braking
	_slide(facing * move_toward(current, wanted, rate * delta), delta)


## Se desplaza [param velocity] un frame sin chocar con nada y se ajusta al suelo que pisa.
func _slide(velocity: Vector3, delta: float) -> void:
	enemy.velocity = velocity
	var next: Vector3 = enemy.global_position + velocity * delta
	var hit: Dictionary = _probe_ground(next)
	if not hit.is_empty():
		next.y = move_toward(next.y, (hit["position"] as Vector3).y, height_speed * delta)
	enemy.global_position = next


## Lanza un rayo hacia abajo contra el mundo desde un poco por encima de [param point].
func _probe_ground(point: Vector3) -> Dictionary:
	if not enemy or not enemy.is_inside_tree():
		return {}
	var from: Vector3 = point + Vector3.UP * step_height
	var to: Vector3 = point + Vector3.DOWN * ground_probe_depth
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, to,
		GROUND_COLLISION_MASK, [enemy.get_rid()])
	return enemy.get_world_3d().direct_space_state.intersect_ray(query)


## Avanza un frame la fase de la hundida en curso.
func _advance_sink(delta: float) -> void:
	enemy.velocity = Vector3.ZERO
	_phase_time += delta
	var progress: float = get_phase_progress()
	ground_animation.y = progress
	var position: Vector3 = enemy.global_position
	match _phase:
		SinkPhase.SINKING:
			position.y = lerpf(_surface_y, _surface_y - sink_depth, smoothstep(0.0, 1.0, progress))
			enemy.global_position = position
			_update_buried(_surface_y)
			if progress >= 1.0:
				_set_phase(SinkPhase.SUNK, sunk_time)
				if sunk_time <= 0.0:
					_begin_emerging()
		SinkPhase.SUNK:
			if progress >= 1.0:
				_begin_emerging()
		SinkPhase.EMERGING:
			position.y = lerpf(_emerge_y - sink_depth, _emerge_y, smoothstep(0.0, 1.0, progress))
			enemy.global_position = position
			_update_buried(_emerge_y)
			if progress >= 1.0:
				_set_phase(SinkPhase.NONE, 0.0)
				_set_buried(false)
				emerged.emit(_emerge_point)


## Pasa bajo el suelo al punto de emergencia y empieza a subir.
func _begin_emerging() -> void:
	_emerge_y = find_ground_height(_emerge_point)
	enemy.global_position = Vector3(_emerge_point.x, _emerge_y - sink_depth, _emerge_point.z)
	_set_phase(SinkPhase.EMERGING, get_emerge_time())
	_update_buried(_emerge_y)
	emerge_started.emit(_emerge_point)


## Apaga las hitboxes con el cuerpo entero bajo el suelo a [param ground_y]; si no, las enciende.
func _update_buried(ground_y: float) -> void:
	_set_buried(enemy.global_position.y + body_height <= ground_y)


## Apunta si está enterrado y enciende o apaga sus hitboxes al cambiar.
func _set_buried(buried: bool) -> void:
	if buried == _buried:
		return
	_buried = buried
	_set_hitboxes(not buried)


## Entra en [param phase] con una duración de [param duration] segundos.
func _set_phase(phase: SinkPhase, duration: float) -> void:
	_phase = phase
	_phase_time = 0.0
	_phase_duration = duration
	ground_animation = Vector2(phase, 0.0)


## Enciende o apaga las hitboxes del enemigo.
func _set_hitboxes(active: bool) -> void:
	for hitbox: Hitbox in enemy.hitboxes:
		hitbox.set_active(active and not enemy.is_hidden)


## Olvida la hundida en curso; las hitboxes quedan a cargo de [Enemy].
func _abort_sink() -> void:
	_set_phase(SinkPhase.NONE, 0.0)
	_buried = false
