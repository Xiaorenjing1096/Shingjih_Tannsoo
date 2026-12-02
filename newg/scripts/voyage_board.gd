extends Control
const Traffic = preload("res://scripts/crew_traffic.gd")
const IssueMarkers = preload("res://scripts/deck_issue_markers.gd")
## Editable cutaway deck. All world coordinates are simulation cells, including negative ones.
signal cell_action(cell: Vector2i, edge: String, secondary: bool)
signal cell_hovered(cell: Vector2i, edge: String, reason: String)
signal rotation_changed(rotation: int)
signal issue_requested(id: String)
signal line_action(start: Vector2i, finish: Vector2i)

const MACHINE_ATLAS := preload("res://art/ship_machines.png")
const CREW_ATLAS := preload("res://art/ship_crew.png")
const FITTINGS := preload("res://art/hull_fittings.png")
const FITTING_IDS := ["window","fin","antenna","engine","beacon","prow"]
const FITTING_SIZES := [Vector2i(26,10),Vector2i(80,19),Vector2i(23,26),Vector2i(22,38),Vector2i(15,13),Vector2i(66,42)]
const PAINT := {"mint":Color("#91e2d0"),"amber":Color("#f4b063"),"steel":Color("#a4becd"),"coral":Color("#f28984"),"violet":Color("#b3a1f1")}
const EDGE_IDS := ["n","e","s","w"]
const MACHINE_IDS := ["reactor","battery","oxygen","recycler","kitchen","table","medbed","cabinet","nav","console","bed","rack"]
const MACHINE_SIZES := [Vector2i(2,2),Vector2i(2,1),Vector2i(2,2),Vector2i(1,2),Vector2i(2,2),Vector2i(2,1),Vector2i(1,2),Vector2i(1,1),Vector2i(2,3),Vector2i(2,1),Vector2i(1,2),Vector2i(1,1)]
const TONES := {"bridge":"72889e","bunks":"8a829e","life":"63998a","med":"a28c96","galley":"a68471","power":"aa955f","cargo":"8f8673","storage":"8e8172","hall":"667989","corridor":"667989","empty":"73808b"}
const MINT := Color("#a1e5c9")
const GOLD := Color("#f1c07d")
const CORAL := Color("#f7927c")
const CELL := 16.0
const INVALID := Vector2i(-9999,-9999)
const DIRECTIONS := [Vector2i.UP,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT]

var model
var tool := "inspect"
var item_id := ""
var rotation_quarters := 0
var move_uid := -1
var selected := INVALID
var selected_edge := ""
var decor_color := "mint"
var anchor := INVALID
var zoom := 1.0
var _center := Vector2.ZERO
var _is_fit := true
var _bounds := Rect2i(0,0,24,9)
var _tiles := {}
var _zones := {}
var _labels: Array = []
var _rim: Array = []
var _fitting_image: Image
var _fitted_bounds := Rect2()
var _decor_hash := -1
var _layout_hash := -1
var _zone_hash := -1
var _time := 0.0
var _tick := 0.0
var _focus_cell := INVALID
var _focus_edge := ""
var _reason := ""
var _last_report := ""
var _pointer := Vector2(-99999,-99999)
var _pointer_on := false
var _mouse_down := false
var _pan := false
var _build_drag_pending := false
var _line_drag := false
var _drag_start := INVALID
var _drag_end := INVALID
var _press_pos := Vector2.ZERO
var _press_time := 0.0
var _last_pos := Vector2.ZERO
var _touches := {}
var _touch_origin := Vector2.ZERO
var _pinch_dist := 0.0
var _pinch_mid := Vector2.ZERO
var _touch_suppress := false
var _stars: Array[Vector3] = []
var _issues

func _ready() -> void:
	_fitting_image = FITTINGS.get_image()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	mouse_exited.connect(_exit_pointer)
	resized.connect(_resize_view)
	var rng := RandomNumberGenerator.new()
	rng.seed = 73195
	for i in 164:
		_stars.append(Vector3(rng.randf(),rng.randf(),rng.randf()))
	set_process(true)

func set_view(voyage) -> void:
	if model != voyage:
		model = voyage
		_layout_hash = -1
		_decor_hash = -1
		_zone_hash = -1
		_is_fit = true
		selected = INVALID
		selected_edge = ""
		anchor = INVALID
		_last_report = ""
		_refresh()
		fit_deck()
		if model.data.get("shipboard_work",false) and not is_instance_valid(_issues):
			_issues = IssueMarkers.new()
			add_child(_issues)
			_issues.issue_requested.connect(func(id:String): issue_requested.emit(id))
		if is_instance_valid(_issues): _issues.sync_orders()
	queue_redraw()

func set_tool(kind: String, blueprint: String = "", turns: int = 0, uid: int = -1) -> void:
	tool = kind
	item_id = blueprint
	rotation_quarters = posmod(turns,4)
	move_uid = uid
	_build_drag_pending=false
	_line_drag=false
	_drag_start=INVALID
	_drag_end=INVALID
	if is_instance_valid(_issues): _issues.sync_orders()
	if kind != "hull": clear_anchor()
	_sync_pointer(true)
	queue_redraw()

func set_move_tool(uid: int, turns: int = 0) -> void:
	set_tool("move_module","",turns,uid)

func set_decor_tool(id: String, turns: int, color: String) -> void:
	decor_color = color
	set_tool("decorate",id,turns)

func set_decor_color(color: String) -> void:
	decor_color = color
	_sync_pointer(true)

func set_selection(cell: Vector2i, edge: String = "") -> void:
	selected=cell
	selected_edge=edge
	_sync_pointer()
	queue_redraw()

func set_build_anchor(cell: Vector2i) -> void:
	anchor=cell
	_sync_pointer(true)
	queue_redraw()

