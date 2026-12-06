class_name ObserverSource
extends Resource

## Fuente de observadores para un [ObservedSense]. Sin estado: la comparten todas las instancias
## de la escena.


## Añade a [param observers] los que hay ahora en el árbol de [param context]; lo implementa la
## subclase.
func collect(_context: Node, _observers: Array[Observer]) -> void:
	pass
