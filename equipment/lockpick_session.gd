class_name LockpickSession
extends RefCounted

## Minijuego local de la ganzúa: la mano dibuja círculos con el ratón y la ganzúa sigue su
## posición alrededor del centro de su propio círculo; el giro neto sube el perno actual y girar
## rápido hace ruido. Pasar rápido por un punto sensible traba el perno: se suelta tecleando una
## secuencia de flechas a tiempo, raspa con una tecla equivocada o si se sigue girando, y si se
## acaba el tiempo el perno vuelve a empezar.

signal started
signal ended
signal pin_set(index: int)
signal warned
signal bound
signal key_typed(index: int)
signal unbound
signal scraped
signal dropped(lost_ratio: float)
signal completed

enum Arrow { UP, LEFT, DOWN, RIGHT }

const SPEED_SMOOTHING: float = 0.08
const SPEED_WINDOW: float = 0.6
const SPEED_GAP: float = 0.05
const SPEED_BASELINE: float = 0.05
const FIT_MIN_TIME: float = 0.1
const FIT_MIN_SAMPLES: int = 6
const FIT_MIN_RADIUS: float = 3.0
const FIT_MIN_SPREAD: float = 0.25
const FIT_SPREAD_RATIO: float = 1.5
const FIT_ROUND_STRETCH: float = 1.35
const FIT_OVAL_HOLD: float = 0.1
const FIT_MIN_SWEEP: float = 0.5
const FIT_MAX_RESIDUAL: float = 0.2
const FIT_MAX_STRETCH: float = 6.0
const FIT_TERMS: int = 5
const POINT_RANGE_MIN: float = 0.15
const POINT_RANGE_MAX: float = 0.85
const REACH_TIME: float = 1.5
const PRESENCE_NONE: float = 0.1
const PRESENCE_FULL: float = 0.5
const TRAIL_TIME: float = 0.5


## Una muestra de la mano para la estela del HUD.
class TrailPoint:
	extends RefCounted

	var angle: float = 0.0
	var time: float = 0.0
	var joined: bool = false
	var back: bool = false


var center_time: float = 0.5
var min_cursor_radius: float = 3.0
var min_reach_ratio: float = 0.25
var max_step_turn: float = deg_to_rad(100.0)
var max_progress_speed: float = 3.0
var bind_slack: float = 0.1
var scrape_penalty: float = 0.5

var proficiency: LockpickProficiency = null
var active: bool = false
var pins: int = 0
var pins_set: int = 0
var turns_per_pin: float = 1.5
var progress: float = 0.0
var angle: float = -PI * 0.5
var presence: float = 0.0
var speed: float = 0.0
var clock: float = 0.0

var _hand_offset: Vector2 = Vector2.ZERO
var _reach: float = 0.0
var _has_angle: bool = false
var _trail: Array[TrailPoint] = []
var _unwrapped: float = 0.0
var _pin_start: float = 0.0
var _high: float = 0.0
var _low: float = 0.0
var _excursion: float = 0.0
var _hand_position: Vector2 = Vector2.ZERO
var _last_position: Vector2 = Vector2.ZERO
var _last_motion_time: float = 0.0
var _samples: PackedVector2Array = PackedVector2Array()
var _sample_times: PackedFloat64Array = PackedFloat64Array()
var _fit_center: Vector2 = Vector2.ZERO
var _fit_axis: Vector2 = Vector2.RIGHT
var _fit_stretch: float = 1.0
var _oval_time: float = 0.0
var _instant_speed: float = 0.0
var _speed_stage: float = 0.0
var _peak_speed: float = 0.0
var _bound: bool = false
var _bound_elapsed: float = 0.0
var _bound_anchor: float = 0.0
var _sequence: Array[int] = []
var _typed: int = 0
var _points: Array[float] = []
var _warned_point: int = -1
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