func clear_anchor() -> void:
	anchor=INVALID
	queue_redraw()

func rotate_tool() -> void:
	if tool not in ["install","move_module","decorate"]: return
	rotation_quarters = (rotation_quarters+1)%4
	rotation_changed.emit(rotation_quarters)
	_sync_pointer(true)
	queue_redraw()

func _fit_scale() -> float:
	var padded := _fitted_bounds.size+Vector2(18,18)
	return maxf(0.08,minf(size.x/maxf(1,padded.x),size.y/maxf(1,padded.y)))

func fit_deck() -> void:
	_is_fit = true
	_center = _fitted_bounds.get_center()
	zoom = _fit_scale()
	_sync_pointer()
	queue_redraw()

func tutorial_mount(decorating:bool) -> Rect2:
	# Prefer a visible site near the central corridor, even on a custom hull.
	var closest:=INF
	var result:=Rect2()
	var view:=Rect2(Vector2.ZERO,size).grow(-8)
	for edge in _rim:
		var cell:Vector2i=edge[0]
		var side:int=edge[1]
		var anchor:=cell+Vector2i(DIRECTIONS[side])
		if not decorating and not model._in_bounds(anchor):continue
		if decorating and not model.decor_at(cell.x,cell.y,EDGE_IDS[side]).is_empty():continue
		var pos:=_screen(_mount(cell,side)) if decorating else _screen((Vector2(anchor)+Vector2.ONE*0.5)*CELL)
		if not view.has_point(pos):continue
		var score:=pos.distance_squared_to(size*Vector2(0.83,0.52))
		if score>=closest:continue
		closest=score
		var dim:=Vector2.ONE*maxf(14,CELL*zoom*(0.78 if decorating else 1))
		result=Rect2(global_position+pos-dim*0.5,dim)
	return result

func _resize_view() -> void:
	if _is_fit: fit_deck()
	else: queue_redraw()

func zoom_by(factor: float) -> void:
	_zoom_at(factor,size*0.5)

func _zoom_at(factor: float, at: Vector2) -> void:
	var before := _world(at)
	zoom = clampf(zoom*factor, minf(_fit_scale()*0.6,0.8), maxf(_fit_scale()*1.35,5.0))
	_center = before-(at-size*0.5)/zoom
	_is_fit = false
	_sync_pointer()
	queue_redraw()

func pan_by(cells: Vector2) -> void:
	_center += cells*CELL
	_is_fit = false
	_sync_pointer()
	queue_redraw()

func _pan_pixels(offset: Vector2) -> void:
	_center -= offset/maxf(zoom,0.01)
	_is_fit = false
	queue_redraw()

func _offset() -> Vector2:
	return (size*0.5-_center*zoom).round()

func _world(p: Vector2) -> Vector2:
	return (p-_offset())/maxf(zoom,0.01)

func _screen(world: Vector2) -> Vector2:
	return _offset()+world*zoom

func _cell(p: Vector2) -> Vector2i:
	return Vector2i((_world(p)/CELL).floor())

func _edge(p: Vector2) -> String:
	var fractional := (_world(p)/CELL).posmod(1.0)
	var gap := minf(minf(fractional.x,1.0-fractional.x),minf(fractional.y,1.0-fractional.y))
	if is_equal_approx(gap,fractional.y):return "n"
	if is_equal_approx(gap,1.0-fractional.x):return "e"
	if is_equal_approx(gap,1.0-fractional.y):return "s"
	return "w"

func _mount(cell: Vector2i, side: int) -> Vector2:
	return (Vector2(cell)+Vector2(0.5,0.5))*CELL+Vector2(DIRECTIONS[side])*CELL*0.5

func _fitting_frame(part: Dictionary) -> Transform2D:
	var side:=EDGE_IDS.find(part.edge)
	var quarter:=posmod(side+int(part.rot),4)
	var dim:Vector2i=FITTING_SIZES[FITTING_IDS.find(part.id)]
	# The connector always meets the rim. Quarter turns swivel the fixture on it.
	var extent:float=dim.y if int(part.rot)%2==0 else dim.x
	var center:=_mount(_coords(part),side)+Vector2(DIRECTIONS[side])*(extent*0.5+2)
	return Transform2D(quarter*PI*0.5,center)

func _fitting_bounds(part: Dictionary) -> Rect2:
	var dim:=Vector2(FITTING_SIZES[FITTING_IDS.find(part.id)])
	return _fitting_frame(part)*Rect2(-dim*0.5,dim)

func _target(point: Vector2) -> Vector3i:
	var cell:=_cell(point)
	var raw:=Vector3i(cell.x,cell.y,EDGE_IDS.find(_edge(point)))
	if tool not in ["inspect","decorate","remove_decor"]:return raw
	var world:=_world(point)
	# The exposed rim remains clickable below a long neighboring fairing.
	var candidates:Array[Vector2i]=[cell]
	for dir in DIRECTIONS:candidates.append(cell+Vector2i(dir))
	var near:=raw
	var distance:=INF
	for xy in candidates:
		if not _tiles.has(xy):continue
		for side in 4:
			if _tiles.has(xy+Vector2i(DIRECTIONS[side])):continue
			var center:=_mount(xy,side)
			var tangent:=Vector2.RIGHT if side%2==0 else Vector2.DOWN
			var on_edge:=center+tangent*clampf((world-center).dot(tangent),-CELL*0.5,CELL*0.5)
			var gap:=world.distance_to(on_edge)
			if gap<distance:
				distance=gap
				near=Vector3i(xy.x,xy.y,side)
	if distance<=4.5:return near
	if not _tiles.has(cell):
		var parts:Array=model.data.get("decorations",[])
		for i in range(parts.size()-1,-1,-1):
			var part:Dictionary=parts[i]
			var index:=FITTING_IDS.find(part.id)
			var dim:=Vector2(FITTING_SIZES[index])
			var local:=_fitting_frame(part).affine_inverse()*world+dim*0.5
			if not Rect2(Vector2.ZERO,dim).has_point(local):continue
			var px:=Vector2i(local.floor())+Vector2i(96*index,0)
			if _fitting_image==null or _fitting_image.get_pixelv(px).a>0.15 or _fitting_image.get_pixelv(px+Vector2i(0,64)).a>0.15:
				return Vector3i(int(part.x),int(part.y),EDGE_IDS.find(part.edge))
	if distance<=CELL*0.55:return near
	return raw

