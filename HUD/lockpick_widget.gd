class_name LockpickWidget
extends ItemHUDWidget

## Cerradura en el centro de la pantalla mientras se fuerza con la ganzúa: la ganzúa apuntando a
## la mano, la estela de la mano, cuánto subió el perno actual, la fila de pernos, cuánto ruido
## hace el giro y, con el perno trabado, la secuencia de flechas y su tiempo. No lleva texto.

const TRAIL_STEP: float = deg_to_rad(4.0)
const BACK_WINDOW: float = 0.1

@export_group("Cerradura")
## Radio de la cara de la cerradura, en píxeles.
@export var face_radius: float = 76.0
## Grosor del borde de la cara, en píxeles.
@export var face_border: float = 2.0
## Radio del arco de avance del perno, en píxeles.
@export var progress_radius: float = 62.0
## Grosor del arco de avance del perno, en píxeles.
@export var progress_width: float = 6.0
## Radio del eje de la ganzúa, en píxeles.
@export var hub_radius: float = 7.0
## Grosor de la ganzúa, en píxeles.
@export var pick_width: float = 3.0
## Desplazamiento máximo del temblor con el perno trabado, en píxeles.
@export var shake_amplitude: float = 2.5
## Rapidez del temblor, en radianes por segundo.
@export var shake_speed: float = 60.0
## Desplazamiento máximo del temblor del perno cerca de un punto sensible, en píxeles.
@export var warn_shake_amplitude: float = 1.3
## Rapidez del temblor del perno cerca de un punto sensible, en radianes por segundo.
@export var warn_shake_speed: float = 47.0

@export_group("Mano")
## Radio del punto que marca la mano sobre el borde, en píxeles.
@export var cursor_radius: float = 6.0
## Radio del halo del punto, en píxeles.
@export var cursor_halo: float = 13.0
## Alfa del punto y la estela con la mano quieta, de 0 a 1.
@export var cursor_idle_alpha: float = 0.35
## Segundos de recorrido de la mano que muestra la estela.
@export var trail_time: float = 0.25
## Grosor de la estela, en píxeles.
@export var trail_width: float = 4.0

@export_group("Ruido")
## Radio del arco de ruido, en píxeles.
@export var noise_radius: float = 98.0
## Grosor del arco de ruido, en píxeles.
@export var noise_width: float = 7.0
## Ángulo que abarca el arco de ruido bajo la cerradura, en grados.
@export var noise_span: float = 140.0
## Largo de la marca de ruido más allá del arco, en píxeles.
@export var noise_mark_overhang: float = 5.0
## Borde oscuro alrededor del arco de ruido y de su marca, en píxeles.
@export var noise_backing: float = 2.0

@export_group("Pernos")
## Tamaño de cada perno de la fila, en píxeles.
@export var pin_size: Vector2 = Vector2(12.0, 20.0)
## Separación entre pernos, en píxeles.
@export var pin_spacing: float = 8.0
## Separación entre la fila de pernos y la cara, en píxeles.
@export var pin_gap: float = 14.0
## Cuánto crece un perno en su destello, en píxeles.
@export var pin_flash_growth: float = 3.0

@export_group("Secuencia")
## Lado de cada flecha de la secuencia, en píxeles.
@export var arrow_size: float = 28.0
## Separación entre flechas, en píxeles.
@export var arrow_spacing: float = 6.0
## Separación entre el arco de ruido y las flechas, en píxeles.
@export var sequence_gap: float = 12.0
## Alto de la barra de tiempo, en píxeles.
@export var timer_height: float = 5.0
## Separación entre las flechas y la barra de tiempo, en píxeles.
@export var timer_gap: float = 6.0
## Fracción de tiempo restante por debajo de la que la barra se pone roja, de 0 a 1.
@export var timer_warning: float = 0.3
## Rapidez del pulso de la flecha siguiente, en radianes por segundo.
@export var next_pulse_speed: float = 9.0

