class_name EtherealAttunement
extends Node

## Sintonía del etéreo con el vidente, de 0 a 1: sube con cada pulso que siente y despacio
## mientras lo ilumina una linterna, baja sola con el tiempo sin luz y se pierde al retirarse. A
## más sintonía emerge más cerca del pulso, antes, busca más y avanza más rápido bajo el haz.

signal changed(value: float)

@export var enemy: Enemy
@export var senses: EnemySenses
@export var beam: ObservedSense
## Sintonía, de 0 a 1, que suma cada pulso que siente.
@export_range(0.0, 1.0, 0.01) var pulse_gain: float = 0.25
## Sintonía que pierde por segundo.
@export var decay_per_second: float = 0.01

@export_group("Emergencia")
## Metros del radio interior del anillo de emergencia sin sintonía.
@export var inner_radius_untuned: float = 4.0
## Metros del radio interior del anillo de emergencia con toda la sintonía.
@export var inner_radius_attuned: float = 2.0
## Metros del radio exterior del anillo de emergencia sin sintonía.
@export var outer_radius_untuned: float = 9.0
## Metros del radio exterior del anillo de emergencia con toda la sintonía.
@export var outer_radius_attuned: float = 4.0
## Segundos que tarda en emerger sin sintonía.
@export var emerge_time_untuned: float = 2.0
## Segundos que tarda en emerger con toda la sintonía.
@export var emerge_time_attuned: float = 1.5

@export_group("Búsqueda")
## Segundos que busca sin sintonía.
@export var search_time_untuned: float = 12.0
## Segundos que busca con toda la sintonía.
@export var search_time_attuned: float = 30.0

@export_group("Haz")
## Sintonía que gana por segundo mientras lo ilumina una linterna.
@export var beam_gain_per_second: float = 0.03
## Fracción de su velocidad con la que se mueve iluminado, sin sintonía.
@export_range(0.0, 1.0, 0.01) var beam_speed_untuned: float = 0.0
## Fracción de su velocidad con la que se mueve iluminado, con toda la sintonía.
@export_range(0.0, 1.0, 0.01) var beam_speed_attuned: float = 0.6

var value: float = 0.0


## Escucha los estímulos que siente y la retirada del enemigo.
func _ready() -> void:
	if senses:
		senses.stimulus_perceived.connect(_on_stimulus_perceived)
	if enemy:
		enemy.retreated.connect(reset)


## En el servidor, la sube mientras lo iluminan y si no la gasta con el tiempo.
func _physics_process(delta: float) -> void:
	if not _is_server():
		return
	if is_lit():
		if beam_gain_per_second > 0.0:
			add(beam_gain_per_second * delta)
	elif value > 0.0 and decay_per_second > 0.0:
		set_value(value - decay_per_second * delta)


## Suma [param amount] a la sintonía.
func add(amount: float) -> void:
	set_value(value + amount)


## Pierde toda la sintonía.
func reset() -> void:
	set_value(0.0)


## Fija la sintonía, acotada de 0 a 1, y emite [code]changed[/code] si cambia.
func set_value(new_value: float) -> void:
	var clamped: float = clampf(new_value, 0.0, 1.0)
	if is_equal_approx(clamped, value):
		value = clamped
		return
	value = clamped
	changed.emit(value)


## Devuelve el radio interior del anillo de emergencia, en metros.
func get_inner_radius() -> float:
	return lerpf(inner_radius_untuned, inner_radius_attuned, value)


## Devuelve el radio exterior del anillo de emergencia, en metros.
func get_outer_radius() -> float:
	return maxf(lerpf(outer_radius_untuned, outer_radius_attuned, value), get_inner_radius())


## Devuelve los segundos que tarda en emerger.
func get_emerge_time() -> float:
	return lerpf(emerge_time_untuned, emerge_time_attuned, value)


## Devuelve los segundos que dura una búsqueda.
func get_search_time() -> float:
	return lerpf(search_time_untuned, search_time_attuned, value)


## Devuelve [code]true[/code] mientras lo ilumina una linterna.
func is_lit() -> bool:
	return beam != null and beam.is_observed()


## Devuelve la fracción de su velocidad con la que se mueve iluminado.
func get_beam_speed_multiplier() -> float:
	return lerpf(beam_speed_untuned, beam_speed_attuned, value)


## Sube la sintonía con cada pulso del vidente que siente.
func _on_stimulus_perceived(stimulus: Stimulus) -> void:
	if stimulus and stimulus.cause == Stimulus.CAUSE_PULSE and _is_server():
		add(pulse_gain)


## Devuelve [code]true[/code] en el servidor o sin peer.
func _is_server() -> bool:
	return multiplayer.multiplayer_peer == null or multiplayer.is_server()
