extends Control
## An interactive marker stays at its equipment's simulation cell while the deck pans or zooms.
signal issue_requested(id: String)

const Activity = preload("res://scripts/dev_activity.gd")
const AMBER := Color("#ffd18b")
const MINT := Color("#a2e0cc")
const PAPER := Color("#e7eee5")
const MUTED := Color("#abc1be")

var deck
var markers := {}
var orders := {}
var current := ""
var grace := -1.0
var bubble := PanelContainer.new()
var location := Label.new()
var title := Label.new()
var reading := Label.new()
var explanation := Label.new()
var requirements := Label.new()
var action := Button.new()

func _ready() -> void:
	deck = get_parent()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	bubble.name = "IssueTooltip"
	bubble.set_meta("deck_issue_tip", true)
	bubble.z_index = 2
	bubble.add_theme_stylebox_override("panel", _style(Color("#142c32f5"), AMBER, 10, 7))
	bubble.mouse_filter = Control.MOUSE_FILTER_STOP
	bubble.mouse_entered.connect(_keep_open)
	bubble.mouse_exited.connect(_leave)
	add_child(bubble)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	bubble.add_child(column)
	for label in [location, title, reading, explanation, requirements]:
		column.add_child(label)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.add_theme_font_size_override("font_size", 14 if label != title else 17)
		label.add_theme_color_override("font_color", MUTED if label == location else (AMBER if label == reading else PAPER))
	action.name = "IssueAction"
	action.custom_minimum_size.y = 27
	action.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	action.size_flags_horizontal = Control.SIZE_SHRINK_END
	action.add_theme_font_size_override("font_size",14)
	action.add_theme_stylebox_override("normal", _style(Color("#294740"), MINT, 10, 3))
	action.add_theme_stylebox_override("hover", _style(Color("#365c51"), MINT, 10, 3))
	action.pressed.connect(func(): _open(current))
	action.focus_entered.connect(_keep_open)
	action.focus_exited.connect(_leave)
	column.add_child(action)
	bubble.hide()

