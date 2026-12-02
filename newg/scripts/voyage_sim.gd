extends RefCounted

const Trace = preload("res://scripts/dev_activity.gd")
const Traffic = preload("res://scripts/crew_traffic.gd")
const Passage = preload("res://scripts/door_passage.gd")
## Editable cruise deck. All persistent data consists of ordinary JSON values.

const SOURCE = preload("res://scripts/sim.gd")
const BuildRules = preload("res://scripts/construction_rules.gd")
const ShipBlueprint = preload("res://scripts/ship_blueprint.gd")
const DockWorkshop = preload("res://scripts/dock_workshop.gd")
const Freight = preload("res://scripts/freight_contracts.gd")
const Duties = preload("res://scripts/ship_duties.gd")
const Medical = preload("res://scripts/ship_medical.gd")
const ShipWorks = preload("res://scripts/ship_work_orders.gd")
const Calendar = preload("res://scripts/game_calendar.gd")
const MATERIALS := DockWorkshop.MATERIALS
const IDS := ["bridge","bunks","life","med","galley","power","cargo","spare"]
const COLUMNS := [0,6,13,20]
const LIMITS := {"min_x":-40,"min_y":-28,"max_x":66,"max_y":38,"max_cells":1500}
const DIRECTIONS := [Vector2i.UP,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT]
const GEOMETRY := ["hull","trim","wall","door","erase","toggle_door","install","move_module","rotate","remove","decorate","remove_decor"]
const DECORATIONS := {"prow":"船首整流罩","window":"舷窗","fin":"装甲翼","antenna":"天线","engine":"引擎罩","beacon":"信标灯"}
const PAINTS := {"mint":"薄荷青","amber":"琥珀金","steel":"钢灰","coral":"珊瑚红","violet":"星紫"}
const EDGES := {"n":Vector2i.UP,"e":Vector2i.RIGHT,"s":Vector2i.DOWN,"w":Vector2i.LEFT}
const OPERATED_DEVICES := ["reactor","battery","oxygen","recycler","kitchen","medbed","nav","console"]
const OPERATION_DIRECTIONS := [Vector2i.DOWN,Vector2i.RIGHT,Vector2i.UP,Vector2i.LEFT]
const MAX_DECORATIONS := 512
const SHIP_TICK := 1.0 / 30.0
const WORK_NAMES := {"salvage":"拆解储备物资","cook":"烹饪口粮","rest":"休息","walk":"移动","build":"安装设备"}
const DRAW := {"oxygen":2.0,"recycler":0.5,"kitchen":0.6,"medbed":0.5,"nav":0.5,"console":1.0}
var blueprints:Dictionary={}
var data:Dictionary={}
var _region_at:Dictionary={}
var _taken:Dictionary={}
var _reserved:Dictionary={}
var _work_access:Dictionary={}
var _operation_at:Dictionary={}
var _door_axes:Dictionary={}
var _groups:Dictionary={}
var _revision:=0
var _hover_key:=""
var _hover_reason:=""
var _clock:=0.0

func _init():
	var template=SOURCE.new()
	blueprints=template.modules.duplicate(true)

func from_prologue(sim) -> bool:
	if sim==null or not (sim.state is Dictionary) or not sim.state.has("cabins"): return false
	var s:Dictionary=sim.state
	blueprints=sim.modules.duplicate(true)
	var inherited:={"parts":int(s.parts),"food":int(s.food),"fuel":float(s.fuel),"power":float(s.power),"oxygen":float(s.oxygen)}
	data={"version":1,"cells":{},"doors":{},"modules":[],"crew":[],"rooms":[],"origins":{},"history":[],
		"build_limits":LIMITS.duplicate(),"initial_bounds":{"x":0,"y":0,"w":24,"h":9},
		"inherited":inherited,"departure_grant":8,"parts":int(s.parts)+8,"food":int(s.food),
		"fuel":float(s.fuel),"power":float(s.power),"oxygen":float(s.oxygen),"elapsed":0.0,"speed":1,
		"time_started":true,"calendar_seconds":Calendar.START_SECONDS,
		"setup":{"resources_seen":true,"refit_seen":true,"deck_built":true},
		"module_stock":{},
		"paused":false,"selected":int(s.selected),"away_crew":-1,"away_team":[],"message":"","log":[],"next_uid":1,"production":0.0,
		"load":0.0,"air_output":0.0,"crew_demand":s.crew.size(),"hull_count":0,"area":0,"room_count":0}
	data["yard_access"]=true
	_reserved.clear()
	data["duty"]=s.get("duty","balanced")
	data["materials"]=DockWorkshop.empty_materials()
	data["build_payment"]="parts"
	for y in 9:
		for x in 24: data.cells[_key(x,y)]="floor" if y==4 else "wall"
	var initial_air:={}
	for i in IDS.size():
		var id:String=IDS[i]
		var r:Dictionary=sim.rooms[i]
		var old:Dictionary=s.cabins[id]
		var origin:=Vector2i(COLUMNS[i%4],0 if i<4 else 6)
		data.origins[id]={"x":origin.x,"y":origin.y}
		for y in int(r.h):
			for x in int(r.w):
				var k:=_key(origin.x+x,origin.y+y)
				data.cells[k]="floor"
				initial_air[k]=float(old.oxygen)
		var door:=_key(origin.x+int(r.door_x),3 if i<4 else 5)
		data.cells[door]="door"
		data.doors[door]=bool(old.door)
		for original in old.items:
			var m:Dictionary=blueprints[original.id]
			data.modules.append({"uid":int(data.next_uid),"id":str(original.id),
				"x":origin.x+int(original.x),"y":origin.y+int(original.y),
				"w":int(m.w),"h":int(m.h),"rot":0,"broken":bool(original.get("broken",false)),
				"origin_room":id,"origin_x":int(original.x),"origin_y":int(original.y)})
			data.next_uid+=1
	for i in s.crew.size():
		var old:Dictionary=s.crew[i]
		var pos:=Vector2i.ZERO
		if old.room=="hall":
			var col:=clampi(roundi(float(old.x)),0,3)
			pos=Vector2i(COLUMNS[col]+2,4)
		else:
			var origin:Dictionary=data.origins.get(old.room,{"x":0,"y":0})
			pos=Vector2i(int(origin.x)+roundi(float(old.x)),int(origin.y)+roundi(float(old.y)))
		data.crew.append({"name":str(old.name),"role":str(old.role),"x":float(pos.x),"y":float(pos.y),
			"hp":float(old.hp),"hunger":float(old.hunger),"energy":float(old.energy),"build_xp":BuildRules.xp(old,i),"medical_skill":Medical.skill(old,i),
			"task":"待命","job":"","path":[],"target":{},"work":0.0,"time":0.0,"progress":0.0})
	data["decorations"]=_original_decorations(data.cells)
	for m in data.modules:
		var original:Dictionary=sim._get_item(m.origin_room,m.origin_x,m.origin_y)
		if original.get("installing",false):
			var builder:=0
			var progress:=0.0
			var dest:={"room":m.origin_room,"x":m.origin_x,"y":m.origin_y}
			var saved:Dictionary=s.resume_jobs.get(sim._job_key("install",dest),{})
			if not saved.is_empty():
				progress=clampf(float(saved.work)/maxf(0.1,float(saved.get("duration",sim.JOBS.install[1]))),0,1)
			for i in s.crew.size():
				var c:Dictionary=s.crew[i]
				if c.job=="install" and c.dest.room==m.origin_room and c.dest.x==m.origin_x and c.dest.y==m.origin_y:
					if BuildRules.reason(c,i,m.id)=="":builder=i
					progress=clampf(c.progress,0,1)
					break
			m["site"]=_new_site(builder,m.id,"parts")
			m.site.work=progress*m.site.seconds
	_rebuild(initial_air)
	for c in data.crew:
		var point:=Vector2i(roundi(c.x),roundi(c.y))
		if not _open(point):
			for d:Vector2i in DIRECTIONS:
				if _open(point+d):
					c.x=float(point.x+d.x); c.y=float(point.y+d.y)
					break
	_refresh_power()
	_update_totals()
	_notice("进入航行甲板。继承 %d 个零件，离港工程补给 +8，现有 %d 个。" % [inherited.parts,data.parts])
	return true

