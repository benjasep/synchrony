class_name MainMenu
extends Control

const TUTORIAL_TECHNICIAN: String = "res://levels/tutoriales/tutorialTecnico.tscn"
const TUTORIAL_SOLDIER: String = "res://levels/tutoriales/TutorialMilitar.tscn"
const TUTORIAL_SEER: String = "res://levels/tutoriales/tutorialVidente.tscn"

@onready var host: Button = %Host
@onready var join: Button = %Join
@onready var tutorial: Button = %Tutorial
@onready var credits: Button = %Credits
@onready var quit: Button = %Quit
@onready var level_tabs: HBoxContainer = %LevelTabs
@onready var main_options: VBoxContainer = %MainOptions
@onready var tutorial_options: VBoxContainer = %TutorialOptions
@onready var technician: Button = %Technician
@onready var soldier: Button = %Soldier
@onready var seer: Button = %Seer
@onready var tutorial_back: Button = %TutorialBack


## Con [code]Game.multiplayer_test[/code] activo salta al arnés lobby_test; si no, conecta los
## pestañas de mapa y los botones para jugar.
func _ready() -> void:
	if Game.instance.multiplayer_test:
		get_tree().change_scene_to_file.call_deferred("res://lobby/lobby_test.tscn")
		return
	_build_level_tabs()
	quit.pressed.connect(func() -> void: get_tree().quit())
	host.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://lobby/host_screen.tscn"))
	join.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://lobby/join_screen.tscn"))
	credits.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://ui/credits.tscn"))
	tutorial.pressed.connect(_show_tutorials.bind(true))
	tutorial_back.pressed.connect(_show_tutorials.bind(false))
	technician.pressed.connect(_start_tutorial.bind(TUTORIAL_TECHNICIAN))
	soldier.pressed.connect(_start_tutorial.bind(TUTORIAL_SOLDIER))
	seer.pressed.connect(_start_tutorial.bind(TUTORIAL_SEER))

	host.grab_focus()


## Cambia entre las opciones principales y las de tutorial, y mueve el foco a las que quedan.
func _show_tutorials(shown: bool) -> void:
	main_options.visible = not shown
	tutorial_options.visible = shown
	if shown:
		technician.grab_focus()
	else:
		tutorial.grab_focus()


## Abre un tutorial para un solo jugador. Descarta cualquier sesión anterior: con jugadores en
## la lista, el nivel usaría sus roles en vez del que fija el tutorial.
## Recibe: [param scene_path] — escena del tutorial.
func _start_tutorial(scene_path: String) -> void:
	Lobby.instance.reset()
	get_tree().change_scene_to_file(scene_path)


func _build_level_tabs() -> void:
	var group: ButtonGroup = ButtonGroup.new()
	var previous_selection: StringName = Game.instance.selected_level
	for level_name: StringName in Game.instance.playable_levels:
		var tab: Button = Button.new()
		tab.text = level_name
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.toggle_mode = true
		tab.button_group = group
		tab.pressed.connect(func() -> void: Game.instance.selected_level = level_name)
		level_tabs.add_child(tab)
		if not group.get_pressed_button() or level_name == previous_selection:
			tab.button_pressed = true
			Game.instance.selected_level = level_name
