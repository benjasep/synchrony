@tool
class_name House
extends Node3D

## Casa del mapa. Abre en sus paredes los huecos por donde se cuela la pesadilla, cada uno con su
## [Passage], recomponiendo las piezas del muro sin estirar las tablas, y deja su [Door] con o sin
## llave.

enum Opening { NONE, LOW, NARROW }

const PLANE_TOLERANCE: float = 0.2
const FLAT_THICKNESS: float = 0.2
const MIN_PANEL_HEIGHT: float = 0.5
const AXIS_TOLERANCE: float = 0.99
const EDGE_MARGIN: float = 0.1
const MIN_PIECE: float = 0.01
const PAIR_DISTANCE: float = 1.0
const PAIR_DEPTH: float = 0.3
const CUT_OVERLAP: float = 0.05
const LINING_UV_METERS: float = 3.0

@export var left_wall: CollisionShape3D
@export var right_wall: CollisionShape3D
@export var back_wall: CollisionShape3D
@export var door: Door

@export_group("Puerta")
## Si la puerta empieza cerrada con llave: solo se abre forzándola con una ganzúa.
@export var door_locked: bool = false
## Pernos que pide su cerradura.
@export var door_pins: int = 3
## Si la puerta empieza abierta; con llave no aplica.
@export var door_open: bool = false

@export_group("Huecos")
## Hueco de la pared izquierda: ninguno, boquete bajo o rendija.
@export var left_opening: Opening = Opening.NONE:
	set(value):
		left_opening = value
		_queue_rebuild()
## Metros, desde el centro de la pared izquierda, hasta el centro de su hueco.
@export var left_offset: float = 0.0:
	set(value):
		left_offset = value
		_queue_rebuild()
## Hueco de la pared derecha: ninguno, boquete bajo o rendija.
@export var right_opening: Opening = Opening.NONE:
	set(value):
		right_opening = value
		_queue_rebuild()
## Metros, desde el centro de la pared derecha, hasta el centro de su hueco.
@export var right_offset: float = 0.0:
	set(value):
		right_offset = value
		_queue_rebuild()
## Hueco de la pared del fondo. Si da a otra casa, esa necesita el suyo enfrente.
@export var back_opening: Opening = Opening.NONE:
	set(value):
		back_opening = value
		_queue_rebuild()
## Metros, desde el centro de la pared del fondo, hasta el centro de su hueco.
@export var back_offset: float = 0.0:
	set(value):
		back_offset = value
		_queue_rebuild()

@export_group("Tamaños")
## Ancho y alto, en metros, del boquete bajo: la pesadilla pasa arrastrándose, el gato no.
@export var low_size: Vector2 = Vector2(1.8, 1.0)
## Ancho y alto, en metros, de la rendija: la pesadilla pasa de lado, el gato no.
@export var narrow_size: Vector2 = Vector2(0.75, 2.0)
## Metros de ancho que se suman al hueco del fondo para que case con el de la casa de detrás.
@export var back_extra_width: float = 0.2

var _generated: Array[Node] = []
var _hidden_panels: Array[MeshInstance3D] = []
var _disabled_shapes: Array[CollisionShape3D] = []
var _rebuild_queued: bool = false


## Un muro recto descrito por su caja de colisión, en el espacio de su cuerpo.
class Wall:
	extends RefCounted
	var shape: CollisionShape3D
	var body: Node3D
	var center: Vector3
	var along: Vector3
	var normal: Vector3
	var length: float = 0.0
	var thickness: float = 0.0
	var bottom: float = 0.0
	var top: float = 0.0


## Le pasa a la puerta su estado de partida antes de que ella lo tome en su [code]_ready[/code].
func _enter_tree() -> void:
	if Engine.is_editor_hint() or not door:
		return
	door.locked = door_locked
	door.pins = door_pins
	door.start_open = door_open


## Abre los huecos al entrar en el árbol.
func _ready() -> void:
	_rebuild()


## Rehace los huecos en el siguiente frame si cambia algo en el inspector.
func _queue_rebuild() -> void:
	if not is_inside_tree() or _rebuild_queued:
		return
	_rebuild_queued = true
	_rebuild.call_deferred()