func restore(snapshot:Dictionary) -> bool:
	if int(snapshot.get("version",0))!=1 or not snapshot.has_all(["cells","doors","modules","crew","rooms","parts","food","power","fuel","oxygen","next_uid"]): return false
	if not snapshot.cells is Dictionary or snapshot.cells.is_empty() or snapshot.cells.size()>LIMITS.max_cells: return false
	if not snapshot.crew is Array or snapshot.crew.size()!=3 or not snapshot.modules is Array or not snapshot.rooms is Array or not snapshot.doors is Dictionary: return false
	if not ShipBlueprint.integer(snapshot.get("away_crew",-1),-1,snapshot.crew.size()-1):return false
	var roster:Variant=snapshot.get("away_team",[])
	if not roster is Array or roster.size()>snapshot.crew.size():return false
	var away:Array=[]
	for index in roster:
		if not ShipBlueprint.integer(index,0,snapshot.crew.size()-1) or int(index) in away:return false
		away.append(int(index))
	if away.is_empty() and int(snapshot.get("away_crew",-1))>=0:away.append(int(snapshot.away_crew))
	if snapshot.has("materials") and not DockWorkshop.valid_materials(snapshot.materials):return false
	if snapshot.get("build_payment","parts") not in ["parts","materials"]:return false
	if not Duties.DIRECTIONS.has(snapshot.get("duty","balanced")):return false
	if not ShipBlueprint.integer(snapshot.get("medical_sequence",0),0,2147483647):return false
	if not ShipBlueprint.integer(snapshot.get("speed",1),1,3) or not snapshot.get("paused",false) is bool:return false
	if snapshot.has("time_started") and not snapshot.time_started is bool:return false
	if snapshot.has("blank_start") and not snapshot.blank_start is bool:return false
	if snapshot.has("calendar_seconds"):
		var calendar_value:Variant=snapshot.calendar_seconds
		if typeof(calendar_value) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(float(calendar_value)) or float(calendar_value)<0:return false
	if snapshot.has("setup"):
		if not snapshot.setup is Dictionary:return false
		for key in ["resources_seen","refit_seen","deck_built"]:
			if snapshot.setup.has(key) and not snapshot.setup[key] is bool:return false
	if snapshot.has("module_stock"):
		if not snapshot.module_stock is Dictionary:return false
		for id in snapshot.module_stock:
			if not id is String or not blueprints.has(id) or not ShipBlueprint.integer(snapshot.module_stock[id],0,999):return false
	for phase in [["clock_phase",SHIP_TICK],["environment_phase",0.5]]:
		var fraction:Variant=snapshot.get(phase[0],0.0)
		if typeof(fraction) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(float(fraction)) or fraction<0 or fraction>phase[1]:return false
	if snapshot.has("medical_wait"):
		var wait_state:Variant=snapshot.medical_wait
		if not wait_state is Dictionary or not wait_state.get("paused") is bool or not ShipBlueprint.integer(wait_state.get("speed"),1,3):return false
	if snapshot.has("history"):
		if not snapshot.history is Array or snapshot.history.size()>30:return false
		for patch in snapshot.history:
			if not patch is Dictionary:return false
			if patch.has("material_cost") and not _valid_material_patch(patch):return false
	for key in snapshot.cells:
		if not key is String or not _valid_key(key) or snapshot.cells[key] not in ["floor","wall","door"]: return false
	for m in snapshot.modules:
		if not m is Dictionary or not m.has_all(["uid","id","x","y","rot","w","h","broken"]) or not blueprints.has(m.id): return false
		if m.has("site") and not _valid_site(m.site):return false
	for c in snapshot.crew:
		if not c is Dictionary or not c.has_all(["name","role","x","y","hp","hunger","energy","job","task","work","time","progress","target","path"]): return false
		if not c.path is Array or not c.target is Dictionary: return false
		if c.has("build_xp") and not ShipBlueprint.integer(c.build_xp,0,12):return false
		if not Medical.valid_patient(c) or not ShipBlueprint.integer(c.get("medical_skill",0),0,3):return false
		if c.has("routine") and (not c.routine is bool or (c.routine and not Duties.is_routine(c))):return false
	if not ShipWorks.valid(snapshot):return false
	for i in snapshot.crew.size():
		var member:Dictionary=snapshot.crew[i]
		if i in away and (member.has("care") or member.job=="attend"):return false
		if member.job=="attend":
			var patient:Variant=member.target.get("patient")
			if not ShipBlueprint.integer(patient,0,snapshot.crew.size()-1) or not snapshot.crew[int(patient)].has("care") or not Duties.is_routine(member):return false
	if snapshot.has("medical_wait") and Medical.patients(snapshot).is_empty():return false
	for r in snapshot.rooms:
		if not r is Dictionary or not r.has_all(["oxygen","cells"]) or not r.cells is Array: return false
	var fittings:Variant=snapshot.get("decorations",null)
	if snapshot.has("decorations"):
		if not fittings is Array or fittings.size()>MAX_DECORATIONS:return false
		var mounted:Dictionary={}
		for fitting in fittings:
			if not valid_decoration(fitting,snapshot.cells):return false
			var mount:=_mount_key(fitting)
			if mounted.has(mount):return false
			mounted[mount]=true
	data=snapshot.duplicate(true)
	_reserve_haul_cells()
	data.away_team=away
	data.away_crew=-1 if away.is_empty() else away[0]
	data.crew_demand=data.crew.size()-away.size()
	for m in data.modules:m.uid=int(m.uid)
	data["materials"]=data.get("materials",DockWorkshop.empty_materials())
	for id in MATERIALS:data.materials[id]=int(data.materials[id])
	data["build_payment"]=data.get("build_payment","parts")
	data["duty"]=data.get("duty","balanced")
	for i in data.crew.size():
		data.crew[i].build_xp=BuildRules.xp(data.crew[i],i)
		data.crew[i].medical_skill=Medical.skill(data.crew[i],i)
	if not data.has("decorations"):data["decorations"]=_original_decorations(data.cells)
	else:
		for fitting in data.decorations:
			fitting.x=int(fitting.x)
			fitting.y=int(fitting.y)
			fitting.rot=int(fitting.rot)
	data["yard_access"]=bool(data.get("yard_access",true))
	data["build_limits"]=LIMITS.duplicate()
	for pair in [["history",[]],["log",[]],["speed",1],["paused",false],["selected",0],["away_crew",-1],["elapsed",0.0],["message",""]]:
		if not data.has(pair[0]): data[pair[0]]=pair[1]
	data["time_started"]=bool(data.get("time_started",true))
	data["calendar_seconds"]=float(data.get("calendar_seconds",Calendar.START_SECONDS))
	if not data.get("setup") is Dictionary:
		data["setup"]={"resources_seen":true,"refit_seen":true,"deck_built":true}
	for key in ["resources_seen","refit_seen","deck_built"]:
		data.setup[key]=bool(data.setup.get(key,true))
	if not data.get("module_stock") is Dictionary:data["module_stock"]={}
	for id in data.module_stock:
		data.module_stock[id]=maxi(0,int(data.module_stock[id]))
	_rebuild(_air_map())
	# Older voyages could save a route entering a door along its frame. Only
	# discard those routes; progress on an already valid trip is retained.
	for c in data.crew:
		if c.path.is_empty():continue
		var pos:=Vector2(c.x,c.y)
		Traffic.align_departure(c.path,pos)
		var cell:=Vector2i(pos.round())
		var replan:=false
		for point in c.path:
			var next:=Vector2i(int(point[0]),int(point[1]))
			if next!=cell and not _crew_step_allowed(cell,next):
				replan=true
				break
			cell=next
		if replan:
			_replan()
			break
	_refresh_power()
	_update_totals()
	_clock=float(data.get("environment_phase",0.0))
	return true

func _notice(msg:String, trace_details:Dictionary={}) -> void:
	Trace.event("ship.notice", {"message":msg} if trace_details.is_empty() else trace_details)
	data.message=msg
	data.log.append(msg)
	if data.log.size()>36: data.log.pop_front()

func can_refit_here() -> bool:
	return data.get("shipboard_work",false) or data.get("yard_access",true)

func configure_blank_start() -> void:
	if data.get("blank_start",false):return
	var prior:=_air_map()
	data.cells={}
	data.doors={}
	data.modules=[]
	data.decorations=[]
	data.origins={}
	data.history=[]
	data.rooms=[]
	data.next_uid=1
	data.module_stock={"reactor":1,"battery":1,"oxygen":1,"recycler":1,"kitchen":1,"table":1,
		"medbed":1,"cabinet":1,"nav":1,"console":1,"bed":3,"rack":1}
	data.setup={"resources_seen":false,"refit_seen":false,"deck_built":false}
	data["blank_start"]=true
	data["assembly_grant"]=100
	data.parts=int(data.parts)+100
	for c in data.crew:
		c.x=0.0
		c.y=0.0
		c.path=[]
		c.target={}
		c.job=""
		c.task="等待船体"
		c.progress=0.0
		c.work=0.0
	_rebuild(prior)
	_refresh_power()
	_update_totals()
	_notice("船体数据库为空。先铺设第一块甲板，再从库存中放置三张床。")

func module_stock_count(id:String) -> int:
	return int(data.get("module_stock",{}).get(id,0))

func preflight_build() -> bool:
	return data.get("shipboard_work",false) and not data.get("time_started",true)

func needs_operation_zone(module_id:String) -> bool:
	return bool(data.get("blank_start",false)) and module_id in OPERATED_DEVICES

func operation_cells(module:Dictionary) -> Array[Vector2i]:
	var result:Array[Vector2i]=[]
	if module.is_empty() or not needs_operation_zone(str(module.get("id",""))):return result
	var direction:Vector2i=OPERATION_DIRECTIONS[posmod(int(module.get("rot",0)),4)]
	if direction.x==0:
		var center:=roundi(float(module.x)+(float(module.w)-1.0)*0.5)
		var start_x:=center-1
		var y:=int(module.y)+int(module.h) if direction.y>0 else int(module.y)-1
		for dx in 2:result.append(Vector2i(start_x+dx,y))
	else:
		var center:=roundi(float(module.y)+(float(module.h)-1.0)*0.5)
		var start_y:=center-1
		var x:=int(module.x)+int(module.w) if direction.x>0 else int(module.x)-1
		for dy in 2:result.append(Vector2i(x,start_y+dy))
	return result

func operation_owner(x:int,y:int) -> int:
	return int(_operation_at.get(_key(x,y),-1))

func _place_crews_on_first_deck() -> void:
	var open:Array[String]=[]
	for key:String in data.cells:
		if data.cells[key]=="floor":open.append(key)
	var center:=Vector2(bounds().get_center())
	open.sort_custom(func(a:String,b:String) -> bool:
		return Vector2(_coord(a)).distance_squared_to(center)<Vector2(_coord(b)).distance_squared_to(center))
	for i in mini(data.crew.size(),open.size()):
		var point:=_coord(open[i])
		var c:Dictionary=data.crew[i]
		c.x=float(point.x)
		c.y=float(point.y)
		c.path=[]
		c.target={}
		c.job=""
		c.task="等待规划"

func _relocate_crews_for_preflight() -> void:
	var occupied:=_occupancy(data.modules)
	for c in data.crew:
		var point:=Vector2i(roundi(c.x),roundi(c.y))
		var key:=_key(point.x,point.y)
		if not occupied.has(key) and data.cells.get(key,"") in ["floor","door"] and (data.cells.get(key)!="door" or data.doors.get(key,true)):continue
		var replacement:=_nearest_free_cell(data.cells,occupied,point)
		if replacement.x==-9999:continue
		c.x=float(replacement.x)
		c.y=float(replacement.y)
		c.path=[]

func mark_setup(key:String) -> void:
	if not data.get("shipboard_work",false) or data.get("time_started",true):return
	var setup:Dictionary=data.get("setup",{})
	if not setup.has(key):return
	setup[key]=true
	data.setup=setup

func time_ready_reason() -> String:
	if data.get("time_started",true):return ""
	var setup:Dictionary=data.get("setup",{})
	var missing:Array[String]=[]
	if not bool(setup.get("refit_seen",false)):missing.append("打开一次甲板改造")
	if not bool(setup.get("deck_built",false)):missing.append("铺设第一块甲板")
	var beds:=0
	for item in data.modules:
		if item.id=="bed" and not item.has("site"):beds+=1
	if beds<3:missing.append("放置初始床 %d / 3"%beds)
	return "" if missing.is_empty() else "首航准备未完成："+"；".join(missing)+"。"

func work_orders() -> Array:
	var result:Array=[]
	if data.get("shipboard_work",false):
		for id in ShipWorks.SPECS:
			if ShipWorks.active(data,id):result.append(ShipWorks.describe(self,id))
	return result

func work_order(id:String) -> Dictionary:
	return ShipWorks.describe(self,id)

func away_members() -> Array:
	var team:Array=data.get("away_team",[])
	if not team.is_empty():return team
	var leader:=int(data.get("away_crew",-1))
	return [leader] if leader>=0 else []

func is_away(index:int) -> bool:
	return index in away_members()

func _key(x:int,y:int) -> String:
	return "%d,%d"%[x,y]

func _coord(k:String) -> Vector2i:
	var xy:=k.split(",")
	return Vector2i(int(xy[0]),int(xy[1]))

func _valid_key(k:String) -> bool:
	var split:=k.split(",")
	return split.size()==2 and split[0].is_valid_int() and split[1].is_valid_int() and _in_bounds(_coord(k))

func _in_bounds(p:Vector2i) -> bool:
	return p.x>=int(LIMITS.min_x) and p.x<=int(LIMITS.max_x) and p.y>=int(LIMITS.min_y) and p.y<=int(LIMITS.max_y)

func _mount_key(fitting:Dictionary) -> String:
	return "%d,%d:%s"%[int(fitting.x),int(fitting.y),fitting.edge]

func exposed_edge(x:int,y:int,edge:String,cells:Dictionary) -> bool:
	if not EDGES.has(edge) or not cells.has(_key(x,y)):return false
	var outside:=Vector2i(x,y)+Vector2i(EDGES[edge])
	return not cells.has(_key(outside.x,outside.y))

