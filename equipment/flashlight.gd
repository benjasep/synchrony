class_name Flashlight
extends Equipment

## Linterna, el único item cuyo estado es del mundo: encenderla, apagarla y los apagones largos
## valen para todos, y los apagones los decide el servidor y los perciben los enemigos. Los
## titileos breves son locales, y en manos ajenas rinde menos según la [LightProficiency].

signal toggled(is_on: bool)
##signal battery_changed(ratio: float)
##signal charge_changed(ratio: float)

const GROUP: StringName = &"flashlight"
const LENS_CLEARANCE: float = 0.05

@export var light: SpotLight3D
@export var switch_audio: AudioStreamPlayer3D

@export_group("Haz")
@export var base_range: float = 12.0
@export var base_energy: float = 4.0

@export_group("Batería")
@export var max_battery: float = 300.0
@export var base_drain: float = 1.0

@export_group("Apagones")
## Metros de alcance del estímulo de cada apagón largo.
@export var blackout_stimulus_radius: float = 20.0

var is_on: bool = false
var battery: float = 300.0

var _blackout_left: float = 0.0
var _flicker_left: float = 0.0
var _rapid_flicker_wait: float = 0.0
var _flickers_in_burst: int = 0
var _steady_light_left: float = 0.0
var _lens_transform: Transform3D = Transform3D.IDENTITY
var _aim_depth: float = 0.0


## Se apunta al grupo de linternas, llena la batería, aplica alcance y energía del haz y deja la
## luz apagada.
func _ready() -> void:
	add_to_group(GROUP)
	battery = max_battery
	_apply_light_settings()
	if light:
		_lens_transform = light.transform
		light.visible = false


## Devuelve la batería restante y si está encendida, para que sobrevivan a soltar y recoger.
func get_state() -> Dictionary:
	return {"battery": battery, "is_on": is_on}


## Restaura batería y encendido (si falta una clave: llena y apagada), ajusta la visibilidad
## de la luz y emite [code]battery_changed[/code].
## Recibe: [param state] — el diccionario que devolvió [code]get_state()[/code].
func set_state(state: Dictionary) -> void:
	battery = state.get("battery", max_battery)
	is_on = state.get("is_on", false)
	_reset_flicker()
	if light:
		light.visible = is_on
	charge_changed.emit(battery / max_battery)


## Recalcula alcance y energía del haz con la competencia del nuevo portador.
func _on_equipped() -> void:
	_reset_flicker()
	_aim_depth = get_beam_range()
	_align_beam()


## Cancela el apagón y el titileo en curso.
func _on_unequipped() -> void:
	_reset_flicker()
	if light:
		light.transform = _lens_transform


## Si está empuñada, alterna la luz en todos los peers y emite [code]used[/code].
func use() -> void:
	if not is_equipped():
		return
	set_light_state.rpc(not is_on)
	used.emit()
	
func get_charge_ratio() -> float:
	return battery / max_battery

## Enciende o apaga la luz y emite [code]toggled[/code]. Es un RPC a todos los peers porque
## la luz es estado del mundo. Ignora la orden de encender si no queda batería.
## [param value] indica si queda encendida y [param play_switch] si se accionó el interruptor.
@rpc("any_peer", "call_local", "reliable")
func set_light_state(value: bool, play_switch: bool = true) -> void:
	if value and battery <= 0.0:
		return
	var switched: bool = is_on != value
	is_on = value
	_reset_flicker()
	if light:
		light.visible = is_on
	if switched and play_switch and switch_audio:
		switch_audio.play()
	toggled.emit(is_on)


## Apunta el centro del haz al primer impacto de la mira, igual que un disparo sin dispersión.
func _physics_process(delta: float) -> void:
	super(delta)
	if not is_on or not wielder or not light:
		return
	var eye: Vector3 = wielder.get_aim_origin()
	_aim_depth = get_beam_range()
	var end: Vector3 = eye + wielder.get_aim_direction() * _aim_depth
	var hit: Dictionary = wielder.trace_aim(eye, end)
	if not hit.is_empty():
		var impact: Vector3 = hit["position"]
		_aim_depth = eye.distance_to(impact)
	_align_beam()


## La posición del haz acompaña al modelo cuando la pata del gato se vuelve a posar.
func update_held_model() -> void:
	super()
	if is_on:
		_align_beam()