@export_group("Colores")
## Fondo de la cara y de los pernos sin poner.
@export var background_color: Color = Color(0.0, 0.0, 0.0, 0.6)
## Borde de la cara y la ganzúa.
@export var border_color: Color = Color(1.0, 1.0, 1.0, 0.9)
## Avance, pernos puestos y giro tranquilo.
@export var good_color: Color = Color(0.945, 0.851, 0.765, 1.0)
## Giro ruidoso y raspón.
@export var noise_color: Color = Color(0.72, 0.26, 0.22, 1.0)
## Tinte del anillo con el perno trabado.
@export var bound_color: Color = Color(0.95, 0.6, 0.3, 1.0)
## Punto de la mano y su estela mientras sube el perno.
@export var cursor_color: Color = Color(0.55, 0.9, 1.0, 1.0)
## Estela de la mano girando hacia atrás respecto del perno actual.
@export var back_color: Color = Color(0.42, 0.42, 0.46, 1.0)
## Avance que se pierde al acabarse el tiempo de la secuencia.
@export var drop_color: Color = Color(0.6, 0.68, 0.9, 1.0)
## Alfa de las pistas sin llenar (avance y ruido), de 0 a 1.
@export var track_alpha: float = 0.3

@export_group("Destellos")
## Duración del destello rojo al raspar, en segundos.
@export var scrape_flash_time: float = 0.35
## Duración del destello de un perno puesto, en segundos.
@export var pin_flash_time: float = 0.4
## Duración del avance que se desploma al acabarse el tiempo, en segundos.
@export var drop_flash_time: float = 0.5

var _session: LockpickSession = null
var _scrape_flash: float = 0.0
var _drop_flash: float = 0.0
var _drop_ratio: float = 0.0
var _pin_flashes: Array[float] = []
var _time: float = 0.0


## Ocupa toda la pantalla sin interceptar el ratón y arranca oculto si no hay sesión activa.
func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_update_visibility()


## Sigue a la [LockpickSession] de la ganzúa; deja de seguir la anterior.
func bind(data: Object) -> void:
	if _session:
		_session.started.disconnect(_on_started)
		_session.ended.disconnect(_on_ended)
		_session.pin_set.disconnect(_on_pin_set)
		_session.scraped.disconnect(_on_scraped)
		_session.dropped.disconnect(_on_dropped)
	_session = data as LockpickSession
	if _session:
		_session.started.connect(_on_started)
		_session.ended.connect(_on_ended)
		_session.pin_set.connect(_on_pin_set)
		_session.scraped.connect(_on_scraped)
		_session.dropped.connect(_on_dropped)
	_reset_flashes()
	_update_visibility()


## Devuelve la sesión que sigue, o [code]null[/code].
func get_session() -> LockpickSession:
	return _session


## Apaga los destellos y redibuja cada frame mientras se ve.
func _process(delta: float) -> void:
	if not visible:
		return
	_time += delta
	_scrape_flash = maxf(_scrape_flash - delta / maxf(scrape_flash_time, 0.001), 0.0)
	_drop_flash = maxf(_drop_flash - delta / maxf(drop_flash_time, 0.001), 0.0)
	for i: int in _pin_flashes.size():
		_pin_flashes[i] = maxf(_pin_flashes[i] - delta / maxf(pin_flash_time, 0.001), 0.0)
	queue_redraw()


## Dibuja el arco de ruido, la fila de pernos, la cerradura con la ganzúa y la secuencia.
func _draw() -> void:
	if not _session or not _session.active:
		return
	var center: Vector2 = size * 0.5
	_draw_noise(center)
	_draw_pins(center)
	var lock_center: Vector2 = center
	if _session.is_bound():
		lock_center += Vector2(sin(_time * shake_speed), cos(_time * shake_speed * 0.77)) \
			* shake_amplitude
	_draw_lock(lock_center)
	if _session.is_bound():
		_draw_sequence(center)


## Dibuja el arco de ruido bajo la cerradura: la franja tranquila, la ruidosa, el relleno y la marca.
func _draw_noise(center: Vector2) -> void:
	var quiet: float = _get_quiet_level()
	var level: float = _session.get_noise_level()
	draw_arc(center, noise_radius, _get_noise_angle(0.0), _get_noise_angle(1.0), 48,
		background_color, noise_width + noise_backing * 2.0, true)
	_draw_noise_band(center, 0.0, quiet, _faded(good_color, track_alpha))
	_draw_noise_band(center, quiet, 1.0, _faded(noise_color, track_alpha))
	_draw_noise_band(center, 0.0, minf(level, quiet), good_color)
	_draw_noise_band(center, quiet, maxf(level, quiet), noise_color)
	var direction: Vector2 = Vector2.from_angle(_get_noise_angle(level))
	var inner: float = noise_radius - noise_width * 0.5 - noise_mark_overhang
	var outer: float = noise_radius + noise_width * 0.5 + noise_mark_overhang
	draw_line(center + direction * (inner - noise_backing), center + direction * (outer + noise_backing),
		background_color, 2.0 + noise_backing * 2.0, true)
	draw_line(center + direction * inner, center + direction * outer, border_color, 2.0, true)


