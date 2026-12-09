extends Node3D

const LEVEL_PATH: String = "res://mapaScene/nivel1.tscn"
const SPEED: float = 4.0
const DT: float = 1.0 / 60.0

var _passes: int = 0
var _failures: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var level: Node = (load(LEVEL_PATH) as PackedScene).instantiate()
	add_child(level)
	for i: int in 4:
		await get_tree().physics_frame

	var world: Node3D = self

	var player: CharacterBody3D = _make_player(world)
	await _walk_test(player, Vector3(65.9, 1.2, -19.6), Vector3(1.0, 0.0, 0.0), 3.0, "mesa pupil blocks walking east", Vector3(66.9, 0.45, -19.6), 0.65, true)
	_free_player(player)
	player = _make_player(world)
	await _walk_test(player, Vector3(65.9, 1.2, -19.6), Vector3(-1.0, 0.0, 0.0), 3.0, "lane beside desk stays passable", Vector3(63.0, 0.45, -19.6), 0.85, false)
	_free_player(player)
	player = _make_player(world)
	await _walk_test(player, Vector3(-63.875, 2.6, 0.0), Vector3(0.0, 0.0, -1.0), 5.0, "church bench blocks walking north", Vector3(-58.0, 1.5, -2.0), 0.75, true)
	_free_player(player)
	player = _make_player(world)
	# Empieza sobre el piso del hospital, debajo de la parte superior del colchón.
	await _walk_test(player, Vector3(-6.2, 0.56, 59.718), Vector3(1.0, 0.0, 0.0), 4.0, "hospital bed blocks walking east", Vector3(-4.2, 0.45, 59.718), 0.85, true)
	_free_player(player)
	player = _make_player(world)
	await _walk_test(player, Vector3(29.472, 1.2, 29.0), Vector3(0.0, 0.0, 1.0), 4.0, "car blocks walking south", Vector3(29.472, 0.45, 31.5), 0.75, true)
	_free_player(player)

	print("FURNITURE summary passed=", _passes, " failed=", _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _make_player(parent: Node) -> CharacterBody3D:
	var body: CharacterBody3D = CharacterBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 1
	body.floor_max_angle = deg_to_rad(45.0)
	body.floor_snap_length = 0.1
	var shape_node: CollisionShape3D = CollisionShape3D.new()
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.1
	shape_node.shape = capsule
	shape_node.position = Vector3(0.0, 0.55, 0.0)
	body.add_child(shape_node)
	parent.add_child(body)
	return body


func _free_player(player: CharacterBody3D) -> void:
	if is_instance_valid(player):
		player.queue_free()
		await get_tree().physics_frame
		await get_tree().physics_frame


func _walk_test(player: CharacterBody3D, start: Vector3, direction: Vector3, duration: float, label: String, threshold: Vector3, tolerance: float, should_stop: bool) -> void:
	player.velocity = Vector3.ZERO
	player.global_position = start
	for i: int in 3:
		await get_tree().physics_frame
	var min_pos: Vector3 = player.global_position
	var max_pos: Vector3 = player.global_position
	var steps: int = int(duration / DT)
	for i: int in steps:
		var gravity: Vector3 = player.get_gravity() * DT
		player.velocity = direction * SPEED + gravity
		player.move_and_slide()
		var pos: Vector3 = player.global_position
		min_pos.x = minf(min_pos.x, pos.x)
		min_pos.y = minf(min_pos.y, pos.y)
		min_pos.z = minf(min_pos.z, pos.z)
		max_pos.x = maxf(max_pos.x, pos.x)
		max_pos.y = maxf(max_pos.y, pos.y)
		max_pos.z = maxf(max_pos.z, pos.z)
	var end_pos: Vector3 = player.global_position
	var crossed: bool = false
	if absf(direction.x) > 0.5:
		var target_x: float = threshold.x
		crossed = (end_pos.x - target_x) * signf(direction.x) > tolerance if direction.x > 0.0 else (target_x - end_pos.x) > tolerance
	else:
		var target_z: float = threshold.z
		crossed = (end_pos.z - target_z) * signf(direction.z) > tolerance if direction.z > 0.0 else (target_z - end_pos.z) > tolerance
	var height_ok: bool = absf(end_pos.y - threshold.y) <= 0.9
	var ok: bool = height_ok and (not crossed if should_stop else crossed)
	if ok:
		_passes += 1
		print("PASS ", label, " end=", end_pos, " bbox=", min_pos, "..", max_pos)
	else:
		_failures += 1
		print("FAIL ", label, " end=", end_pos, " bbox=", min_pos, "..", max_pos, " crossed=", crossed, " height_ok=", height_ok, " threshold=", threshold)
