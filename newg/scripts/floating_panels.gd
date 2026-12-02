extends Control

const Activity = preload("res://scripts/dev_activity.gd")

const Card = preload("res://scripts/construction_card.gd")
const SETTINGS := "floating_panels"
const TOOLS := {
	"crew":["crew","舰务任务"], "yard":["yard","船坞服务"], "structure":["hull","结构施工"],
	"devices":["reactor","舱内设备"], "decor":["fin","船体外饰"], "blueprint":["blueprint","船体蓝图"],
	"log":["console","航行日志"], "undo":["undo","撤销"], "leave":["leave_yard","离坞"]
}
const PANELS := {
	"材料货舱":"cargo", "材料工坊":"cargo", "舰务任务":"crew", "航行日志":"log", "全船配电盘":"power",
	"星际船坞":"yard", "结构施工":"structure", "船体外饰":"decor", "选择设备":"devices",
	"船体蓝图":"blueprint", "保存当前船体":"blueprint", "布局预览":"blueprint", "粘贴蓝图文本":"blueprint",
	"地表行动":"landing", "登陆艇已返航":"manifest", "远航改装":"refit"
}
const INSET := Vector2(6,5)

var ui
var host
var layer:Control
var shortcuts:HBoxContainer
var windows:Dictionary={}
var positions:Dictionary={}
var stock_labels:Array=[]
var log_label:Label
var route_id:=0
var context:Array=[]
var dragged:PanelContainer
var drag_offset:=Vector2.ZERO
var touch_index:=-1
var closing:=false

func setup_prologue(owner) -> void:
	host=owner
	_setup_layer()

func setup(v) -> void:
	ui=v
	host=v.host
	if not is_instance_valid(layer):_setup_layer()
	layer.move_to_front()
	_sync_context()
	if is_instance_valid(shortcuts):
		remove_child(shortcuts)
		shortcuts.queue_free()
	shortcuts=HBoxContainer.new()
	shortcuts.alignment=BoxContainer.ALIGNMENT_CENTER
	shortcuts.add_theme_constant_override("separation",6)
	add_child(shortcuts)
	shortcuts.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	custom_minimum_size.y=50
	var actions:=["crew","yard","blueprint","log"]
	if ui.route.yard_access():
		actions=["crew","structure","devices","decor","blueprint","undo","leave","log"]
	elif ui.route.data.landed:
		actions=["crew","log"]
	for id in actions:
		var entry:Array=TOOLS[id]
		var key:=Card.add(host,shortcuts,entry[0],entry[1],_activate.bind(id),50,false,"mint",false)
		key.size_flags_horizontal=Control.SIZE_SHRINK_CENTER
		key.custom_minimum_size.x=98
		key.set_meta("panel_shortcut",id)

func _sync_context() -> void:
	var current:Array=[ui.route.data.sector,ui.route.data.port,ui.route.data.dest,ui.route.data.landed,ui.route.yard_access()]
	if route_id!=ui.route.get_instance_id():
		for w in windows.values():close_window(w)
	elif current!=context:
		# A catalogue or departure confirmation opened at another port has stale actions.
		for id in windows.keys():
			if id not in ["log","refit"]:close_window(windows[id])
	context=current
	route_id=ui.route.get_instance_id()

func _setup_layer() -> void:
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	var saved:Variant=host.config.get_value(SETTINGS,"positions",host.config.get_value("deck_console","positions",{}))
	if saved is Dictionary:
		for id in saved:
			if saved[id] is Vector2 and saved[id].is_finite():positions[id]=saved[id].clamp(Vector2.ZERO,Vector2.ONE)
	layer=Control.new()
	layer.name="FloatingPanels"
	layer.mouse_filter=Control.MOUSE_FILTER_IGNORE
	layer.z_index=9
	host.add_child(layer)
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.resized.connect(_resize_windows)

func refresh_readouts() -> void:
	_sync_context()
	for item in stock_labels:
		if not is_instance_valid(item.label):continue
		var stock:Dictionary=ui.model.data.materials if item.source=="ship" else ui.route.data.cargo
		item.label.text="%s ×%d"%[ui.model.MATERIALS[item.material],stock.get(item.material,0)]
	if is_instance_valid(log_label):
		var latest:Array=ui.model.data.log.duplicate()
		latest.reverse()
		log_label.text="\n\n".join(latest)

