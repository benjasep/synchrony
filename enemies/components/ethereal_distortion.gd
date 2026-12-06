class_name EtherealDistortion
extends Node

## Lo que perciben del etéreo quienes no son el vidente: copias de sus mallas que comparten su
## esqueleto, en la capa de distorsión, con un shader que las llena de franjas que refractan lo que
## hay detrás. Es local: cada peer calcula la intensidad con su cámara, su lectura del haz y el
## destello del drenaje.

const SHADER: Shader = preload("res://enemies/components/ethereal_distortion.gdshader")
const COPY_PREFIX: String = "Distorsion_"
const WELD_PRECISION: float = 1000.0
const GROW_CULL_MARGIN: float = 1.0
const TINT_SLOTS: Array[StringName] = [&"tint_a", &"tint_b", &"tint_c"]

static var _smooth_meshes: Dictionary[Mesh, Mesh] = {}

@export var enemy: Enemy
@export var drain: DrainAttack
@export var beam: ObservedSense

@export_group("Distancia")
## Metros desde los que no se ve.
@export var far_distance: float = 6.0
## Metros por debajo de los cuales deja de ser un temblor leve.
@export var near_distance: float = 2.0
## Metros a los que llega a su mayor presencia sin golpear.
@export var contact_distance: float = 0.8
## Intensidad, de 0 a 1, a [code]near_distance[/code].
@export_range(0.0, 1.0, 0.01) var tremor_intensity: float = 0.25
## Intensidad, de 0 a 1, a [code]contact_distance[/code].
@export_range(0.0, 1.0, 0.01) var close_intensity: float = 0.6
## Metros de alto del cuerpo, desde sus pies, para medir la distancia a su punto más cercano.
@export var body_height: float = 3.0

@export_group("Haz")
## Intensidad mínima, de 0 a 1, mientras un haz lo alcanza, a cualquier distancia.
@export_range(0.0, 1.0, 0.01) var beam_floor: float = 0.35
## Factor por el que el haz multiplica la intensidad por cercanía.
@export var beam_gain: float = 1.5
## Intensidad máxima, de 0 a 1, iluminado y sin golpear.
@export_range(0.0, 1.0, 0.01) var beam_cap: float = 0.8
## Tinte de las franjas, de 0 a 1, sin haz.
@export_range(0.0, 1.0, 0.01) var base_color: float = 0.3
## Tinte de las franjas, de 0 a 1, iluminado.
@export_range(0.0, 1.0, 0.01) var beam_color: float = 0.75
## Segundos entre evaluaciones locales del haz.
@export_range(0.02, 1.0, 0.01) var beam_check_interval: float = 0.1
## Fracción por segundo con la que sigue al haz al alcanzarlo o soltarlo.
@export var beam_fade_speed: float = 6.0

@export_group("Destello")
## Intensidad, de 0 a 1, del destello al golpear.
@export_range(0.0, 1.0, 0.01) var flash_intensity: float = 1.0
## Segundos que tarda el destello en subir.
@export var flash_rise: float = 0.06
## Segundos que tarda el destello en apagarse.
@export var flash_decay: float = 0.5

@export_group("Franjas")
## Metros entre franjas, a lo ancho del cuerpo visto desde la cámara.
@export_range(0.01, 0.5, 0.005, "suffix:m") var stripe_spacing: float = 0.04
## Ancho de la línea de cada franja, en fracción del espacio entre franjas.
@export_range(0.02, 0.5, 0.01) var stripe_width: float = 0.14
## Metros que se mecen las franjas a cada lado.
@export_range(0.0, 0.5, 0.005, "suffix:m") var wave_amplitude: float = 0.05
## Metros de alto de cada ondulación.
@export_range(0.1, 5.0, 0.05, "suffix:m") var wave_length: float = 0.9
## Ondulaciones por segundo que suben por el cuerpo.
@export_range(0.0, 3.0, 0.01) var wave_speed: float = 0.3
## Cuánto comparten las franjas su ondulación, de 0 a 1: 1 paralelas, 0 cada una con la suya.
@export_range(0.0, 1.0, 0.01) var wave_coherence: float = 0.5
## Desvío máximo del fondo dentro de cada franja con intensidad 1, en espacios entre franjas.
@export_range(0.0, 3.0, 0.05) var refraction: float = 1.0
## Franjas seguidas que comparten tono.
@export_range(1, 12) var stripes_per_tone: int = 1
## Tonos que alternan las franjas, de uno a tres.
@export var tints: Array[Color] = [Color(0.74, 0.45, 1.0), Color(0.45, 1.0, 0.62)]