## Empieza a forzar una cerradura de [param total_pins] con [param already_set] ya puestos.
func begin(total_pins: int, already_set: int, pin_turns: float, profile: LockpickProficiency,
		rng_seed: int = 0) -> void:
	proficiency = profile
	pins = maxi(total_pins, 1)
	pins_set = clampi(already_set, 0, pins)
	turns_per_pin = maxf(pin_turns * (profile.turns_multiplier if profile else 1.0), 0.05)
	if rng_seed != 0:
		_rng.seed = rng_seed
	else:
		_rng.randomize()
	_hand_offset = Vector2.ZERO
	_reach = 0.0
	_has_angle = false
	_trail.clear()
	angle = -PI * 0.5
	presence = 0.0
	clock = 0.0
	_unwrapped = 0.0
	_hand_position = Vector2.ZERO
	_last_position = Vector2.ZERO
	_last_motion_time = 0.0
	_samples.clear()
	_sample_times.clear()
	_instant_speed = 0.0
	_speed_stage = 0.0
	_oval_time = 0.0
	speed = 0.0
	_peak_speed = 0.0
	active = true
	_start_pin()
	started.emit()
	if pins_set >= pins:
		completed.emit()
		end()


## Deja de forzar; lo puesto queda en la puerta.
func end() -> void:
	if not active:
		return
	active = false
	_bound = false
	_sequence.clear()
	_typed = 0
	speed = 0.0
	_speed_stage = 0.0
	_instant_speed = 0.0
	ended.emit()


## Mueve la mano con el movimiento relativo del ratón, en píxeles.
func feed_motion(relative: Vector2) -> void:
	if not active:
		return
	_hand_offset += relative
	_hand_position += relative


## Teclea [param direction], una [enum Arrow], en la secuencia del perno trabado; devuelve si
## había secuencia.
func feed_key(direction: int) -> bool:
	if not active or not _bound:
		return false
	if direction != _sequence[_typed]:
		_scrape()
		return true
	_typed += 1
	key_typed.emit(_typed - 1)
	if _typed >= _sequence.size():
		_bound = false
		_sequence.clear()
		_typed = 0
		unbound.emit()
	return true


## Avanza el minijuego [param delta] segundos.
func tick(delta: float) -> void:
	if not active or delta <= 0.0:
		return
	clock += delta
	_prune_trail()
	_follow_hand(delta)
	_measure_speed(delta)
	var gain: float = _update_excursion()
	if _bound:
		_tick_bound(delta)
		return
	var before: float = progress
	progress += gain * minf(1.0, max_progress_speed / maxf(speed, 0.001))
	if _cross_points(before):
		return
	_update_warning()
	if progress >= turns_per_pin:
		_complete_pin()


## Pone los pernos que otro jugador ya colocó en la misma puerta.
func sync_pins(count: int) -> void:
	if not active or count <= pins_set:
		return
	pins_set = mini(count, pins)
	if pins_set >= pins:
		completed.emit()
		end()
	else:
		_start_pin()


## Devuelve la velocidad más alta desde la última llamada, en vueltas por segundo.
func take_peak_speed() -> float:
	var peak: float = _peak_speed
	_peak_speed = speed
	return peak


## Devuelve las muestras de la mano de los últimos TRAIL_TIME segundos, de vieja a nueva.
func get_trail() -> Array[TrailPoint]:
	return _trail


## Devuelve hacia dónde avanza el perno actual: 1 horario, -1 antihorario, 0 sin decidir.
func get_pin_direction() -> int:
	if _high > -_low:
		return 1
	if -_low > _high:
		return -1
	return 0


## Devuelve [code]true[/code] si el perno actual está trabado.
func is_bound() -> bool:
	return _bound


## Devuelve [code]true[/code] si el perno actual está a menos de warn_distance de un punto sensible.
func is_warning() -> bool:
	return active and not _bound and _find_warning_point() >= 0


## Devuelve la secuencia de [enum Arrow] que suelta el perno trabado; vacía sin traba.
func get_sequence() -> Array[int]:
	return _sequence


## Devuelve cuántas flechas de la secuencia ya se teclearon.
func get_typed_count() -> int:
	return _typed


## Devuelve los segundos que quedan para teclear la secuencia; 0 sin traba.
func get_time_left() -> float:
	return maxf(_get_time_limit() - _bound_elapsed, 0.0) if _bound else 0.0