func valid_decoration(fitting:Variant,cells:Dictionary) -> bool:
	if not fitting is Dictionary or fitting.size()!=6 or not fitting.has_all(["x","y","edge","id","rot","color"]):return false
	if not fitting.id is String or not fitting.color is String or not fitting.edge is String:return false
	if not DECORATIONS.has(fitting.id) or not PAINTS.has(fitting.color):return false
	if not ShipBlueprint.integer(fitting.x,LIMITS.min_x,LIMITS.max_x) or not ShipBlueprint.integer(fitting.y,LIMITS.min_y,LIMITS.max_y):return false
	if not ShipBlueprint.integer(fitting.rot,0,3):return false
	return exposed_edge(int(fitting.x),int(fitting.y),fitting.edge,cells)

func _original_decorations(cells:Dictionary) -> Array:
	var result:Array=[]
	for item in [[0,4,"w","prow","steel"],[23,2,"e","engine","amber"],[23,6,"e","engine","amber"],[7,0,"n","fin","mint"],[16,0,"n","fin","steel"],[7,8,"s","fin","mint"],[16,8,"s","fin","steel"],[1,0,"n","window","mint"],[13,0,"n","antenna","steel"],[23,4,"e","beacon","amber"]]:
		# A v0.4 save may have grown over one of the original hardpoints.
		if exposed_edge(item[0],item[1],item[2],cells):
			result.append({"x":item[0],"y":item[1],"edge":item[2],"id":item[3],"rot":0,"color":item[4]})
	return result

func decor_at(x:int,y:int,edge:String) -> Dictionary:
	for item in data.get("decorations",[]):
		if int(item.x)==x and int(item.y)==y and item.edge==edge:return item
	return {}

func set_build_payment(payment:String) -> bool:
	if data.is_empty() or payment not in ["parts","materials"]:return false
	data.build_payment=payment
	return true

func build_cost(action:String,module_id:String="",count:int=1,payment:String="") -> Dictionary:
	var mode:String=str(data.get("build_payment","parts")) if payment=="" else payment
	return DockWorkshop.build_cost(action,module_id,count,mode,blueprints)

func cost_text(cost:Dictionary) -> String:
	return DockWorkshop.cost_text(cost)

func workshop_recipes() -> Array:
	var offers:Array=[]
	if data.is_empty():return offers
	for id in DockWorkshop.RECIPES:
		var spec:Dictionary=DockWorkshop.RECIPES[id].duplicate(true)
		spec["id"]=id
		spec["reason"]=DockWorkshop.craft_error(data,id)
		spec["enabled"]=spec.reason==""
		offers.append(spec)
	return offers

func _valid_material_patch(patch:Dictionary) -> bool:
	# Saves contain undo records. A raw-material refund must match the bill for
	# the geometry recorded in that entry, including after a JSON round trip.
	if not patch.material_cost is Dictionary or not patch.has_all(["action","before","after","tiles","cost"]):return false
	if patch.action not in ["hull","install","wall","door"] or not patch.tiles is Array or not patch.after is Dictionary or not patch.before is Dictionary:return false
	if not patch.before.is_empty() or not DockWorkshop.quantity(patch.cost):return false
	if patch.action!="install" and int(patch.cost)!=0:return false
	var id:Variant=patch.after.get("id","")
	if not id is String:return false
	if patch.action!="install":
		if not patch.after.is_empty() or patch.tiles.is_empty() or patch.tiles.size()>LIMITS.max_cells:return false
		if patch.action!="hull" and patch.tiles.size()!=1:return false
		var seen:Dictionary={}
		for tile in patch.tiles:
			if not tile is Dictionary or not tile.has_all(["key","before","after","door_before","door_after"]):return false
			if not tile.key is String or not _valid_key(tile.key) or seen.has(tile.key):return false
			if not tile.before is String or not tile.after is String:return false
			if patch.action=="hull" and (tile.before!="" or tile.after!="floor"):return false
			if patch.action!="hull" and (tile.before not in ["floor","wall","door"] or tile.after!=patch.action):return false
			seen[tile.key]=true
	else:
		if not patch.tiles.is_empty() or not patch.after.has_all(["uid","id","x","y","w","h","rot","broken"]) or not blueprints.has(id):return false
		if not ShipBlueprint.integer(patch.after.uid,1,DockWorkshop.CAP) or not ShipBlueprint.integer(patch.after.rot,0,3):return false
		if not ShipBlueprint.integer(patch.after.x,LIMITS.min_x,LIMITS.max_x) or not ShipBlueprint.integer(patch.after.y,LIMITS.min_y,LIMITS.max_y):return false
		var dims:=_size(id,int(patch.after.rot))
		if not ShipBlueprint.integer(patch.after.w,dims.x,dims.x) or not ShipBlueprint.integer(patch.after.h,dims.y,dims.y):return false
	var times:int=patch.tiles.size() if patch.action=="hull" else 1
	var expected:=build_cost(patch.action,id,times,"combined" if patch.action=="install" else "materials")
	if patch.action=="install":expected.erase("parts")
	if patch.action=="door" and patch.tiles[0].before!="floor":expected={"silica":1}
	if expected.is_empty() or expected.size()!=patch.material_cost.size():return false
	for key in expected:
		if not DockWorkshop.quantity(patch.material_cost.get(key)) or int(patch.material_cost[key])!=int(expected[key]):return false
	return true

func export_blueprint(title:String="我的飞船") -> String:
	if data.is_empty():return ""
	return ShipBlueprint.encode(self,title)

func _new_site(builder:int,id:String,payment:String) -> Dictionary:
	return {"builder":builder,"work":0.0,"seconds":BuildRules.seconds(id,BuildRules.level(data.crew[builder],builder)),"payment":payment}

func _valid_site(site:Variant) -> bool:
	if not site is Dictionary or not site.has_all(["builder","work","seconds","payment"]):return false
	if not ShipBlueprint.integer(site.builder,0,2) or site.payment not in ["parts","materials","combined"]:return false
	if typeof(site.work) not in [TYPE_FLOAT,TYPE_INT] or typeof(site.seconds) not in [TYPE_FLOAT,TYPE_INT]:return false
	return is_finite(float(site.work)) and is_finite(float(site.seconds)) and site.seconds>0 and site.work>=0 and site.work<=site.seconds

func _builder_score(i:int) -> float:
	var c:Dictionary=data.crew[i]
	return BuildRules.level(c,i)*100.0+float(c.energy)*0.1+float(c.hp)*0.1

func best_builder(id:String,site:Dictionary={}) -> int:
	var best:=-1
	var best_score:=-INF
	var occupied:Dictionary={}
	if not site.is_empty():
		occupied=_taken.duplicate()
		occupied.merge(_reserved)
		for x in int(site.w):
			for y in int(site.h):occupied[_key(int(site.x)+x,int(site.y)+y)]=true
	for i in data.crew.size():
		var c:Dictionary=data.crew[i]
		if not Duties.can_mobilize(data,i) or BuildRules.reason(c,i,id)!="":continue
		if not site.is_empty() and _flood(Vector2i(roundi(c.x),roundi(c.y)),data.cells,occupied,data.doors,false,_perimeter(site)).end=="":continue
		var score:=_builder_score(i)
		if score>best_score:
			best_score=score
			best=i
	return best

func builder_issue(id:String,builder:int=-1) -> String:
	if builder<0:
		return "" if best_builder(id)>=0 else "目前没有可出勤的建造 Lv.%d 船员。"%BuildRules.required(id)
	if builder>=data.crew.size():return "请选择船员。"
	var c:Dictionary=data.crew[builder]
	if c.has("care"):return "%s 正在治疗，康复后可以施工。"%c.name
	if c.hp<=0 or is_away(builder):return "请指派在船上并能行动的船员。"
	if c.job not in ["","build"] and not Duties.is_routine(c):return "%s 正在%s，请等待工作结束。"%[c.name,c.task]
	return BuildRules.reason(c,builder,id)

func _plan_issue(plan:Dictionary) -> String:
	if not data.get("hauls",{}).is_empty():return "有设备正在搬运，请先完成或取消。"
	for order in data.get("work_orders",{}).values():
		if not order.assigned.is_empty():return "有正在处理的舰内异常，请先完成作业。"
	for m in data.modules:
		if m.has("site"):return "有设备尚在施工，请先完工或取消，再替换整船布局。"
	plan["builders"]={}
	if int(plan.next_uid)==int(data.next_uid):return ""
	var reachable:={}
	if data.get("shipboard_work",false):
		for i in data.crew.size():
			if Duties.can_mobilize(data,i):
				reachable[i]=_flood(plan.crew_positions[i],plan.cells,plan.occupied,plan.doors,false).seen
	for m in plan.modules:
		if int(m.uid)<int(data.next_uid):continue
		var builder:=best_builder(m.id)
		if builder<0:return builder_issue(m.id)
		if data.get("shipboard_work",false):
			builder=-1
			var goals:=_perimeter(m).keys()
			for i in reachable:
				if BuildRules.reason(data.crew[i],i,m.id)!="":continue
				if goals.any(func(k):return reachable[i].has(k)) and (builder<0 or _builder_score(i)>_builder_score(builder)):builder=i
			if builder<0:return "蓝图内的%s没有合格船员可以抵达，请打开通向设备的舱门或调整通道。"%blueprints[m.id].name
		plan.builders[int(m.uid)]=builder
	return ""

func preview_blueprint(text:String) -> Dictionary:
	if data.is_empty():return {"ok":false,"error":"请先载入航行。"}
	var result:Dictionary=ShipBlueprint.prepare(self,text)
	if result.ok:
		result["build_issue"]=_plan_issue(result.plan)
		result["new_modules"]=int(result.plan.next_uid)-int(data.next_uid)
	result.erase("plan")
	return result

func import_blueprint(text:String) -> bool:
	if data.is_empty():return false
	if not can_refit_here():return _reject("请在已解锁的星际船坞停靠，再应用布局。")
	var review:Dictionary=ShipBlueprint.prepare(self,text)
	if not review.ok:return _reject(review.error)
	var issue:=_plan_issue(review.plan)
	if issue!="":return _reject(issue)
	if not review.affordable:
		if int(review.cost)>int(data.parts):return _reject("改装还缺 %d 个零件。"%[int(review.cost)-int(data.parts)])
		return _reject(str(review.get("material_error","改装原料不足。")))
	var plan:Dictionary=review.plan
	for m in plan.modules:
		if plan.builders.has(int(m.uid)) and not preflight_build():m["site"]=_new_site(int(plan.builders[int(m.uid)]),m.id,"combined")
	var prior:=_air_map()
	data.cells=plan.cells
	data.doors=plan.doors
	data.modules=plan.modules
	data.decorations=plan.decorations
	data.next_uid=plan.next_uid
	data.parts-=int(review.cost)
	for id in plan.materials:data.materials[id]-=int(plan.materials[id])
	data.history.clear()
	for i in data.crew.size():
		data.crew[i].x=float(plan.crew_positions[i].x)
		data.crew[i].y=float(plan.crew_positions[i].y)
	_rebuild(prior)
	_refresh_power()
	_replan()
	for i in data.crew.size():_start_build(i)
	_update_totals()
	var applied_cost:=cost_text(plan.materials)
	if not applied_cost.is_empty():applied_cost=" + "+applied_cost
	_notice("已应用「%s」，使用 %d 个零件%s。"%[review.name,review.cost,applied_cost], {"blueprint_applied":true, "cost":review.cost,"materials":plan.materials})
	return true