func _style(bg: Color, edge: Color, horizontal: int, vertical: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = edge
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = horizontal
	style.content_margin_right = horizontal
	style.content_margin_top = vertical
	style.content_margin_bottom = vertical
	return style

func sync_orders() -> void:
	if not is_node_ready(): return
	visible = deck.model != null and deck.model.data.get("shipboard_work", false) and not deck.model.data.get("cells", {}).is_empty() and deck.tool == "inspect"
	if not visible:
		_dismiss()
		return
	var active := {}
	for order in deck.model.work_orders():
		if order.state == "done": continue
		var id := str(order.id)
		active[id] = order
		var pin: Button = markers.get(id)
		if pin == null:
			pin = _new_marker(id)
			markers[id] = pin
		var busy: bool = order.state in ["working","walking","queued"]
		var blocked := not str(order.blocked).is_empty()
		var appearance := "working" if busy else ("blocked" if blocked else "open")
		if pin.get_meta("issue_phase", "") != appearance:
			pin.set_meta("issue_phase", appearance)
			pin.text = "…" if busy else "!"
			var color := MINT if busy else AMBER
			pin.add_theme_stylebox_override("normal", _style(color.darkened(0.22) if blocked else color, Color("#594d36"), 2, 0))
			pin.add_theme_stylebox_override("hover", _style(color.lightened(0.16), PAPER, 2, 0))
		if id == current: _fill_bubble(order)
	for id in markers.keys():
		if active.has(id): continue
		if current == id: _dismiss()
		var pin: Button = markers[id]
		markers.erase(id)
		pin.hide()
		pin.queue_free()
	orders = active
	_update_positions()

func _new_marker(id: String) -> Button:
	var pin := Button.new()
	pin.name = "Issue_" + id
	pin.set_meta("deck_issue", id)
	pin.focus_mode = Control.FOCUS_ALL
	pin.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	pin.add_theme_font_size_override("font_size", 19)
	pin.add_theme_color_override("font_color", Color("#2c2b20"))
	pin.add_theme_color_override("font_hover_color", Color("#17271e"))
	pin.mouse_entered.connect(_show_issue.bind(id))
	pin.mouse_exited.connect(_leave)
	pin.focus_entered.connect(_show_issue.bind(id))
	pin.focus_exited.connect(_leave)
	pin.pressed.connect(_open.bind(id))
	pin.size = Vector2(29,27)
	add_child(pin)
	return pin

func _keep_open() -> void:
	grace = -1.0

func _leave() -> void:
	grace = 0.3

func _dismiss() -> void:
	bubble.hide()
	current = ""
	grace = -1.0

func _show_issue(id: String) -> void:
	if not orders.has(id): return
	if current != id:
		Activity.event("ship.issue_inspected", {"id":id, "state":orders[id].state})
	current = id
	grace = -1.0
	_fill_bubble(orders[id])
	bubble.show()
	_place_bubble()

func _open(id: String) -> void:
	if not orders.has(id): return
	_dismiss()
	Activity.interact("ui.deck_issue", {"id":id}, func(): issue_requested.emit(id))

func _fill_bubble(order: Dictionary) -> void:
	var busy: bool = order.state in ["walking","working","queued"]
	var blocked: bool = not str(order.blocked).is_empty()
	var phase := "处理中" if busy else ("待处理 · 条件不足" if blocked else "待处理")
	location.text = "%s  /  %s" % [order.room, phase]
	title.text = order.title
	reading.text = order.reading
	explanation.text = "原因  %s\n影响  %s\n处理  %s" % [order.cause,order.impact,order.remedy]
	if blocked and not busy: explanation.text += "\n" + str(order.blocked)
	requirements.text = "%d 人 · 约 %d 秒 · %s" % [order.required, ceili(order.duration), order.cost]
	if busy: requirements.text = "班组 %d 人 · %s" % [order.assigned.size(), ("前往作业点" if order.state == "walking" else "剩余 %d 秒" % ceili(order.remaining))]
	action.text = "查看进度  ›" if busy else ("查看处理办法  ›" if blocked else "安排人员  ›")
	action.set_meta("deck_issue_action", str(order.id))

func _place_bubble() -> void:
	if not markers.has(current): return
	var pin: Button = markers[current]
	var card_width := minf(318, size.x - 8)
	bubble.custom_minimum_size.x = card_width
	bubble.size = Vector2(card_width, 0)
	var right := pin.position.x + pin.size.x + 4
	var x := right if right + card_width <= size.x - 4 else pin.position.x - card_width - 4
	bubble.position = Vector2(clampf(x,4,maxf(4,size.x-bubble.size.x-4)),
		clampf(pin.position.y - bubble.size.y * 0.45,4,maxf(4,size.y-bubble.size.y-4))).round()

func _update_positions() -> void:
	for id in markers:
		if not orders.has(id): continue
		var pin: Button = markers[id]
		var cell: Vector2i = orders[id].cell
		var center: Vector2 = deck._screen((Vector2(cell) + Vector2(0.5,0.35)) * deck.CELL)
		pin.position = (center - Vector2(pin.size.x * 0.5, pin.size.y)).round()
		pin.visible = Rect2(Vector2.ZERO,size).encloses(pin.get_rect())
		if current == id and not pin.visible: _dismiss()
	if bubble.visible: _place_bubble()

func _process(delta: float) -> void:
	if not is_visible_in_tree(): return
	_update_positions()
	if grace < 0 or current.is_empty(): return
	grace -= delta
	if grace > 0: return
	var mouse := get_local_mouse_position()
	if bubble.get_rect().has_point(mouse) or markers[current].get_rect().has_point(mouse):
		_keep_open()
	else:
		_dismiss()

func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and bubble.visible and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_dismiss()
		get_viewport().set_input_as_handled()