## Devuelve la fracción del tiempo de la secuencia que queda, de 1 a 0.
func get_time_ratio() -> float:
	return clampf(get_time_left() / maxf(_get_time_limit(), 0.001), 0.0, 1.0)


## Devuelve cuánto subió el perno actual, de 0 a 1.
func get_pin_ratio() -> float:
	return clampf(progress / turns_per_pin, 0.0, 1.0)


## Devuelve la velocidad respecto de la que hace ruido máximo, de 0 a 1.
func get_noise_level() -> float:
	var loud: float = proficiency.loud_speed if proficiency else 3.0
	return clampf(speed / maxf(loud, 0.01), 0.0, 1.0)


## Devuelve el radio de ruido, en metros, a la velocidad actual.
func get_noise_radius() -> float:
	return proficiency.get_noise_radius(speed) if proficiency else 0.0


## Acerca a la mano el centro de su círculo y gira la ganzúa lo que la mano giró a su alrededor.
func _follow_hand(delta: float) -> void:
	_hand_offset *= exp(-delta / maxf(center_time, 0.01))
	var reach: float = _hand_offset.length()
	_reach = maxf(reach, _reach * exp(-delta / REACH_TIME))
	var ratio: float = reach / maxf(_reach, 0.001)
	presence = 0.0 if reach < min_cursor_radius \
		else clampf(inverse_lerp(PRESENCE_NONE, PRESENCE_FULL, ratio), 0.0, 1.0)
	if reach < min_cursor_radius or ratio < min_reach_ratio:
		_has_angle = false
		return
	var hand_angle: float = _hand_offset.angle()
	var turn: float = wrapf(hand_angle - angle, -PI, PI)
	var joined: bool = _has_angle and absf(turn) <= max_step_turn
	if joined:
		_unwrapped += turn / TAU
	angle = hand_angle
	_has_angle = true
	var point: TrailPoint = TrailPoint.new()
	point.angle = hand_angle
	point.time = clock
	point.joined = joined
	point.back = joined and turn * float(get_pin_direction()) < 0.0
	_trail.append(point)


## Mide las vueltas por segundo de la mano alrededor de lo que dibujó en los últimos SPEED_WINDOW
## segundos (un círculo, o una elipse si lleva FIT_OVAL_HOLD alargada, medida sobre SPEED_BASELINE
## para no sumar su temblor) y las suaviza con dos polos.
func _measure_speed(delta: float) -> void:
	if _hand_position != _last_position:
		_samples.append(_hand_position)
		_sample_times.append(clock)
		while _samples.size() > 1 and clock - _sample_times[0] > SPEED_WINDOW:
			_samples.remove_at(0)
			_sample_times.remove_at(0)
		_instant_speed = 0.0
		var span: float = -1.0
		var elliptic: bool = _fit_ellipse()
		if elliptic and _fit_stretch > FIT_ROUND_STRETCH:
			_oval_time += clock - _last_motion_time
		else:
			_oval_time = 0.0
		if elliptic and _oval_time >= FIT_OVAL_HOLD:
			span = SPEED_BASELINE
		elif _fit_circle():
			span = 0.0
		if span >= 0.0:
			var last: int = _samples.size() - 1
			var from: int = last - 1
			while from > 0 and _sample_times[last] - _sample_times[from] < span:
				from -= 1
			var turned: float = _get_phase(_samples[from]).angle_to(_get_phase(_samples[last]))
			_instant_speed = absf(turned) / TAU / maxf(_sample_times[last] - _sample_times[from], delta)
		_last_position = _hand_position
		_last_motion_time = clock
	elif clock - _last_motion_time > SPEED_GAP:
		_instant_speed = 0.0
	var blend: float = 1.0 - exp(-delta / SPEED_SMOOTHING)
	_speed_stage = lerpf(_speed_stage, _instant_speed, blend)
	speed = lerpf(speed, _speed_stage, blend)
	_peak_speed = maxf(_peak_speed, speed)