func _activate(id:String) -> void:
	_sync_context()
	if windows.has(id):
		var w:Control=windows[id]
		w.move_to_front()
		host.overlay=w
		return
	match id:
		"crew":ui.crew_dialog()
		"yard":ui.yard_dialog()
		"structure":ui.structure_dialog()
		"devices":ui.catalog()
		"decor":ui.decor_catalog()
		"blueprint":ui.library.open(ui)
		"log":ui.logbook()
		"undo":ui.apply_model("undo")
		"leave":ui.route_action("leave_yard")

func accepts(title:String) -> bool:
	if ui==null:return title in ["舰务任务","航行日志","全船配电盘"]
	return PANELS.has(title) or title.ends_with("守泉人洛珀")

func owns(w:Variant) -> bool:
	return is_instance_valid(w) and w.get_parent()==layer

func open_window(title:String,width:int) -> VBoxContainer:
	# A player can act on arrival before the next periodic HUD refresh.
	if ui!=null:_sync_context()
	var id:String=PANELS.get(title,"contact")
	if windows.has(id):close_window(windows[id])
	var w:=PanelContainer.new()
	w.name="Tool_"+id
	w.set_meta("panel_id",id)
	w.set_meta("dialog_title",title)
	w.set_meta("panel_width",width)
	w.mouse_filter=Control.MOUSE_FILTER_STOP
	var shell=host.style(Color("#1a2b32"),Color("#5f807b"),5,10,8)
	shell.shadow_color=Color("#050d14a0")
	shell.shadow_size=4
	shell.shadow_offset=Vector2(1,3)
	w.add_theme_stylebox_override("panel",shell)
	layer.add_child(w)
	windows[id]=w
	host.overlay=w
	var box=host.stack(w,5)
	var header=host.row(box,6)
	var grip:=PanelContainer.new()
	grip.set_meta("panel_grip",true)
	grip.mouse_filter=Control.MOUSE_FILTER_STOP
	grip.mouse_default_cursor_shape=Control.CURSOR_MOVE
	grip.tooltip_text="拖动标题栏移动窗口"
	grip.add_theme_stylebox_override("panel",host.style(Color("#2e444b"),Color("#476366"),3,8,1))
	host.expand(grip)
	header.add_child(grip)
	var line=host.row(grip,8)
	line.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var art:String=TOOLS[id][0] if TOOLS.has(id) else str({"power":"reactor","cargo":"workshop","refit":"battery","landing":"crew","manifest":"workshop"}.get(id,"map"))
	var ico:=TextureRect.new()
	ico.texture=Card.Icons.sample(art)
	ico.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	ico.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ico.custom_minimum_size=Vector2(24,24)
	ico.mouse_filter=Control.MOUSE_FILTER_IGNORE
	line.add_child(ico)
	host.label(line,title,18,host.PAPER)
	host.spring(line)
	host.label(line,"≡",16,host.DIM)
	grip.gui_input.connect(_grip_input.bind(w,grip))
	host.button(header,"关闭",close_window.bind(w),"ghost",34)
	var sc:=ScrollContainer.new()
	sc.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
	sc.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
	host.expand(sc,true)
	box.add_child(sc)
	var body=host.stack(sc,7)
	host.expand(body)
	w.set_meta("desk_body",w.get_path_to(body))
	w.modulate.a=0
	_fit.call_deferred(w)
	body.minimum_size_changed.connect(func():_fit.call_deferred(w))
	return body

func _travel(w:Control) -> Vector2:
	return (layer.size-w.size-2*INSET).max(Vector2.ZERO)