func _exit_pointer() -> void:
	_pointer_on = false
	_sync_pointer()
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if model == null: return
	if event is InputEventScreenTouch:
		_touch_event(event)
		accept_event()
	elif event is InputEventScreenDrag:
		_touch_motion(event)
		accept_event()
	elif event is InputEventPanGesture:
		_pan_pixels(-event.delta*8)
		accept_event()
	elif event is InputEventMagnifyGesture:
		_zoom_at(event.factor,event.position)
		accept_event()
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION:
		_pointer=event.position
		_pointer_on=true
		if _mouse_down:
			if _build_drag_pending and tool in ["hull","wall"]:
				if not _line_drag and _press_pos.distance_to(event.position)>6:_line_drag=true
				if _line_drag:
					_drag_end=_cell(event.position)
					selected=_drag_end
					_sync_pointer()
					queue_redraw()
			else:
				if _press_pos.distance_to(event.position)>6: _pan=true
				if _pan: _pan_pixels(event.position-_last_pos)
		_last_pos=event.position
		_sync_pointer()
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION:
		_pointer=event.position
		_pointer_on=true
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			if event.pressed: _zoom_at(1.18 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1.0/1.18,event.position)
		elif event.button_index in [MOUSE_BUTTON_MIDDLE,MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
			if event.pressed:
				_press_pos=event.position
				_last_pos=event.position
				_mouse_down=true
				_pan=event.button_index==MOUSE_BUTTON_MIDDLE
				_build_drag_pending=event.button_index==MOUSE_BUTTON_LEFT and tool in ["hull","wall"]
				_drag_start=_cell(event.position)
				_drag_end=_drag_start
				_line_drag=false
			elif _mouse_down:
				_mouse_down=false
				if _line_drag:
					_drag_end=_cell(event.position)
					line_action.emit(_drag_start,_drag_end)
				elif not _pan: _act(event.position,event.button_index==MOUSE_BUTTON_RIGHT)
				_pan=false
				_build_drag_pending=false
				_line_drag=false
				_drag_start=INVALID
				_drag_end=INVALID
		_sync_pointer()
		accept_event()

func _touch_event(e: InputEventScreenTouch) -> void:
	if e.pressed:
		_touches[e.index]=e.position
		if _touches.size()==1:
			_press_time=_time
			_touch_origin=e.position
			_last_pos=e.position
			_pointer=e.position
			_pointer_on=true
			_touch_suppress=false
			_pan=false
		elif _touches.size()==2:
			var v:=_touches.values()
			_pinch_mid=(Vector2(v[0])+Vector2(v[1]))*0.5
			_pinch_dist=Vector2(v[0]).distance_to(v[1])
			_touch_suppress=true
	elif _touches.has(e.index):
		var was_last:=_touches.size()==1
		_touches.erase(e.index)
		if was_last and not e.canceled and not _pan and not _touch_suppress:
			_act(e.position,_time-_press_time>0.5)
		if _touches.size()==1:
			_last_pos=_touches.values()[0]
		if _touches.is_empty():
			_pan=false
			_pointer_on=false
	_sync_pointer()

func _touch_motion(e: InputEventScreenDrag) -> void:
	if not _touches.has(e.index): return
	_touches[e.index]=e.position
	if _touches.size()>=2:
		var v:=_touches.values()
		var midpoint:Vector2=(Vector2(v[0])+Vector2(v[1]))*0.5
		var distance:=Vector2(v[0]).distance_to(v[1])
		_pan_pixels(midpoint-_pinch_mid)
		if _pinch_dist>2 and distance>2: _zoom_at(distance/_pinch_dist,midpoint)
		_pinch_mid=midpoint
		_pinch_dist=distance
	elif _touches.size()==1:
		if e.position.distance_to(_touch_origin)>11: _pan=true
		if _pan or _touch_suppress: _pan_pixels(e.position-_last_pos)
		_pointer=e.position
		_pointer_on=true
		_last_pos=e.position
	_sync_pointer()

func _act(point: Vector2, secondary: bool) -> void:
	var hit:=_target(point)
	selected=Vector2i(hit.x,hit.y)
	selected_edge=EDGE_IDS[hit.z]
	cell_action.emit(selected,selected_edge,secondary)
	_tick=0.0
	_sync_pointer(true)
	queue_redraw()

func _coords(value: Variant) -> Vector2i:
	if value is Vector2i:return value
	if value is Vector2:return Vector2i(value)
	if value is Array and value.size()>=2:return Vector2i(int(value[0]),int(value[1]))
	if value is Dictionary:return Vector2i(int(value.get("x",0)),int(value.get("y",0)))
	var pieces:=str(value).split(",")
	if pieces.size()==2:return Vector2i(int(pieces[0]),int(pieces[1]))
	return INVALID

func _process(delta: float) -> void:
	if model==null: return
	_time+=delta
	_tick-=delta
	if _tick<=0:
		_tick=0.22
		_refresh()
		if is_instance_valid(_issues): _issues.sync_orders()
		_sync_pointer()
	queue_redraw()

func _refresh() -> void:
	if model==null: return
	var cells:Dictionary=model.data.get("cells",{})
	var checksum:=hash(cells)
	if checksum != _layout_hash:
		_layout_hash=checksum
		_tiles.clear()
		_rim.clear()
		for key in cells:
			_tiles[_coords(key)]=str(cells[key])
		_bounds=model.bounds()
		if _bounds.size==Vector2i.ZERO:_bounds=Rect2i(-10,-7,20,14)
		for k in _tiles:
			var xy:Vector2i=k
			for d in range(4):
				if not _tiles.has(xy+Vector2i(DIRECTIONS[d])):
					_rim.append([xy,d])
		_decor_hash=-1
	var fittings: Array=model.data.get("decorations",[])
	var fitting_stamp:=hash(fittings)
	if fitting_stamp!=_decor_hash:
		_decor_hash=fitting_stamp
		_fitted_bounds=Rect2(Vector2(_bounds.position)*CELL,Vector2(_bounds.size)*CELL).grow(7.0)
		for part in fittings:
			_fitted_bounds=_fitted_bounds.merge(_fitting_bounds(part))
		if _is_fit:fit_deck()
	var rooms:Array=model.data.get("rooms",[])
	var stamp:=0
	for r in rooms:
		stamp=hash([stamp,r.get("type",""),r.get("name",""),r.get("cells",[]),r.get("powered",false)])
	if stamp!=_zone_hash:
		_zone_hash=stamp
		_zones.clear()
		_labels.clear()
		for r in rooms:
			var entries:Array=r.get("cells",[])
			var code:=str(r.get("type","empty"))
			var label:=str(r.get("name",""))
			var spot:=INVALID
			for k in entries:
				var xy:=_coords(k)
				_zones[xy]=code
				if spot==INVALID or xy.y<spot.y or (xy.y==spot.y and xy.x<spot.x):spot=xy
			if not model.data.get("blank_start",false) and spot!=INVALID and entries.size()>=4 and label!="" and code not in ["empty","hall","storage","junk"]:
				_labels.append({"cell":spot,"name":label,"type":code,"powered":bool(r.get("powered",false))})

func _moved_item() -> Dictionary:
	if model!=null:
		for it in model.data.get("modules",[]):
			if int(it.get("uid",-1))==move_uid:return it
	return {}

func _rect_cells(a: Vector2i,b: Vector2i) -> Rect2i:
	var start:=Vector2i(mini(a.x,b.x),mini(a.y,b.y))
	return Rect2i(start,Vector2i(absi(a.x-b.x)+1,absi(a.y-b.y)+1))

func _preview(cell: Vector2i) -> String:
	if model==null or cell==INVALID or tool=="inspect":return ""
	var p:Dictionary={"x":cell.x,"y":cell.y}
	match tool:
		"decorate":
			p.merge({"id":item_id,"edge":_focus_edge,"rot":rotation_quarters,"color":decor_color})
		"remove_decor":
			p["edge"]=_focus_edge
		"install":
			if item_id=="": return ""
			p["module"]=item_id
			p["rot"]=rotation_quarters
		"move_module":
			if move_uid<0:return ""
			p["uid"]=move_uid
			p["rot"]=rotation_quarters
		"rotate", "remove":
			var it: Dictionary=model.item_at(cell.x,cell.y)
			if it.is_empty():return "这个格子没有模块"
			p["uid"]=int(it.uid)
		"hull":
			if anchor!=INVALID:
				var rect:=_rect_cells(anchor,cell)
				p={"x":rect.position.x,"y":rect.position.y,"w":rect.size.x,"h":rect.size.y}
			elif _tiles.is_empty():
				return "第一块甲板至少需要 3 格。点选一个起点，再点对角格确定范围。"
	return str(model.preview(tool,p))

func _sync_pointer(force: bool=false) -> void:
	if model==null:return
	if _pointer_on and not _pan and _touches.size()<2:
		var hit:=_target(_pointer)
		_focus_cell=Vector2i(hit.x,hit.y)
		_focus_edge=EDGE_IDS[hit.z]
	else:
		_focus_cell=selected
		_focus_edge=selected_edge
	_reason=_preview(_focus_cell) if _focus_cell!=INVALID else ""
	var report:=str([_focus_cell,_focus_edge,_reason,tool])
	if (report!=_last_report or force) and _focus_cell!=INVALID:
		_last_report=report
		cell_hovered.emit(_focus_cell,_focus_edge,_reason)
	queue_redraw()


func _draw() -> void:
	if size.x<2 or size.y<2:return
	draw_rect(Rect2(Vector2.ZERO,size),Color("#101c25"))
	_draw_space()
	if model==null or _tiles.is_empty():return
	_transform_world()
	var visible:=Rect2(_world(Vector2.ZERO),size/maxf(zoom,0.01)).grow(20.0)
	_draw_mounts()
	for edge in _rim:
		var xy:Vector2i=edge[0]
		if visible.has_point(Vector2(xy)*CELL):_draw_rim(xy,int(edge[1]))
	for key in _tiles:
		var xy:Vector2i=key
		var p:=Vector2(xy)*CELL
		if not visible.has_point(p):continue
		var section:=str(_tiles[xy])
		_draw_floor(xy,p)
		if section=="wall":_draw_bulkhead(xy,p)
		elif section=="door":_draw_door(xy,p)
	_draw_build_drag_preview()
	_draw_operation_zones(visible)
	for item in model.data.get("modules",[]):
		var p:=Vector2(float(item.x),float(item.y))*CELL
		if not visible.grow(48).has_point(p):continue
		var shader_color:=Color("#c7a4a0") if item.get("broken",false) else Color.WHITE
		if tool=="move_module" and move_uid==int(item.get("uid",-1)):shader_color=Color(0.75,0.86,0.87,0.42)
		if item.has("site"):shader_color=Color(0.85,0.78,0.57,0.49)
		_machine(str(item.id),p,int(item.get("rot",0)),shader_color)
		if item.has("site"):
			var footprint:=Rect2(p,Vector2(item.w,item.h)*CELL).grow(-1.0)
			_brackets(footprint,Color("#f0c471"),4)
			var meter:=Rect2(footprint.position+Vector2(0,footprint.size.y-2.5),Vector2(footprint.size.x,2.5))
			draw_rect(meter,Color("#40382d"))
			meter.size.x*=clampf(float(item.site.work)/float(item.site.seconds),0,1)
			draw_rect(meter,Color("#ffd780"))
		if item.get("broken",false):
			var fp:=Vector2(float(item.w),float(item.h))*CELL
			var alert:=p+Vector2(fp.x-5,3)
			draw_rect(Rect2(alert-Vector2.ONE,Vector2(5,6)),Color("#532f3a"))
			draw_rect(Rect2(alert+Vector2(1,0),Vector2(1,2)),CORAL)
			draw_rect(Rect2(alert+Vector2(1,3),Vector2.ONE),CORAL)
	_draw_crew()
	_draw_selection()
	draw_set_transform(Vector2.ZERO,0,Vector2.ONE)
	_draw_labels()
	_draw_screen_marks()

func _draw_operation_zones(visible:Rect2) -> void:
	for item in model.data.get("modules",[]):
		if item.has("site"):continue
		var cells:Array[Vector2i]=model.operation_cells(item)
		if cells.is_empty():continue
		var selected_item:=selected==Vector2i(roundi(float(item.x)),roundi(float(item.y)))
		var tint:=Color("#f1c47d") if selected_item else Color("#71b7a6")
		for cell in cells:
			var p:=Vector2(cell)*CELL
			if not visible.grow(CELL).has_point(p):continue
			draw_rect(Rect2(p+Vector2(2,2),Vector2.ONE*(CELL-4)),Color(tint,0.10))
			draw_rect(Rect2(p+Vector2(2,2),Vector2.ONE*(CELL-4)),Color(tint,0.64),false,1)
			draw_line(p+Vector2(6,CELL*0.5),p+Vector2(CELL-6,CELL*0.5),Color(tint,0.48),1)
			draw_line(p+Vector2(CELL*0.5,6),p+Vector2(CELL*0.5,CELL-6),Color(tint,0.48),1)

func _line_cells(start:Vector2i,finish:Vector2i) -> Array[Vector2i]:
	var cells:Array[Vector2i]=[]
	if start==INVALID or finish==INVALID:return cells
	var delta:=finish-start
	if absi(delta.x)>=absi(delta.y):
		for x in range(mini(start.x,finish.x),maxi(start.x,finish.x)+1):cells.append(Vector2i(x,start.y))
	else:
		for y in range(mini(start.y,finish.y),maxi(start.y,finish.y)+1):cells.append(Vector2i(start.x,y))
	return cells

func _draw_build_drag_preview() -> void:
	if not _line_drag:return
	for cell in _line_cells(_drag_start,_drag_end):
		var p:=Vector2(cell)*CELL
		draw_rect(Rect2(p+Vector2(1,1),Vector2.ONE*(CELL-2)),Color("#f1c47d55"))
		draw_rect(Rect2(p+Vector2(1,1),Vector2.ONE*(CELL-2)),GOLD,false,1.5)

func _transform_world() -> void:
	draw_set_transform(_offset(),0,Vector2.ONE*zoom)

func _draw_space() -> void:
	var ext:=Rect2(Vector2.ZERO,size)
	for star in _stars:
		var p:=Vector2(fposmod(star.x*size.x-_center.x*(0.02+star.z*0.04),size.x),fposmod(star.y*size.y-_center.y*(0.02+star.z*0.04),size.y)).round()
		var shade:=Color("#6d8c9c") if star.z>0.76 else Color("#3e586a")
		draw_rect(Rect2(p,Vector2.ONE*(2 if star.z>0.96 else 1)),shade)
		if star.z>0.976:
			draw_line(p+Vector2(-2,0),p+Vector2(2,0),Color(shade,0.66))
			draw_line(p+Vector2(0,-2),p+Vector2(0,2),Color(shade,0.66))
	if tool in ["inspect","move","remove","toggle_door"] and not _tiles.is_empty():return
	# A construction lattice follows the same origin as the occupied deck.
	var unit:=CELL*zoom
	if unit<4:return
	var origin:=_offset().posmod(unit)
	var columns:=ceili(size.x/unit)+1
	var rows:=ceili(size.y/unit)+1
	for y in rows:
		for x in columns:
			var at:Vector2=(origin+Vector2(x*unit,y*unit)).round()
			if ext.has_point(at):draw_rect(Rect2(at,Vector2(1,1)),Color("#3f615f"))
	for i in range(-1,columns,4):
		var a:=origin.x+i*unit
		draw_line(Vector2(a,0),Vector2(a,size.y),Color("#314b502c"),1)
	for j in range(-1,rows,4):
		var b:=origin.y+j*unit
		draw_line(Vector2(0,b),Vector2(size.x,b),Color("#314b502c"),1)
	if _tiles.is_empty():
		var font:=get_theme_default_font()
		var title:="从一片空白开始"
		var hint:="打开甲板改造，用「铺甲板」在任意格画出第一片船体"
		var title_size:=font.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,20)
		var hint_size:=font.get_string_size(hint,HORIZONTAL_ALIGNMENT_LEFT,-1,14)
		draw_string(font,size*Vector2(0.5,0.47)-Vector2(title_size.x*0.5,0),title,HORIZONTAL_ALIGNMENT_LEFT,-1,20,Color("#d8e8df"))
		draw_string(font,size*Vector2(0.5,0.47)+Vector2(-hint_size.x*0.5,24),hint,HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color("#8da9a6"))

