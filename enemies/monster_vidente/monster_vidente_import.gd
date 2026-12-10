@tool
extends EditorScenePostImport

const FEET: Array[NodePath] = [
	^"Armature/Skeleton3D:IK_canilla1.L",
	^"Armature/Skeleton3D:IK_canilla1.R",
]
const ROOT: NodePath = ^"Armature/Skeleton3D:raiz"


func _post_import(scene: Node) -> Object:
	var player: AnimationPlayer = scene.get_node("AnimationPlayer")
	player.get_animation(&"idle").loop_mode = Animation.LOOP_LINEAR
	player.get_animation(&"walk").loop_mode = Animation.LOOP_LINEAR
	var sink: Animation = player.get_animation(&"hundirse_tierra")
	var emerge: Animation = player.get_animation(&"emerger_tierra")
	_remove_ground_motion(sink, 0.0)
	_remove_ground_motion(emerge, emerge.length)
	return scene


## La locomoción ya mueve la entidad en Y. Quita de los tres huesos raíz el descenso o ascenso
## común de los pies, conservando el cambio de postura respecto de ellos.
func _remove_ground_motion(clip: Animation, surface_time: float) -> void:
	var left: int = clip.find_track(FEET[0], Animation.TYPE_POSITION_3D)
	var right: int = clip.find_track(FEET[1], Animation.TYPE_POSITION_3D)
	var root: int = clip.find_track(ROOT, Animation.TYPE_POSITION_3D)
	var surface_y: float = _feet_height(clip, left, right, surface_time)
	var times: PackedFloat32Array = []
	for track: int in [left, right, root]:
		for key: int in clip.track_get_key_count(track):
			var time: float = clip.track_get_key_time(track, key)
			if not times.has(time):
				times.append(time)
	times.sort()
	var normalized: Array[PackedVector3Array] = []
	for track: int in [left, right, root]:
		var positions: PackedVector3Array = []
		for time: float in times:
			var position: Vector3 = clip.position_track_interpolate(track, time)
			position.y += surface_y - _feet_height(clip, left, right, time)
			positions.append(position)
		normalized.append(positions)
	var tracks: Array[int] = [left, right, root]
	for index: int in tracks.size():
		var track: int = tracks[index]
		for key: int in range(clip.track_get_key_count(track) - 1, -1, -1):
			clip.track_remove_key(track, key)
		for key: int in times.size():
			clip.position_track_insert_key(track, times[key], normalized[index][key])


func _feet_height(clip: Animation, left: int, right: int, time: float) -> float:
	return (clip.position_track_interpolate(left, time).y
		+ clip.position_track_interpolate(right, time).y) * 0.5
