class_name ImpactBurst
extends Node3D

## Efecto de impacto de un solo uso: dispara a la vez todas sus [CPUParticles3D] hijas en cuanto
## entra al árbol, ya colocado, y se libera solo cuando acaba la más larga.

## Segundos de margen tras la última partícula antes de liberarse.
@export var free_margin: float = 0.25

var _time_left: float = 0.0


## Lanza las partículas desde el transform ya puesto y calcula cuándo liberarse.
func _ready() -> void:
	_time_left = get_duration()
	for particles: CPUParticles3D in get_particles():
		particles.restart()


## Cuenta el tiempo y se libera al acabar.
func _process(delta: float) -> void:
	_time_left -= delta
	if _time_left <= 0.0:
		queue_free()


## Devuelve sus [CPUParticles3D] hijas.
func get_particles() -> Array[CPUParticles3D]:
	var found: Array[CPUParticles3D] = []
	for child: Node in get_children():
		var particles: CPUParticles3D = child as CPUParticles3D
		if particles:
			found.append(particles)
	return found


## Devuelve los segundos que vive: la vida de la partícula más larga más el margen.
func get_duration() -> float:
	var longest: float = 0.0
	for particles: CPUParticles3D in get_particles():
		longest = maxf(longest, particles.lifetime / maxf(particles.speed_scale, 0.001))
	return longest + free_margin