var _copies: Array[MeshInstance3D] = []
var _material: ShaderMaterial = null
var _intensity: float = 0.0
var _color_amount: float = 0.0
var _lit: bool = false
var _lit_amount: float = 0.0
var _beam_check_left: float = 0.0
var _flash_wait: float = -1.0
var _flash_time: float = -1.0


## Espera a que el enemigo tenga su modelo para copiarlo y escucha el drenaje y la retirada.
func _ready() -> void:
	if not enemy:
		return
	if enemy.is_node_ready():
		_build_copies()
	else:
		enemy.ready.connect(_build_copies, CONNECT_ONE_SHOT)
	enemy.retreated.connect(_on_retreated)
	if drain:
		drain.drain_started.connect(_on_drain_started)


## Evalúa el haz cada [code]beam_check_interval[/code] en este peer.
func _physics_process(delta: float) -> void:
	_beam_check_left -= delta
	if _beam_check_left > 0.0:
		return
	_beam_check_left = beam_check_interval
	_lit = is_beam_on_body()


## Avanza el destello, sigue al haz y aplica la intensidad para la cámara activa.
func _process(delta: float) -> void:
	_advance_flash(delta)
	var target: float = 1.0 if _lit else 0.0
	_lit_amount = move_toward(_lit_amount, target, beam_fade_speed * delta)
	var camera: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if not enemy or enemy.is_retreated or not camera \
			or camera.cull_mask & Statics.DISTORTION_VISUAL_LAYER == 0:
		_apply(0.0, 0.0, 0.0)
		return
	var distance: float = get_distance_to(camera.global_position)
	var flash: float = get_flash()
	if _material:
		_material.set_shader_parameter(&"body_origin", enemy.global_position)
	_apply(intensity_for(distance, _lit_amount, flash), color_for(_lit_amount, flash),
		flash * flash_reach_for(distance))


## Devuelve la intensidad, de 0 a 1, a esa distancia en metros, con ese haz y ese destello.
func intensity_for(distance: float, lit_amount: float, flash: float) -> float:
	var proximity: float = proximity_for(distance)
	var lit_value: float = maxf(proximity, minf(maxf(proximity * beam_gain, beam_floor), beam_cap))
	var steady: float = lerpf(proximity, lit_value, clampf(lit_amount, 0.0, 1.0))
	return clampf(maxf(steady, flash * flash_intensity * flash_reach_for(distance)), 0.0, 1.0)


## Devuelve cuánto del destello se ve a [param distance] metros, de 0 a 1.
func flash_reach_for(distance: float) -> float:
	return 1.0 - smoothstep(near_distance, far_distance, distance)


## Devuelve la intensidad, de 0 a 1, que da solo la cercanía a [param distance] metros.
func proximity_for(distance: float) -> float:
	if distance >= far_distance:
		return 0.0
	if distance >= near_distance:
		return tremor_intensity * smoothstep(far_distance, near_distance, distance)
	var closeness: float = inverse_lerp(near_distance, contact_distance, distance)
	return lerpf(tremor_intensity, close_intensity, clampf(closeness, 0.0, 1.0))