func _draw_screen_marks() -> void:
	# Small viewport edge ticks indicate scale while zooming and panning.
	var space:=CELL*zoom
	if space<7:return
	var x0:=fposmod(_offset().x,space)
	var y0:=fposmod(_offset().y,space)
	for i in ceili(size.x/space):
		var at:=roundf(x0+i*space)
		draw_line(Vector2(at,0),Vector2(at,3),Color("#526268"),1)
	for j in ceili(size.y/space):
		var at:=roundf(y0+j*space)
		draw_line(Vector2(0,at),Vector2(3,at),Color("#526268"),1)

func _draw_mounts() -> void:
	for part in model.data.get("decorations",[]):
		_draw_fitting(part,Color.WHITE)

func _draw_fitting(part: Dictionary,tint: Color) -> void:
	var index:=FITTING_IDS.find(part.id)
	if index<0 or part.edge not in EDGE_IDS:return
	var frame:=_fitting_frame(part)
	var dim:=Vector2(FITTING_SIZES[index])
	var side:=EDGE_IDS.find(part.edge)
	var socket:=_mount(_coords(part),side)
	var normal:=Vector2(DIRECTIONS[side])
	draw_line(socket+normal*2,socket+normal*8,Color("#465461")*tint,7)
	draw_line(socket+normal*3,socket+normal*7,Color("#9da9a8")*tint,3)
	draw_set_transform(_screen(frame.origin),frame.get_rotation(),Vector2.ONE*zoom)
	var destination:=Rect2(-dim*0.5,dim)
	var palette:Color=PAINT.get(part.color,MINT)
	draw_texture_rect_region(FITTINGS,destination,Rect2(Vector2(96*index,0),dim),tint)
	draw_texture_rect_region(FITTINGS,destination,Rect2(Vector2(96*index,64),dim),palette*tint)
	if part.id=="engine":
		var pulse:=0.35+0.30*sin(_time*6.0+float(part.y))
		draw_rect(Rect2(-3,-dim.y*0.5,6,2),palette.lightened(0.45)*Color(tint,pulse*tint.a))
	_transform_world()

