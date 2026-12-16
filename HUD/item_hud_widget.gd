class_name ItemHUDWidget
extends Control

## Widget del HUD de un item empuñado. El HUD lo crea desde [code]Equipment.hud_scene[/code] y le
## pasa [code]Equipment.get_hud_data()[/code].


## Recibe los datos del item; las subclases los guardan y se dibujan con ellos.
func bind(_data: Object) -> void:
	pass


## Devuelve [code]true[/code] si, mientras se ve, ocupa el centro y hay que ocultar el aviso de
## interacción.
func covers_prompt() -> bool:
	return true