## Ajusta un círculo a las muestras recientes de la mano (Kåsa) y deja su centro; devuelve si es
## confiable: arco suficiente, radio mínimo y forma de círculo, no de recta ni de temblor.
func _fit_circle() -> bool:
	var count: int = _samples.size()
	if count < FIT_MIN_SAMPLES or _sample_times[count - 1] - _sample_times[0] < FIT_MIN_TIME:
		return false
	var mean_x: float = 0.0
	var mean_y: float = 0.0
	for point: Vector2 in _samples:
		mean_x += point.x
		mean_y += point.y
	mean_x /= count
	mean_y /= count
	var suu: float = 0.0
	var suv: float = 0.0
	var svv: float = 0.0
	var suuu: float = 0.0
	var svvv: float = 0.0
	var suvv: float = 0.0
	var svuu: float = 0.0
	for point: Vector2 in _samples:
		var u: float = point.x - mean_x
		var v: float = point.y - mean_y
		suu += u * u
		suv += u * v
		svv += v * v
		suuu += u * u * u
		svvv += v * v * v
		suvv += u * v * v
		svuu += v * u * u
	var det: float = suu * svv - suv * suv
	if det <= 1e-9:
		return false
	var half_trace: float = (suu + svv) * 0.5 / count
	var spread: float = sqrt(maxf(half_trace - sqrt(maxf(half_trace * half_trace - det / (count * count),
		0.0)), 0.0))
	var b1: float = 0.5 * (suuu + suvv)
	var b2: float = 0.5 * (svvv + svuu)
	var uc: float = (b1 * svv - b2 * suv) / det
	var vc: float = (suu * b2 - suv * b1) / det
	var radius: float = sqrt(uc * uc + vc * vc + (suu + svv) / count)
	var center_x: float = mean_x + uc
	var center_y: float = mean_y + vc
	var squared: float = 0.0
	for point: Vector2 in _samples:
		var away: float = sqrt((point.x - center_x) * (point.x - center_x)
			+ (point.y - center_y) * (point.y - center_y)) - radius
		squared += away * away
	var residual: float = sqrt(squared / count)
	if radius < FIT_MIN_RADIUS or residual > FIT_MAX_RESIDUAL * radius:
		return false
	if spread <= FIT_MIN_SPREAD or spread < FIT_SPREAD_RATIO * residual:
		return false
	_fit_center = Vector2(center_x, center_y)
	_fit_axis = Vector2.RIGHT
	_fit_stretch = 1.0
	return true


