extends Control
const Traffic = preload("res://scripts/crew_traffic.gd")
## One deck, one coordinate system. Mouse, touch, and palette drops address the same cells.
signal room_pressed(room_id: String)
signal cell_pressed(room_id: String, cell: Vector2i, secondary: bool)
signal module_dropped(room_id: String, cell: Vector2i, module_id: String)

const HULL := preload("res://art/drifter_hull.png")
const MACHINES := preload("res://art/ship_machines.png")
const CREW := preload("res://art/ship_crew.png")
const IDS := ["bridge", "bunks", "life", "med", "galley", "power", "cargo", "spare"]
const MACHINE_IDS := ["reactor", "battery", "oxygen", "recycler", "kitchen", "table", "medbed", "cabinet", "nav", "console", "bed", "rack"]
const COL_X := [72, 166, 276, 386]
const COL_W := [90, 106, 106, 74]
const CELL := 16
const HALL_CENTER_Y := 118.0
const WORLD := Rect2(-9, -7, 585, 252)
const ROOM_COLORS := ["93b8bd","9e9db5","6ebdac","c59c9d","d5a474","d6b16c","aa9b80","8e99aa"]
const FLOOR_COLORS := ["394755","424252","32534f","4a424d","4d4341","4c463d","46464b","3b414d"]
const CREW_COLORS := [Color("#f0ae6d"),Color("#cad6b7"),Color("#7bcaca")]
const MENU_ITEMS := {
	"bridge":[["console",0,0],["nav",3,0]], "bunks":[["bed",0,0],["bed",3,0]],
	"life":[["oxygen",0,0],["recycler",4,0]], "med":[["medbed",0,0],["cabinet",3,1]],
	"galley":[["kitchen",0,0],["table",3,1]], "power":[["reactor",0,1],["battery",4,2]],
	"cargo":[["rack",0,2],["rack",3,2],["rack",0,0],["rack",3,0]], "spare":[]}

var sim
var room_id := ""
var module_id := ""
var menu_preview := false
var selected_crew := 0
var _camera := WORLD.get_center()
var _zoom := 1.0
var _initialized := false
var _time := 0.0
var _elapsed_anim := 0.0
var _hover := Vector2(-10000,-10000)
var _press := Vector2.ZERO
var _touch_id := -1
var _press_time := 0.0
var _touch_drift := false
var _drop_id := ""
var _info := {}
var _info_age := 10.0
var _lamp_levels := {}
var _energize_at := {}
var _room_flashes := {}
var _crew_pos: Array[Vector2] = []
var _crew_anim: Array[float] = []
var _crew_initialized := false

func _ready() -> void:
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_exited.connect(_on_mouse_exit)
	set_process(true)

func set_view(simulation, focus_room: String = "", active_module: String = "", preview: bool = false) -> void:
	if sim != simulation or preview != menu_preview:
		_crew_initialized = false
		_info_age = 10.0
		_info.clear()
		_lamp_levels.clear()
		_energize_at.clear()
		_room_flashes.clear()
	if room_id != focus_room:
		_hover = Vector2(-10000, -10000)
		_drop_id = ""
		_info_age = 10.0
	sim = simulation
	room_id = focus_room
	module_id = active_module
	menu_preview = preview
	mouse_default_cursor_shape = Control.CURSOR_ARROW if preview else Control.CURSOR_POINTING_HAND
	queue_redraw()

func set_selection(crew_index: int) -> void:
	selected_crew = crew_index
	queue_redraw()

func _on_mouse_exit() -> void:
	_hover = Vector2(-10000,-10000)
	_drop_id = ""
	queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END:
		_drop_id = ""
		queue_redraw()

func _room_rect(i: int) -> Rect2:
	return Rect2(COL_X[i % 4],42 if i < 4 else 132,COL_W[i % 4],64)

func _grid_rect(i: int) -> Rect2:
	var room: Dictionary = sim.rooms[i]
	var outer := _room_rect(i)
	return Rect2(outer.position + Vector2(floor((outer.size.x - int(room.w)*CELL)/2.0),12),Vector2(int(room.w)*CELL,int(room.h)*CELL))

