class_name SoundBank
extends Node3D

## Sonidos de una escena, uno por evento: cada hijo AudioStreamPlayer3D o AudioStreamPlayer se
## llama como su evento y solo suena si tiene un stream asignado.

signal played(event: StringName)

## Multiplica el radio de ruido que recibe play() para fijar hasta dónde se oye; 0 no lo toca.
@export var radius_to_distance: float = 1.0

var _base_volumes: Dictionary[StringName, float] = {}
var _levels: Dictionary[StringName, float] = {}


## Reproduce [param event]; con [param radius] en metros, se oye hasta esa distancia.
func play(event: StringName, radius: float = 0.0) -> void:
	played.emit(event)
	var node: Node = get_node_or_null(NodePath(String(event)))
	var spatial: AudioStreamPlayer3D = node as AudioStreamPlayer3D
	if spatial and spatial.stream:
		if radius > 0.0 and radius_to_distance > 0.0:
			spatial.max_distance = radius * radius_to_distance
		spatial.play()
		return
	var flat: AudioStreamPlayer = node as AudioStreamPlayer
	if flat and flat.stream:
		flat.play()


## Lleva el sonido en bucle [param event] a [param level], de 0 (parado) a 1 (volumen del nodo).
func set_level(event: StringName, level: float) -> void:
	level = clampf(level, 0.0, 1.0)
	_levels[event] = level
	if not has_sound(event):
		return
	var node: Node = get_node(NodePath(String(event)))
	if not _base_volumes.has(event):
		_base_volumes[event] = node.get(&"volume_db")
	node.set(&"volume_db", _base_volumes[event] + linear_to_db(maxf(level, 0.001)))
	var playing: bool = node.get(&"playing")
	if level > 0.001 and not playing:
		node.call(&"play")
	elif level <= 0.001 and playing:
		node.call(&"stop")


## Devuelve el último nivel pedido para el bucle [param event].
func get_level(event: StringName) -> float:
	return _levels.get(event, 0.0)


## Devuelve [code]true[/code] si el evento tiene un nodo con stream asignado.
func has_sound(event: StringName) -> bool:
	var node: Node = get_node_or_null(NodePath(String(event)))
	var spatial: AudioStreamPlayer3D = node as AudioStreamPlayer3D
	if spatial:
		return spatial.stream != null
	var flat: AudioStreamPlayer = node as AudioStreamPlayer
	return flat != null and flat.stream != null
