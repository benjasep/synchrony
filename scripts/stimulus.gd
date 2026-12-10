class_name Stimulus
extends RefCounted

## Algo perceptible que acaba de pasar en el mundo: un disparo, una carrera, el pulso del vidente,
## un apagón de la linterna.

const CAUSE_SHOT: StringName = &"disparo"
const CAUSE_SPRINT: StringName = &"carrera"
const CAUSE_PULSE: StringName = &"pulso"
const CAUSE_BLACKOUT: StringName = &"apagon"
const CAUSE_PULSE_HEADING: StringName = &"pulso_rumbo"
const CAUSE_LOCKPICK: StringName = &"ganzua"

var kind: Statics.StimulusKind = Statics.StimulusKind.NOISE
var cause: StringName = &""
var position: Vector3 = Vector3.ZERO
var radius: float = 0.0
var source: Node3D = null
var direction: Vector3 = Vector3.ZERO
var time_msec: int = 0
## Metros que puede distar [code]position[/code] de donde pasó de verdad, para quien lo percibió.
var uncertainty: float = 0.0


## Devuelve una copia percibida en [param point] con [param error] metros de incertidumbre.
func heard_at(point: Vector3, error: float) -> Stimulus:
	var copy: Stimulus = Stimulus.new()
	copy.kind = kind
	copy.cause = cause
	copy.position = point
	copy.radius = radius
	copy.source = source
	copy.direction = direction
	copy.time_msec = time_msec
	copy.uncertainty = error
	return copy


## Devuelve [code]true[/code] si [param point] queda dentro del alcance del estímulo.
func reaches(point: Vector3) -> bool:
	return position.distance_squared_to(point) <= radius * radius