func bounds() -> Rect2i:
	if data.is_empty(): return Rect2i()
	var first:=true
	var answer:=Rect2i()
	for k:String in data.cells:
		var p:=_coord(k)
		if first:
			answer=Rect2i(p,Vector2i.ONE); first=false
		else:
			answer=answer.merge(Rect2i(p,Vector2i.ONE))
	return answer

func room_at(x:int,y:int) -> Dictionary:
	var i:int=_region_at.get(_key(x,y),-1)
	return {} if i<0 else data.rooms[i]

func item_at(x:int,y:int) -> Dictionary:
	var i:int=_taken.get(_key(x,y),-1)
	return {} if i<0 else data.modules[i]

func _module_index(uid:int,list:Array) -> int:
	for i in list.size():
		if int(list[i].uid)==uid: return i
	return -1

func _size(module:String,rot:int) -> Vector2i:
	var m:Dictionary=blueprints[module]
	return Vector2i(int(m.w),int(m.h)) if posmod(rot,2)==0 else Vector2i(int(m.h),int(m.w))

func _occupancy(list:Array) -> Dictionary:
	var taken:={}
	for i in list.size():
		var m:Dictionary=list[i]
		for y in int(m.h):
			for x in int(m.w):
				taken[_key(int(m.x)+x,int(m.y)+y)]=i
	return taken

func _air_map() -> Dictionary:
	var air:={}
	for r in data.get("rooms",[]):
		for k in r.cells: air[k]=float(r.oxygen)
	return air

func _rebuild(prior:Dictionary) -> void:
	_revision+=1
	_hover_key=""
	_work_access.clear()
	_taken=_occupancy(data.modules)
	_operation_at.clear()
	for item in data.modules:
		if item.has("site"):continue
		for cell in operation_cells(item):
			_operation_at[_key(cell.x,cell.y)]=int(item.uid)
	_door_axes=Passage.axes(data.cells,data.doors)
	_region_at.clear()
	_groups.clear()
	data.rooms=[]
	var idx:=0
	for first:String in data.cells:
		if data.cells[first]!="floor" or _region_at.has(first): continue
		var group:Array=[first]
		_region_at[first]=idx
		var cursor:=0
		var air:=0.0
		while cursor<group.size():
			var k:String=group[cursor]; cursor+=1
			var cell:=_coord(k)
			air+=float(prior.get(k,data.oxygen))
			for d:Vector2i in DIRECTIONS:
				var next:=_key(cell.x+d.x,cell.y+d.y)
				if data.cells.get(next,"")=="floor" and not _region_at.has(next):
					_region_at[next]=idx; group.append(next)
		data.rooms.append({"index":idx,"cells":group,"area":group.size(),"type":"empty","name":"空舱",
			"purity":0,"bonus":"可部署模块","factor":0.0,"oxygen":air/maxi(1,group.size()),"powered":false,"modules":[]})
		idx+=1
	for m in data.modules:
		if m.has("site"):continue
		var idx_room:int=_region_at.get(_key(m.x,m.y),-1)
		if idx_room>=0: data.rooms[idx_room].modules.append(m.uid)
	for r in data.rooms: _classify(r)
	data.hull_count=data.cells.size()
	data.area=_region_at.size()
	data.room_count=data.rooms.size()
	_clock=0

func _classify(r:Dictionary) -> void:
	var counts:={}
	var used:=0
	for uid in r.modules:
		var m:Dictionary=data.modules[_module_index(int(uid),data.modules)]
		if m.broken: continue
		counts[m.id]=int(counts.get(m.id,0))+1
		used+=int(m.w)*int(m.h)
	var winner:=""
	var best:=0
	for id in SOURCE.RECIPES:
		var recipe:Dictionary=SOURCE.RECIPES[id][1]
		var complete:=true
		var tiles:=0
		for mod in recipe:
			if int(counts.get(mod,0))<int(recipe[mod]): complete=false
			tiles+=int(blueprints[mod].w)*int(blueprints[mod].h)*int(recipe[mod])
		if complete and tiles>best:
			best=tiles; winner=id
	if winner!="":
		r.type=winner; r.name="设施区" if data.get("blank_start",false) else SOURCE.RECIPES[winner][0]
		r.purity=roundi(100.0*best/maxi(used,1))
		r.factor=maxf(0.5,float(r.purity)/100.0)
		if winner=="cargo":
			r.bonus="拆解 +1 零件 · 货运封装 +%d 位"%Freight.room_slots(int(r.area),int(counts.rack))
		else:
			r.bonus="%s +%d%%"%[SOURCE.RECIPES[winner][2],roundi(float(SOURCE.RECIPES[winner][3])*r.factor)]
	elif used>0 or not r.modules.is_empty():
		r.type="storage";r.name="设施区" if data.get("blank_start",false) else "杂物间";r.bonus="设备独立运行" if data.get("blank_start",false) else "设施耗电 +10%"
	elif r.cells.has("2,4"):
		r.type="corridor";r.name="公共走廊";r.bonus="连接舱室"
	if not _groups.has(r.type): _groups[r.type]=[]
	_groups[r.type].append(r.index)

func _open(p:Vector2i) -> bool:
	var k:=_key(p.x,p.y)
	var surface:String=data.cells.get(k,"")
	return not _taken.has(k) and not _reserved.has(k) and (surface=="floor" or (surface=="door" and data.doors.get(k,false)))

func _flood(start:Vector2i,cells:Dictionary,taken:Dictionary,doors:Dictionary,all_doors:bool,targets:Dictionary={}) -> Dictionary:
	var axes:=Passage.axes(cells,doors)
	var first:=_key(start.x,start.y)
	var seen:={first:""}
	var queue:Array[Vector2i]=[start]
	var at:=0
	while at<queue.size():
		var p:=queue[at]; at+=1
		var pk:=_key(p.x,p.y)
		if targets.has(pk): return {"end":pk,"seen":seen}
		for d:Vector2i in DIRECTIONS:
			var other:=p+d
			var k:=_key(other.x,other.y)
			if seen.has(k) or taken.has(k): continue
			var type:String=cells.get(k,"")
			if type!="floor" and not (type=="door" and (all_doors or doors.get(k,false))): continue
			if not Passage.allowed(axes,pk,k,d):continue
			seen[k]=pk;queue.append(other)
	return {"end":"","seen":seen}

func _nearest_free_cell(cells:Dictionary,occupied:Dictionary,origin:Vector2i) -> Vector2i:
	var best:=Vector2i(-9999,-9999)
	var distance:=INF
	for key:String in cells:
		if cells[key] not in ["floor","door"] or occupied.has(key):continue
		var point:=_coord(key)
		var measured:=origin.distance_squared_to(point)
		if measured<distance:
			best=point;distance=measured
	return best

func door_axis(cell:Vector2i) -> Vector2i:
	return _door_axes.get(_key(cell.x,cell.y),Vector2i.ZERO)

func _crew_step_allowed(from:Vector2i,to:Vector2i) -> bool:
	return _open(to) and Passage.allowed(_door_axes,_key(from.x,from.y),_key(to.x,to.y),to-from)

func _path(index:int,targets:Dictionary,nearby_goal:bool=false) -> Variant:
	if data.is_empty() or index<0 or index>=data.crew.size() or targets.is_empty(): return null
	var cells:Dictionary={}
	for key in targets:
		var cell:=_coord(key)
		if _open(cell):cells[cell]=true
	return Traffic.route(data.crew,index,cells,_crew_step_allowed,false,away_members(),nearby_goal)

func path_to(index:int,x:int,y:int) -> Array:
	var p:Variant=_path(index,{_key(x,y):true})
	return [] if p==null else p

func _perimeter(m:Dictionary) -> Dictionary:
	var targets:={}
	var controlled:=operation_cells(m)
	if not controlled.is_empty():
		for cell in controlled:targets[_key(cell.x,cell.y)]=true
		return targets
	for dx in int(m.w):
		targets[_key(int(m.x)+dx,int(m.y)-1)]=true
		targets[_key(int(m.x)+dx,int(m.y)+int(m.h))]=true
	for dy in int(m.h):
		targets[_key(int(m.x)-1,int(m.y)+dy)]=true
		targets[_key(int(m.x)+int(m.w),int(m.y)+dy)]=true
	return targets

func can_reach_workstation(index:int,m:Dictionary) -> bool:
	var uid:=int(m.uid)
	if not _work_access.has(uid):
		var access:={}
		var occupied:=_taken.duplicate()
		occupied.merge(_reserved)
		for k in _perimeter(m):
			var cell:=_coord(k)
			if not access.has(k) and _open(cell):
				access.merge(_flood(cell,data.cells,occupied,data.doors,false).seen)
		_work_access[uid]=access
	var c:Dictionary=data.crew[index]
	return _work_access[uid].has(_key(roundi(c.x),roundi(c.y)))

func _point_list(payload:Dictionary) -> Array:
	var points:Array=[]
	if payload.has("cells"):
		if not payload.cells is Array or payload.cells.size()>1500: return []
		for point in payload.cells:
			if point is Vector2i or point is Vector2:
				points.append(Vector2i(point))
			elif point is Array and point.size()==2:
				points.append(Vector2i(int(point[0]),int(point[1])))
			elif point is Dictionary and point.has_all(["x","y"]):
				points.append(Vector2i(int(point.x),int(point.y)))
			else: return []
	else:
		if not payload.has_all(["x","y"]): return []
		var w:=int(payload.get("w",1));var h:=int(payload.get("h",1))
		if w<=0 or h<=0 or w*h>1500: return []
		for y in h:
			for x in w: points.append(Vector2i(int(payload.x)+x,int(payload.y)+y))
	return points

func _deny(reason:String) -> Dictionary:
	return {"error":reason}

