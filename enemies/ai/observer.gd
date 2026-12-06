class_name Observer
extends RefCounted

## Quien puede ver algo desde un punto: un haz de linterna, unos ojos. Mira desde
## [code]origin[/code] hacia [code]direction[/code], dentro de un cono de semiángulo
## [code]half_angle[/code] (radianes) y hasta [code]max_range[/code] metros.

var origin: Vector3 = Vector3.ZERO
var direction: Vector3 = Vector3.FORWARD
var half_angle: float = 0.0
var max_range: float = 0.0
var source: Node = null


## Crea un observador con la dirección normalizada.
static func create(from: Vector3, towards: Vector3, cone_half_angle: float, reach: float,
		owner_node: Node = null) -> Observer:
	var observer: Observer = Observer.new()
	observer.origin = from
	observer.direction = towards.normalized() if towards.length_squared() > 0.0 \
		else Vector3.FORWARD
	observer.half_angle = cone_half_angle
	observer.max_range = reach
	observer.source = owner_node
	return observer


## Devuelve [code]true[/code] si [param point] cae dentro de su cono y su alcance, sin mirar muros.
func covers(point: Vector3) -> bool:
	var offset: Vector3 = point - origin
	var distance: float = offset.length()
	if distance > max_range:
		return false
	if distance < 0.001:
		return true
	return offset.dot(direction) >= cos(clampf(half_angle, 0.0, PI)) * distance