func _process(delta: float) -> void:
	if sim == null or size.x < 1 or size.y < 1:
		return
	_time += delta
	_info_age += delta
	if _info_age >= 0.16:
		_info_age = 0.0
		for i in range(sim.rooms.size()):
			var id: String = sim.rooms[i].id
			var next: Dictionary = sim.room_info(id)
			var previous: Dictionary = _info.get(id,{})
			if not previous.is_empty():
				if next.recipe != previous.recipe and next.recipe in IDS:
					_room_flashes[id] = _time
				if next.powered and not previous.powered:
					_energize_at[id] = _time + float((i+3)%8)*0.09
			_info[id] = next
	for id in _info:
		var lit: bool = menu_preview or (_info[id].powered and _time >= float(_energize_at.get(id,0.0)))
		var target_level := 1.0 if lit else 0.0
		_lamp_levels[id] = move_toward(float(_lamp_levels.get(id,target_level)),target_level,delta*3.4)
	if not bool(sim.state.get("paused",false)) or menu_preview:
		_elapsed_anim += delta
	var target := WORLD
	var focus := IDS.find(room_id)
	if focus >= 0 and not menu_preview:
		target = _room_rect(focus).grow_individual(15,12,15,14)
	var z := minf(size.x/target.size.x, size.y/target.size.y)
	var blend := 1.0-exp(-delta*10.0) if _initialized else 1.0
	_zoom = lerpf(_zoom, z, blend)
	_camera = _camera.lerp(target.get_center(), blend)
	_initialized = true
	_update_crew(delta)
	queue_redraw()

func _update_crew(_delta: float) -> void:
	if _crew_pos.size() != sim.state.crew.size():
		_crew_pos.resize(sim.state.crew.size())
		_crew_anim.resize(sim.state.crew.size())
		_crew_initialized = false
	var feet:Array[Vector2]=[]
	for person in sim.state.crew:
		feet.append(_crew_world(Vector2(person.wx,person.wy)))
	var spots:=Traffic.display_positions(feet)
	for n in range(_crew_pos.size()):
		var dest:=spots[n]
		var person:Dictionary=sim.state.crew[n]
		# Keep walkers in the aperture when someone passes on the opposite side.
		if not person.route.is_empty() and person.wy>2 and person.wy<4 and not is_equal_approx(feet[n].y,HALL_CENTER_Y):
			dest.x=feet[n].x
		var old := _crew_pos[n]
		_crew_pos[n] = dest
		_crew_anim[n] += old.distance_to(_crew_pos[n])*0.25 if _crew_initialized else 0.0
	_crew_initialized = true

func _door_x(i:int) -> float:
	return _grid_rect(i).position.x+(int(sim.rooms[i].door_x)+0.5)*CELL

func _crew_world(at:Vector2) -> Vector2:
	var col:=clampi(floori(at.x/7),0,3)
	if is_equal_approx(at.y,3.0):
		var lane:=(at.x-int(sim.rooms[0].door_x))/7.0
		var left:=clampi(floori(lane),0,2)
		return Vector2(lerpf(_door_x(left),_door_x(left+1),lane-left),HALL_CENTER_Y)
	var upper:=at.y<3
	var i:=col if upper else col+4
	var grid:=_grid_rect(i)
	if at.y<=2 or at.y>=4:
		return grid.position+(at-Vector2(col*7,0 if upper else 4)+Vector2(0.5,0.5))*CELL
	# Opposing cabins can have different widths and therefore different door
	# centers. Turn on the corridor's centerline before approaching the sill.
	var hall:=Vector2(_door_x(col),HALL_CENTER_Y)
	var aligned:=Vector2(_door_x(i),hall.y)
	var inside:=Vector2(aligned.x,grid.position.y+CELL*(2.5 if upper else 0.5))
	var lateral:=hall.distance_to(aligned)
	var distance:=absf(at.y-3.0)*(lateral+aligned.distance_to(inside))
	if distance<=lateral:return hall.move_toward(aligned,distance)
	return aligned.move_toward(inside,distance-lateral)

