class_name InventoryHUD
extends Control

## Barra de ranuras del inventario, abajo y al centro de la pantalla del dueño. Dibuja una
## ranura por cada [code]InventoryComponent.max_slots[/code]: un cuadrado negro semitransparente
## que, si el inventario tiene un item en esa posición, muestra su [code]icon[/code]. La ranura
## del item que se empuña se resalta con un borde. Encima de las ranuras hay hasta dos barras:
## la de enfriamiento de la habilidad del rol, que se vacía al usarla y se rellena con el
## tiempo, y la de carga del item empuñado, que solo se ve si ese item tiene carga
## ([code]Equipment.get_charge_ratio()[/code] >= 0). No conoce ningún item ni rol concretos:
## [Player] la instancia en [code]_spawn_hud()[/code], solo en el peer dueño, y le pasa el
## inventario y la habilidad con [code]setup()[/code].

@export_group("Ranuras")
@export var slot_size: Vector2 = Vector2(72.0, 72.0)
@export var slot_spacing: int = 12
@export var bottom_margin: int = 24
@export var icon_padding: int = 8
@export var corner_radius: int = 6

@export_group("Colores")
## Negro con alfa 0.6; sube el alfa a 1.0 para ranuras totalmente opacas.
@export var slot_color: Color = Color(0.0, 0.0, 0.0, 0.6)
@export var active_border_color: Color = Color(1.0, 1.0, 1.0, 0.9)
@export var active_border_width: int = 3

@export_group("Barras")
@export var bar_height: int = 8
## Separación entre las barras y las ranuras.
@export var bar_gap: int = 8
@export var bar_background_color: Color = Color(0.0, 0.0, 0.0, 0.6)
## Color de la barra de carga del item empuñado.
@export var charge_color: Color = Color(0.945, 0.851, 0.765, 1.0)
## Color de la barra de enfriamiento de la habilidad.
@export var cooldown_color: Color = Color(0.4, 0.7, 1.0)
## Ancho en píxeles de la barra de enfriamiento (la de carga ocupa todo el ancho de las ranuras).
@export var cooldown_bar_width: int = 60
## Píxeles extra que se sube la barra de enfriamiento sobre lo demás.
@export var cooldown_bar_lift: int = 12
## Píxeles que se corre la barra de enfriamiento a la derecha desde el centro (negativo = a la
## izquierda). Nunca sale del ancho de las ranuras.
@export var cooldown_bar_shift: int = 200
@onready var _pickup_prompt: Label = $PickupPrompt

var _inventory: InventoryComponent
var _charge_source: Equipment = null
var _panels: Array[PanelContainer] = []
var _icons: Array[TextureRect] = []
var _charge_bar: ProgressBar
var _cooldown_bar: ProgressBar
var _cooldown_holder: MarginContainer
var _innate_ability: PlayerAbility
var _cooldown_source: PlayerAbility
var _normal_style: StyleBoxFlat
var _active_style: StyleBoxFlat
var _interaction: InteractionComponent
var _widget_source: Equipment = null
var _item_widget: ItemHUDWidget = null
var _prompt_text: String = ""
var _pickup_text: String = ""

## Aviso en la zona de extracción cuando aún faltan objetos de la misión.
const MISSING_OBJECTIVES_TEXT: String = "Faltan objetos para finalizar el nivel"

static var _placeholder: RegEx = RegEx.create_from_string("\\{(\\w+)\\}")


## Ocupa toda la pantalla pero no intercepta el ratón.
func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pickup_prompt.hide()


## Construye las ranuras y las barras, las pinta con lo que ya hay (el loadout inicial se
## entrega antes de que exista el HUD) y se suscribe a los cambios del inventario y de la
## habilidad. Solo actúa la primera vez.
## Recibe: [param inventory] — inventario del jugador dueño de este HUD; [param ability] — su
## habilidad innata, si el rol tiene una.
func setup(inventory: InventoryComponent, ability: PlayerAbility = null, interaction: InteractionComponent = null) -> void:
	if _inventory or not inventory:
		return
	_inventory = inventory
	_interaction = interaction
	_innate_ability = ability
	_pickup_text = _get_pickup_prompt_text()
	_set_prompt_text(_pickup_text)
	_build_styles()
	_build_layout(inventory.max_slots)
	inventory.item_added.connect(_on_inventory_changed)
	inventory.item_removed.connect(_on_inventory_changed)
	inventory.item_equipped.connect(_on_inventory_changed)
	_refresh()


## Crea el estilo normal y el de la ranura activa; solo difieren en el borde.
func _build_styles() -> void:
	_normal_style = _make_style(0, Color.TRANSPARENT)
	_active_style = _make_style(active_border_width, active_border_color)