func _fit(w:PanelContainer) -> void:
	if closing or not is_instance_valid(w) or w.is_queued_for_deletion() or not w.is_inside_tree():return
	var available:Vector2=(layer.size-2*INSET).max(Vector2(1,1))
	var width:=minf(float(w.get_meta("panel_width")),available.x)
	var body:Control=w.get_node(w.get_meta("desk_body"))
	var minimum:=body.get_combined_minimum_size()
	var height:=minimum.y+64.0
	if minimum.x>width-34:height+=18.0
	w.size=Vector2(width,minf(height,available.y*0.76))
	var id:String=w.get_meta("panel_id")
	var travel:=_travel(w)
	var position_hint:=Vector2(0.03 if id in ["crew","log","yard"] else 0.97,0.88)
	if positions.has(id):position_hint=positions[id]
	if w!=dragged:w.position=INSET+(position_hint*travel).round()
	w.modulate.a=1.0

func _resize_windows() -> void:
	for w in windows.values():_fit.call_deferred(w)

func _grip_input(event:InputEvent,w:PanelContainer,grip:Control) -> void:
	if is_instance_valid(dragged):return
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed:
		drag_offset=event.global_position-w.global_position
		touch_index=-1
	elif event is InputEventScreenTouch and event.pressed:
		drag_offset=grip.get_global_transform_with_canvas()*event.position-w.global_position
		touch_index=event.index
	else:return
	dragged=w
	get_viewport().set_input_as_handled()

func _move_drag(pointer:Vector2) -> void:
	dragged.global_position=(pointer-drag_offset).clamp(INSET,INSET+_travel(dragged))

func _end_drag(pointer:Vector2) -> void:
	_move_drag(pointer)
	var limits:=_travel(dragged)
	var id:String = dragged.get_meta("panel_id")
	var position_hint:Vector2 = (dragged.position-INSET)/limits.max(Vector2.ONE)
	Activity.begin("ui.move_panel", {"panel":id})
	positions[id]=position_hint
	host.config.set_value(SETTINGS,"positions",positions.duplicate())
	host.save_settings()
	dragged=null
	touch_index=-1
	Activity.finish("ui.move_panel", {"x":position_hint.x, "y":position_hint.y})

func _cancel_drag() -> void:
	var previous:=dragged
	dragged=null
	touch_index=-1
	if is_instance_valid(previous):_fit(previous)

func _notification(what:int) -> void:
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT and not closing:_cancel_drag()

func _input(event:InputEvent) -> void:
	if closing or not is_inside_tree() or not is_instance_valid(layer):return
	if host.blocking_dialog():
		if is_instance_valid(dragged):_cancel_drag()
		return
	if is_instance_valid(dragged):
		if event is InputEventKey and event.keycode==KEY_ESCAPE and event.pressed:
			_cancel_drag()
		elif touch_index<0 and event is InputEventMouseMotion:_move_drag(event.position)
		elif touch_index<0 and event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and not event.pressed:_end_drag(event.position)
		elif event is InputEventScreenDrag and event.index==touch_index:_move_drag(event.position)
		elif event is InputEventScreenTouch and event.index==touch_index and not event.pressed:
			if event.canceled:_cancel_drag()
			else:_end_drag(event.position)
		else:return
		get_viewport().set_input_as_handled()
		return
	if (event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed) or (event is InputEventScreenTouch and event.pressed):
		for i in range(layer.get_child_count()-1,-1,-1):
			var w:=layer.get_child(i) as PanelContainer
			if w and w.visible and w.get_global_rect().has_point(event.position):
				host.overlay=w
				w.move_to_front()
				return

func close_window(w:PanelContainer) -> void:
	if not is_instance_valid(w) or w.is_queued_for_deletion():return
	if w==dragged:_cancel_drag()
	var id:String=w.get_meta("panel_id")
	if id=="cargo":stock_labels.clear()
	if id=="log":log_label=null
	windows.erase(id)
	w.hide()
	w.queue_free()
	if host.overlay==w:host.overlay=top_window()

func top_window() -> PanelContainer:
	for i in range(layer.get_child_count()-1,-1,-1):
		var w:=layer.get_child(i) as PanelContainer
		if w and w.visible and not w.is_queued_for_deletion():return w
	return null

func shutdown() -> void:
	closing=true
	dragged=null
	if owns(host.overlay):host.overlay=null
	windows.clear()
	layer.hide()
	layer.queue_free()
	queue_free()