func _offset() -> Vector2:
	return (size*0.5 - _camera*_zoom).round()

func _point(local: Vector2) -> Vector2:
	return (local-_offset())/maxf(_zoom,0.001)

func _screen(world: Vector2) -> Vector2:
	return _offset() + world*_zoom

func tutorial_rect(id:String,cell:Vector2i=Vector2i(-1,-1),footprint:Vector2i=Vector2i.ONE) -> Rect2:
	var i:=IDS.find(id)
	if i<0:return Rect2()
	var area:=_room_rect(i)
	if cell.x>=0:area=Rect2(_grid_rect(i).position+Vector2(cell)*CELL,Vector2(footprint)*CELL)
	return Rect2(global_position+_screen(area.position),area.size*_zoom).intersection(get_global_rect())

func _room_at(world: Vector2) -> int:
	for i in range(IDS.size()):
		if _room_rect(i).has_point(world):
			return i
	return -1

func _cell_at(i: int, world: Vector2) -> Vector2i:
	return Vector2i(((world-_grid_rect(i).position)/CELL).floor())

func _gui_input(event: InputEvent) -> void:
	if menu_preview or sim == null:
		return
	if event is InputEventMouseMotion:
		_hover = event.position
		return
	if event is InputEventScreenTouch:
		if event.pressed and _touch_id == -1:
			_touch_id = event.index
			_press = event.position
			_hover = event.position
			_press_time = _time
			_touch_drift = false
		elif not event.pressed and event.index == _touch_id:
			if not _touch_drift and not event.canceled:
				_activate(event.position,_time-_press_time >= 0.48)
			_touch_id = -1
		accept_event()
	elif event is InputEventScreenDrag and event.index == _touch_id:
		_hover = event.position
		_touch_drift = _touch_drift or _press.distance_to(_hover) > 18.0
		accept_event()
	elif event is InputEventMouseButton:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT:
			_hover = event.position
			if event.pressed:
				_press = event.position
			elif event.position.distance_to(_press) < 14.0 and not event.canceled:
				_activate(event.position,event.button_index == MOUSE_BUTTON_RIGHT)
			accept_event()

func _activate(local: Vector2, secondary: bool) -> void:
	var world := _point(local)
	var index := _room_at(world)
	if index < 0:
		return
	var id: String = IDS[index]
	if id != room_id:
		room_pressed.emit(id)
	elif _grid_rect(index).has_point(world):
		cell_pressed.emit(id,_cell_at(index,world),secondary)

func _can_drop_data(at_position: Vector2, data: Variant) -> bool:
	if menu_preview or sim == null or not (data is Dictionary) or not data.has("module_id"):
		return false
	_hover = at_position
	_drop_id = str(data.module_id)
	var world := _point(at_position)
	var i := _room_at(world)
	return i >= 0 and _grid_rect(i).has_point(world) and sim.modules.has(_drop_id)

func _drop_data(at_position: Vector2, data: Variant) -> void:
	var world := _point(at_position)
	var i := _room_at(world)
	if i >= 0 and data is Dictionary and data.has("module_id"):
		module_dropped.emit(IDS[i],_cell_at(i,world),str(data.module_id))
	_drop_id = ""
	_info_age = 10.0

func _draw() -> void:
	if sim == null or not _initialized:
		return
	draw_set_transform(_offset(),0.0,Vector2.ONE*_zoom)
	_draw_thrusters()
	draw_texture(HULL,Vector2.ZERO)
	_draw_corridor()
	var focus := IDS.find(room_id)
	var hover_room := _room_at(_point(_hover))
	for i in range(IDS.size()):
		_draw_room(i,focus,hover_room)
	_draw_crew()
	for i in range(IDS.size()):
		if focus >= 0 and i != focus and not menu_preview:
			draw_rect(_room_rect(i),Color(0.03,0.045,0.085,0.46))
	_draw_focus(focus,hover_room)
	draw_set_transform(Vector2.ZERO,0,Vector2.ONE)
	_draw_labels(focus)