## Devuelve un estilo de ranura. El margen interior es el mismo con y sin borde, para que el
## ícono no se mueva al resaltar la ranura.
## Recibe: [param border_width] — grosor del borde; [param border_color] — su color.
func _make_style(border_width: int, border_color: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = slot_color
	style.set_border_width_all(border_width)
	style.border_color = border_color
	style.set_corner_radius_all(corner_radius)
	style.set_content_margin_all(icon_padding)
	return style


## Devuelve un estilo liso con esquinas redondeadas para el fondo o el relleno de una barra.
## Recibe: [param color] — color del estilo.
func _make_bar_style(color: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(2)
	return style


## Devuelve una barra delgada de 0 a 1 sin porcentaje, con el fondo común y el relleno dado.
## Recibe: [param fill_color] — color del relleno.
func _make_bar(fill_color: Color) -> ProgressBar:
	var bar: ProgressBar = ProgressBar.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.show_percentage = false
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.step = 0.001
	bar.custom_minimum_size = Vector2(0.0, bar_height)
	bar.add_theme_stylebox_override(&"background", _make_bar_style(bar_background_color))
	bar.add_theme_stylebox_override(&"fill", _make_bar_style(fill_color))
	return bar


## Crea una columna pegada al borde inferior y centrada: de arriba abajo, la barra de
## enfriamiento (si hay habilidad), la de carga (oculta hasta que haga falta) y la fila de
## ranuras. La barra de carga se estira al ancho de la fila; la de enfriamiento es más corta,
## va un poco más arriba y corrida respecto al centro.
## Recibe: [param slot_count] — cuántas ranuras dibujar.
func _build_layout(slot_count: int) -> void:
	var margin: MarginContainer = MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override(&"margin_bottom", bottom_margin)
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var column: VBoxContainer = VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.size_flags_vertical = Control.SIZE_SHRINK_END
	column.add_theme_constant_override(&"separation", bar_gap)
	margin.add_child(column)

	_cooldown_bar = _make_bar(cooldown_color)
	_cooldown_bar.custom_minimum_size = Vector2(cooldown_bar_width, bar_height)
	_cooldown_bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var row_width: float = slot_count * slot_size.x + maxi(slot_count - 1, 0) * slot_spacing
	var free_width: int = maxi(roundi(row_width) - cooldown_bar_width, 0)
	var left_margin: int = clampi(roundi(free_width / 2.0) + cooldown_bar_shift, 0, free_width)
	_cooldown_holder = MarginContainer.new()
	_cooldown_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cooldown_holder.add_theme_constant_override(&"margin_left", left_margin)
	_cooldown_holder.add_theme_constant_override(&"margin_bottom", cooldown_bar_lift)
	_cooldown_holder.add_child(_cooldown_bar)
	column.add_child(_cooldown_holder)

	_charge_bar = _make_bar(charge_color)
	_charge_bar.visible = false
	column.add_child(_charge_bar)

	var row: HBoxContainer = HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", slot_spacing)
	column.add_child(row)

	for i: int in slot_count:
		var panel: PanelContainer = PanelContainer.new()
		panel.custom_minimum_size = slot_size
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_theme_stylebox_override(&"panel", _normal_style)
		row.add_child(panel)

		var icon: TextureRect = TextureRect.new()
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		panel.add_child(icon)

		_panels.append(panel)
		_icons.append(icon)


## Devuelve: el item que ocupa la ranura [param index] del inventario, o [code]null[/code]
## si está vacía.
func _get_item(index: int) -> Equipment:
	if index < _inventory.items.size():
		return _inventory.items[index]
	return null


## Redibuja todas las ranuras desde [code]inventory.items[/code]: el ícono del item de esa
## posición (o nada si está vacía) y el borde en la del item que se empuña. Luego apunta la
## barra de carga al item empuñado.
func _refresh() -> void:
	for i: int in _icons.size():
		var item: Equipment = _get_item(i)
		_icons[i].texture = item.icon if item else null
		var is_active: bool = item != null and item == _inventory.active_item
		_panels[i].add_theme_stylebox_override(&"panel", _active_style if is_active else _normal_style)
	_bind_charge_source(_inventory.active_item)
	_bind_item_widget(_inventory.active_item)
	var item_ability: PlayerAbility = _inventory.active_item.get_ability() if _inventory.active_item else null
	_bind_cooldown_source(item_ability if item_ability else _innate_ability)


func _bind_cooldown_source(source: PlayerAbility) -> void:
	if source != _cooldown_source:
		if is_instance_valid(_cooldown_source):
			_cooldown_source.cooldown_changed.disconnect(_on_cooldown_changed)
		_cooldown_source = source
		if _cooldown_source:
			_cooldown_source.cooldown_changed.connect(_on_cooldown_changed)
	_cooldown_holder.visible = is_instance_valid(_cooldown_source)
	if _cooldown_holder.visible:
		_cooldown_bar.value = _cooldown_source.get_cooldown_ratio()


## Cambia el item cuya carga muestra la barra: se desuscribe del anterior, se suscribe al nuevo
## y repinta la barra con su carga actual.
## Recibe: [param source] — el item empuñado, o [code]null[/code] si hay manos vacías.
func _bind_charge_source(source: Equipment) -> void:
	if source != _charge_source:
		if is_instance_valid(_charge_source) and _charge_source.charge_changed.is_connected(_on_charge_changed):
			_charge_source.charge_changed.disconnect(_on_charge_changed)
		_charge_source = source
		if _charge_source:
			_charge_source.charge_changed.connect(_on_charge_changed)
	_update_charge_bar(_charge_source.get_charge_ratio() if _charge_source else -1.0)


## Muestra u oculta la barra de carga y la llena.
## Recibe: [param ratio] — carga de 0.0 a 1.0; un valor negativo oculta la barra.
func _update_charge_bar(ratio: float) -> void:
	_charge_bar.visible = ratio >= 0.0
	if _charge_bar.visible:
		_charge_bar.value = ratio


## Cualquier cambio del inventario (item añadido, quitado o empuñado) redibuja la barra.
## Recibe: [param _item] — el item afectado; no hace falta, se relee todo el inventario.
func _on_inventory_changed(_item: Equipment) -> void:
	_refresh()


## La carga del item empuñado cambió.
## Recibe: [param ratio] — carga de 0.0 a 1.0.
func _on_charge_changed(ratio: float) -> void:
	_update_charge_bar(ratio)


## El enfriamiento de la habilidad avanzó: 0.0 recién usada, 1.0 lista.
## Recibe: [param ratio] — fracción de enfriamiento recuperada.
func _on_cooldown_changed(ratio: float) -> void:
	_cooldown_bar.value = ratio


## Cambia el widget del item empuñado: libera el anterior e instancia el del nuevo, si tiene.
func _bind_item_widget(source: Equipment) -> void:
	if source == _widget_source:
		return
	_widget_source = source
	if is_instance_valid(_item_widget):
		_item_widget.queue_free()
	_item_widget = null
	if not source or not source.hud_scene:
		return
	var node: Node = source.hud_scene.instantiate()
	_item_widget = node as ItemHUDWidget
	if not _item_widget:
		push_error("hud_scene de %s no es un ItemHUDWidget" % source.display_name)
		node.free()
		return
	add_child(_item_widget)
	_item_widget.bind(source.get_hud_data())


## Muestra el aviso del interactuable apuntado: "Recoger" para los pickups y el suyo para los
## demás; nada mientras se ve un widget del item que ocupa el centro. Sin nada apuntado, en la
## zona de extracción avisa si faltan objetos.
func _physics_process(_delta: float) -> void:
	var target: Interactable = null
	if _interaction:
		target = _interaction.current_target

	var text: String = ""
	var widget_shown: bool = is_instance_valid(_item_widget) and _item_widget.visible \
		and _item_widget.covers_prompt()
	if is_instance_valid(target) and not widget_shown and target.can_interact(_interaction.player):
		if target is EquipmentPickup:
			text = _pickup_text
		else:
			text = format_prompt(target.get_prompt(_interaction.player))
	if text.is_empty() and not widget_shown and _interaction and MissionDirector.instance \
			and MissionDirector.instance.is_waiting_for_objectives(_interaction.player):
		text = MISSING_OBJECTIVES_TEXT
	if text != _prompt_text:
		_set_prompt_text(text)
	_pickup_prompt.visible = not text.is_empty()


## Cambia el texto del aviso y lo vuelve a centrar bajo la mira.
func _set_prompt_text(text: String) -> void:
	_prompt_text = text
	_pickup_prompt.text = text
	_pickup_prompt.reset_size()
	_pickup_prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_pickup_prompt.position.y += 32.0


## Devuelve el aviso de los pickups con la tecla de interactuar.
func _get_pickup_prompt_text() -> String:
	return format_prompt("{interact} para recoger objeto")


## Reemplaza cada {acción} del mapa de entrada por [tecla]; sin tecla asignada, la quita.
static func format_prompt(text: String) -> String:
	var result: String = text
	for found: RegExMatch in _placeholder.search_all(text):
		var action: StringName = StringName(found.get_string(1))
		if not InputMap.has_action(action):
			continue
		var label: String = get_action_label(action)
		result = result.replace(found.get_string(), "[%s]" % label if not label.is_empty() else "")
	return result.strip_edges()


## Devuelve la tecla o el botón del ratón de [param action] ("E", "Clic"), o "" si no tiene.
static func get_action_label(action: StringName) -> String:
	for event: InputEvent in InputMap.action_get_events(action):
		var key_event: InputEventKey = event as InputEventKey
		if key_event:
			var keycode: Key = key_event.keycode
			if keycode == KEY_NONE:
				keycode = key_event.physical_keycode
				if DisplayServer.get_name() != "headless":
					keycode = DisplayServer.keyboard_get_keycode_from_physical(keycode)
			if keycode != KEY_NONE:
				return OS.get_keycode_string(keycode)
			continue
		var mouse_event: InputEventMouseButton = event as InputEventMouseButton
		if mouse_event:
			match mouse_event.button_index:
				MOUSE_BUTTON_LEFT:
					return "Clic"
				MOUSE_BUTTON_RIGHT:
					return "Clic derecho"
				MOUSE_BUTTON_MIDDLE:
					return "Clic central"
	return ""
