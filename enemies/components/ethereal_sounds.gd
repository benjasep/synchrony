extends SoundBank

## Sonidos espaciales del Etéreo. El servidor marca los pasos y las transiciones del suelo.
## La mezcla de radio sigue la distancia a la cámara de cada jugador.

const RADIO_MEDIUM: StringName = &"radio_medio"
const RADIO_NEAR: StringName = &"radio_cerca"
const RADIO_FADE_SPEED: float = 4.0

@export var enemy: Enemy
@export var locomotion: EtherealLocomotion
@export_range(0.2, 2.0, 0.05, "suffix:m") var step_distance: float = 0.95
@export var radio_far_distance: float = 12.0
@export var radio_middle_distance: float = 6.0
@export var radio_near_distance: float = 2.0

var _step_progress: float = 0.0
var _radio_suppressed: bool = false

@onready var _step_audio: AudioStreamPlayer3D = $paso
@onready var _sink_audio: AudioStreamPlayer3D = $hundirse
@onready var _emerge_audio: AudioStreamPlayer3D = $aparecer


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server() or enemy.is_retreated or locomotion.is_sinking():
		return
	var velocity: Vector3 = enemy.velocity
	_step_progress += Vector2(velocity.x, velocity.z).length() * delta
	if _step_progress >= step_distance:
		_step_progress = fposmod(_step_progress, step_distance)
		_play_step.rpc()


func _process(delta: float) -> void:
	var camera: Camera3D = get_viewport().get_camera_3d()
	var near: float = 0.0
	var medium: float = 0.0
	if camera and not _radio_suppressed and not enemy.is_retreated:
		var distance: float = global_position.distance_to(camera.global_position)
		near = 1.0 - smoothstep(radio_near_distance, radio_middle_distance, distance)
		medium = (1.0 - smoothstep(radio_middle_distance, radio_far_distance, distance)) * (1.0 - near)
	_fade_radio(RADIO_MEDIUM, medium, delta)
	_fade_radio(RADIO_NEAR, near, delta)


func _fade_radio(event: StringName, target: float, delta: float) -> void:
	var current: float = get_level(event)
	if not is_equal_approx(current, target):
		set_level(event, move_toward(current, target, RADIO_FADE_SPEED * delta))


@rpc("authority", "call_local", "unreliable")
func _play_step() -> void:
	if not enemy.is_retreated and not _radio_suppressed:
		play(&"paso")


func _on_hit_received() -> void:
	play(&"dolor")


func _on_sink_started(_destination: Vector3) -> void:
	_play_ground_transition.rpc(true, enemy.global_position)


func _on_emerge_started(_destination: Vector3) -> void:
	# La locomoción ya lo situó debajo del punto exacto de la superficie.
	var surface: Vector3 = enemy.global_position + Vector3.UP * locomotion.sink_depth
	_play_ground_transition.rpc(false, surface)


@rpc("authority", "call_local", "reliable")
func _play_ground_transition(sinking: bool, point: Vector3) -> void:
	_radio_suppressed = sinking
	if sinking:
		_step_progress = 0.0
		_step_audio.stop()
		_sink_audio.global_position = point
		play(&"hundirse")
	else:
		_emerge_audio.global_position = point
		play(&"aparecer")


func _on_enemy_retreated() -> void:
	_step_progress = 0.0
	_step_audio.stop()
	_sink_audio.stop()
	_emerge_audio.stop()
	set_level(RADIO_MEDIUM, 0.0)
	set_level(RADIO_NEAR, 0.0)


func _on_enemy_returned() -> void:
	_play_ground_transition(false, enemy.global_position)