func _patch(action:String,payload:Dictionary) -> Dictionary:
	var patch:={"action":action,"tiles":[],"before":{},"after":{},"cost":0,"error":""}
	if action in ["decorate","remove_decor"]:
		if not payload.has_all(["x","y","edge"]) or not payload.edge is String or not EDGES.has(payload.edge):return _deny("请选择一个朝外的船体边缘。")
		if not ShipBlueprint.integer(payload.x,LIMITS.min_x,LIMITS.max_x) or not ShipBlueprint.integer(payload.y,LIMITS.min_y,LIMITS.max_y):return _deny("外饰安装位置超出船体。")
		var x:=int(payload.x)
		var y:=int(payload.y)
		var old:=decor_at(x,y,payload.edge)
		if not exposed_edge(x,y,payload.edge,data.cells):return _deny("请选择朝向太空的船体边缘。")
		patch["decor_before"]=[] if old.is_empty() else [old.duplicate(true)]
		patch["decor_after"]=[]
		if action=="remove_decor":
			if old.is_empty():return _deny("此边缘没有外饰可卸下。")
			patch.cost=-1
		else:
			var next:={"id":payload.get("id",""),"x":x,"y":y,"edge":payload.edge,"rot":payload.get("rot",0),"color":payload.get("color","mint")}
			if not valid_decoration(next,data.cells):return _deny("外饰种类、方向或涂装无效。")
			if next==old:return _deny("此安装位已使用相同的外饰与涂装。")
			if old.is_empty() and data.decorations.size()>=MAX_DECORATIONS:return _deny("已用完全部外饰安装配额。")
			patch.decor_after=[next]
			patch.cost=1 if old.is_empty() else 0
		return patch
	if action=="trim":
		if not ShipBlueprint.integer(payload.get("x"),LIMITS.min_x,LIMITS.max_x) or not ShipBlueprint.integer(payload.get("y"),LIMITS.min_y,LIMITS.max_y):
			return _deny("请选择一个船体边缘格。")
		var x:=int(payload.x)
		var y:=int(payload.y)
		var key:=_key(x,y)
		if not data.cells.has(key):return _deny("这里没有可裁切的甲板。")
		var exposed:=false
		for edge in EDGES:
			if exposed_edge(x,y,edge,data.cells):
				exposed=true
				break
		if not exposed:return _deny("只能从外缘逐格裁切船体。")
		if _taken.has(key):return _deny("请先移走这格上的设备。")
		if operation_owner(x,y)>=0:return _deny("这格是设备的操作区，移走设备后才能裁切。")
		patch.tiles.append({"key":key,"before":data.cells[key],"after":"","door_before":data.doors.get(key,false),"door_after":false})
		patch["decor_before"]=[]
		patch["decor_after"]=[]
		for fitting in data.decorations:
			if int(fitting.x)==x and int(fitting.y)==y:patch.decor_before.append(fitting.duplicate(true))
		patch.cost=-1
		return patch
	if action=="hull":
		var points:=_point_list(payload)
		if points.is_empty(): return _deny("请选择有效的扩建范围。")
		var added:={}
		for p:Vector2i in points:
			if not _in_bounds(p): return _deny("超出本船扩建边界。")
			var k:=_key(p.x,p.y)
			if data.cells.has(k): continue
			added[k]=true
		if added.is_empty(): return _deny("这些格已经有船体。")
		if data.cells.is_empty() and added.size()<data.crew.size():return _deny("第一块甲板至少需要 %d 格，供三名船员落脚。"%data.crew.size())
		if data.cells.size()+added.size()>LIMITS.max_cells: return _deny("已达到船体面积上限。")
		# Seed each new component that touches the old hull, then flood only
		# through the requested tiles. Corner contact is intentionally excluded.
		var reached:={}
		var queue:Array[Vector2i]=[]
		if data.cells.is_empty():
			var first_key:String=added.keys()[0]
			var first_point:=_coord(first_key)
			queue.append(first_point)
			reached[first_key]=true
		else:
			for k:String in added:
				var p:=_coord(k)
				for d:Vector2i in DIRECTIONS:
					if data.cells.has(_key(p.x+d.x,p.y+d.y)):
						queue.append(p); reached[k]=true; break
		var at:=0
		while at<queue.size():
			var p:=queue[at];at+=1
			for d:Vector2i in DIRECTIONS:
				var next:=p+d;var k:=_key(next.x,next.y)
				if added.has(k) and not reached.has(k):
					reached[k]=true;queue.append(next)
		if reached.size()!=added.size(): return _deny("新增甲板必须连成同一片船体。")
		for k:String in added:
			patch.tiles.append({"key":k,"before":"","after":"floor","door_before":false,"door_after":false})
		var covered:Array=[]
		for fitting in data.decorations:
			var outer:=Vector2i(int(fitting.x),int(fitting.y))+Vector2i(EDGES[fitting.edge])
			if added.has(_key(outer.x,outer.y)):covered.append(fitting.duplicate(true))
		if not covered.is_empty():
			patch["decor_before"]=covered
			patch["decor_after"]=[]
		var pay:Variant=payload.get("payment",data.build_payment)
		if pay not in ["parts","materials"]:return _deny("请选择零件或原料施工。")
		if pay=="materials":patch["material_cost"]=build_cost("hull","",added.size(),"materials")
		else:patch.cost=added.size()
		return patch
	if action in ["install","move_module","rotate","remove"]:
		var index:=_module_index(int(payload.get("uid",-1)),data.modules)
		if action!="install":
			if index<0: return _deny("请选择已有模块。")
			patch.before=data.modules[index].duplicate(true)
			if patch.before.has("site"):return _deny("设备正在施工；可取消施工并退料。")
			for c in data.crew:
				if c.job!="" and int(c.target.get("uid",-2))==int(patch.before.uid): return _deny("船员正在使用这个模块，请先结束工作。")
		if action=="remove":
			if patch.before.get("stocked",false):
				patch["stock_restore"]=str(patch.before.id)
			else:patch.cost=-ceili(float(blueprints[patch.before.id].cost)*0.5)
			return patch
		var id:String=str(payload.get("module","")) if action=="install" else str(patch.before.id)
		if not blueprints.has(id): return _deny("请选择一个模块。")
		var rot:=posmod(int(patch.before.rot)+1,4) if action=="rotate" else posmod(int(payload.get("rot",patch.before.get("rot",0))),4)
		var point:=Vector2i(int(payload.get("x",patch.before.get("x",-1000))),int(payload.get("y",patch.before.get("y",-1000))))
		var dim:=_size(id,rot)
		var mod:Dictionary=patch.before.duplicate(true)
		if mod.is_empty(): mod={"uid":int(data.next_uid),"id":id,"broken":false}
		mod.x=point.x;mod.y=point.y;mod.w=dim.x;mod.h=dim.y;mod.rot=rot
		var stocked:=action=="install" and module_stock_count(id)>0
		if stocked:mod["stocked"]=true
		var own_uid:=int(mod.get("uid",-1))
		if not patch.before.is_empty() and mod==patch.before: return _deny("模块已经在这里。")
		for y in dim.y:
			for x in dim.x:
				var k:=_key(point.x+x,point.y+y)
				if data.cells.get(k,"")!="floor": return _deny("模块必须完整落在地板上，不能覆盖墙、门或太空。")
				if _taken.has(k) and int(_taken[k])!=index: return _deny("模块占地重叠。")
				var owner:=operation_owner(point.x+x,point.y+y)
				if owner>=0 and owner!=own_uid:return _deny("设备不能占用其他设备的操作区。")
		var controlled:=operation_cells(mod)
		for cell in controlled:
			if not _in_bounds(cell):return _deny("设备的操作区超出建造边界。")
			var key:=_key(cell.x,cell.y)
			if data.cells.get(key,"")!="floor":return _deny("设备朝向的那一侧必须保留 2 格可通行甲板作为操作区。")
			if _taken.has(key) and int(_taken[key])!=index:return _deny("操作区不能放置其他设备。")
			var zone_owner:=operation_owner(cell.x,cell.y)
			if zone_owner>=0 and zone_owner!=own_uid:return _deny("两台设备的操作区不能重叠，请旋转或移开其中一台。")
		patch.after=mod
		if action=="install":
			var builder:int=int(payload.index) if payload.has("index") else best_builder(id,mod)
			if builder<0 and not payload.has("index"):
				var unavailable:=builder_issue(id)
				return _deny(unavailable if unavailable!="" else "合格施工员到不了操作位，请检查通道和舱门。")
			if builder<0 or builder>=data.crew.size():return _deny("施工员不存在。")
			var issue:=builder_issue(id,builder)
			if issue!="":return _deny(issue)
			var combined:Dictionary=build_cost("install",id,1,"combined")
			if stocked:
				patch["stock_id"]=id
				patch.cost=0
			else:
				patch.cost=int(combined.get("parts",0))
				var raw:=combined.duplicate(true)
				raw.erase("parts")
				patch["material_cost"]=raw
				if not preflight_build():patch.after["site"]=_new_site(builder,id,"combined")
		return patch
	if action not in ["wall","door","erase","toggle_door"]: return _deny("未知的施工操作。")
	if not payload.has_all(["x","y"]): return _deny("请选择一个格子。")
	var k:=_key(int(payload.x),int(payload.y))
	var old:String=data.cells.get(k,"")
	if old=="": return _deny("先在这格铺设船体。")
	if _taken.has(k): return _deny("先移走这格上的模块。")
	if action in ["wall","door"] and operation_owner(int(payload.x),int(payload.y))>=0:return _deny("操作区必须保持空置，不能修建墙体或舱门。")
	var next:=old
	var door_before:bool=bool(data.doors.get(k,false))
	var door_after:=false
	match action:
		"wall":
			next="wall";patch.cost=1
		"door":
			next="door";door_after=true;patch.cost=2 if old=="floor" else 1
		"erase":
			if old=="floor": return _deny("这里只有地板。")
			next="floor"
		"toggle_door":
			if old!="door": return _deny("这里没有舱门。")
			door_after=not door_before
	if next==old and (old!="door" or door_after==door_before): return _deny("该格已经是所选结构。")
	patch.tiles.append({"key":k,"before":old,"after":next,"door_before":door_before,"door_after":door_after})
	if action in ["wall","door"]:
		var pay:Variant=payload.get("payment",data.build_payment)
		if pay not in ["parts","materials"]:return _deny("请选择零件或原料施工。")
		if pay=="materials":
			patch["material_cost"]={"silica":1} if action=="door" and old!="floor" else build_cost(action,"",1,"materials")
			patch.cost=0
	return patch

func _apply_to(cells:Dictionary,doors:Dictionary,list:Array,patch:Dictionary,reverse:bool) -> void:
	for t in patch.tiles:
		var type:String=t.before if reverse else t.after
		if type=="": cells.erase(t.key)
		else: cells[t.key]=type
		if type=="door": doors[t.key]=t.door_before if reverse else t.door_after
		else: doors.erase(t.key)
	var before:Dictionary=patch.after if reverse else patch.before
	var after:Dictionary=patch.before if reverse else patch.after
	if not before.is_empty():
		var i:=_module_index(int(before.uid),list)
		if i>=0:
			if after.is_empty(): list.remove_at(i)
			else: list[i]=after.duplicate(true)
	elif not after.is_empty(): list.append(after.duplicate(true))

func _apply_fittings(patch:Dictionary,reverse:bool) -> void:
	if not patch.has("decor_before"):return
	var removed:Array=patch.decor_after if reverse else patch.decor_before
	var added:Array=patch.decor_before if reverse else patch.decor_after
	var indices:Dictionary={}
	for fitting in removed:indices[_mount_key(fitting)]=true
	for i in range(data.decorations.size()-1,-1,-1):
		if indices.has(_mount_key(data.decorations[i])):data.decorations.remove_at(i)
	for fitting in added:
		var copy:Dictionary=fitting.duplicate(true)
		copy.x=int(copy.x)
		copy.y=int(copy.y)
		copy.rot=int(copy.rot)
		data.decorations.append(copy)