func _align_beam() -> void:
	if not light or not wielder:
		return
	var eye: Vector3 = wielder.get_aim_origin()
	var forward: Vector3 = wielder.get_aim_direction().normalized()
	var depth: float = maxf(_aim_depth, LENS_CLEARANCE)
	var target: Vector3 = eye + forward * depth
	var lens: Transform3D = light.get_parent_node_3d().global_transform * _lens_transform
	var lens_depth: float = (lens.origin - eye).dot(forward)
	# Cuando el blanco queda pegado a la cámara, deja el emisor antes de la superficie.
	if lens_depth > depth - LENS_CLEARANCE:
		lens.origin = eye.lerp(lens.origin, (depth - LENS_CLEARANCE) / lens_depth)
	var beam_direction: Vector3 = lens.origin.direction_to(target)
	var rotation: Quaternion = Quaternion(-lens.basis.z.normalized(), beam_direction)
	lens.basis = Basis(rotation) * lens.basis
	light.global_transform = lens


## Con la luz encendida, gasta batería según la competencia y emite
## [code]battery_changed[/code]. Al agotarse la apaga para todos por RPC (lo envían el
## servidor y cualquier peer donde esté empuñada); si queda batería, procesa el parpadeo.
## Recibe: [param delta] — segundos desde el frame anterior.
func _process(delta: float) -> void:
	if not is_on:
		return

	battery = maxf(battery - base_drain * _get_drain_multiplier() * delta, 0.0)
	charge_changed.emit(battery / max_battery)

	if battery <= 0.0:
		if multiplayer.is_server() or is_equipped():
			set_light_state.rpc(false, false)
		return

	_process_flicker(delta)


## Avanza el corte o la pausa en curso; si no hay, el servidor sortea apagones y cada peer titileos.
func _process_flicker(delta: float) -> void:
	if not light:
		return
	var light_proficiency: LightProficiency = _get_light_proficiency()
	if not light_proficiency:
		return
	if _blackout_left > 0.0:
		_blackout_left -= delta
		if _blackout_left <= 0.0:
			_end_cut(light_proficiency)
		return
	if _flicker_left > 0.0:
		_flicker_left -= delta
		if _flicker_left <= 0.0:
			_end_cut(light_proficiency)
		return
	if _steady_light_left > 0.0:
		_steady_light_left = maxf(_steady_light_left - delta, 0.0)
		return
	if multiplayer.is_server() and _roll_blackout(light_proficiency, delta):
		return
	if light_proficiency.rapid_flicker_interval_max > 0.0:
		_rapid_flicker_wait -= delta
		if _rapid_flicker_wait <= 0.0:
			_start_rapid_flicker(light_proficiency)


## Sortea en el servidor un apagón; si sale, lo anuncia a todos y emite su estímulo.
func _roll_blackout(light_proficiency: LightProficiency, delta: float) -> bool:
	var chance: float = _get_flicker_chance()
	if not wielder or chance <= 0.0 or randf() >= chance * delta:
		return false
	var min_duration: float = maxf(light_proficiency.flicker_duration_min, 0.0)
	var max_duration: float = maxf(light_proficiency.flicker_duration_max, min_duration)
	var duration: float = randf_range(min_duration, max_duration)
	if duration <= 0.0:
		return false
	_apply_blackout.rpc(duration)
	StimulusBus.broadcast(Statics.StimulusKind.UNSTABLE_LIGHT, Stimulus.CAUSE_BLACKOUT,
		wielder.global_position, blackout_stimulus_radius, wielder)
	return true


## Deja el haz a oscuras [param duration] segundos en todos los peers, si sigue encendida en mano.
@rpc("authority", "call_local", "reliable")
func _apply_blackout(duration: float) -> void:
	if not is_on or not is_equipped() or not light or duration <= 0.0:
		return
	_flicker_left = 0.0
	_steady_light_left = 0.0
	_blackout_left = duration
	_begin_cut()


## Empieza un titileo breve local con la duración de la competencia.
func _start_rapid_flicker(light_proficiency: LightProficiency) -> void:
	var min_duration: float = maxf(light_proficiency.rapid_flicker_duration_min, 0.0)
	var max_duration: float = maxf(light_proficiency.rapid_flicker_duration_max, min_duration)
	_flicker_left = randf_range(min_duration, max_duration)
	if _flicker_left > 0.0:
		_begin_cut()


## Apaga el haz, cuenta un corte más de la ráfaga y programa el siguiente titileo.
func _begin_cut() -> void:
	_flickers_in_burst += 1
	light.light_energy = 0.0
	_schedule_rapid_flicker()


