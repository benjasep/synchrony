class_name CardDeck
extends Equipment

## Mazo del vidente: da el pulso de eco a quien lo empuña.

const PULSE_SCENE: PackedScene = preload("res://player/abilities/seer_echo_ability.tscn")

## Metros de alcance base del estímulo del pulso.
@export var pulse_stimulus_radius: float = 40.0
## Segundos tras el pulso a los que avisa hacia dónde se movió el portador; lo que dura el pulso.
@export var pulse_heading_delay: float = 2.5
## Metros en planta que tiene que moverse el portador durante el pulso para que haya rumbo.
@export var pulse_heading_min_distance: float = 0.5

var _echo_mode: VisionMode
var _pulse: SeerEchoAbility


## Devuelve el pulso de eco del mazo.
func get_ability() -> PlayerAbility:
	return _pulse


## Crea el pulso de eco del portador local y le pasa a la visión de eco.
func _on_equipped() -> void:
	if not wielder.is_local_player() or not wielder.perception:
		return
	var handling: CardDeckProficiency = proficiency as CardDeckProficiency
	if not handling or not handling.echo_vision:
		return
	if not _pulse:
		_echo_mode = handling.echo_vision.duplicate() as VisionMode
		_echo_mode.perception_radius *= handling.radius_multiplier
		_pulse = PULSE_SCENE.instantiate() as SeerEchoAbility
		_pulse.echo_mode = _echo_mode
		_pulse.pulse_radius *= handling.radius_multiplier
		_pulse.pulse_speed *= handling.radius_multiplier
		add_child(_pulse)
		_pulse.setup(wielder)
		_pulse.activated.connect(_on_pulse_activated)
	_pulse.set_equipped(true)
	wielder.perception.transition_vision_mode(_echo_mode, handling.transition_duration)


## Desactiva el pulso y devuelve al portador su visión normal.
func _on_unequipped() -> void:
	if not _pulse:
		return
	_pulse.set_equipped(false)
	var handling: CardDeckProficiency = proficiency as CardDeckProficiency
	wielder.perception.transition_vision_mode(wielder.profile.vision_mode, handling.transition_duration)


## Avisa al servidor de que se lanzó el pulso.
func _on_pulse_activated() -> void:
	_announce_pulse.rpc_id(Statics.SERVER_ID)


## Emite en el servidor el estímulo del pulso desde la posición del portador y programa su rumbo.
@rpc("any_peer", "call_local", "reliable")
func _announce_pulse() -> void:
	if not multiplayer.is_server() or not wielder:
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id != 0 and sender_id != wielder.data.id:
		return
	var origin: Vector3 = wielder.global_position
	var radius: float = get_pulse_stimulus_radius()
	StimulusBus.broadcast(Statics.StimulusKind.PULSE, Stimulus.CAUSE_PULSE, origin, radius, wielder)
	if is_inside_tree():
		get_tree().create_timer(pulse_heading_delay, false).timeout.connect(
			_announce_pulse_heading.bind(origin, radius, wielder.get_instance_id()))


## Emite en el servidor, desde donde se lanzó el pulso, hacia dónde se movió después quien lo lanzó.
func _announce_pulse_heading(origin: Vector3, radius: float, carrier_id: int) -> void:
	var carrier: Player = instance_from_id(carrier_id) as Player
	if not carrier or not carrier.is_inside_tree():
		return
	StimulusBus.broadcast(Statics.StimulusKind.PULSE, Stimulus.CAUSE_PULSE_HEADING, origin, radius,
		carrier, get_pulse_heading(origin, carrier.global_position))


## Devuelve el rumbo en planta de [param from] a [param to], o cero si se movió menos del mínimo.
func get_pulse_heading(from: Vector3, to: Vector3) -> Vector3:
	var offset: Vector3 = Vector3(to.x - from.x, 0.0, to.z - from.z)
	if offset.length() < pulse_heading_min_distance:
		return Vector3.ZERO
	return offset.normalized()


## Devuelve el alcance del estímulo del pulso para el portador actual.
func get_pulse_stimulus_radius() -> float:
	var handling: CardDeckProficiency = proficiency as CardDeckProficiency
	if not handling:
		return pulse_stimulus_radius
	return pulse_stimulus_radius * handling.radius_multiplier