func _draw_thrusters() -> void:
	var engaged: bool = menu_preview or float(sim.state.get("warmup",0)) > 0 or sim.state.get("status","") == "won"
	var flame := int(4.0+sin(_elapsed_anim*12.0)*2.0)
	for engine in [Vector2(540,52),Vector2(550,120),Vector2(540,172)]:
		var w := (13+flame) if engaged else 4
		var c := Color("#519bba") if engaged else Color("#b47850")
		draw_colored_polygon(PackedVector2Array([engine+Vector2(0,-5),engine+Vector2(w,0),engine+Vector2(0,5)]),Color(c,0.35))
		draw_colored_polygon(PackedVector2Array([engine+Vector2(0,-3),engine+Vector2(w*0.73,0),engine+Vector2(0,3)]),Color(c,0.78))
		draw_rect(Rect2(engine-Vector2(1,1),Vector2(w*0.35,2)),Color("#d8dcc5"))
	# Exterior navigation lights always run on their own circuit.
	for p in [Vector2(68,42),Vector2(70,193),Vector2(457,43),Vector2(448,200)]:
		var on := fmod(_time+p.x*0.02,3.1) < 0.32
		draw_rect(Rect2(p,Vector2(3,1)),Color("#a7efd9") if on else Color("#598880"))

func _draw_corridor() -> void:
	draw_rect(Rect2(58,106,407,25),Color("#242636"))
	draw_rect(Rect2(61,109,400,19),Color("#41444b"))
	for x in range(64,460,11):
		draw_rect(Rect2(x,110,10,16),Color("#4b4b50") if x%2==0 else Color("#494950"))
		draw_rect(Rect2(x+1,110,8,1),Color("#62616a"))
		draw_rect(Rect2(x,124,9,1),Color("#353742"))
		draw_rect(Rect2(x+3,117,4,1),Color("#746d68"))
	for y in [107,128]:
		draw_rect(Rect2(62,y,398,2),Color("#86847d"))
		for x in range(70,455,23):
			draw_rect(Rect2(x,y,7,1),Color("#c4a377"))
	for i in range(4):
		var xc := int(_grid_rect(i).position.x)+(int(sim.rooms[i].door_x)*CELL)+8
		draw_rect(Rect2(xc-5,111,10,2),Color("#c0aa80"))
		draw_rect(Rect2(xc-5,123,10,2),Color("#c0aa80"))