## Devuelve la casa a su estado original y abre los huecos pedidos.
func _rebuild() -> void:
	_rebuild_queued = false
	_restore()
	if Engine.is_editor_hint() and get_tree().edited_scene_root == self:
		return
	var center: Vector3 = _get_house_center()
	_open(left_wall, left_opening, left_offset, 0.0, center)
	_open(right_wall, right_opening, right_offset, 0.0, center)
	_open(back_wall, back_opening, back_offset, back_extra_width, center)


## Quita las piezas generadas y vuelve a mostrar y activar lo que se tapó.
func _restore() -> void:
	for node: Node in _generated:
		if is_instance_valid(node):
			node.get_parent().remove_child(node)
			node.queue_free()
	_generated.clear()
	for panel: MeshInstance3D in _hidden_panels:
		if is_instance_valid(panel):
			panel.visible = true
	_hidden_panels.clear()
	for shape: CollisionShape3D in _disabled_shapes:
		if is_instance_valid(shape):
			shape.disabled = false
	_disabled_shapes.clear()


## Abre en [param shape] un hueco de tipo [param kind] centrado a [param offset] metros.
func _open(shape: CollisionShape3D, kind: Opening, offset: float, extra_width: float,
		house_center: Vector3) -> void:
	if kind == Opening.NONE or not shape:
		return
	var wall: Wall = _describe_wall(shape)
	if not wall:
		push_warning("%s: %s no es una pared de caja." % [name, shape.name])
		return
	var size: Vector2 = (low_size if kind == Opening.LOW else narrow_size) + Vector2(extra_width, 0.0)
	var limit: float = wall.length * 0.5 - EDGE_MARGIN
	var start: float = clampf(offset - size.x * 0.5, -limit, limit - size.x)
	var end: float = start + size.x
	var opening_top: float = minf(wall.bottom + size.y, wall.top)
	if not is_equal_approx(start, offset - size.x * 0.5):
		push_warning("%s: el hueco de %s se salía de la pared y se movió." % [name, shape.name])
	_split_collision(wall, start, end, opening_top)
	for panel: MeshInstance3D in _find_panels(wall):
		_split_panel(wall, panel, start, end, opening_top)
	var shared: bool = extra_width > 0.0
	_add_passage(wall, (start + end) * 0.5, Vector2(end - start, opening_top - wall.bottom),
		shared, house_center)


## Devuelve el muro de [param shape], o [code]null[/code] si no es una caja.
func _describe_wall(shape: CollisionShape3D) -> Wall:
	var box: BoxShape3D = shape.shape as BoxShape3D
	var body: Node3D = shape.get_parent() as Node3D
	if not box or not body:
		return null
	var wall: Wall = Wall.new()
	wall.shape = shape
	wall.body = body
	var basis: Basis = shape.transform.basis
	var x_length: float = box.size.x * basis.x.length()
	var z_length: float = box.size.z * basis.z.length()
	wall.center = shape.transform.origin
	if x_length >= z_length:
		wall.along = basis.x.normalized()
		wall.length = x_length
		wall.thickness = z_length
	else:
		wall.along = basis.z.normalized()
		wall.length = z_length
		wall.thickness = x_length
	wall.along.y = 0.0
	wall.along = wall.along.normalized()
	wall.normal = wall.along.cross(Vector3.UP).normalized()
	var height: float = box.size.y * basis.y.length()
	wall.bottom = wall.center.y - height * 0.5
	wall.top = wall.center.y + height * 0.5
	return wall


## Cambia la caja del muro por tres: a cada lado del hueco y encima.
func _split_collision(wall: Wall, start: float, end: float, opening_top: float) -> void:
	var half: float = wall.length * 0.5
	_add_box(wall, -half, start, wall.bottom, wall.top)
	_add_box(wall, end, half, wall.bottom, wall.top)
	_add_box(wall, start, end, opening_top, wall.top)
	wall.shape.disabled = true
	_disabled_shapes.append(wall.shape)


## Añade al cuerpo del muro una caja que cubre de [param from] a [param to] a lo largo.
func _add_box(wall: Wall, from: float, to: float, low: float, high: float) -> void:
	if to - from < MIN_PIECE or high - low < MIN_PIECE:
		return
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(to - from, high - low, wall.thickness)
	var piece: CollisionShape3D = CollisionShape3D.new()
	piece.name = "%sHueco%d" % [wall.shape.name, _generated.size()]
	piece.shape = box
	var origin: Vector3 = wall.center + wall.along * ((from + to) * 0.5)
	origin.y = (low + high) * 0.5
	piece.transform = Transform3D(Basis(wall.along, Vector3.UP, wall.normal), origin)
	wall.body.add_child(piece)
	_generated.append(piece)


