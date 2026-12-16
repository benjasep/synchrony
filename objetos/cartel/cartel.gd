@tool
class_name Cartel
extends StaticBody3D

## Cartel de madera con un texto que se escribe desde el inspector y se ve en el editor. Si el
## texto no entra en la tabla, la letra se achica hasta que entre.

const MIN_FONT_SIZE: int = 12
const FONT_STEP: int = 2
## Metros de la tabla disponibles para el texto, sin los márgenes.
const TEXT_AREA: Vector2 = Vector2(1.45, 0.75)

## Lo que dice el cartel. Admite varias líneas.
@export_multiline var text: String = "Escribe aquí":
	set(value):
		text = value
		_update_label()
## Tamaño máximo de la letra.
@export_range(12, 256, 2) var font_size: int = 96:
	set(value):
		font_size = value
		_update_label()
## Color de la letra.
@export var text_color: Color = Color(0.95, 0.91, 0.8):
	set(value):
		text_color = value
		_update_label()

@onready var _label: Label3D = $Texto


func _ready() -> void:
	_update_label()


func _update_label() -> void:
	if not is_node_ready():
		return
	_label.text = text
	_label.modulate = text_color
	_label.width = TEXT_AREA.x / _label.pixel_size
	_label.font_size = _fitting_font_size()


func _fitting_font_size() -> int:
	var font: Font = _label.font if _label.font else ThemeDB.fallback_font
	var area: Vector2 = TEXT_AREA / _label.pixel_size
	var fitted: int = font_size
	while fitted > MIN_FONT_SIZE:
		# Solo corta entre palabras: una palabra demasiado larga también achica la letra.
		var needed: Vector2 = font.get_multiline_string_size(
				text, HORIZONTAL_ALIGNMENT_CENTER, area.x, fitted, -1,
				TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND)
		if needed.x <= area.x and needed.y <= area.y:
			break
		fitted -= FONT_STEP
	return maxi(fitted, MIN_FONT_SIZE)