## Ajusta una elipse a las muestras recientes de la mano (cónica por mínimos cuadrados) y deja su
## centro y su forma; devuelve si es confiable: eje menor mínimo, no demasiado alargada, poco residuo
## y al menos FIT_MIN_SWEEP vueltas recorridas, así que ni una recta, ni el temblor de la mano
## quieta, ni un arco corto cuentan.
func _fit_ellipse() -> bool:
	var count: int = _samples.size()
	if count < FIT_MIN_SAMPLES or _sample_times[count - 1] - _sample_times[0] < FIT_MIN_TIME:
		return false
	var mean_x: float = 0.0
	var mean_y: float = 0.0
	for point: Vector2 in _samples:
		mean_x += point.x
		mean_y += point.y
	mean_x /= count
	mean_y /= count
	var spread: float = 0.0
	for point: Vector2 in _samples:
		spread += (point.x - mean_x) * (point.x - mean_x) + (point.y - mean_y) * (point.y - mean_y)
	var scale: float = sqrt(spread / count)
	if scale < FIT_MIN_RADIUS * 0.5:
		return false
	var width: int = FIT_TERMS + 1
	var system: PackedFloat64Array = PackedFloat64Array()
	system.resize(FIT_TERMS * width)
	var terms: PackedFloat64Array = PackedFloat64Array()
	terms.resize(FIT_TERMS)
	for point: Vector2 in _samples:
		var u: float = (point.x - mean_x) / scale
		var v: float = (point.y - mean_y) / scale
		terms[0] = u * u
		terms[1] = u * v
		terms[2] = v * v
		terms[3] = u
		terms[4] = v
		for row: int in FIT_TERMS:
			for column: int in FIT_TERMS:
				system[row * width + column] += terms[row] * terms[column]
			system[row * width + FIT_TERMS] += terms[row]
	var conic: PackedFloat64Array = _solve(system, FIT_TERMS)
	if conic.is_empty():
		return false
	var a: float = conic[0]
	var b: float = conic[1]
	var c: float = conic[2]
	var det: float = 4.0 * a * c - b * b
	if a <= 0.0 or det <= 1e-12:
		return false
	var center_u: float = (b * conic[4] - 2.0 * c * conic[3]) / det
	var center_v: float = (b * conic[3] - 2.0 * a * conic[4]) / det
	var level: float = 1.0 + a * center_u * center_u + b * center_u * center_v + c * center_v * center_v
	var half_sum: float = (a + c) * 0.5
	var half_gap: float = sqrt((a - c) * (a - c) * 0.25 + b * b * 0.25)
	var steep: float = half_sum + half_gap
	var flat: float = half_sum - half_gap
	if level <= 0.0 or flat <= 0.0:
		return false
	var stretch: float = sqrt(steep / flat)
	if scale * sqrt(level / steep) < FIT_MIN_RADIUS or stretch > FIT_MAX_STRETCH:
		return false
	var squared: float = 0.0
	for point: Vector2 in _samples:
		var du: float = (point.x - mean_x) / scale - center_u
		var dv: float = (point.y - mean_y) / scale - center_v
		var away: float = sqrt(maxf(a * du * du + b * du * dv + c * dv * dv, 0.0) / level) - 1.0
		squared += away * away
	if sqrt(squared / count) > FIT_MAX_RESIDUAL:
		return false
	var axis_angle: float = 0.5 * atan2(b, a - c)
	_fit_center = Vector2(mean_x + center_u * scale, mean_y + center_v * scale)
	_fit_axis = Vector2(cos(axis_angle), sin(axis_angle))
	_fit_stretch = stretch
	var swept: float = 0.0
	var lowest: float = 0.0
	var highest: float = 0.0
	var previous: Vector2 = _get_phase(_samples[0])
	for index: int in range(1, count):
		var current: Vector2 = _get_phase(_samples[index])
		swept += previous.angle_to(current)
		lowest = minf(lowest, swept)
		highest = maxf(highest, swept)
		previous = current
	return highest - lowest >= FIT_MIN_SWEEP * TAU


## Devuelve [param point] visto desde el centro de la elipse ajustada y estirada hasta un círculo,
## así su ángulo avanza parejo aunque la mano dibuje una elipse.
func _get_phase(point: Vector2) -> Vector2:
	var away: Vector2 = point - _fit_center
	return Vector2(away.dot(_fit_axis) * _fit_stretch, away.dot(Vector2(-_fit_axis.y, _fit_axis.x)))


## Resuelve por eliminación gaussiana el sistema aumentado de [param size] ecuaciones; devuelve
## vacío si es singular.
func _solve(system: PackedFloat64Array, size: int) -> PackedFloat64Array:
	var width: int = size + 1
	for column: int in size:
		var pivot: int = column
		for row: int in range(column + 1, size):
			if absf(system[row * width + column]) > absf(system[pivot * width + column]):
				pivot = row
		if absf(system[pivot * width + column]) < 1e-12:
			return PackedFloat64Array()
		if pivot != column:
			for k: int in width:
				var held: float = system[column * width + k]
				system[column * width + k] = system[pivot * width + k]
				system[pivot * width + k] = held
		for row: int in range(column + 1, size):
			var factor: float = system[row * width + column] / system[column * width + column]
			for k: int in range(column, width):
				system[row * width + k] -= factor * system[column * width + k]
	var result: PackedFloat64Array = PackedFloat64Array()
	result.resize(size)
	for row: int in range(size - 1, -1, -1):
		var total: float = system[row * width + size]
		for k: int in range(row + 1, size):
			total -= system[row * width + k] * result[k]
		result[row] = total / system[row * width + row]
	return result