func _draw_rim(xy:Vector2i,dir:int) -> void:
	var p:=Vector2(xy)*CELL
	var n:=Vector2(DIRECTIONS[dir])
	var along:=Vector2.RIGHT if dir%2==0 else Vector2.DOWN
	var a:=p
	if dir==1:a.x+=CELL
	elif dir==2:a.y+=CELL
	var b:=a+along*CELL
	var depth:=4.0 if dir in [0,3] else 5.0
	draw_colored_polygon(PackedVector2Array([a,b,b+n*(depth+2.0),a+n*(depth+2.0)]),Color("#151a26"))
	var skin:=Color("#889298") if dir in [0,3] else Color("#5f6976")
	draw_colored_polygon(PackedVector2Array([a,b,b+n*depth,a+n*depth]),skin)
	draw_line(a+n*depth,b+n*depth,Color("#b6baba") if dir in [0,3] else Color("#79848d"),1)
	draw_line(a+n,b+n,Color("#3c414f"),1)
	draw_line(a+along*1+n*2,a+along*1+n*(depth-0.2),Color("#475362"))
	var variation:=posmod(xy.x*3+xy.y*7+dir,7)
	if variation==0 or variation==4:
		draw_line(a+along*5+n*(depth-1),a+along*10+n*(depth-1),Color("#85b7b5"),1)
	elif variation==3:
		for j in range(3):draw_line(a+along*(5+j*3)+n*2,a+along*(4+j*3)+n*(depth-1),Color("#e0b477"),1)
	if variation%3==0:
		draw_rect(Rect2((a+along*12+n*3).round(),Vector2.ONE),Color("#bfc3bc"))