## Dibuja el tramo del arco de ruido entre [param from_level] y [param to_level].
func _draw_noise_band(center: Vector2, from_level: float, to_level: float, color: Color) -> void:
	if to_level - from_level <= 0.001:
		return
	var points: int = maxi(ceili(48.0 * (to_level - from_level)), 3)
	draw_arc(center, noise_radius, _get_noise_angle(from_level), _get_noise_angle(to_level),
		points, color, noise_width, true)


## Dibuja la fila de pernos sobre la cerradura: puestos, el actual con su avance y los que faltan.
func _draw_pins(center: Vector2) -> void:
	var count: int = _session.pins
	var width: float = count * pin_size.x + maxi(count - 1, 0) * pin_spacing
	var top: float = center.y - face_radius - pin_gap - pin_size.y
	for i: int in count:
		var rect: Rect2 = Rect2(Vector2(center.x - width * 0.5 + i * (pin_size.x + pin_spacing), top),
			pin_size)
		var flash: float = _pin_flashes[i] if i < _pin_flashes.size() else 0.0
		rect = rect.grow(pin_flash_growth * flash)
		if i < _session.pins_set:
			draw_rect(rect, good_color.lerp(Color.WHITE, flash))
			continue
		if i == _session.pins_set and _session.is_warning():
			rect.position += Vector2(sin(_time * warn_shake_speed),
				cos(_time * warn_shake_speed * 1.31)) * warn_shake_amplitude
		draw_rect(rect, background_color)
		if i == _session.pins_set:
			var collapse: float = _get_drop_collapse()
			if collapse > 0.0:
				var lost_height: float = rect.size.y * _drop_ratio * collapse
				draw_rect(Rect2(rect.position.x, rect.end.y - lost_height, rect.size.x, lost_height),
					_faded(drop_color, 0.4 + 0.5 * _drop_flash))
			var fill_height: float = rect.size.y * _session.get_pin_ratio()
			var fill_color: Color = bound_color if _session.is_bound() else good_color
			draw_rect(Rect2(rect.position.x, rect.end.y - fill_height, rect.size.x, fill_height),
				_faded(fill_color, 0.7))
			draw_rect(rect, border_color.lerp(drop_color, _drop_flash), false, 1.5)
		else:
			draw_rect(rect, _faded(border_color, 0.35), false, 1.0)


## Dibuja la cara, el avance del perno actual, la estela, la ganzúa y la mano en [param center].
func _draw_lock(center: Vector2) -> void:
	var bound: bool = _session.is_bound()
	var ring: Color = bound_color if bound else border_color
	var fill: Color = background_color.lerp(_faded(bound_color, background_color.a), 0.25) \
		if bound else background_color
	ring = ring.lerp(drop_color, _drop_flash * 0.6).lerp(noise_color, _scrape_flash)
	fill = fill.lerp(_faded(noise_color, 0.75), _scrape_flash)
	draw_circle(center, face_radius, fill, true, -1.0, true)
	draw_arc(center, face_radius, 0.0, TAU, 72, ring, face_border, true)

	var progress_color: Color = bound_color if bound else good_color
	draw_arc(center, progress_radius, 0.0, TAU, 64, _faded(progress_color, track_alpha),
		progress_width, true)
	var collapse: float = _get_drop_collapse()
	if collapse > 0.0 and _drop_ratio > 0.001:
		var lost: float = _drop_ratio * collapse
		draw_arc(center, progress_radius, -PI * 0.5, -PI * 0.5 + TAU * lost,
			maxi(ceili(64.0 * lost), 3), _faded(drop_color, 0.4 + 0.6 * _drop_flash),
			progress_width, true)
	var ratio: float = _session.get_pin_ratio()
	if ratio > 0.001:
		draw_arc(center, progress_radius, -PI * 0.5, -PI * 0.5 + TAU * ratio,
			maxi(ceili(64.0 * ratio), 3), progress_color, progress_width, true)

	_draw_trail(center)
	var tip: Vector2 = center + Vector2.from_angle(_session.angle) * face_radius
	draw_line(center, tip, border_color, pick_width, true)
	draw_circle(center, hub_radius, good_color, true, -1.0, true)
	_draw_cursor(tip)