func _draw_room(i: int, focus: int, hover_room: int) -> void:
	var id: String = IDS[i]
	var outer := _room_rect(i)
	var grid := _grid_rect(i)
	var cabin: Dictionary = sim.state.cabins[id]
	var level := float(_lamp_levels.get(id,0.0))
	var powered := level > 0.45
	var accent := Color(ROOM_COLORS[i])
	var base := Color(FLOOR_COLORS[i]).darkened(0.22).lerp(Color(FLOOR_COLORS[i]).lightened(0.09),level)
	var barrier := Color("#767985")
	draw_rect(outer,Color("#111825"))
	draw_rect(outer.grow(-1),barrier)
	draw_rect(outer.grow(-3),Color("#282d3b"))
	draw_rect(Rect2(outer.position+Vector2(3,3),Vector2(outer.size.x-6,8)),Color("#2c3342"))
	draw_rect(Rect2(outer.position+Vector2(4,3),Vector2(2,6)),accent)
	var status := Color("#9e917f")
	if powered:
		status = Color("#8bc8af")
	if bool(cabin.leak):
		status = Color("#ff8c77")
	if id == str(sim.state.get("target_room","")) and not menu_preview and not powered:
		status = Color("#f2bb68")
	var right := outer.end.x
	draw_rect(Rect2(right-12,outer.position.y+5,5,2),Color("#111c29"))
	draw_rect(Rect2(right-12,outer.position.y+5,3,2),status)
	# Door-side light rails bring a repaired room visibly online.
	var strip := Rect2(outer.position.x+6,outer.end.y-3,outer.size.x*0.21,1)
	draw_rect(strip,Color("#4a4a52").lerp(accent.lightened(0.20),level))
	if level > 0.05:
		draw_rect(Rect2(strip.position-Vector2(0,1),strip.size+Vector2(0,2)),Color(accent,level*0.14))
	# Shoulder machinery occupies unusable space beside the interior grid.
	for side_x in [outer.position.x+4, grid.end.x+2]:
		var available := grid.position.x - outer.position.x-6.0
		if available < 4.0:
			continue
		draw_rect(Rect2(side_x,grid.position.y,available,grid.size.y),Color("#3d4552"))
		for y in range(4,45,6):
			draw_rect(Rect2(side_x+1,grid.position.y+y,available-2,2),Color("#272f3a"))
	for y in range(int(sim.rooms[i].h)):
		for x in range(int(sim.rooms[i].w)):
			var p := grid.position + Vector2(x*CELL,y*CELL)
			var shade := base.lightened(0.055) if (x+2*y+i)%3 == 0 else base
			if not powered:
				shade = shade.darkened(0.11)
			draw_rect(Rect2(p,Vector2(CELL,CELL)),Color("#292e3a"))
			draw_rect(Rect2(p+Vector2.ONE,Vector2(15,15)),shade)
			draw_rect(Rect2(p+Vector2(1,1),Vector2(13,1)),shade.lightened(0.11))
			draw_rect(Rect2(p+Vector2(13,13),Vector2(1,1)),shade.darkened(0.20))
			if (x+y+i)%5 == 1:
				draw_line(p+Vector2(3,11),p+Vector2(7,11),shade.lightened(0.09))
				draw_line(p+Vector2(4,12),p+Vector2(8,12),shade.darkened(0.08))
			if focus == i and module_id != "":
				draw_rect(Rect2(p+Vector2(1,1),Vector2(2,1)),Color("#909f9b"))
	var door_x := int(grid.position.x) + int(sim.rooms[i].door_x)*CELL
	var door_y := int(outer.end.y)-3 if i<4 else int(outer.position.y)
	_draw_door(Vector2(door_x,door_y),bool(cabin.door),powered)
	if menu_preview:
		for m in MENU_ITEMS[id]:
			_draw_machine(str(m[0]),grid.position+Vector2(int(m[1])*CELL,int(m[2])*CELL),true,false,false)
	else:
		for item in cabin.items:
			_draw_machine(str(item.id),grid.position+Vector2(float(item.x)*CELL,float(item.y)*CELL),powered,bool(item.get("broken",false)),bool(item.get("installing",false)))
	if bool(cabin.leak) and not menu_preview:
		var hit := grid.end - Vector2(8,10)
		draw_polyline(PackedVector2Array([hit+Vector2(-11,-6),hit+Vector2(-4,-3),hit+Vector2(-7,0),hit+Vector2(4,3),hit+Vector2(9,8)]),Color("#f38871"),2)
		for k in range(3):
			var flow := fmod(_elapsed_anim*7+k*5,14.0)
			draw_line(hit+Vector2(flow,k*3-6),hit+Vector2(flow+3,k*3-7),Color(0.70,0.91,0.99,1-flow/14.0))
	if not menu_preview and focus < 0:
		if id == str(sim.state.get("target_room","")):
			_brackets(outer.grow(1),Color("#f0bc74"),6,1.5)
		elif hover_room == i:
			_brackets(outer.grow(1),Color("#a4dacf"),6,1.3)

func _draw_door(p: Vector2, is_open: bool, powered: bool) -> void:
	draw_rect(Rect2(p,Vector2(CELL,4)),Color("#1d2531"))
	if is_open:
		draw_rect(Rect2(p+Vector2(2,0),Vector2(12,4)),Color("#596067"))
		draw_rect(Rect2(p+Vector2(3,1),Vector2(10,2)),Color("#a3a091"))
		for x in [0,13]:
			draw_rect(Rect2(p+Vector2(x,0),Vector2(3,4)),Color("#becac0") if powered else Color("#ada397"))
	else:
		draw_rect(Rect2(p+Vector2(1,-1),Vector2(14,5)),Color("#946954"))
		for x in range(3,14,4):
			draw_line(p+Vector2(x,0),p+Vector2(x-2,3),Color("#e8bd81"),1)

