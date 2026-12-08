extends SoundBank

## Reproduce los sonidos espaciales de la Pesadilla a partir de sus eventos de combate.

@export var enemy: Enemy
@export var combat: EnemyCombat
## Segundos entre los tics ambientales mientras la Pesadilla está presente.
@export var tick_interval: Vector2 = Vector2(8.0, 14.0)

@onready var _tick_timer: Timer = $IntervaloTick
@onready var _tick_audio: AudioStreamPlayer3D = $tick
@onready var _roar_audio: AudioStreamPlayer3D = $rugido
@onready var _bite_audio: AudioStreamPlayer3D = $mordida
@onready var _separation_audio: AudioStreamPlayer3D = $separacion


func _ready() -> void:
	_on_enemy_returned()


func _on_enemy_returned() -> void:
	if multiplayer.is_server():
		_tick_timer.start(randf_range(tick_interval.x, tick_interval.y))


func _on_enemy_retreated() -> void:
	_tick_timer.stop()
	_tick_audio.stop()
	_roar_audio.stop()
	_bite_audio.stop()


func _on_tick_timeout() -> void:
	if enemy.is_retreated:
		return
	if not combat.is_busy() and not _roar_audio.playing:
		_play_tick.rpc()
	_on_enemy_returned()


@rpc("authority", "call_local", "unreliable")
func _play_tick() -> void:
	if not enemy.is_retreated and not _roar_audio.playing:
		play(&"tick")


func _on_hit_received() -> void:
	play(&"dolor")


func _on_attack_started(_target: Player) -> void:
	_tick_audio.stop()
	play(&"rugido")


func _on_grab_event(event: StringName, victim: Player) -> void:
	match event:
		&"mordida":
			if victim and victim.is_captured():
				_roar_audio.stop()
				play(&"mordida")
		GrabAttack.EVENT_RELEASE_VICTIM:
			_bite_audio.stop()


func _on_victim_separated(victim: Player) -> void:
	_bite_audio.stop()
	var head: RigidBody3D = victim.capture.get_head_piece()
	_separation_audio.global_position = head.global_position if head else global_position
	play(&"separacion")


func _on_grab_finished() -> void:
	_bite_audio.stop()
