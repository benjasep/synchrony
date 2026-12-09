class_name CatAccessories
extends Node

## Las prendas comparten el Skeleton3D del gato. Los GLB se exportan en el reposo de
## BaseCat y sus skins enlazan por nombre, independientemente del orden de los huesos.
const INVENTORY_SCENES: Dictionary[Statics.EquipmentTag, PackedScene] = {
	Statics.EquipmentTag.FIREARM: preload("res://assets/chaqueta_militar.glb"),
	Statics.EquipmentTag.LOCKPICK: preload("res://assets/cinturon_tecnico.glb"),
	Statics.EquipmentTag.CARD_DECK: preload("res://assets/collar.glb"),
}
const STRAP_ROOTS: Array[StringName] = [&"tira_D", &"tira_I"]
const STRAP_TIPS: Array[StringName] = [&"tira_D_punta", &"tira_I_punta"]

var headwear: Node3D
var bodywear: Node3D
var _inventory: InventoryComponent
var _health: HealthComponent
var _garments: Dictionary[Statics.EquipmentTag, Node3D] = {}


func configure(skeleton: Skeleton3D, headwear_scene: PackedScene,
		inventory: InventoryComponent, health: HealthComponent) -> void:
	if not skeleton:
		return
	if headwear_scene:
		headwear = _add_garment(skeleton, skeleton, headwear_scene, &"Headwear")
		_setup_strap_physics(skeleton)
	if not inventory:
		return
	bodywear = Node3D.new()
	bodywear.name = &"Bodywear"
	skeleton.add_child(bodywear)
	for tag: Statics.EquipmentTag in INVENTORY_SCENES:
		_garments[tag] = _add_garment(skeleton, bodywear, INVENTORY_SCENES[tag],
				INVENTORY_SCENES[tag].resource_path.get_file().get_basename())
	_inventory = inventory
	_health = health
	_inventory.item_added.connect(_refresh_bodywear)
	_inventory.item_removed.connect(_refresh_bodywear)
	if _health:
		_health.died.connect(_refresh_bodywear)
		_health.revived.connect(_refresh_bodywear)
	_refresh_bodywear()


func _refresh_bodywear(_item: Equipment = null) -> void:
	var alive: bool = not _health or not _health.is_dead
	for tag: Statics.EquipmentTag in _garments:
		_garments[tag].visible = alive and _inventory.has_tag(tag)


func _add_garment(skeleton: Skeleton3D, parent: Node3D, scene: PackedScene,
		garment_name: StringName) -> Node3D:
	var garment: Node3D = Node3D.new()
	garment.name = garment_name
	parent.add_child(garment)
	var source: Node = scene.instantiate()
	var rigs: Array[Node] = source.find_children("*", "Skeleton3D", true, false)
	if rigs.is_empty():
		push_error("La prenda %s no tiene Skeleton3D" % scene.resource_path)
		source.free()
		return garment
	var rig: Skeleton3D = rigs[0] as Skeleton3D
	_add_strap_bones(skeleton, rig)
	for child: Node in rig.get_children():
		var mesh: MeshInstance3D = child as MeshInstance3D
		if mesh and mesh.skin:
			mesh.owner = null
			mesh.reparent(garment, false)
			mesh.skeleton = mesh.get_path_to(skeleton)
	source.free()
	return garment


## Los huesos adicionales del casco conservan su reposo local respecto a cabeza.
func _add_strap_bones(skeleton: Skeleton3D, source: Skeleton3D) -> void:
	for bone: int in source.get_bone_count():
		var bone_name: StringName = source.get_bone_name(bone)
		if not String(bone_name).begins_with("tira_"):
			continue
		var parent_name: StringName = source.get_bone_name(source.get_bone_parent(bone))
		var index: int = skeleton.add_bone(bone_name)
		skeleton.set_bone_parent(index, skeleton.find_bone(parent_name))
		skeleton.set_bone_rest(index, source.get_bone_rest(bone))
		skeleton.reset_bone_pose(index)


func _setup_strap_physics(skeleton: Skeleton3D) -> void:
	if skeleton.find_bone(STRAP_ROOTS[0]) == -1:
		return
	var springs: SpringBoneSimulator3D = SpringBoneSimulator3D.new()
	springs.name = &"HelmetStraps"
	skeleton.add_child(springs)
	springs.set_setting_count(STRAP_ROOTS.size())
	for index: int in STRAP_ROOTS.size():
		springs.set_root_bone_name(index, STRAP_ROOTS[index])
		springs.set_end_bone_name(index, STRAP_TIPS[index])
		springs.set_rotation_axis(index, SpringBoneSimulator3D.ROTATION_AXIS_X)
		springs.set_stiffness(index, 2.0)
		springs.set_drag(index, 0.55)
		springs.set_gravity(index, 0.4)