## Devuelve el tinte de las franjas, de 0 a 1, con ese haz y ese destello.
func color_for(lit_amount: float, flash: float) -> float:
	return maxf(lerpf(base_color, beam_color, clampf(lit_amount, 0.0, 1.0)), flash)


## Devuelve los metros de [param point] al punto más cercano del eje vertical de su cuerpo.
func get_distance_to(point: Vector3) -> float:
	if not enemy:
		return INF
	var feet: Vector3 = enemy.global_position
	var height: float = clampf(point.y - feet.y, 0.0, body_height)
	return point.distance_to(feet + Vector3.UP * height)


## Devuelve si un haz encendido ve ahora su cuerpo, evaluado en este peer con el núcleo del sentido.
func is_beam_on_body() -> bool:
	if not beam or not enemy or not enemy.is_inside_tree() or enemy.is_retreated:
		return false
	var points: PackedVector3Array = beam.get_body_points()
	for observer: Observer in beam.collect_observers():
		if beam.find_visible_point(observer, points) >= 0:
			return true
	return false


## Devuelve [code]true[/code] si en la última evaluación local lo alcanzaba un haz.
func is_lit() -> bool:
	return _lit


## Devuelve cuánto pesa ahora el haz, de 0 a 1.
func get_lit_amount() -> float:
	return _lit_amount


## Devuelve el destello en curso, de 0 a 1.
func get_flash() -> float:
	if _flash_time < 0.0:
		return 0.0
	if _flash_time < flash_rise:
		return _flash_time / flash_rise
	return clampf(1.0 - (_flash_time - flash_rise) / maxf(flash_decay, 0.001), 0.0, 1.0)


## Devuelve [code]true[/code] si hay un destello programado para el final de un aviso.
func is_flash_pending() -> bool:
	return _flash_wait >= 0.0


## Devuelve la intensidad aplicada en el último frame, de 0 a 1.
func get_intensity() -> float:
	return _intensity


## Devuelve el color aplicado en el último frame, de 0 a 1.
func get_color_amount() -> float:
	return _color_amount


## Devuelve las copias de sus mallas.
func get_copies() -> Array[MeshInstance3D]:
	return _copies


## Devuelve el material que comparten sus copias.
func get_material() -> ShaderMaterial:
	return _material


## Copia cada malla visible del modelo, junto a ella y con su esqueleto, en la capa de distorsión.
func _build_copies() -> void:
	if not enemy.model or not _copies.is_empty():
		return
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	var sources: Array[MeshInstance3D] = []
	_collect_sources(enemy.model, sources)
	for source: MeshInstance3D in sources:
		var copy: MeshInstance3D = MeshInstance3D.new()
		copy.name = COPY_PREFIX + source.name
		copy.mesh = smooth_mesh(source.mesh)
		copy.skin = source.skin
		copy.transform = source.transform
		copy.material_override = _material
		copy.layers = Statics.DISTORTION_VISUAL_LAYER
		copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		copy.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		copy.extra_cull_margin = source.extra_cull_margin + GROW_CULL_MARGIN
		copy.visible = false
		source.add_sibling(copy)
		var skeleton: Skeleton3D = source.get_node_or_null(source.skeleton) as Skeleton3D
		if skeleton:
			copy.skeleton = copy.get_path_to(skeleton)
		_copies.append(copy)
	apply_pattern()
	_apply(0.0, 0.0, 0.0)