## Olvida las muestras de la estela más viejas que TRAIL_TIME.
func _prune_trail() -> void:
	while not _trail.is_empty() and clock - _trail[0].time > TRAIL_TIME:
		_trail.pop_front()


## Actualiza el giro neto del perno actual y devuelve cuánto creció.
func _update_excursion() -> float:
	var turned: float = _unwrapped - _pin_start
	_high = maxf(_high, turned)
	_low = minf(_low, turned)
	var excursion: float = maxf(_high, -_low)
	var gain: float = excursion - _excursion
	_excursion = excursion
	return gain


## Traba el perno si el avance cruzó un punto sensible girando más rápido que bind_speed;
## devuelve si se trabó.
func _cross_points(before: float) -> bool:
	var limit: float = proficiency.bind_speed if proficiency else 1.6
	for point: float in _points:
		if before < point and progress >= point and speed > limit:
			_bind()
			return true
	return false


## Avisa una vez al entrar en la zona de aviso de cada punto sensible.
func _update_warning() -> void:
	var near: int = _find_warning_point()
	if near >= 0 and near != _warned_point:
		_warned_point = near
		warned.emit()
	elif near < 0:
		_warned_point = -1


## Devuelve el punto sensible a menos de warn_distance por delante del avance, o -1.
func _find_warning_point() -> int:
	var distance: float = proficiency.warn_distance if proficiency else 0.0
	if distance <= 0.0:
		return -1
	for i: int in _points.size():
		if progress < _points[i] and progress >= _points[i] - distance:
			return i
	return -1


## Con el perno trabado: raspa si se sigue girando pasada la reacción y lo pierde si se acaba el tiempo.
func _tick_bound(delta: float) -> void:
	_bound_elapsed += delta
	var grace: float = proficiency.bind_grace if proficiency else 0.35
	if _bound_elapsed <= grace:
		_bound_anchor = _unwrapped
	elif absf(_unwrapped - _bound_anchor) > bind_slack:
		_scrape()
		return
	if _bound_elapsed >= _get_time_limit():
		_drop()


## Traba el perno actual y sortea la secuencia que lo suelta.
func _bind() -> void:
	_bound = true
	_bound_elapsed = 0.0
	_bound_anchor = _unwrapped
	_warned_point = -1
	_typed = 0
	_sequence.clear()
	var length: int = maxi(proficiency.unbind_sequence_length if proficiency else 3, 1)
	for i: int in length:
		_sequence.append(_rng.randi_range(Arrow.UP, Arrow.RIGHT))
	bound.emit()


## Raspa el perno trabado: lo suelta y le quita scrape_penalty vueltas.
func _scrape() -> void:
	_bound = false
	_sequence.clear()
	_typed = 0
	progress = maxf(progress - scrape_penalty, 0.0)
	scraped.emit()


## Se acabó el tiempo de la secuencia: el perno actual vuelve a empezar desde cero.
func _drop() -> void:
	var lost: float = get_pin_ratio()
	_start_pin()
	dropped.emit(lost)


## Devuelve los segundos para teclear la secuencia.
func _get_time_limit() -> float:
	return proficiency.unbind_time_limit if proficiency else 2.5


## Cierra el perno actual y pasa al siguiente o termina.
func _complete_pin() -> void:
	var index: int = pins_set
	pins_set += 1
	pin_set.emit(index)
	if pins_set >= pins:
		completed.emit()
		end()
	else:
		_start_pin()


## Prepara el perno actual desde cero y sortea sus puntos sensibles.
func _start_pin() -> void:
	progress = 0.0
	_pin_start = _unwrapped
	_high = 0.0
	_low = 0.0
	_excursion = 0.0
	_bound = false
	_typed = 0
	_sequence.clear()
	_warned_point = -1
	_points.clear()
	var expected: float = proficiency.sensitive_points_per_pin if proficiency else 0.0
	var count: int = floori(expected)
	if _rng.randf() < expected - float(count):
		count += 1
	for i: int in count:
		_points.append(_rng.randf_range(POINT_RANGE_MIN, POINT_RANGE_MAX) * turns_per_pin)
	_points.sort()
