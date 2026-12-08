class_name Interactable
extends Area3D

## Cualquier cosa del mundo con la que un jugador puede interactuar. La interacción es
## autoritativa del servidor: [InteractionComponent] la pide y el servidor llama a
## [code]perform()[/code]. Las subclases que sobrescriban [code]_ready()[/code] deben llamar a
## [code]super()[/code], o pierden la capa de interacción y el rayo deja de detectarlas.

signal interacted(player: Player)

## Es una máscara: 4 = capa 3, la única que mira el rayo de [InteractionComponent].
const INTERACTION_LAYER: int = 4
const GRAVITY: float = 9.8
var velocity_y: float = 0.0


@export var prompt: String = "Interactuar"
@export var enabled: bool = true
@export var is_local_only: bool = false
## Cae hasta la base de su contenedor. Solo los items soltados (que nacen elevados sobre los
## pies del jugador) caen; un pickup colocado por el nivel nace donde va y se queda ahí, sin
## hundirse en la geometría: el altar de la capilla tiene el suyo a un metro del suelo.
@export var falls: bool = false


## Fuerza la capa de interacción y anula la máscara de colisión, sin fiarse de la escena.
func _ready() -> void:
	collision_layer = INTERACTION_LAYER
	collision_mask = 0


## Comprueba si [param player] puede interactuar ahora. Se evalúa en el cliente antes de
## pedirlo y otra vez en el servidor; las subclases añaden sus condiciones a las de
## [code]super()[/code].
## Devuelve: [code]true[/code] si está habilitado y [param player] no es [code]null[/code].
func can_interact(player: Player) -> bool:
	return enabled and player != null


## Texto del aviso que ve [param _player]; las subclases lo cambian según su estado.
func get_prompt(_player: Player) -> String:
	return prompt


## Ejecuta la interacción. Solo lo llama el servidor tras validar al emisor y
## [code]can_interact()[/code]; las subclases lo sobrescriben. La base emite
## [code]interacted[/code].
## Recibe: [param player] — quien interactúa.
func perform(player: Player) -> void:
	interacted.emit(player)
	
func _physics_process(delta: float) -> void:
	if not falls:
		return
	# Aplicar gravedad
	velocity_y -= GRAVITY * delta
	position.y += velocity_y * delta
	# Límite: no bajar de 0
	if position.y <= 0.0:
		position.y = 0.0
		velocity_y = 0.0
