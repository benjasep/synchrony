class_name FlashlightObserverSource
extends ObserverSource

## Las linternas que alumbran de verdad (encendidas, en mano y sin apagón), cada una con su haz
## como observador: su cono y su alcance con el multiplicador del portador.


## Añade un observador por cada linterna que alumbra en el árbol de [param context].
func collect(context: Node, observers: Array[Observer]) -> void:
	if not context or not context.is_inside_tree():
		return
	for node: Node in context.get_tree().get_nodes_in_group(Flashlight.GROUP):
		var flashlight: Flashlight = node as Flashlight
		if flashlight and flashlight.is_beam_lit():
			observers.append(Observer.create(flashlight.get_beam_origin(),
				flashlight.get_beam_direction(), flashlight.get_beam_half_angle(),
				flashlight.get_beam_range(), flashlight))
