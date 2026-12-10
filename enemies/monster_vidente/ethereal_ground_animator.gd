extends Node

## Muestrea los clips del suelo con el avance que se replica junto a la posición del etéreo.

@export var enemy: Enemy
@export var locomotion: EtherealLocomotion
## Ruta al árbol dentro del modelo que instancia [Enemy].
@export var tree_path: NodePath

var _tree: AnimationTree
var _playback: AnimationNodeStateMachinePlayback
var _ground_clip: StringName = &""


func _ready() -> void:
	enemy.ready.connect(_bind_tree, CONNECT_ONE_SHOT)


func _bind_tree() -> void:
	_tree = enemy.model.get_node(tree_path) as AnimationTree
	_playback = _tree.get("parameters/playback") as AnimationNodeStateMachinePlayback


func _physics_process(_delta: float) -> void:
	if not _playback or enemy.is_hidden:
		return
	var ground: Vector2 = locomotion.ground_animation
	var progress: float = ground.y
	var clip: StringName = &""
	match int(ground.x):
		EtherealLocomotion.SinkPhase.SUNK:
			progress = 1.0
			clip = &"hundirse_tierra"
		EtherealLocomotion.SinkPhase.SINKING:
			clip = &"hundirse_tierra"
		EtherealLocomotion.SinkPhase.EMERGING:
			clip = &"emerger_tierra"
	if clip != _ground_clip:
		if clip != &"":
			_playback.start(clip)
		elif not enemy.melee_rig.is_running():
			_playback.start(&"locomotion")
		_ground_clip = clip
	if clip != &"":
		_tree.set("parameters/%s/seek/seek_request" % clip,
			progress * _tree.get_animation(clip).length)