## Devuelve el haz a su energía y, si la ráfaga llegó a su límite, empieza la pausa encendida.
func _end_cut(light_proficiency: LightProficiency) -> void:
	_blackout_left = 0.0
	_flicker_left = 0.0
	light.light_energy = base_energy * _get_energy_multiplier()
	if _flickers_in_burst >= clampi(light_proficiency.flicker_burst_limit, 1, 3):
		_start_steady_light()


## Devuelve [code]true[/code] mientras dura un apagón largo.
func is_blacked_out() -> bool:
	return _blackout_left > 0.0


## Devuelve [code]true[/code] si el haz alumbra para el mundo: encendida, en una mano viva, con
## batería y sin apagón. Los titileos breves son locales y no cuentan.
func is_beam_lit() -> bool:
	if not is_on or not is_equipped() or not light or not light.is_inside_tree():
		return false
	if battery <= 0.0 or is_blacked_out():
		return false
	return wielder.health == null or not wielder.health.is_dead


## Devuelve de dónde sale el haz, en global.
func get_beam_origin() -> Vector3:
	return light.global_position if light else global_position


## Devuelve hacia dónde apunta el haz, en global y normalizado.
func get_beam_direction() -> Vector3:
	var frame: Basis = light.global_basis if light else global_basis
	return -frame.z.normalized()


## Devuelve el semiángulo del cono del haz, en radianes.
func get_beam_half_angle() -> float:
	return deg_to_rad(light.spot_angle) if light else 0.0


## Devuelve el alcance del haz, en metros, con el multiplicador del portador.
func get_beam_range() -> float:
	return base_range * _get_range_multiplier()


## Cancela el apagón y el titileo en curso al encender, apagar, restaurar o cambiar de portador.
func _reset_flicker() -> void:
	_blackout_left = 0.0
	_flicker_left = 0.0
	_start_steady_light()
	_schedule_rapid_flicker()
	_apply_light_settings()


## Deja la luz estable varios segundos antes de permitir una nueva ráfaga de fallos.
func _start_steady_light() -> void:
	_flickers_in_burst = 0
	_steady_light_left = 0.0
	var light_proficiency: LightProficiency = _get_light_proficiency()
	if not light_proficiency:
		return
	var min_duration: float = maxf(light_proficiency.steady_duration_min, 0.0)
	var max_duration: float = maxf(light_proficiency.steady_duration_max, min_duration)
	_steady_light_left = randf_range(min_duration, max_duration)


## Programa la pausa encendida antes del siguiente titileo breve; el técnico los desactiva.
func _schedule_rapid_flicker() -> void:
	_rapid_flicker_wait = 0.0
	var light_proficiency: LightProficiency = _get_light_proficiency()
	if not light_proficiency or light_proficiency.rapid_flicker_interval_max <= 0.0:
		return
	var min_interval: float = maxf(light_proficiency.rapid_flicker_interval_min, 0.0)
	var max_interval: float = maxf(light_proficiency.rapid_flicker_interval_max, min_interval)
	_rapid_flicker_wait = randf_range(min_interval, max_interval)


## Aplica a la luz el alcance y la energía base escalados por la competencia del portador.
func _apply_light_settings() -> void:
	if not light:
		return
	light.spot_range = base_range * _get_range_multiplier()
	light.light_energy = base_energy * _get_energy_multiplier()


## Devuelve: la competencia cacheada como [LightProficiency], o [code]null[/code] si no hay
## portador o no es de luz.
func _get_light_proficiency() -> LightProficiency:
	return proficiency as LightProficiency


## Devuelve el multiplicador de alcance de la competencia, o 1.0 sin ella.
func _get_range_multiplier() -> float:
	var light_proficiency: LightProficiency = _get_light_proficiency()
	return light_proficiency.range_multiplier if light_proficiency else 1.0


## Devuelve el multiplicador de energía del haz de la competencia, o 1.0 sin ella.
func _get_energy_multiplier() -> float:
	var light_proficiency: LightProficiency = _get_light_proficiency()
	return light_proficiency.energy_multiplier if light_proficiency else 1.0


## Devuelve la probabilidad de parpadeo por segundo de la competencia, o 0.0 sin ella.
func _get_flicker_chance() -> float:
	var light_proficiency: LightProficiency = _get_light_proficiency()
	return light_proficiency.flicker_chance if light_proficiency else 0.0


## Devuelve el multiplicador de consumo de batería de la competencia, o 1.0 sin ella.
func _get_drain_multiplier() -> float:
	var light_proficiency: LightProficiency = _get_light_proficiency()
	return light_proficiency.drain_multiplier if light_proficiency else 1.0