func _tone(kind:String) -> Color:
	return Color(str(TONES.get(kind,"7a8990")))

func _draw_floor(xy:Vector2i,p:Vector2) -> void:
	var zone:=str(_zones.get(xy,"hall"))
	var base:=Color("#28343e").lerp(_tone(zone),0.38)
	var variant:=posmod(xy.x*13+xy.y*29,11)
	if variant in [0,3,7]:base=base.lightened(0.035)
	draw_rect(Rect2(p,Vector2(CELL,CELL)),Color("#28313a"))
	draw_rect(Rect2(p+Vector2.ONE,Vector2(15,15)),base)
	draw_line(p+Vector2(2,1),p+Vector2(13,1),base.lightened(0.12))
	draw_line(p+Vector2(1,2),p+Vector2(1,12),base.lightened(0.07))
	draw_line(p+Vector2(3,15),p+Vector2(13,15),base.darkened(0.10))
	if variant==3 or variant==8:
		draw_line(p+Vector2(4,12),p+Vector2(9,12),base.darkened(0.14))
		draw_line(p+Vector2(5,13),p+Vector2(9,13),base.lightened(0.05))
	if tool not in ["inspect","move"] and zoom>1:
		draw_rect(Rect2(p+Vector2.ONE,Vector2(2,1)),Color("#79978f"))
	if zone in ["hall","corridor"]:
		draw_rect(Rect2(p+Vector2(6,8),Vector2(4,1)),Color("#85847a"))
		if posmod(xy.x,4)==0:draw_rect(Rect2(p+Vector2(7,3),Vector2(2,1)),Color("#9eae9d"))

func _partition(xy:Vector2i) -> bool:
	return str(_tiles.get(xy,"")) in ["wall","door"]