## Dibuja bajo el arco de ruido la secuencia que suelta el perno trabado: las tecleadas
## encendidas, la siguiente resaltada, y la barra de tiempo que se vacía y enrojece al final.
func _draw_sequence(center: Vector2) -> void:
	var sequence: Array[int] = _session.get_sequence()
	var count: int = sequence.size()
	if count == 0:
		return
	var typed: int = _session.get_typed_count()
	var width: float = count * arrow_size + (count - 1) * arrow_spacing
	var left: float = center.x - width * 0.5
	var top: float = center.y + noise_radius + noise_width * 0.5 + noise_backing + sequence_gap
	var pulse: float = 0.5 + 0.5 * sin(_time * next_pulse_speed)
	for i: int in count:
		var rect: Rect2 = Rect2(Vector2(left + i * (arrow_size + arrow_spacing), top),
			Vector2(arrow_size, arrow_size))
		draw_rect(rect.grow(noise_backing), background_color)
		var glyph: Color = _faded(border_color, 0.3)
		if i < typed:
			draw_rect(rect, _faded(good_color, 0.85))
			glyph = background_color
		elif i == typed:
			draw_rect(rect, _faded(bound_color, 0.2 + 0.15 * pulse))
			draw_rect(rect.grow(1.0 + pulse), bound_color, false, 2.0)
			glyph = Color.WHITE
		else:
			draw_rect(rect, _faded(border_color, 0.35), false, 1.0)
		_draw_arrow(rect.get_center(), sequence[i], arrow_size * 0.34, glyph)
	var bar: Rect2 = Rect2(Vector2(left, top + arrow_size + timer_gap), Vector2(width, timer_height))
	draw_rect(bar.grow(noise_backing), background_color)
	var ratio: float = _session.get_time_ratio()
	var bar_color: Color = noise_color if ratio < timer_warning else bound_color
	draw_rect(bar, _faded(bar_color, track_alpha))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), bar_color)


## Dibuja una flecha de [param half] píxeles de medio largo en [param at], hacia [param direction].
func _draw_arrow(at: Vector2, direction: int, half: float, color: Color) -> void:
	var turn: float = 0.0
	match direction:
		LockpickSession.Arrow.LEFT:
			turn = -PI * 0.5
		LockpickSession.Arrow.DOWN:
			turn = PI
		LockpickSession.Arrow.RIGHT:
			turn = PI * 0.5
	var shape: PackedVector2Array = PackedVector2Array([Vector2(0.0, -1.0), Vector2(0.85, -0.05),
		Vector2(0.3, -0.05), Vector2(0.3, 1.0), Vector2(-0.3, 1.0), Vector2(-0.3, -0.05),
		Vector2(-0.85, -0.05)])
	var points: PackedVector2Array = PackedVector2Array()
	for corner: Vector2 in shape:
		points.append(at + corner.rotated(turn) * half)
	draw_colored_polygon(points, color)


## Dibuja la estela de la mano sobre el borde: de su color mientras sube el perno, gris al volver.
func _draw_trail(center: Vector2) -> void:
	var trail: Array[LockpickSession.TrailPoint] = _session.get_trail()
	var strength: float = _get_cursor_strength()
	var points: PackedVector2Array = PackedVector2Array()
	var colors: PackedColorArray = PackedColorArray()
	for i: int in range(1, trail.size()):
		var point: LockpickSession.TrailPoint = trail[i]
		var fresh: float = _get_freshness(point)
		if not point.joined or fresh <= 0.0:
			_draw_trail_run(points, colors)
			points = PackedVector2Array()
			colors = PackedColorArray()
			continue
		var from: float = trail[i - 1].angle
		var span: float = wrapf(point.angle - from, -PI, PI)
		var base: Color = back_color if point.back else cursor_color
		var start_alpha: float = strength * _get_freshness(trail[i - 1])
		var steps: int = maxi(ceili(absf(span) / TRAIL_STEP), 1)
		for step: int in range(0 if points.is_empty() else 1, steps + 1):
			var weight: float = float(step) / float(steps)
			points.append(center + Vector2.from_angle(from + span * weight) * face_radius)
			colors.append(_faded(base, lerpf(start_alpha, strength * fresh, weight)))
	_draw_trail_run(points, colors)