func _layout_error(patch:Dictionary,reverse:bool=false) -> String:
	if not str(patch.get("error","")).is_empty(): return patch.error
	if reverse and data.get("shipboard_work",false) and not patch.after.is_empty():
		var uid:=int(patch.after.uid)
		var index:=_module_index(uid,data.modules)
		if index<0:return "原设备已不在舰上，无法撤销。"
		for c in data.crew:
			if c.job=="" or int(c.target.get("uid",-1))!=uid:continue
			if c.job=="build" and patch.action=="install" and data.modules[index].has("site"):continue
			return "船员正在使用这台设备，结束工作后可撤销。"
	if not _reserved.is_empty():
		for tile in patch.tiles:
			if _reserved.has(tile.key):return "目标区域已为设备搬运预留。"
		for m:Dictionary in [patch.before,patch.after]:
			if m.is_empty():continue
			if data.hauls.has(str(int(m.uid))):return "设备已有搬运工单，可先取消。"
			for y in int(m.h):
				for x in int(m.w):
					if _reserved.has(_key(int(m.x)+x,int(m.y)+y)):return "目标区域已为设备搬运预留。"
	var cost:int=int(patch.cost)*(-1 if reverse else 1)
	if data.parts<cost: return "需要 %d 个零件，现有 %d 个。"%[cost,data.parts]
	if patch.has("material_cost"):
		if reverse:
			if not DockWorkshop.can_receive(data.materials,patch.material_cost):return "货舱已满，无法退还施工原料。"
			if patch.action=="install" and _module_index(int(patch.after.uid),data.modules)<0:return "原设备已不存在，无法退料。"
			for tile in patch.tiles:
				if data.cells.get(tile.key,"")!=tile.after:return "原施工位置已改变，无法退料。"
		else:
			var issue:=DockWorkshop.material_error(data.materials,patch.material_cost)
			if issue!="":return issue
	if patch.action in ["decorate","remove_decor"]:return ""
	# A new floor next to a freestanding door can change its inferred axis.
	if not reverse and patch.action=="hull":
		var beside_door:=false
		for tile in patch.tiles:
			var cell:=_coord(tile.key)
			for d:Vector2i in DIRECTIONS:
				if _door_axes.has(_key(cell.x+d.x,cell.y+d.y)):
					beside_door=true
					break
			if beside_door:break
		if not beside_door:return ""
	var cells:Dictionary=data.cells.duplicate()
	var doors:Dictionary=data.doors.duplicate()
	var list:Array=data.modules.duplicate()
	_apply_to(cells,doors,list,patch,reverse)
	if not reverse and patch.action=="hull" and data.cells.is_empty():
		return ""
	if patch.action=="trim" and not reverse:
		if cells.is_empty() or ShipBlueprint._component(cells,cells.keys()[0]).size()!=cells.size():return "裁切会使船体断开，请保留相连的主结构。"
	var occupied:=_occupancy(list)
	occupied.merge(_reserved)
	var crew_points:Array[Vector2i]=[]
	for c in data.crew:
		var point:=Vector2i(roundi(c.x),roundi(c.y))
		if preflight_build() and (occupied.has(_key(point.x,point.y)) or cells.get(_key(point.x,point.y),"") not in ["floor","door"]):
			var replacement:=_nearest_free_cell(cells,occupied,point)
			if replacement.x==-9999:return "没有空余甲板供船员避让设备。"
			point=replacement
		crew_points.append(point)
	if patch.action=="install" and not reverse:
		var site:Dictionary=patch.after
		var goal:=_perimeter(site)
		var route:=_flood(crew_points[0],cells,occupied,doors,false,goal)
		if route.end=="":return "船员到不了该设备的操作位，请保持设备旁有可通行甲板。"
	for point in crew_points:
		var k:=_key(point.x,point.y)
		if occupied.has(k) or cells.get(k,"") not in ["floor","door"]: return "船员正站在施工位置，请先移动船员。"
		if cells.get(k)=="door" and not doors.get(k,true): return "船员位于门槛，暂时不能关门。"
	var seen:Dictionary=_flood(crew_points[0],cells,occupied,doors,true).seen
	for point in crew_points:
		if not seen.has(_key(point.x,point.y)): return "施工会将船员永久隔离，请留出通道或安装舱门。"
	for m in list:
		var usable:=false
		for k in _perimeter(m):
			if seen.has(k):
				usable=true;break
		if not usable: return "施工会封死%s，请保留至少一个可达的操作位。"%blueprints[m.id].name
	return ""

func can_place(module:String,x:int,y:int,rot:int=0,ignore_uid:int=-1) -> String:
	if ignore_uid>=0: return preview("move_module",{"uid":ignore_uid,"x":x,"y":y,"rot":rot})
	return preview("install",{"module":module,"x":x,"y":y,"rot":rot})

func preview(action:String,payload:Dictionary={}) -> String:
	if data.is_empty(): return "请先载入航行。"
	if action=="craft":return DockWorkshop.craft_error(data,payload.get("recipe"))
	if not can_refit_here() and (action in GEOMETRY or action=="undo") and action!="toggle_door":
		return "需要停靠已解锁的星际船坞。"
	if action=="undo":
		if data.history.is_empty(): return "还没有可以撤销的施工。"
		return _layout_error(data.history.back(),true)
	if action not in GEOMETRY: return ""
	var token:="%d:%s:%s:%d:%s:%s:%s"%[_revision,data.parts,data.build_payment,data.materials.hash(),action,str(payload),str(away_members())]
	for i in data.crew.size():
		var c:Dictionary=data.crew[i]
		token+=":%d,%d,%s,%s,%s,%d"%[roundi(c.x),roundi(c.y),c.job,c.get("routine",false),c.hp>0,BuildRules.level(c,i)]
	if token==_hover_key: return _hover_reason
	_hover_key=token
	_hover_reason=_layout_error(_patch(action,payload))
	return _hover_reason

func command(action:String,payload:Dictionary={}) -> bool:
	if Trace.file == null:
		return _command(action, payload)
	var previous:String = data.get("message", "")
	var name := "ship." + action
	Trace.begin(name, payload)
	var ok := _command(action, payload)
	var result := {"ok":ok, "paused":data.get("paused", false), "speed":data.get("speed", 1)}
	if data.get("message", "") != previous:
		result.message = data.get("message", "")
	Trace.finish(name, result)
	return ok

func _command(action:String,payload:Dictionary) -> bool:
	if data.is_empty(): return false
	if action=="dispatch_work":return ShipWorks.dispatch(self,payload)
	if action=="cancel_move":return _cancel_haul(int(payload.get("uid",-1)))
	if action=="make_filter" and data.get("shipboard_work",false):
		if data.parts<1 or data.materials.fiber<1:return _reject("制作滤芯需 1 零件和 1 生物纤维。")
		data.parts-=1;data.materials.fiber-=1;data.spare_filters+=1
		_notice("已用 1 零件和 1 生物纤维制作备用滤芯。")
		return true
	if action=="medical_wait":return Medical.toggle_wait(self)
	if action=="duty":
		var id:String=payload.get("id","")
		if not Duties.DIRECTIONS.has(id):return _reject("未知的舰务方向。")
		data.duty=id
		_notice("舰务调整为"+str(Duties.DIRECTIONS[id].name)+"。")
		if not data.paused:_dispatch_duties()
		return true
	if action=="cancel_build":return _cancel_site(int(payload.get("uid",-1)))
	if action=="start_time":
		if not data.get("shipboard_work",false) or data.get("time_started",true):return _reject("当前航程不需要重新启动首航时钟。")
		var reason:=time_ready_reason()
		if reason!="":return _reject(reason)
		data.time_started=true
		data.paused=false
		_notice("首航时钟开始流动。世代第 %d 年，第 1 月，第 1 日。" % int(Calendar.parts(float(data.calendar_seconds)).year))
		return true
	if action=="craft":
		var issue:=DockWorkshop.craft_error(data,payload.get("recipe"))
		if issue!="":return _reject(issue)
		var spec:Dictionary=DockWorkshop.RECIPES[payload.recipe]
		for id in spec.inputs:data.materials[id]-=int(spec.inputs[id])
		for id in spec.outputs:data[id]+=int(spec.outputs[id])
		if spec.outputs.has("power"):_refresh_power()
		_notice("%s完成。消耗%s，获得%s。"%[spec.name,cost_text(spec.inputs),cost_text(spec.outputs)])
		return true
	if action in GEOMETRY or action=="undo":
		if not can_refit_here() and action!="toggle_door":return _reject("需要停靠已解锁的星际船坞。")
		var reverse:=action=="undo"
		if reverse and data.history.is_empty(): return _reject("没有可撤销的施工。")
		var patch:Dictionary=data.history.back() if reverse else _patch(action,payload)
		var problem:=_layout_error(patch,reverse)
		if problem!="": return _reject(problem)
		if data.get("shipboard_work",false) and action=="move_module":return _queue_haul(patch)
		if data.get("shipboard_work",false) and reverse and patch.action=="move_module":
			return _queue_haul({"before":patch.after,"after":patch.before},patch.get("instance_id",""))
		var air:=_air_map()
		var seed_hull:bool=not reverse and patch.action=="hull" and data.cells.is_empty()
		_apply_to(data.cells,data.doors,data.modules,patch,reverse)
		if seed_hull:_place_crews_on_first_deck()
		elif preflight_build():_relocate_crews_for_preflight()
		if patch.has("stock_id"):
			var stock_id:String=str(patch.stock_id)
			data.module_stock[stock_id]=maxi(0,module_stock_count(stock_id)+(-1 if not reverse else 1))
		if patch.has("stock_restore"):
			var restored_id:String=str(patch.stock_restore)
			data.module_stock[restored_id]=maxi(0,module_stock_count(restored_id)+(1 if not reverse else -1))
		_apply_fittings(patch,reverse)
		data.parts-=int(patch.cost)*(-1 if reverse else 1)
		for id in patch.get("material_cost",{}):
			data.materials[id]+=int(patch.material_cost[id])*(1 if reverse else -1)
		if reverse: data.history.pop_back()
		else:
			data.history.append(patch)
			if data.history.size()>30: data.history.pop_front()
			if patch.action=="install": data.next_uid=int(data.next_uid)+1
			if patch.action=="hull":data.setup.deck_built=true
		_rebuild(air)
		_refresh_power()
		_replan()
		if not reverse and action=="install" and patch.after.has("site"):
			var builder:=int(patch.after.site.builder)
			_start_build(builder)
			_notice("%s 已接单安装%s，现场工时 %.1f 秒。"%[data.crew[builder].name,blueprints[patch.after.id].name,patch.after.site.seconds])
			_update_totals()
			return true
		_update_totals()
		var names:={"hull":"铺设船体","trim":"裁切船体","wall":"修建内墙","door":"安装舱门","erase":"拆除隔断","toggle_door":"切换舱门","install":"部署模块","move_module":"搬移模块","rotate":"旋转模块","remove":"拆除模块","decorate":"装配外饰","remove_decor":"卸下外饰"}
		var feedback:="撤销了%s"%names[patch.action] if reverse else str(names[patch.action])+"完成"
		if patch.action=="hull": feedback+=" · %d 格"%patch.tiles.size()
		if patch.action in ["hull","trim"] and not patch.get("decor_before",[]).is_empty():
			feedback+="，%s %d 件外饰"%["恢复" if reverse else "卸下",patch.decor_before.size()]
		if patch.has("material_cost"):
			feedback+="，%s%s"%["退还" if reverse else "消耗",cost_text(patch.material_cost)]
		_notice("%s。可用零件 %d。"%[feedback,data.parts])
		return true
	var ix:=int(payload.get("index",data.selected))
	if ix<0 or ix>=data.crew.size(): return false
	match action:
		"select":
			data.selected=ix;return true
		"pause":
			if not data.get("time_started",true):
				data.paused=true
				return true
			if data.has("medical_wait"):
				Medical.stop_wait(data,"clock_changed")
				data.paused=true
				return true
			data.paused=not bool(data.paused);return true
		"speed":
			Medical.stop_wait(data,"clock_changed")
			data.speed=clampi(int(payload.get("value",1)),1,3);return true
	if is_away(ix): return _reject("这名船员正在地表探索，请选择留船人员。")
	if data.crew[ix].has("care"):return _reject("这名船员正在接受治疗，康复后可重新出勤。")
	if data.crew[ix].job in ["ship_work","haul"]:return _reject("这名船员已在执行舰内工单。")
	if data.crew[ix].job=="build":return _reject("这名船员正在施工，可在工地取消施工后改派。")
	if action=="move":
		var k:=_key(int(payload.get("x",-1000)),int(payload.get("y",-1000)))
		var route:Variant=_path(ix,{k:true},true)
		if route==null: return _reject("此地没有可通行的路线，请检查舱门和模块占地。")
		_order(ix,"walk",{"x":payload.x,"y":payload.y},route,0)
		return true
	if action=="work": action=str(payload.get("job",""))
	if action in ["salvage","cook","rest","repair"]:
		if data.crew[ix].job!="": return _reject("这名船员正在工作，可调度空闲船员。")
		var id:String={"salvage":"rack","cook":"kitchen","rest":"bed","repair":""}[action]
		var target:=_station(ix,id,action)
		if target.is_empty():
			return _reject("需要可抵达且空闲的%s。"%("故障设备" if action=="repair" else str(blueprints[id].name)))
		var m:Dictionary=target.item
		var r:=room_at(int(m.x),int(m.y))
		if action=="cook" and not r.powered: return _reject("厨房没有供电，检查电池和反应堆。")
		if action=="repair" and data.parts<1: return _reject("修复需要 1 个零件。")
		var seconds:float={"salvage":14.0,"cook":24.0,"rest":16.0,"repair":12.0}[action]
		_order(ix,action,{"uid":m.uid},target.path,seconds)
		_notice("%s 已接单：%s。"%[data.crew[ix].name,data.crew[ix].task])
		return true
	return _reject("未知航行指令。")