func _draw_machine(id: String, p: Vector2, powered: bool, broken: bool, installing: bool) -> void:
	var index := MACHINE_IDS.find(id)
	if index < 0 or not sim.modules.has(id):
		return
	var definition: Dictionary = sim.modules[id]
	var dims := Vector2(int(definition.w)*CELL,int(definition.h)*CELL)
	var region := Rect2((index%6)*36, floori(index/6.0)*52, dims.x,dims.y)
	var color := Color.WHITE if powered else Color("#ccbdc0")
	if installing:
		color = Color(0.62,0.90,0.86,0.70)
	if broken:
		color = Color("#b89896")
	draw_texture_rect_region(MACHINES,Rect2(p,dims),region,color)
	if powered and not broken:
		if id == "reactor":
			draw_circle(p+Vector2(16,15),3.0,Color(1.0,0.90,0.64,0.26+0.20*sin(_elapsed_anim*4.0)))
		elif id == "console" or id == "battery" or id == "nav" or id == "oxygen":
			var blink := fmod(_elapsed_anim + p.x*0.1,2.0)
			draw_rect(Rect2(p+Vector2(5,4),Vector2(2,1)),Color("#b3edcf") if blink < 1.4 else Color("#517f80"))
	if broken:
		draw_line(p+Vector2(4,7),p+Vector2(9,10),Color("#2f222d"),2.0)
		draw_line(p+Vector2(9,10),p+Vector2(6,15),Color("#2f222d"),2.0)
		var warn := p+Vector2(dims.x-4,4)
		draw_rect(Rect2(warn-Vector2(2,2),Vector2(5,5)),Color("#482d36"))
		draw_rect(Rect2(warn-Vector2(0,1),Vector2(1,2)),Color("#ffc290"))
	if installing:
		_brackets(Rect2(p+Vector2.ONE,dims-2*Vector2.ONE),Color("#88d7c5"),3,1)

func _draw_crew() -> void:
	for n in range(_crew_pos.size()):
		var person: Dictionary = sim.state.crew[n]
		var p := _crew_pos[n].round()
		var main := n == selected_crew and not menu_preview
		var fainted := bool(person.get("fainted",false)) or float(person.get("hp",100)) <= 0
		draw_rect(Rect2(p+Vector2(-4,0),Vector2(9,3)),Color(0.06,0.08,0.12,0.75))
		if main:
			var c: Color = CREW_COLORS[n%3]
			var corners := Rect2(p-Vector2(8,13),Vector2(16,18))
			_brackets(corners,Color(c,0.96),3,1)
			draw_colored_polygon(PackedVector2Array([p+Vector2(-2,-17),p+Vector2(2,-17),p+Vector2(0,-14)]),c)
		if fainted:
			draw_set_transform(_offset()+p*_zoom,PI*0.5,Vector2.ONE*_zoom)
			draw_texture_rect_region(CREW,Rect2(-7,-13,16,20),Rect2((n%3)*16,0,16,20),Color("#b2a4a5"))
			draw_set_transform(_offset(),0.0,Vector2.ONE*_zoom)
		else:
			var bob := int(sin(_crew_anim[n])*1.5)
			draw_texture_rect_region(CREW,Rect2(p+Vector2(-8,-14+bob),Vector2(16,20)),Rect2((n%3)*16,0,16,20))
		var progress := float(person.get("progress",0.0))
		if not menu_preview and progress>0 and progress<1:
			draw_rect(Rect2(p+Vector2(-5,-16),Vector2(11,2)),Color("#18232e"))
			draw_rect(Rect2(p+Vector2(-5,-16),Vector2(maxi(1,roundi(11*progress)),1)),Color("#9ee5c3"))