## Dibuja un tramo continuo de la estela sobre un borde oscuro.
func _draw_trail_run(points: PackedVector2Array, colors: PackedColorArray) -> void:
	if points.size() < 2:
		return
	var backing: PackedColorArray = PackedColorArray()
	for color: Color in colors:
		backing.append(_faded(background_color, color.a))
	draw_polyline_colors(points, backing, trail_width + noise_backing * 2.0, true)
	draw_polyline_colors(points, colors, trail_width, true)


## Dibuja el punto de la mano en [param at]: tenue con la mano quieta y con halo gris al volver.
func _draw_cursor(at: Vector2) -> void:
	var strength: float = _get_cursor_strength()
	var halo: Color = _faded(back_color, 0.6) if _is_turning_back() else _faded(cursor_color, 0.25)
	draw_circle(at, cursor_halo, _faded(halo, strength), true, -1.0, true)
	draw_circle(at, cursor_radius + noise_backing, _faded(background_color, strength), true, -1.0,
		true)
	draw_circle(at, cursor_radius, _faded(cursor_color, strength), true, -1.0, true)
	draw_circle(at, cursor_radius * 0.45, _faded(Color.WHITE, strength), true, -1.0, true)


## Devuelve cuánto se ven el punto y la estela según la presencia de la mano, de 0 a 1.
func _get_cursor_strength() -> float:
	return lerpf(cursor_idle_alpha, 1.0, _session.presence)


## Devuelve [code]true[/code] si la mano giró hacia atrás en los últimos BACK_WINDOW segundos.
func _is_turning_back() -> bool:
	var direction: int = _session.get_pin_direction()
	var trail: Array[LockpickSession.TrailPoint] = _session.get_trail()
	var net: float = 0.0
	for i: int in range(trail.size() - 1, 0, -1):
		if _session.clock - trail[i].time > BACK_WINDOW:
			break
		if trail[i].joined:
			net += wrapf(trail[i].angle - trail[i - 1].angle, -PI, PI)
	return net * float(direction) < 0.0


## Devuelve cuánto le queda a [param point] en la estela: 1 recién tomada, 0 ya vieja.
func _get_freshness(point: LockpickSession.TrailPoint) -> float:
	return clampf(1.0 - (_session.clock - point.time) / maxf(trail_time, 0.001), 0.0, 1.0)


## Devuelve el nivel de ruido, de 0 a 1, hasta el que girar casi no suena.
func _get_quiet_level() -> float:
	var profile: LockpickProficiency = _session.proficiency
	if not profile:
		return 0.4
	return clampf(profile.quiet_speed / maxf(profile.loud_speed, 0.01), 0.0, 1.0)


## Devuelve el ángulo del arco de ruido para [param level]: 0 a la izquierda, 1 a la derecha.
func _get_noise_angle(level: float) -> float:
	var span: float = deg_to_rad(noise_span)
	return PI * 0.5 + span * 0.5 - level * span


## Devuelve cuánto queda del avance perdido mientras se desploma, de 1 a 0.
func _get_drop_collapse() -> float:
	return _drop_flash * _drop_flash


## Devuelve [param color] con su alfa multiplicado por [param alpha].
func _faded(color: Color, alpha: float) -> Color:
	return Color(color, color.a * alpha)


## Se muestra solo con la sesión activa.
func _update_visibility() -> void:
	visible = _session != null and _session.active
	queue_redraw()


## Apaga los destellos y ajusta uno por perno.
func _reset_flashes() -> void:
	_scrape_flash = 0.0
	_drop_flash = 0.0
	_drop_ratio = 0.0
	_pin_flashes.clear()
	if _session:
		_pin_flashes.resize(_session.pins)
		_pin_flashes.fill(0.0)


## Empezó a forzar: se muestra.
func _on_started() -> void:
	_reset_flashes()
	_update_visibility()


## Dejó de forzar: se oculta.
func _on_ended() -> void:
	_update_visibility()


## Un perno quedó puesto: lo hace destellar.
func _on_pin_set(index: int) -> void:
	if index >= _pin_flashes.size():
		_pin_flashes.resize(index + 1)
	_pin_flashes[index] = 1.0


## El perno trabado raspó, por girar o por una tecla equivocada: destello rojo.
func _on_scraped() -> void:
	_scrape_flash = 1.0


## Se acabó el tiempo de la secuencia: el avance perdido se desploma.
func _on_dropped(lost_ratio: float) -> void:
	_drop_ratio = lost_ratio
	_drop_flash = 1.0
