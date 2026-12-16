class_name AmmoWidget
extends ItemHUDWidget

## Munición del arma empuñada, abajo a la derecha: balas cargadas / balas para recargar.

## Color del texto con balas en el cargador.
@export var loaded_color: Color = Color.WHITE
## Color del texto con el cargador vacío.
@export var empty_color: Color = Color(1.0, 0.35, 0.3)

var _firearm: Firearm = null

@onready var _label: Label = %Ammo


## Sigue la munición de [param data], un [Firearm]; el HUD la llama con el widget ya en el árbol.
func bind(data: Object) -> void:
	if is_instance_valid(_firearm):
		_firearm.ammo_changed.disconnect(_on_ammo_changed)
	_firearm = data as Firearm
	visible = _firearm != null
	if _firearm:
		_firearm.ammo_changed.connect(_on_ammo_changed)
		_on_ammo_changed(_firearm.in_magazine, _firearm.reserve_ammo)


## Está en una esquina: el aviso del centro puede verse a la vez.
func covers_prompt() -> bool:
	return false


func _on_ammo_changed(in_magazine: int, reserve: int) -> void:
	_label.text = "%d / %d" % [in_magazine, reserve]
	_label.modulate = loaded_color if in_magazine > 0 else empty_color