func _reject(why:String) -> bool:
	_notice(why)
	return false

func _reserve_haul_cells() -> void:
	_reserved.clear()
	_work_access.clear()
	for h in data.get("hauls",{}).values():
		var index:=_module_index(int(h.uid),data.modules)
		if index<0:continue
		var size:=_size(data.modules[index].id,int(h.rot))
		for y in size.y:
			for x in size.x:_reserved[_key(int(h.x)+x,int(h.y)+y)]=int(h.uid)
	_hover_key=""

func _haul_destination(h:Dictionary,m:Dictionary) -> Dictionary:
	var moved:=m.duplicate(true)
	var size:=_size(m.id,int(h.rot))
	moved.x=int(h.x);moved.y=int(h.y);moved.rot=int(h.rot);moved.w=size.x;moved.h=size.y
	return moved

func _haul_path(ix:int,h:Dictionary) -> Variant:
	var index:=_module_index(int(h.uid),data.modules)
	if index<0:return null
	var m:Dictionary=data.modules[index]
	var target:Dictionary=_haul_destination(h,m) if h.leg=="carry" else m
	return _path(ix,_perimeter(target))

func _queue_haul(patch:Dictionary,undo_of:String="") -> bool:
	var m:Dictionary=patch.after
	var key:=str(int(m.uid))
	data.hauls[key]={"uid":int(m.uid),"instance_id":ShipWorks.new_instance_id(),"x":m.x,"y":m.y,"rot":m.rot,"builder":-1,"leg":"queue","work":0.0,"seconds":3.0+float(m.w*m.h)}
	if undo_of!="":data.hauls[key].undo_of=undo_of
	_reserve_haul_cells()
	_replan()
	_start_hauls()
	if not data.hauls.has(key):return false
	var h:Dictionary=data.hauls[key]
	var label:String="等待空闲船员" if int(h.builder)<0 else str(data.crew[int(h.builder)].name)+"正在前往设备"
	_notice("已安排搬运%s，目标格已预留。%s。"%[blueprints[m.id].name,label])
	Trace.event("haul.queued",{"uid":int(m.uid),"instance_id":h.instance_id,"from":[patch.before.x,patch.before.y],"to":[m.x,m.y]})
	return true

func _start_hauls() -> void:
	for h in data.hauls.values():
		if h.leg!="queue":continue
		var best:=-1
		var best_route:Array=[]
		var available:=false
		var index:=_module_index(int(h.uid),data.modules)
		var dest:=_haul_destination(h,data.modules[index])
		for i in data.crew.size():
			if data.crew[i].job!="" or not Duties.can_mobilize(data,i):continue
			available=true
			var path:Variant=_haul_path(i,h)
			if path!=null and (best<0 or path.size()<best_route.size()) and _path(i,_perimeter(dest))!=null:best=i;best_route=path
		if best<0:
			if available:_cancel_haul(int(h.uid),"搬运通路不通，设备留在原位。请打开舱门或留出操作位后重试。")
			continue
		h.builder=best;h.leg="pickup"
		_order(best,"haul",{"uid":int(h.uid)},best_route,float(h.seconds))
		data.crew[best].task="前往搬运设备"

func _cancel_haul(uid:int,message:String="已取消搬运，原设备仍在原位。") -> bool:
	var key:=str(uid)
	if not data.get("hauls",{}).has(key):return _reject("这台设备没有待取消的搬运。")
	var h:Dictionary=data.hauls[key]
	var ix:=int(h.builder)
	if ix>=0 and data.crew[ix].job=="haul":_idle(data.crew[ix])
	data.hauls.erase(key);_reserve_haul_cells()
	_notice(message)
	Trace.event("haul.cancelled",{"uid":uid,"instance_id":h.instance_id,"reason":message})
	return true

func _advance_haul(ix:int,dt:float) -> void:
	var c:Dictionary=data.crew[ix]
	var uid:=int(c.target.uid)
	var key:=str(uid)
	var h:Dictionary=data.hauls.get(key,{})
	if h.is_empty():_idle(c);return
	if h.leg=="pickup":
		h.leg="carry"
		var next:Variant=_haul_path(ix,h)
		if next==null:
			_cancel_haul(uid,"源设备仍在原位。目标通道不可达，请调整后重新搬运。")
			return
		c.path=next;c.task="搬运并固定设备"
		return
	h.work=minf(float(h.seconds),float(h.work)+dt);c.work=h.work;c.progress=h.work/float(h.seconds)
	if h.work<float(h.seconds):return
	var index:=_module_index(uid,data.modules)
	var source:Dictionary=data.modules[index]
	var dest:=_haul_destination(h,source)
	var patch:={"action":"move_module","before":source.duplicate(true),"after":dest,"tiles":[],"cost":0,"error":"","instance_id":h.instance_id}
	data.hauls.erase(key);_reserve_haul_cells();_idle(c)
	var problem:=_layout_error(patch)
	if problem!="":
		_notice("搬运取消，设备留在原位。"+problem)
		Trace.event("haul.cancelled",{"uid":uid,"instance_id":h.instance_id,"reason":problem})
		return
	var air:=_air_map()
	_apply_to(data.cells,data.doors,data.modules,patch,false)
	if h.has("undo_of"):
		for n in range(data.history.size()-1,-1,-1):
			if data.history[n].get("instance_id")==h.undo_of:
				data.history.remove_at(n)
				break
	else:
		data.history.append(patch)
		if data.history.size()>30:data.history.pop_front()
	_rebuild(air);_refresh_power();_replan();_update_totals()
	_notice("%s 已搬运并固定%s。"%[c.name,blueprints[dest.id].name])
	Trace.event("haul.completed",{"uid":uid,"instance_id":h.instance_id,"crew":ix,"from":[source.x,source.y],"to":[dest.x,dest.y]})

func _cancel_site(uid:int) -> bool:
	if not can_refit_here():return _reject("请先停靠船坞，再取消施工。")
	var idx:=_module_index(uid,data.modules)
	if idx<0 or not data.modules[idx].has("site"):return _reject("这里没有可取消的施工。")
	var module:Dictionary=data.modules[idx]
	var bill:=build_cost("install",module.id,1,module.site.payment)
	var raw_bill:=bill.duplicate(true)
	raw_bill.erase("parts")
	if module.site.payment in ["materials","combined"] and not DockWorkshop.can_receive(data.materials,raw_bill):return _reject("货舱已满，无法退还原料。")
	var air:=_air_map()
	data.modules.remove_at(idx)
	for i in range(data.history.size()-1,-1,-1):
		var patch:Dictionary=data.history[i]
		if patch.action=="install" and int(patch.after.uid)==uid:data.history.remove_at(i)
	for key in bill:
		if key=="parts":data.parts+=int(bill[key])
		else:data.materials[key]+=int(bill[key])
	_rebuild(air);_refresh_power();_replan();_start_build(int(module.site.builder));_update_totals()
	_notice("取消%s施工，退回%s。"%[blueprints[module.id].name,cost_text(bill)])
	return true

func _start_build(ix:int) -> void:
	var c:Dictionary=data.crew[ix]
	if not can_refit_here() or c.has("care") or (c.job!="" and (data.get("shipboard_work",false) or not Duties.is_routine(c))) or c.hp<=0 or is_away(ix):return
	for m in data.modules:
		if not m.has("site") or int(m.site.builder)!=ix:continue
		var route:Variant=_path(ix,_perimeter(m))
		if route==null:continue
		_order(ix,"build",{"uid":int(m.uid)},route,float(m.site.seconds))
		c.task="安装"+str(blueprints[m.id].name)
		c.work=m.site.work;c.progress=c.work/c.time
		return

func _order(ix:int,job:String,target:Dictionary,route:Array,seconds:float) -> void:
	var c:Dictionary=data.crew[ix]
	c.routine=false
	c.job=job
	c.task=WORK_NAMES.get(job,"维修设备")
	c.target=target;c.path=route;c.time=seconds;c.work=0.0;c.progress=0.0

func _idle(c:Dictionary) -> void:
	Duties.clear_order(c)

func _station(ix:int,id:String,job:String) -> Dictionary:
	var best:={}
	for m in data.modules:
		if m.has("site") or data.get("hauls",{}).has(str(int(m.uid))):continue
		if (job=="repair" and not m.broken) or (job!="repair" and (m.broken or m.id!=id)): continue
		if job=="cook" and not room_at(m.x,m.y).get("powered",false):continue
		var busy:=false
		for c in data.crew:
			if c.job!="" and int(c.target.get("uid",-1))==int(m.uid): busy=true;break
		if busy: continue
		var route:Variant=_path(ix,_perimeter(m))
		if route!=null and (best.is_empty() or route.size()<best.path.size()):
			best={"item":m,"path":route}
	return best