## Devuelve los paneles visibles que forman la pared de [param wall].
func _find_panels(wall: Wall) -> Array[MeshInstance3D]:
	var panels: Array[MeshInstance3D] = []
	for node: Node in find_children("*", "MeshInstance3D", true, false):
		var panel: MeshInstance3D = node as MeshInstance3D
		if not panel.visible or _generated.has(panel) or not _is_flat(panel):
			continue
		var t: Transform3D = _to_body(wall, panel)
		if absf(t.basis.x.normalized().dot(wall.along)) < AXIS_TOLERANCE:
			continue
		if absf((t.origin - wall.center).dot(wall.normal)) > PLANE_TOLERANCE:
			continue
		var span: Vector2 = _get_span(wall, panel)
		if span.y < -wall.length * 0.5 or span.x > wall.length * 0.5:
			continue
		panels.append(panel)
	return panels


## Tapa [param panel] y pone en su sitio una copia con el hueco recortado.
func _split_panel(wall: Wall, panel: MeshInstance3D, start: float, end: float,
		opening_top: float) -> void:
	var span: Vector2 = _get_span(wall, panel)
	var heights: Vector2 = _get_heights(wall, panel)
	if span.x >= end or span.y <= start or heights.x >= opening_top:
		return
	var inverse: Transform3D = _to_body(wall, panel).affine_inverse()
	var below: float = minf(wall.bottom, heights.x) - CUT_OVERLAP
	var a: Vector3 = inverse * _wall_point(wall, start, below)
	var b: Vector3 = inverse * _wall_point(wall, end, opening_top)
	var hole: Rect2 = Rect2(minf(a.x, b.x), minf(a.y, b.y), absf(b.x - a.x), absf(b.y - a.y))
	var surfaces: Array[int] = []
	var mesh: ArrayMesh = _cut_mesh(panel.mesh, hole, surfaces)
	panel.visible = false
	_hidden_panels.append(panel)
	var piece: MeshInstance3D = MeshInstance3D.new()
	piece.name = "%sHueco" % panel.name
	piece.mesh = mesh
	piece.transform = panel.transform
	piece.material_override = panel.material_override
	for index: int in surfaces.size():
		if surfaces[index] >= 0 and surfaces[index] < panel.get_surface_override_material_count():
			piece.set_surface_override_material(index,
				panel.get_surface_override_material(surfaces[index]))
	piece.cast_shadow = panel.cast_shadow
	piece.layers = panel.layers
	panel.get_parent().add_child(piece)
	_generated.append(piece)


## Devuelve [param mesh] sin lo que cae dentro de [param hole] y con sus cantos forrados.
## Apunta en [param surfaces] de qué superficie original sale cada una.
func _cut_mesh(mesh: Mesh, hole: Rect2, surfaces: Array[int]) -> ArrayMesh:
	var result: ArrayMesh = ArrayMesh.new()
	var bounds: AABB = mesh.get_aabb()
	var far: float = bounds.size.length() + 1.0
	var pieces: Array[Rect2] = [
		Rect2(-far, -far, hole.position.x + far, far * 2.0),
		Rect2(hole.end.x, -far, far, far * 2.0),
		Rect2(hole.position.x, hole.end.y, hole.size.x, far),
		Rect2(hole.position.x, -far, hole.size.x, hole.position.y + far),
	]
	var edge_material: Material = null
	for surface: int in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(surface)
		var output: Array = _clip_surface(arrays, pieces)
		if not edge_material:
			edge_material = mesh.surface_get_material(surface)
		var produced: PackedVector3Array = output[Mesh.ARRAY_VERTEX]
		if produced.is_empty():
			continue
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, output)
		result.surface_set_material(result.get_surface_count() - 1,
			mesh.surface_get_material(surface))
		surfaces.append(surface)
	var lining: Array = _line_hole(hole, bounds)
	var lined: PackedVector3Array = lining[Mesh.ARRAY_VERTEX]
	if not lined.is_empty():
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, lining)
		result.surface_set_material(result.get_surface_count() - 1, edge_material)
		surfaces.append(-1)
	return result