func _brackets(r: Rect2,c: Color,length: float,width: float) -> void:
	for v in [Vector2.ZERO,Vector2(1,0),Vector2(0,1),Vector2.ONE]:
		var corner: Vector2 = r.position + r.size*v
		var dir: Vector2 = Vector2.ONE - 2.0*v
		draw_line(corner,corner+Vector2(dir.x*length,0),c,width)
		draw_line(corner,corner+Vector2(0,dir.y*length),c,width)

func _draw_focus(focus: int, hover_room: int) -> void:
	if menu_preview:
		return
	if focus >= 0:
		_brackets(_room_rect(focus).grow(1),Color("#96d0c2"),6,1)
	if hover_room < 0 or (hover_room != focus and _drop_id == ""):
		return
	var world := _point(_hover)
	var grid := _grid_rect(hover_room)
	if not grid.has_point(world):
		return
	var cell := _cell_at(hover_room,world)
	var p := grid.position + Vector2(cell)*CELL
	var active := _drop_id if _drop_id != "" else module_id
	if active == "" or not sim.modules.has(active):
		draw_rect(Rect2(p+Vector2.ONE,Vector2(CELL-2,CELL-2)),Color(0.63,0.87,0.82,0.13))
		_brackets(Rect2(p+Vector2.ONE,Vector2(CELL-2,CELL-2)),Color("#a8d2c6"),3,1)
		return
	var definition: Dictionary = sim.modules[active]
	var dims := Vector2(int(definition.w)*CELL,int(definition.h)*CELL)
	var reason: String = sim.can_place(IDS[hover_room],active,cell.x,cell.y)
	var tint := Color("#8adeba") if reason == "" else Color("#f38b78")
	var index := MACHINE_IDS.find(active)
	if index >= 0:
		draw_texture_rect_region(MACHINES,Rect2(p,dims),Rect2((index%6)*36,floori(index/6.0)*52,dims.x,dims.y),Color(tint,0.65))
	draw_rect(Rect2(p,dims),Color(tint,0.20))
	draw_rect(Rect2(p,dims),tint,false,1)
	_brackets(Rect2(p,dims),tint,4,1.5)

func _draw_labels(focus: int) -> void:
	var font := get_theme_default_font()
	if font == null:
		return
	var font_size := clampi(roundi(_zoom*6.8),9,24)
	for i in range(IDS.size()):
		if focus >= 0 and focus != i:
			continue
		var r := _room_rect(i)
		var p := _screen(r.position+Vector2(8,10)).round()
		if p.x < -50 or p.x > size.x or p.y < 0 or p.y > size.y:
			continue
		var text_width := int((r.size.x-23)*_zoom)
		var label := str(sim.rooms[i].name)
		var id: String = IDS[i]
		var info: Dictionary = _info.get(id,{})
		if not menu_preview and info.get("recipe","") in IDS:
			label = str(info.name)
		draw_string(font,p+Vector2(0,1),label,HORIZONTAL_ALIGNMENT_LEFT,text_width,font_size,Color("#18212c"))
		draw_string(font,p,label,HORIZONTAL_ALIGNMENT_LEFT,text_width,font_size,Color("#d3d6ce"))
		if not menu_preview and _room_flashes.has(id):
			var age := _time - float(_room_flashes[id])
			if age < 1.8:
				var message := label+"成立"
				var fs := clampi(roundi(_zoom*8.0),13,23)
				var extent := font.get_string_size(message,HORIZONTAL_ALIGNMENT_LEFT,-1,fs)
				var at := _screen(r.get_center())-extent*0.5-Vector2(0,minf(8.0,age*9.0))
				var alpha := clampf((1.8-age)*4.0,0.0,1.0)
				draw_rect(Rect2(at-Vector2(7,3),extent+Vector2(14,6)),Color(0.06,0.12,0.15,alpha*0.92))
				draw_string(font,at+Vector2(0,font.get_ascent(fs)),message,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,Color(0.66,0.94,0.79,alpha))