func _draw_bulkhead(xy:Vector2i,p:Vector2) -> void:
	var dark:=Color("#202934")
	var light:=Color("#9da5a8")
	draw_rect(Rect2(p,Vector2(16,16)),Color("#3c4653"))
	draw_rect(Rect2(p+Vector2(1,2),Vector2(14,13)),dark)
	var ctr:=p+Vector2(8,8)
	for vec in DIRECTIONS:
		var dir:=Vector2i(vec)
		if _partition(xy+dir):
			var dst:=ctr+Vector2(dir)*8
			draw_line(ctr,dst,Color("#707b85"),9)
			draw_line(ctr+Vector2(-1,-1),dst+Vector2(-1,-1),Color("#a1a7a5"),2)
	draw_rect(Rect2(ctr-Vector2(4,4),Vector2(9,9)),Color("#75808b"))
	draw_line(ctr-Vector2(4,4),ctr+Vector2(3,-4),light)
	draw_line(ctr+Vector2(4,-3),ctr+Vector2(4,4),Color("#4f5868"))
	draw_rect(Rect2(ctr-Vector2(2,1),Vector2(4,2)),Color("#4b5863"))
	if posmod(xy.x+xy.y,6)==0:draw_rect(Rect2(ctr-Vector2(1,1),Vector2(3,1)),Color("#d3ba88"))

func _draw_door(xy:Vector2i,p:Vector2) -> void:
	var doors:Dictionary=model.data.get("doors",{})
	var opened:bool=bool(doors.get(str(xy.x)+","+str(xy.y),true))
	var horizontal:bool=model.door_axis(xy)==Vector2i.DOWN
	draw_rect(Rect2(p+Vector2(1,1),Vector2(14,14)),Color("#33474c"))
	if horizontal:
		for x in [1,12]:
			draw_rect(Rect2(p+Vector2(x,3),Vector2(3,10)),Color("#a3aa9e"))
			draw_rect(Rect2(p+Vector2(x,5),Vector2(2,3)),MINT if opened else CORAL)
		if opened:
			for j in [6,9]:draw_line(p+Vector2(4,j),p+Vector2(11,j),Color("#82968d"))
		else:
			draw_rect(Rect2(p+Vector2(4,4),Vector2(8,8)),Color("#ae8061"))
			for x in [5,9]:draw_line(p+Vector2(x,5),p+Vector2(x-1,10),Color("#e9bd7e"),2)
	else:
		for y in [1,12]:
			draw_rect(Rect2(p+Vector2(3,y),Vector2(10,3)),Color("#a3aa9e"))
			draw_rect(Rect2(p+Vector2(5,y),Vector2(3,2)),MINT if opened else CORAL)
		if opened:
			for j in [6,9]:draw_line(p+Vector2(j,4),p+Vector2(j,11),Color("#82968d"))
		else:
			draw_rect(Rect2(p+Vector2(4,4),Vector2(8,8)),Color("#ae8061"))
			for y in [5,9]:draw_line(p+Vector2(5,y),p+Vector2(10,y-1),Color("#e9bd7e"),2)

func _machine(id:String,p:Vector2,rot:int,tint:Color) -> void:
	var index:=MACHINE_IDS.find(id)
	if index<0:
		draw_rect(Rect2(p+Vector2.ONE,Vector2(14,14)),Color("#9da6a5"))
		return
	var original:=Vector2(MACHINE_SIZES[index])*CELL
	var rotated:=Vector2(original.y,original.x) if posmod(rot,2)==1 else original
	draw_set_transform(_screen(p+rotated*0.5),posmod(rot,4)*PI*0.5,Vector2.ONE*zoom)
	draw_texture_rect_region(MACHINE_ATLAS,Rect2(-original*0.5,original),Rect2((index%6)*36,floori(index/6.0)*52,original.x,original.y),tint)
	_transform_world()


func _crew_feet() -> Array[Vector2]:
	var feet:Array[Vector2]=[]
	for c in model.data.crew:
		feet.append((Vector2(c.x,c.y)+Vector2(0.5,0.5))*CELL)
	var spots:=Traffic.display_positions(feet,model.away_members())
	for i in spots.size():
		var c:Dictionary=model.data.crew[i]
		if c.path.is_empty():continue
		var axis:Vector2i=model.door_axis(Vector2i(roundi(c.x),roundi(c.y)))
		if axis==Vector2i.DOWN:spots[i].x=feet[i].x
		elif axis==Vector2i.RIGHT:spots[i].y=feet[i].y
	return spots

func _draw_crew() -> void:
	var people:Array=model.data.get("crew",[])
	var spots:=_crew_feet()
	for i in range(people.size()):
		if model.is_away(i):continue
		var c:Dictionary=people[i]
		var p:=spots[i]
		draw_rect(Rect2(p+Vector2(-4,0),Vector2(9,3)),Color("#16202dd0"))
		var bob: float=sin(_time*9+i)*0.7 if not c.get("path",[]).is_empty() else 0.0
		if float(c.get("hp",100))<=0.0:
			draw_set_transform(_screen(p),PI*0.5,Vector2.ONE*zoom)
			draw_texture_rect_region(CREW_ATLAS,Rect2(-8,-13,16,20),Rect2((i%3)*16,0,16,20),Color("#bba4ac"))
			_transform_world()
		else:
			draw_texture_rect_region(CREW_ATLAS,Rect2((p+Vector2(-8,-14+bob)).round(),Vector2(16,20)),Rect2((i%3)*16,0,16,20))
		if c.has("care"):
			var badge:Vector2=(p+Vector2(3,-18)).round()
			draw_rect(Rect2(badge,Vector2(8,8)),Color("#233d41"))
			draw_rect(Rect2(badge+Vector2(3,1),Vector2(2,6)),MINT)
			draw_rect(Rect2(badge+Vector2(1,3),Vector2(6,2)),MINT)