## Recorta cada triángulo de [param arrays] a cada rectángulo de [param pieces].
func _clip_surface(arrays: Array, pieces: Array[Rect2]) -> Array:
	var vertices: PackedVector3Array = _packed_vector3(arrays[Mesh.ARRAY_VERTEX])
	var normals: PackedVector3Array = _packed_vector3(arrays[Mesh.ARRAY_NORMAL])
	var tangents: PackedFloat32Array = _packed_float(arrays[Mesh.ARRAY_TANGENT])
	var uvs: PackedVector2Array = _packed_vector2(arrays[Mesh.ARRAY_TEX_UV])
	var uvs2: PackedVector2Array = _packed_vector2(arrays[Mesh.ARRAY_TEX_UV2])
	var indices: PackedInt32Array = _packed_int(arrays[Mesh.ARRAY_INDEX])
	if indices.is_empty():
		for index: int in vertices.size():
			indices.append(index)
	var output: Array[PackedFloat32Array] = []
	for corner: int in range(0, indices.size() - 2, 3):
		var triangle: Array[PackedFloat32Array] = []
		for offset: int in 3:
			var index: int = indices[corner + offset]
			triangle.append(_pack_vertex(vertices[index],
				normals[index] if index < normals.size() else Vector3.ZERO,
				_tangent_at(tangents, index),
				uvs[index] if index < uvs.size() else Vector2.ZERO,
				uvs2[index] if index < uvs2.size() else Vector2.ZERO))
		for rect: Rect2 in pieces:
			var polygon: Array[PackedFloat32Array] = triangle
			polygon = _clip_polygon(polygon, 0, rect.position.x, true)
			polygon = _clip_polygon(polygon, 0, rect.end.x, false)
			polygon = _clip_polygon(polygon, 1, rect.position.y, true)
			polygon = _clip_polygon(polygon, 1, rect.end.y, false)
			for fan: int in range(1, polygon.size() - 1):
				output.append(polygon[0])
				output.append(polygon[fan])
				output.append(polygon[fan + 1])
	return _unpack_vertices(output, not normals.is_empty(), not tangents.is_empty(),
		not uvs.is_empty(), not uvs2.is_empty())


## Devuelve la parte de [param polygon] que queda a un lado del límite [param limit] del eje.
func _clip_polygon(polygon: Array[PackedFloat32Array], axis: int, limit: float,
		keep_above: bool) -> Array[PackedFloat32Array]:
	var output: Array[PackedFloat32Array] = []
	var sign: float = 1.0 if keep_above else -1.0
	for index: int in polygon.size():
		var current: PackedFloat32Array = polygon[index]
		var following: PackedFloat32Array = polygon[(index + 1) % polygon.size()]
		var current_side: float = (current[axis] - limit) * sign
		var following_side: float = (following[axis] - limit) * sign
		if current_side >= 0.0:
			output.append(current)
		if (current_side >= 0.0) != (following_side >= 0.0):
			output.append(_lerp_vertex(current, following,
				current_side / (current_side - following_side)))
	return output


## Devuelve los cantos del hueco, de una cara del muro a la otra, mirando hacia dentro.
func _line_hole(hole: Rect2, bounds: AABB) -> Array:
	var near: float = bounds.position.z
	var back: float = bounds.end.z
	var output: Array[PackedFloat32Array] = []
	if back - near < MIN_PIECE:
		return _unpack_vertices(output, true, true, true, false)
	var low: float = maxf(hole.position.y, bounds.position.y)
	var high: float = minf(hole.end.y, bounds.end.y)
	var left: float = maxf(hole.position.x, bounds.position.x)
	var right: float = minf(hole.end.x, bounds.end.x)
	if hole.position.x > bounds.position.x and high > low:
		_add_lining(output, Vector3(hole.position.x, low, near), Vector3.UP * (high - low),
			Vector3(0.0, 0.0, back - near), Vector3.RIGHT)
	if hole.end.x < bounds.end.x and high > low:
		_add_lining(output, Vector3(hole.end.x, low, near), Vector3.UP * (high - low),
			Vector3(0.0, 0.0, back - near), Vector3.LEFT)
	if hole.end.y < bounds.end.y and right > left:
		_add_lining(output, Vector3(left, hole.end.y, near), Vector3.RIGHT * (right - left),
			Vector3(0.0, 0.0, back - near), Vector3.DOWN)
	if hole.position.y > bounds.position.y and right > left:
		_add_lining(output, Vector3(left, hole.position.y, near), Vector3.RIGHT * (right - left),
			Vector3(0.0, 0.0, back - near), Vector3.UP)
	return _unpack_vertices(output, true, true, true, false)


