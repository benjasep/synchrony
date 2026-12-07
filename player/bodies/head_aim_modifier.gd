class_name HeadAimModifier
extends SkeletonModifier3D

## Hace que el hueso de la cabeza mire hacia donde mira el jugador, por encima de la animación.
##
## El cuerpo visible lleva su propio retraso (ver [code]Player.body_follow_time[/code]): gira
## hacia la mirada un rato más tarde. La cabeza va al día: este modificador le añade el giro que
## le falta al cuerpo para apuntar adonde apunta [member aim], en yaw (sobre la vertical) y en
## pitch (sobre el lado derecho del cuerpo), así que mientras el cuerpo alcanza la mirada la
## cabeza se adelanta y luego se queda quieta encima de él.
##
## Corre como cualquier [SkeletonModifier3D], después del [AnimationTree]: la pose que escribe se
## descarta al acabar el frame y el siguiente vuelve a partir de la animación, así que el giro no
## se acumula. Componerlo sobre los ejes del cuerpo, como hace
## [code]cat_animations_generator.gd[/code], lo deja compatible con el cabeceo que ya traen las
## animaciones (idle, caminar, correr).

## Hueso de la cabeza.
@export var bone: StringName = &"cabeza"
## Nodo cuya orientación copia la cabeza: la cámara del jugador.
@export var aim: Node3D
## Nodo del cuerpo visible del jugador ([code]Player.body[/code]), el que gira con retraso: es el
## marco al que se le mide lo que le falta para mirar como [member aim].
@export var body: Node3D
## Grados de cabeceo que, como mucho, se le piden a la cabeza: el modelo no está hecho para
## doblar más y mirar al cenit lo dejaría del revés.
@export var max_pitch: float = 60.0

var _index: int = -1
var _resolved_skeleton: Skeleton3D = null


## Traduce el nombre del hueso a un índice del esqueleto antes del primer frame.
func _ready() -> void:
	_resolve()


## Nombre de hueso que el editor comprueba al abrir la escena.
func _validate_bone_names() -> void:
	_resolve()


## Gira la cabeza lo que le falta al cuerpo para mirar como [member aim].
## Recibe: [param _delta] — segundos desde la última actualización del esqueleto (no se usa).
func _process_modification_with_delta(_delta: float) -> void:
	var skeleton: Skeleton3D = get_skeleton()
	if not skeleton or not aim or not body:
		return
	if _index < 0:
		if _resolved_skeleton == skeleton:
			return
		_resolve()
		if _index < 0:
			return

	# Los ejes del personaje (vertical y derecha) en el espacio del esqueleto: el modelo viene
	# escalado y girado, y el giro se aplica sobre estos ejes, no sobre los suyos.
	var to_skeleton: Basis = skeleton.global_basis.orthonormalized().inverse()
	var ahead: Vector3 = -aim.global_basis.z
	var yaw: float = wrapf(_get_yaw(ahead) - _get_yaw(-body.global_basis.z), -PI, PI)
	var pitch: float = clampf(asin(clampf(ahead.y, -1.0, 1.0)),
		-deg_to_rad(max_pitch), deg_to_rad(max_pitch))
	var turn: Quaternion = Quaternion((to_skeleton * Vector3.UP).normalized(), yaw) \
		* Quaternion((to_skeleton * body.global_basis.x).normalized(), pitch)

	# Sobre la pose de este frame: la cabeza pasa de mirar como el cuerpo a mirar como la cámara.
	var pose: Transform3D = skeleton.get_bone_global_pose(_index)
	skeleton.set_bone_global_pose(_index,
		Transform3D(Basis(turn) * pose.basis.orthonormalized(), pose.origin))


## Devuelve el yaw de una dirección: el ángulo que la aparta de mirar a -Z, sobre la vertical.
func _get_yaw(direction: Vector3) -> float:
	return atan2(-direction.x, -direction.z)


## Traduce [member bone] a un índice del esqueleto y avisa una sola vez si no existe.
func _resolve() -> void:
	var skeleton: Skeleton3D = get_skeleton()
	if not skeleton:
		return
	_resolved_skeleton = skeleton
	_index = skeleton.find_bone(bone)
	if _index < 0:
		push_warning("HeadAimModifier %s: el esqueleto no tiene el hueso '%s'" % [name, bone])
