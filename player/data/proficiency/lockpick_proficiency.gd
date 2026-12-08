class_name LockpickProficiency
extends ProficiencyProfile

## Manejo de la ganzúa: cuánto ruido hace girarla, hasta qué velocidad casi no suena, qué tan
## rápido hay que girar para que un punto sensible trabe el perno y cómo se suelta. El técnico la
## tiene neutra; los demás hacen más ruido, se traban antes y teclean una secuencia más larga.

const MIN_AUDIBLE_SPEED: float = 0.1

## Multiplica todos los radios de ruido.
@export var noise_multiplier: float = 1.0

## Vueltas por segundo hasta las que la ganzúa casi no suena.
@export var quiet_speed: float = 1.2

## Vueltas por segundo a las que el ruido llega a su máximo.
@export var loud_speed: float = 3.0

## Metros de ruido girando por debajo de quiet_speed.
@export var quiet_radius: float = 3.0

## Metros de ruido apenas se pasa de quiet_speed.
@export var min_radius: float = 6.0

## Metros de ruido a loud_speed o más, y al raspar.
@export var max_radius: float = 18.0

## Puntos sensibles esperados por perno.
@export var sensitive_points_per_pin: float = 1.0

## Vueltas por segundo por encima de las que pasar por un punto sensible traba el perno.
@export var bind_speed: float = 1.6

## Vueltas antes de un punto sensible desde las que el perno tiembla; 0 sin aviso.
@export var warn_distance: float = 0.3

## Segundos para dejar de girar cuando un perno se traba, antes de que raspe.
@export var bind_grace: float = 0.35

## Flechas que hay que teclear para soltar un perno trabado.
@export var unbind_sequence_length: int = 3

## Segundos para teclear la secuencia antes de perder el avance del perno.
@export var unbind_time_limit: float = 2.5

## Multiplica las vueltas que pide cada perno.
@export var turns_multiplier: float = 1.0


## Radio de ruido, en metros, al girar a [param speed] vueltas por segundo; 0 casi quieta.
func get_noise_radius(speed: float) -> float:
	if speed < MIN_AUDIBLE_SPEED:
		return 0.0
	var radius: float = quiet_radius
	if speed > quiet_speed:
		var span: float = maxf(loud_speed - quiet_speed, 0.01)
		radius = lerpf(min_radius, max_radius, clampf((speed - quiet_speed) / span, 0.0, 1.0))
	return radius * noise_multiplier


## Radio de ruido, en metros, al raspar un perno trabado.
func get_scrape_radius() -> float:
	return max_radius * noise_multiplier