## Añade a [param output] el rectángulo de [param origin] con lados [param side_a] y
## [param side_b], de cara a [param normal].
func _add_lining(output: Array[PackedFloat32Array], origin: Vector3, side_a: Vector3,
		side_b: Vector3, normal: Vector3) -> void:
	var tangent: Plane = Plane(side_a.normalized(), 1.0)
	var corners: Array[Vector3] = [origin, origin + side_a, origin + side_a + side_b,
		origin + side_b]
	var uvs: Array[Vector2] = [Vector2.ZERO, Vector2(side_a.length(), 0.0) / LINING_UV_METERS,
		Vector2(side_a.length(), side_b.length()) / LINING_UV_METERS,
		Vector2(0.0, side_b.length()) / LINING_UV_METERS]
	var order: Array[int] = [0, 1, 2, 0, 2, 3]
	if side_a.cross(side_b).dot(normal) > 0.0:
		order = [0, 2, 1, 0, 3, 2]
	for index: int in order:
		output.append(_pack_vertex(corners[index], normal, tangent, uvs[index], Vector2.ZERO))


## Empaqueta un vértice como [code][posición, normal, tangente, uv, uv2][/code].
func _pack_vertex(position: Vector3, normal: Vector3, tangent: Plane, uv: Vector2,
		uv2: Vector2) -> PackedFloat32Array:
	return PackedFloat32Array([position.x, position.y, position.z, normal.x, normal.y, normal.z,
		tangent.x, tangent.y, tangent.z, tangent.d, uv.x, uv.y, uv2.x, uv2.y])


## Interpola dos vértices empaquetados.
func _lerp_vertex(a: PackedFloat32Array, b: PackedFloat32Array, weight: float) -> PackedFloat32Array:
	var result: PackedFloat32Array = PackedFloat32Array()
	result.resize(a.size())
	for index: int in a.size():
		result[index] = lerpf(a[index], b[index], weight)
	result[9] = a[9]
	return result