func _dispatch_duties() -> void:
	var order:Dictionary=Duties.DIRECTIONS[data.duty]
	for job:String in order.jobs:
		if data.crew.any(func(c):return c.job==job):continue
		if job=="cook" and int(data.food)>=int(order.food):continue
		if job=="salvage" and int(data.parts)>=int(order.parts):continue
		if job=="repair" and (data.parts<1 or not data.modules.any(func(m):return m.broken and not m.has("site"))):continue
		var id:String={"repair":"","salvage":"rack","cook":"kitchen"}[job]
		var best:=-1
		var score:=-INF
		var target:Dictionary={}
		for i in data.crew.size():
			var c:Dictionary=data.crew[i]
			if c.job!="" or not Duties.can_mobilize(data,i) or c.energy<20 or (c.hunger<28 and data.food>0):continue
			var station:=_station(i,id,job)
			if station.is_empty():continue
			var suitability:float=(100.0 if Duties.preferred(job,i) else 0.0)-station.path.size()+float(c.energy)*0.05
			if suitability>score:
				score=suitability
				best=i
				target=station
		if best>=0:
			var duration:float={"repair":12.0,"salvage":14.0,"cook":24.0}[job]
			_order(best,job,{"uid":target.item.uid},target.path,duration)
			data.crew[best].routine=true

func _replan() -> void:
	for i in data.crew.size():
		var c:Dictionary=data.crew[i]
		if c.job=="":continue
		if c.job=="recover":
			c.target={};c.path=[]
			continue
		if c.job=="attend":
			_idle(c)
			continue
		if c.job=="haul":
			var haul:Dictionary=data.get("hauls",{}).get(str(int(c.target.uid)),{})
			if haul.is_empty():_idle(c);continue
			var path:Variant=_haul_path(i,haul)
			if path==null:_cancel_haul(int(haul.uid),"没有可用的搬运路线，已取消工单。")
			else:c.path=path
			continue
		var targets:={}
		if c.job=="walk":targets[_key(int(c.target.x),int(c.target.y))]=true
		else:
			var idx:=_module_index(int(c.target.get("uid",-1)),data.modules)
			if idx>=0: targets=_perimeter(data.modules[idx])
		var route:Variant=_path(i,targets,c.job=="walk")
		if route==null:
			_idle(c)
			_notice("%s 的路线已改变，等待重新指派。"%c.name)
		else: c.path=route
	ShipWorks.tick(self,0.0)

func _refresh_power() -> void:
	var output:=0.0
	var load_total:float=0.25+0.001*data.area
	var air:=0.0
	var battery:=false
	for r in data.rooms:
		r["load"]=0.0;r["generation"]=0.0;r["air_output"]=0.0
		for uid in r.modules:
			var idx:=_module_index(uid,data.modules)
			var m:Dictionary=data.modules[idx]
			if m.broken: continue
			if m.id=="battery": battery=true
			if m.id=="reactor":
				r.generation+=6.0*(1.0+0.25*r.factor if r.type=="power" else 1.0)
			if m.id=="oxygen":
				r.air_output+=20.0*(1.0+0.2*r.factor if r.type=="life" else 1.0)*(0.45 if data.get("filter_dirty",false) else 1.0)
			var demand:float=DRAW.get(m.id,0.0)
			if r.type=="life" and m.id in ["oxygen","recycler"]: demand*=1.0-0.1*r.factor
			r.load+=demand
		load_total+=r.load
		output+=r.generation
	var available:float=output+(8.0 if data.power>0.01 and battery else 0.0)
	var used:float=0.25+0.001*data.area
	# Critical life support is allocated first when generation is insufficient.
	for priority in ["life","other"]:
		for r in data.rooms:
			if (priority=="life")!=(r.air_output>0): continue
			r.powered=(output>0 or (battery and data.power>0)) and used+float(r.load)<=available+0.001
			if r.powered:
				used+=r.load;air+=r.air_output
	data.production=output;data.load=load_total;data.air_output=air
	data["power_used"]=used
	data["battery_present"]=battery

func step(delta:float) -> void:
	if data.is_empty() or bool(data.paused) or delta<=0: return
	step_game_time(delta*float(data.speed))

func step_game_time(seconds:float) -> void:
	if not data.get("time_started",true):return
	var left:=seconds
	while left>0.0001 and not data.paused:
		var dt:=minf(left,0.25);left-=dt;data.elapsed+=dt
		var away:=away_members()
		var speeds:=Traffic.prepare_step(data.crew,_crew_step_allowed,false,away)
		for ix in data.crew.size():
			if ix not in away: _step_crew(ix,dt,speeds[ix])
		ShipWorks.tick(self,dt)
		_clock+=dt
		if _clock>=0.5-0.0000001:
			_environment(_clock)
			Medical.assign(self)
			for ix in data.crew.size():_start_build(ix)
			if data.get("shipboard_work",false):_start_hauls()
			_dispatch_duties()
			_clock=0
	if data.has("clock_phase"):data.environment_phase=_clock
	data.crew_demand=data.crew.size()-away_members().size()

func _step_crew(ix:int,dt:float,passing_speed:float=1.0) -> void:
	var c:Dictionary=data.crew[ix]
	if c.hp<=0:return
	var r:=room_at(roundi(c.x),roundi(c.y))
	var air:float=r.get("oxygen",data.oxygen)
	c.hunger=maxf(0.0,float(c.hunger)-dt/13.0)
	c.energy=maxf(0.0,float(c.energy)-dt*(0.055 if c.job!="" else 0.025))
	if air<10.0 or c.hunger<=0.0: c.hp=maxf(1.0,float(c.hp)-dt*0.4)
	elif not c.has("care") and c.energy>35 and c.hunger>35: c.hp=minf(100.0,float(c.hp)+dt*0.055)
	if c.job=="":
		if c.hunger<28.0 and data.food>0:
			data.food-=1;c.hunger=minf(100.0,float(c.hunger)+43.0)
			if data.get("shipboard_work",false):data.food_consumed+=1
		elif c.energy<18.0:
			var bed:=_station(ix,"bed","rest")
			if not bed.is_empty(): _order(ix,"rest",{"uid":bed.item.uid},bed.path,16.0)
		return
	var speed:float=(2.4 if ix==2 else 2.0)*(0.55 if c.energy<10 or c.hp<15 else 1.0)
	var travel:=speed*dt*passing_speed
	while travel>0 and not c.path.is_empty():
		var next:Array=c.path[0]
		var target:=Vector2(float(next[0]),float(next[1]))
		var current:=Vector2(float(c.x),float(c.y))
		var dist:=current.distance_to(target)
		var pos:=current.move_toward(target,travel)
		var reached:=dist<=travel+0.00001
		if reached:pos=target
		c.x=pos.x;c.y=pos.y
		travel-=dist
		if reached:c.path.pop_front()
	if c.has("care"):
		Medical.tick(self,ix,dt)
		return
	if c.job=="attend" or not c.path.is_empty(): return
	if c.job=="ship_work":return
	if c.job=="haul":
		_advance_haul(ix,dt)
		return
	if c.job=="walk": _idle(c);return
	var idx:=_module_index(int(c.target.get("uid",-1)),data.modules)
	if idx<0: _idle(c);return
	var m:Dictionary=data.modules[idx]
	if c.job=="build":
		if not m.has("site") or int(m.site.builder)!=ix or not can_refit_here():_idle(c);return
		if not _perimeter(m).has(_key(roundi(c.x),roundi(c.y))):
			_replan();return
		m.site.work=minf(float(m.site.seconds),float(m.site.work)+dt)
		c.work=m.site.work;c.progress=c.work/float(m.site.seconds)
		if c.progress>=1:
			m.erase("site");BuildRules.award(c,ix)
			var prior:=_air_map()
			_rebuild(prior);_refresh_power();_update_totals()
			_notice("%s 已安装%s，设备可用。%s"%[c.name,blueprints[m.id].name,BuildRules.skill_text(c,ix)])
			_idle(c);_start_build(ix)
		return
	var station:=room_at(m.x,m.y)
	if c.job=="cook" and not station.get("powered",false): return
	var rate:=1.0
	if ix==0 and c.job=="repair": rate*=1.4
	if ix==1 and c.job=="cook": rate*=1.3
	if c.job=="cook" and station.type=="galley":rate*=1.0+0.30*station.factor
	if c.job=="rest" and station.type=="bunks":rate*=1.0+0.25*station.factor
	c.work+=dt*rate
	c.progress=clampf(c.work/maxf(c.time,0.01),0.0,1.0)
	if c.progress<1.0:return
	match c.job:
		"salvage":
			var gain:=4 if station.type=="cargo" else 3
			data.parts+=gain;_notice("%s 拆解完成，获得 %d 个零件。"%[c.name,gain])
		"cook":
			data.food+=2;_notice("%s 备好 2 份口粮。"%c.name)
			if data.get("shipboard_work",false):data.food_produced+=2
		"rest":
			c.energy=minf(100.0,float(c.energy)+55.0);c.hp=minf(100.0,float(c.hp)+12.0)
			_notice("%s 休息完毕，已恢复工作能力。"%c.name)
		"repair":
			if data.parts>0:
				data.parts-=1;m.broken=false
				_rebuild(_air_map());_refresh_power()
				_notice("%s 已修好%s。"%[c.name,blueprints[m.id].name])
			else:_notice("零件不足，维修暂停。")
	_idle(c)

func _environment(dt:float) -> void:
	_refresh_power()
	if data.battery_present:
		data.power=clampf(float(data.power)+(float(data.production)-float(data.power_used))*dt,0,100)
	else: data.power=0.0
	var balances:={}
	for r in data.rooms: balances[int(r.index)]=0.0
	# Door cells bound rooms for recipes. Atmospheric exchange only passes
	# through an open door and therefore still follows the edited floor plan.
	for k:String in data.doors:
		if not data.doors[k]:continue
		var p:=_coord(k)
		var neighbors:Array=[]
		var axis:Vector2i=_door_axes[k]
		for d:Vector2i in [axis,-axis]:
			var id:int=_region_at.get(_key(p.x+d.x,p.y+d.y),-1)
			if id>=0 and not neighbors.has(id): neighbors.append(id)
		for i in neighbors.size():
			for j in range(i+1,neighbors.size()):
				var a:Dictionary=data.rooms[neighbors[i]];var b:Dictionary=data.rooms[neighbors[j]]
				var transfer:float=(float(b.oxygen)-float(a.oxygen))*minf(dt*0.12,0.4)*mini(a.area,b.area)
				balances[int(a.index)]+=transfer;balances[int(b.index)]-=transfer
	for r in data.rooms:
		var sources:float=float(r.air_output) if r.powered else 0.0
		balances[int(r.index)]+=sources*dt*0.48
		balances[int(r.index)]-=dt*0.003*int(r.area)
	for ix in data.crew.size():
		if is_away(ix):continue
		var c:Dictionary=data.crew[ix]
		var region_index:int=_region_at.get(_key(roundi(c.x),roundi(c.y)),-1)
		if region_index>=0:balances[region_index]-=dt*3.1
	for r in data.rooms:
		r.oxygen=clampf(float(r.oxygen)+float(balances[int(r.index)])/maxi(1,int(r.area)),0.0,100.0)
	_update_totals()

func _update_totals() -> void:
	var weighted:=0.0
	for r in data.rooms: weighted+=float(r.oxygen)*int(r.area)
	if int(data.area)>0:data.oxygen=weighted/float(data.area)