## Pasa al material el dibujo de las franjas: espaciado, ondulación, refracción y tonos.
func apply_pattern() -> void:
	if not _material:
		return
	_material.set_shader_parameter(&"stripe_spacing", stripe_spacing)
	_material.set_shader_parameter(&"stripe_width", stripe_width)
	_material.set_shader_parameter(&"wave_amplitude", wave_amplitude)
	_material.set_shader_parameter(&"wave_length", wave_length)
	_material.set_shader_parameter(&"wave_speed", wave_speed)
	_material.set_shader_parameter(&"wave_coherence", wave_coherence)
	_material.set_shader_parameter(&"refraction", refraction)
	_material.set_shader_parameter(&"stripes_per_tone", float(stripes_per_tone))
	var count: int = clampi(tints.size(), 1, TINT_SLOTS.size())
	_material.set_shader_parameter(&"tint_count", count)
	for slot: int in TINT_SLOTS.size():
		var tint: Color = tints[mini(slot, tints.size() - 1)] if not tints.is_empty() else Color.WHITE
		_material.set_shader_parameter(TINT_SLOTS[slot], tint)


## Devuelve [param source] con las normales promediadas por posición, para hincharla sin abrirla.
static func smooth_mesh(source: Mesh) -> Mesh:
	var array_mesh: ArrayMesh = source as ArrayMesh
	if not array_mesh or array_mesh.get_blend_shape_count() > 0:
		return source
	if _smooth_meshes.has(source):
		return _smooth_meshes[source]
	var result: ArrayMesh = ArrayMesh.new()
	for surface: int in array_mesh.get_surface_count():
		var arrays: Array = array_mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		if normals.size() == vertices.size():
			var sums: Dictionary[Vector3i, Vector3] = {}
			for i: int in vertices.size():
				var key: Vector3i = Vector3i((vertices[i] * WELD_PRECISION).round())
				sums[key] = sums.get(key, Vector3.ZERO) + normals[i]
			for i: int in vertices.size():
				var key: Vector3i = Vector3i((vertices[i] * WELD_PRECISION).round())
				normals[i] = sums[key].normalized()
			arrays[Mesh.ARRAY_NORMAL] = normals
		var flags: int = 0
		var bones: PackedInt32Array = PackedInt32Array()
		if arrays[Mesh.ARRAY_BONES] != null:
			bones = arrays[Mesh.ARRAY_BONES]
		if bones.size() == vertices.size() * 8:
			flags = Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		result.add_surface_from_arrays(array_mesh.surface_get_primitive_type(surface), arrays, [], {},
			flags)
	_smooth_meshes[source] = result
	return result


## Añade a [param found] las mallas visibles de [param node] y su descendencia.
func _collect_sources(node: Node, found: Array[MeshInstance3D]) -> void:
	var mesh_instance: MeshInstance3D = node as MeshInstance3D
	if mesh_instance:
		if not mesh_instance.visible or not mesh_instance.mesh:
			return
		found.append(mesh_instance)
	for child: Node in node.get_children():
		_collect_sources(child, found)


## Pone intensidad, color y destello en el material y oculta las copias si no se ve nada.
func _apply(intensity: float, color: float, flash: float) -> void:
	_intensity = intensity
	_color_amount = color
	var shown: bool = intensity > 0.001
	if _material:
		_material.set_shader_parameter(&"intensity", intensity)
		_material.set_shader_parameter(&"color_amount", color)
		_material.set_shader_parameter(&"flash", flash)
	for copy: MeshInstance3D in _copies:
		if copy.visible != shown:
			copy.visible = shown


## Cuenta el aviso pendiente y avanza el destello en curso.
func _advance_flash(delta: float) -> void:
	if _flash_wait >= 0.0:
		_flash_wait -= delta
		if _flash_wait < 0.0:
			_flash_time = 0.0
	if _flash_time >= 0.0:
		_flash_time += delta
		if _flash_time > flash_rise + flash_decay:
			_flash_time = -1.0


## Programa el destello para cuando acabe el aviso del drenaje que empieza.
func _on_drain_started(_target: Player) -> void:
	_flash_wait = drain.windup if drain else 0.0


## Retirado no se ve: cancela el destello pendiente y el que esté en curso.
func _on_retreated() -> void:
	_flash_wait = -1.0
	_flash_time = -1.0
	_lit = false
	_lit_amount = 0.0
	_apply(0.0, 0.0, 0.0)