## Convierte vértices empaquetados en los arrays de una superficie.
func _unpack_vertices(packed: Array[PackedFloat32Array], with_normals: bool,
		with_tangents: bool, with_uvs: bool, with_uvs2: bool) -> Array:
	var vertices: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var tangents: PackedFloat32Array = PackedFloat32Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	var uvs2: PackedVector2Array = PackedVector2Array()
	for vertex: PackedFloat32Array in packed:
		vertices.append(Vector3(vertex[0], vertex[1], vertex[2]))
		normals.append(Vector3(vertex[3], vertex[4], vertex[5]).normalized())
		tangents.append_array(PackedFloat32Array([vertex[6], vertex[7], vertex[8], vertex[9]]))
		uvs.append(Vector2(vertex[10], vertex[11]))
		uvs2.append(Vector2(vertex[12], vertex[13]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	if with_normals:
		arrays[Mesh.ARRAY_NORMAL] = normals
	if with_tangents:
		arrays[Mesh.ARRAY_TANGENT] = tangents
	if with_uvs:
		arrays[Mesh.ARRAY_TEX_UV] = uvs
	if with_uvs2:
		arrays[Mesh.ARRAY_TEX_UV2] = uvs2
	return arrays


## Devuelve la tangente del vértice [param index], o una nula si no hay.
func _tangent_at(tangents: PackedFloat32Array, index: int) -> Plane:
	if index * 4 + 3 >= tangents.size():
		return Plane(Vector3.RIGHT, 1.0)
	return Plane(tangents[index * 4], tangents[index * 4 + 1], tangents[index * 4 + 2],
		tangents[index * 4 + 3])


## Devuelve [param value] como array de vectores, vacío si no lo es.
func _packed_vector3(value: Variant) -> PackedVector3Array:
	return value if value is PackedVector3Array else PackedVector3Array()


## Devuelve [param value] como array de vectores 2D, vacío si no lo es.
func _packed_vector2(value: Variant) -> PackedVector2Array:
	return value if value is PackedVector2Array else PackedVector2Array()


## Devuelve [param value] como array de decimales, vacío si no lo es.
func _packed_float(value: Variant) -> PackedFloat32Array:
	return value if value is PackedFloat32Array else PackedFloat32Array()


## Devuelve [param value] como array de enteros, vacío si no lo es.
func _packed_int(value: Variant) -> PackedInt32Array:
	return value if value is PackedInt32Array else PackedInt32Array()


## Devuelve el punto del plano medio del muro a [param along] metros y [param height] de alto.
func _wall_point(wall: Wall, along: float, height: float) -> Vector3:
	var point: Vector3 = wall.center + wall.along * along
	point.y = height
	return point


## Añade el [Passage] del hueco; si da a otra casa, solo lo pone la primera de las dos.
func _add_passage(wall: Wall, along: float, size: Vector2, shared: bool,
		house_center: Vector3) -> void:
	var outward: Vector3 = wall.normal
	if (wall.center - _to_body_point(wall, house_center)).dot(outward) < 0.0:
		outward = -outward
	var depth: float = wall.thickness
	var origin: Vector3 = wall.center + wall.along * along
	origin.y = wall.bottom
	if shared:
		depth = PAIR_DEPTH
		origin += outward * (PAIR_DEPTH - wall.thickness) * 0.5
	var global_origin: Vector3 = wall.body.global_transform * origin
	if shared and _has_passage_near(global_origin):
		return
	var passage: Passage = Passage.new()
	passage.name = "%sPaso" % wall.shape.name
	passage.size = size
	passage.depth = depth
	var basis: Basis = Basis(wall.along, Vector3.UP, wall.along.cross(Vector3.UP).normalized())
	passage.transform = _from_body(wall, self, Transform3D(basis, origin))
	add_child(passage)
	_generated.append(passage)


## Dice si ya hay un [Passage] a menos de [constant PAIR_DISTANCE] de [param point].
func _has_passage_near(point: Vector3) -> bool:
	for node: Node in get_tree().get_nodes_in_group(Passage.GROUP):
		var other: Passage = node as Passage
		if not other or _generated.has(other):
			continue
		var gap: Vector3 = other.global_position - point
		gap.y = 0.0
		if gap.length() < PAIR_DISTANCE:
			return true
	return false


## Devuelve el centro de la casa, entre sus paredes izquierda y derecha.
func _get_house_center() -> Vector3:
	if left_wall and right_wall:
		return (left_wall.global_position + right_wall.global_position) * 0.5
	return global_position


## Dice si [param panel] es un plano de pared, delgado y de altura de muro.
func _is_flat(panel: MeshInstance3D) -> bool:
	if not panel.mesh:
		return false
	var bounds: AABB = panel.mesh.get_aabb()
	return bounds.size.z < FLAT_THICKNESS and bounds.size.y >= MIN_PANEL_HEIGHT


## Devuelve, a lo largo del muro, de dónde a dónde llega [param panel].
func _get_span(wall: Wall, panel: MeshInstance3D) -> Vector2:
	var t: Transform3D = _to_body(wall, panel)
	var bounds: AABB = panel.mesh.get_aabb()
	var a: float = (t * Vector3(bounds.position.x, 0.0, 0.0) - wall.center).dot(wall.along)
	var b: float = (t * Vector3(bounds.end.x, 0.0, 0.0) - wall.center).dot(wall.along)
	return Vector2(minf(a, b), maxf(a, b))


## Devuelve la altura de abajo y la de arriba de [param panel].
func _get_heights(wall: Wall, panel: MeshInstance3D) -> Vector2:
	var t: Transform3D = _to_body(wall, panel)
	var bounds: AABB = panel.mesh.get_aabb()
	var a: float = (t * Vector3(0.0, bounds.position.y, 0.0)).y
	var b: float = (t * Vector3(0.0, bounds.end.y, 0.0)).y
	return Vector2(minf(a, b), maxf(a, b))


## Devuelve la transformada de [param node] en el espacio del cuerpo del muro.
func _to_body(wall: Wall, node: Node3D) -> Transform3D:
	return wall.body.global_transform.affine_inverse() * node.global_transform


## Devuelve [param point], global, en el espacio del cuerpo del muro.
func _to_body_point(wall: Wall, point: Vector3) -> Vector3:
	return wall.body.global_transform.affine_inverse() * point


## Pasa [param t], del espacio del cuerpo del muro, al de [param parent].
func _from_body(wall: Wall, parent: Node3D, t: Transform3D) -> Transform3D:
	return parent.global_transform.affine_inverse() * wall.body.global_transform * t