func _brackets(r:Rect2,c:Color,d:float=3) -> void:
	for k in [Vector2.ZERO,Vector2(0,1),Vector2(1,0),Vector2.ONE]:
		var dir:=Vector2.ONE-Vector2(k)*2
		var at:Vector2=r.position+r.size*Vector2(k)
		draw_line(at,at+Vector2(d*dir.x,0),c,1)
		draw_line(at,at+Vector2(0,d*dir.y),c,1)

func _draw_selection() -> void:
	if selected!=INVALID and selected!=_focus_cell:
		_brackets(Rect2(Vector2(selected)*CELL+Vector2.ONE,Vector2(14,14)),Color("#b8cdba"),3)
	if anchor!=INVALID:
		_brackets(Rect2(Vector2(anchor)*CELL+Vector2.ONE,Vector2(14,14)),GOLD,4)
	if _focus_cell==INVALID or (_pan and not _touches.is_empty()):return
	var cell:=_focus_cell
	var preview:=Rect2(Vector2(cell)*CELL,Vector2(CELL,CELL))
	var negative:=_reason!=""
	var tint:=CORAL if negative else MINT
	if _focus_edge in EDGE_IDS and tool in ["inspect","decorate","remove_decor"]:
		var side:=EDGE_IDS.find(_focus_edge)
		var exterior:=_tiles.has(cell) and not _tiles.has(cell+Vector2i(DIRECTIONS[side]))
		var part:Dictionary={}
		if exterior and model.has_method("decor_at"):
			part=model.decor_at(cell.x,cell.y,_focus_edge)
		if tool=="decorate" and item_id in FITTING_IDS:
			part={"x":cell.x,"y":cell.y,"edge":_focus_edge,"rot":rotation_quarters,"id":item_id,"color":decor_color}
			_draw_fitting(part,Color(CORAL if negative else Color.WHITE,0.74))
		if not part.is_empty() or (exterior and tool=="remove_decor"):
			var highlight:=GOLD if tool=="inspect" else tint
			if not part.is_empty():_brackets(_fitting_bounds(part).grow(1),highlight,3)
			var mount:=_mount(cell,side)
			var tangent:=Vector2.RIGHT if side%2==0 else Vector2.DOWN
			draw_line(mount-tangent*6,mount+tangent*6,highlight,2)
			return
	if tool=="inspect":
		tint=GOLD
		var it:Dictionary=model.item_at(cell.x,cell.y)
		if not it.is_empty():preview=Rect2(Vector2(int(it.x),int(it.y))*CELL,Vector2(int(it.w),int(it.h))*CELL)
		draw_rect(preview,Color(tint,0.06))
		_brackets(preview.grow(-0.5),tint,4)
		return
	if tool=="hull" and anchor!=INVALID:
		var full:=_rect_cells(anchor,cell)
		preview=Rect2(Vector2(full.position)*CELL,Vector2(full.size)*CELL)
	elif tool in ["install","move_module"]:
		var id:=item_id
		if tool=="move_module" and move_uid>=0:id=str(_moved_item().get("id",""))
		var idx:=MACHINE_IDS.find(id)
		if idx>=0:
			var d:=Vector2(MACHINE_SIZES[idx])
			preview.size=(Vector2(d.y,d.x) if rotation_quarters%2==1 else d)*CELL
			_machine(id,preview.position,rotation_quarters,Color(tint,0.66))
	elif tool in ["remove","rotate"]:
		var it:Dictionary=model.item_at(cell.x,cell.y)
		if not it.is_empty():preview=Rect2(Vector2(int(it.x),int(it.y))*CELL,Vector2(int(it.w),int(it.h))*CELL)
	if tool=="move":
		draw_circle(preview.get_center(),3,Color(tint,0.65))
		draw_arc(preview.get_center(),5,0,TAU,12,tint,1)
	elif tool=="wall" or tool=="door":
		var p:=preview.position
		draw_rect(Rect2(p+Vector2(1,4),Vector2(14,8)),Color(tint,0.40))
		if tool=="wall":
			draw_line(p+Vector2(2,7),p+Vector2(14,7),tint,2)
		else:
			for x in [2,11]:draw_rect(Rect2(p+Vector2(x,4),Vector2(3,8)),tint)
	draw_rect(preview,Color(tint,0.17))
	draw_rect(preview,tint,false,0.9)
	_brackets(preview.grow(-0.5),tint,4)
	if negative:
		var at:=preview.position+Vector2(3,3)
		draw_line(at,at+Vector2(4,4),tint,1)
		draw_line(at+Vector2(4,0),at+Vector2(0,4),tint,1)

func _draw_labels() -> void:
	if tool not in ["inspect","move"] or zoom<0.73:return
	var font:=get_theme_default_font()
	if font==null:return
	var fs:=clampi(roundi(zoom*5.6),9,15)
	for entry in _labels:
		var first:Vector2i=entry.cell
		var at:=_screen(Vector2(first)*CELL+Vector2(0,1)).round()
		var label:=str(entry.name)
		var ext:=font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,fs)
		var rect:=Rect2(at-Vector2(0,fs*0.5),Vector2(ext.x+6,fs+3))
		if not Rect2(Vector2.ZERO,size).intersects(rect):continue
		draw_rect(rect,Color("#17232cdb"))
		var tag:=_tone(str(entry.type)).lightened(0.22) if entry.powered else Color("#889491")
		draw_rect(Rect2(rect.position,Vector2(2,rect.size.y)),tag)
		draw_string(font,rect.position+Vector2(4,font.get_ascent(fs)),label,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,Color("#dde4d8"))

