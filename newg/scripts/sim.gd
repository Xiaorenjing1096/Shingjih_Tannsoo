extends RefCounted

const Activity = preload("res://scripts/dev_activity.gd")
const Rescue = preload("res://scripts/tutorial_rescue.gd")
const Traffic = preload("res://scripts/crew_traffic.gd")
const BuildRules = preload("res://scripts/construction_rules.gd")
const Duties = preload("res://scripts/ship_duties.gd")
## The ship simulation is independent of rendering, input devices and frame rate.

const SAVE_PATH := "user://save.json"
const CHECKPOINT_PATH := "user://checkpoint.json"

const SANDBOX_PATH := "user://sandbox.json"
const VERSION := 1
const ROOM_IDS := ["bridge", "bunks", "life", "med", "galley", "power", "cargo", "spare"]
const STAGES := ["苏醒", "通电", "呼吸", "吃饭", "引擎", "起飞"]
const MODULE_GROUP := {"bridge":"hab", "bunks":"hab", "life":"life", "med":"life", "galley":"hab", "power":"life", "cargo":"hab", "spare":"hab"}
const MODULE_BUS := {"oxygen":"life","recycler":"life","medbed":"life","console":"hab","nav":"hab","kitchen":"hab"}
const BASE_LOAD := {"oxygen":2.0,"recycler":0.5,"medbed":0.5,"console":1.0,"nav":0.5}
const RECIPES := {
	"power": ["机房", {"reactor":1, "battery":1}, "发电与充能", 25],
	"life": ["生命维持舱", {"oxygen":1, "recycler":1}, "供氧效率", 20],
	"galley": ["食堂", {"kitchen":1, "table":1}, "烹饪速度", 30],
	"med": ["医疗室", {"medbed":1, "cabinet":1}, "治疗速度", 50],
	"bridge": ["驾驶舱", {"nav":1, "console":1}, "导航校准", 50],
	"bunks": ["宿舍", {"bed":2}, "精力恢复", 25],
	"cargo": ["货舱", {"rack":2}, "拆解零件", 1]
}
# Job metadata: display name, base seconds, work category.
const JOBS := {
	"salvage":["拆解备用件", 12.0, "haul"], "start":["启动反应堆", 30.0, "repair"],
	"breaker":["重合电闸", 4.0, "repair"], "repair_water":["修复水循环", 12.0, "repair"],
	"patch":["修补舱壁", 12.0, "repair"], "cook":["烹饪口粮", 30.0, "life"],
	"meal":["全员用餐", 15.0, "life"], "diagnose":["诊断主引擎", 6.0, "repair"],
	"parts":["领取引擎备件", 9.0, "haul"], "repair_engine":["更换引擎组件", 15.0, "repair"],
	"test_engine":["引擎通电测试", 5.0, "repair"], "vent":["双人泄压", 18.0, "repair"],
	"calibrate":["校准导航", 24.0, "repair"], "warmup":["预热主引擎", 60.0, "repair"],
	"fuel_can":["回收燃料罐", 10.0, "haul"], "pump":["从主储罐泵入燃料", 20.0, "haul"],
	"repair_pump":["修复燃料泵", 14.0, "repair"],
	"ignite":["点火起飞", 5.0, "repair"], "rest":["上床休息", 18.0, "life"],
	"eat":["进食", 9.0, "life"], "heal":["救治伤员", 16.0, "life"],
	"firstaid":["紧急转运与急救", 26.0, "life"],
	"stabilize":["现场急救", 9.0, "life"],
	"install":["安装模块", 3.0, "repair"], "remove":["拆除模块", 10.0, "haul"]
}
const REQUIRED_CREW := ["vent", "start"]
const INJURY_THRESHOLD := 1.0

var rooms: Array = []
var modules: Dictionary = {}
var state: Dictionary = {}
var _room_defs: Dictionary = {}
var _grid := AStarGrid2D.new()
var _grid_dirty := true
var _quarter := 0.0
var _checkpoint: Dictionary = {}

var save_path := SAVE_PATH
var checkpoint_path := CHECKPOINT_PATH

func set_save_slot(sandbox:bool) -> void:
	save_path=SANDBOX_PATH if sandbox else SAVE_PATH
	checkpoint_path="user://sandbox_checkpoint.json" if sandbox else CHECKPOINT_PATH
	_checkpoint={}

func has_slot(sandbox:bool) -> bool:
	var path:=SANDBOX_PATH if sandbox else SAVE_PATH
	return FileAccess.file_exists(path) or FileAccess.file_exists(path+".bak")

func _init() -> void:
	var sizes := [[5,3], [4,3], [6,3], [4,3], [5,3], [6,3], [4,3], [4,3]]
	var names := ["驾驶舱","船员舱","生命维持舱","医疗室","食堂","动力舱","货舱","空舱"]
	for i in ROOM_IDS.size():
		var room := {"id":ROOM_IDS[i], "name":names[i], "w":sizes[i][0], "h":sizes[i][1], "door_x":2}
		rooms.append(room)
		_room_defs[room.id] = room
	var defs := [
		["reactor","反应堆",2,2,2],["battery","电池组",2,1,2],
		["oxygen","生命维持",2,2,2],["recycler","水循环",1,2,2],
		["kitchen","厨房",2,2,2],["table","餐桌",2,1,1],
		["medbed","医疗床",1,2,1],["cabinet","药柜",1,1,1],
		["nav","导航台",2,3,2],["console","控制台",2,1,1],
		["bed","床",1,2,1],["rack","货架",1,1,1]]
	for def in defs:
		modules[def[0]] = {"name":def[1],"w":def[2],"h":def[3],"cost":def[4]}
	reset()

func reset() -> void:
	state = {
		"version":VERSION, "stage":0, "status":"running", "elapsed":0.0, "paused":false, "speed":1,
		"parts":4, "food":6, "fuel":0.0, "power":40.0, "oxygen":100.0, "injuries":0, "selected":0,"duty":"balanced",
		"crew":[], "cabins":{}, "buses":{"life":100,"hab":100,"drive":100},
		"online":{"life":false,"hab":false,"drive":false}, "flags":{}, "resume_jobs":{},
		"log":[], "message":"", "objective":"", "brief":"", "target_room":"power",
		"event_in":-1.0, "airless_for":0.0, "warning":"", "warmup":0.0,
		"false_alarm_at":float(randi_range(230,310)), "notice_pause":0.0, "grade":""}
	for room in rooms:
		state.cabins[room.id] = {"items":[], "door":true, "oxygen":100.0, "leak":false}
	var initial := [
		["bridge","console",0,0],["bunks","bed",0,0],["bunks","bed",3,0],
		["life","recycler",0,0],["med","medbed",0,0],["galley","table",0,2],
		["power","battery",4,2],["cargo","rack",0,2],["cargo","rack",3,2]]
	for item in initial:
		state.cabins[item[0]].items.append(_item(item[1],item[2],item[3],item[1]=="recycler"))
	var people := [["玛拉","工程师",1,62],["老周","医生 / 厨师",0,58],["伊莎","领航员",2,46]]
	for p in people:
		var crew := {"name":p[0], "role":p[1], "hp":100.0, "hunger":float(p[3]), "energy":86.0,
			"room":"hall","x":float(p[2]),"y":0.0,"wx":float(2+7*p[2]),"wy":3.0,
			"task":"待命","job":"","progress":0.0,"work":0.0,"duration":0.0,"route":[],"dest":{},
			"priority":{"repair":true,"life":true,"haul":true},"auto":false,"helping":-1,"fainted":false}
		crew.build_xp=BuildRules.BASE_XP[state.crew.size()]
		state.crew.append(crew)
	_layout_changed()
	_quarter = 0
	_notice("老 K · 休眠第 1,463 天。动力舱没亮，先去看看配电盘。")
	_set_goal()
	_checkpoint = state.duplicate(true)

func _item(id:String,x:int,y:int,broken:bool=false) -> Dictionary:
	return {"id":id,"x":x,"y":y,"broken":broken,"installing":false}

func _notice(line:String, event:bool=false) -> void:
	Activity.event("chapter.notice", {"message":line})
	state.message = line
	state.log.append(line)
	if state.log.size()>32: state.log.pop_front()
	if event: state.notice_pause = 0.5

func _reject(line:String) -> bool:
	_notice(line)
	return false

func _flag(key:String) -> bool:
	return bool(state.flags.get(key,false))

func _set_flag(key:String,value:bool=true) -> void:
	state.flags[key] = value

func room_info(id:String) -> Dictionary:
	if not state.cabins.has(id): return {}
	var cabin:Dictionary = state.cabins[id]
	var counts := {}
	var occupied := 0
	for item in cabin.items:
		if item.installing: continue
		counts[item.id] = int(counts.get(item.id,0))+1
		occupied += int(modules[item.id].w)*int(modules[item.id].h)
	var best := ""
	var best_area := 0
	var nearest := ""
	var nearest_score := -1.0
	var nearest_missing := ""
	for recipe in RECIPES:
		var req:Dictionary = RECIPES[recipe][1]
		var total := 0
		var matched := 0
		var area := 0
		var missing:PackedStringArray = []
		for m in req:
			var need:int = req[m]
			var have := mini(need,int(counts.get(m,0)))
			total += need
			matched += have
			area += need*int(modules[m].w)*int(modules[m].h)
			if have<need:
				missing.append(str(modules[m].name)+" ×"+str(need-have))
		if matched==total and area>best_area:
			best=recipe
			best_area=area
		var score:=float(matched)/float(total)
		if recipe==id: score+=0.02
		if score>nearest_score:
			nearest_score=score
			nearest=recipe
			nearest_missing="、".join(missing)
	var recipe_id := best if best!="" else ("empty" if occupied==0 else "storage")
	var purity := roundi(100.0*best_area/maxi(1,occupied)) if best!="" else 0
	var factor := maxf(0.5,float(purity)/100.0) if best!="" else 0.0
	var bonus := "等待部署" if occupied==0 else "耗电 +10%"
	if best!="":
		bonus = "拆解 +1 零件" if best=="cargo" else "%s +%d%%" % [RECIPES[best][2],roundi(float(RECIPES[best][3])*factor)]
	var name := str(RECIPES[best][0]) if best!="" else ("空舱" if occupied==0 else "杂物间")
	return {"name":name, "recipe":recipe_id, "purity":purity, "factor":factor, "bonus":bonus,
		"missing":"" if best!="" else "%s还缺%s" % [RECIPES[nearest][0],nearest_missing],
		"powered":_room_power(id,recipe_id),"oxygen":cabin.oxygen,"door":cabin.door,"leak":cabin.leak,"items":cabin.items}

func _room_power(id:String,recipe:String="") -> bool:
	var group:String=MODULE_GROUP.get(recipe,MODULE_GROUP.get(id,"hab"))
	return _flag("breaker") and bool(state.online.get(group,false))

func _functional_room(recipe:String) -> String:
	for room in rooms:
		if room_info(room.id).recipe!=recipe: continue
		var working := true
		for item in state.cabins[room.id].items:
			if RECIPES[recipe][1].has(item.id) and item.broken: working=false
		if working: return room.id
	return ""

func _get_item(room:String,x:int,y:int) -> Dictionary:
	if not state.cabins.has(room): return {}
	for item in state.cabins[room].items:
		var size:Dictionary=modules[item.id]
		if Rect2i(int(item.x),int(item.y),int(size.w),int(size.h)).has_point(Vector2i(x,y)): return item
	return {}

func can_place(room:String,module:String,x:int,y:int,index:int=-1) -> String:
	if not state.cabins.has(room) or not modules.has(module): return "请选择舱室和模块"
	if index<0:
		if best_builder(module)<0:return "没有可出勤的建造 Lv.%d 船员。"%BuildRules.required(module)
	elif index>=state.crew.size():return "施工员不存在。"
	else:
		var skill_issue:=BuildRules.reason(state.crew[index],index,module)
		if skill_issue!="":return skill_issue
	var def:Dictionary=_room_defs[room]
	var m:Dictionary=modules[module]
	if not state.cabins[room].door: return "舱门已隔离"
	if x<0 or y<0 or x+int(m.w)>int(def.w) or y+int(m.h)>int(def.h): return "模块超出舱室边界"
	var rect:=Rect2i(x,y,int(m.w),int(m.h))
	if rect.has_point(_door_cell(room)): return "请保留舱门通道"
	for other in state.cabins[room].items:
		var size:Dictionary=modules[other.id]
		if rect.intersects(Rect2i(int(other.x),int(other.y),int(size.w),int(size.h))): return "这里已有模块"
	if int(state.parts)<int(m.cost): return "零件不足，可在货舱拆解备用件"
	if index<0 and _best_worker("install",room,module,_approach(room,{"id":module,"x":x,"y":y}))<0:return "合格的施工员到不了这里，请检查舱门与设备通道。"
	return ""

func best_builder(module:String) -> int:
	return _best_worker("install","",module)

func _available(c:Dictionary) -> bool:
	if c.hp<=0 or c.job in Rescue.MEDICAL_JOBS:return false
	if c.job=="":return true
	if not c.auto:return false
	if c.job=="assist" and c.dest.get("lead_job","") in ["vent","start","meal"]:return false
	return true

func _best_worker(job:String,room:String,module:String="",points:Array=[],routine:bool=false) -> int:
	var best:=-1
	var highest:=-INF
	for i in state.crew.size():
		var c:Dictionary=state.crew[i]
		if not _available(c):continue
		if routine and (c.job!="" or not c.priority.get(JOBS[job][2],false) or c.energy<20):continue
		if job=="heal" and i!=1:continue
		if job=="firstaid" and i==1:continue
		if job=="install" and BuildRules.reason(c,i,module)!="":continue
		if not module.is_empty() and not modules.has(module):continue
		var score:=float(c.energy)*0.05+float(c.hp)*0.05
		if job=="install":score+=BuildRules.level(c,i)*100.0
		elif job=="rest":score-=float(c.energy)*2.0
		elif job=="eat":score-=float(c.hunger)*2.0
		elif Duties.preferred(job,i):score+=100
		if c.job!="":score-=5
		if room!="":
			var approach:Array=points if not points.is_empty() else _waypoints(room,job,{"room":room})
			var path:Variant=_route(c,room,approach)
			if path==null:continue
			score-=0.1*float(path.size())
		if score>highest:
			highest=score
			best=i
	return best

func _door_cell(room:String) -> Vector2i:
	var door_y:=2 if ROOM_IDS.find(room)<4 else 0
	return Vector2i(int(_room_defs[room].door_x),door_y)

func _global_cell(room:String,x:int,y:int) -> Vector2i:
	var index:=ROOM_IDS.find(room)
	return Vector2i((index%4)*7+x,(0 if index<4 else 4)+y)

func _rebuild_grid() -> void:
	_grid.region=Rect2i(0,0,27,7)
	_grid.cell_size=Vector2.ONE
	_grid.diagonal_mode=AStarGrid2D.DIAGONAL_MODE_NEVER
	_grid.update()
	_grid.fill_solid_region(_grid.region,true)
	for x in 27: _grid.set_point_solid(Vector2i(x,3),false)
	for r in rooms:
		for y in int(r.h):
			for x in int(r.w):
				if _get_item(r.id,x,y).is_empty():
					_grid.set_point_solid(_global_cell(r.id,x,y),false)
		var d:=_door_cell(r.id)
		_grid.set_point_solid(_global_cell(r.id,d.x,d.y),not state.cabins[r.id].door)
		# Physical walls separate each room from the hallway. Path search below
		# checks crossings explicitly so only the actual door is traversable.
	_grid_dirty=false

func _valid_edge(a:Vector2i,b:Vector2i) -> bool:
	if a.y!=3 and b.y!=3: return true
	if a.y==3 and b.y==3: return true
	var inner:=a if b.y==3 else b
	var col:=floori(float(inner.x)/7.0)
	var room:String=ROOM_IDS[col+(0 if inner.y<3 else 4)]
	return inner.x%7==int(_room_defs[room].door_x) and state.cabins[room].door

func _crew_step_allowed(from:Vector2i,to:Vector2i) -> bool:
	if _grid_dirty:_rebuild_grid()
	return _grid.region.has_point(to) and not _grid.is_point_solid(to) and _valid_edge(from,to)

func _route(crew:Dictionary,room:String,points:Array,nearby_goal:bool=false) -> Variant:
	if _grid_dirty: _rebuild_grid()
	if room!="hall" and not state.cabins[room].door: return null
	var targets:={}
	for p in points:
		if room=="hall":
			if p.x>=0 and p.x<27: targets[Vector2i(p.x,3)]=true
			continue
		if p.x<0 or p.y<0 or p.x>=int(_room_defs[room].w) or p.y>=int(_room_defs[room].h): continue
		var world:=_global_cell(room,p.x,p.y)
		if not _grid.is_point_solid(world): targets[world]=true
	return Traffic.route(state.crew,state.crew.find(crew),targets,_crew_step_allowed,true,-1,nearby_goal)

func _position(crew:Dictionary) -> void:
	var col:=clampi(floori(float(crew.wx)/7.0),0,3)
	if crew.wy>2.5 and crew.wy<3.5:
		crew.room="hall"
		crew.x=clampf((float(crew.wx)-2.0)/7.0,0.0,3.0)
		crew.y=0.0
	else:
		var top:bool=crew.wy<=2.5
		crew.room=ROOM_IDS[col+(0 if top else 4)]
		crew.x=float(crew.wx)-col*7
		crew.y=float(crew.wy)-(0 if top else 4)

func crew_location(index:int) -> Dictionary:
	if index<0 or index>=state.crew.size(): return {}
	var c:Dictionary=state.crew[index]
	return {"room":c.room,"x":c.x,"y":c.y}

func _approach(room:String,item:Dictionary) -> Array:
	if item.is_empty(): return [_door_cell(room)]
	var points:Array=[]
	var def:Dictionary=modules[item.id]
	for ix in int(def.w):
		points.append(Vector2i(int(item.x)+ix,int(item.y)-1))
		points.append(Vector2i(int(item.x)+ix,int(item.y)+int(def.h)))
	for iy in int(def.h):
		points.append(Vector2i(int(item.x)-1,int(item.y)+iy))
		points.append(Vector2i(int(item.x)+int(def.w),int(item.y)+iy))
	return points

func _waypoints(room:String,job:String,dest:Dictionary) -> Array:
	if job=="move": return [Vector2i(int(dest.x),int(dest.y))]
	if dest.get("pickup",false) or job=="stabilize":
		var p:Dictionary=state.crew[int(dest.patient)]
		if room=="hall": return [Vector2i(roundi(p.wx),0)]
		var cell:=Vector2i(roundi(p.x),roundi(p.y))
		return [cell,cell+Vector2i.RIGHT,cell+Vector2i.LEFT,cell+Vector2i.UP,cell+Vector2i.DOWN]
	if job=="install" or job=="remove":
		return _approach(room,_get_item(room,int(dest.x),int(dest.y)))
	var station:String={"start":"reactor","breaker":"battery","repair_water":"recycler","salvage":"rack","parts":"rack","eat":"table","meal":"table","cook":"kitchen","rest":"bed","heal":"medbed","firstaid":"medbed","calibrate":"nav","ignite":"console"}.get(job,"")
	if station!="":
		for item in state.cabins[room].items:
			if item.id==station and not item.installing: return _approach(room,item)
	return [_door_cell(room)]

var _functional_cache:Dictionary={}
var _electrical:Dictionary={}
var _layout_revision:=0

func _layout_changed() -> void:
	_functional_cache.clear()
	_electrical.clear()
	_layout_revision+=1
	_grid_dirty=true

func _room_for(recipe:String,fallback:String="") -> String:
	if not _functional_cache.has(recipe):
		_functional_cache[recipe]=_functional_room(recipe)
	var result:String=_functional_cache[recipe]
	return fallback if result=="" else result

func _offer(options:Array,id:String,hint:String,enabled:bool=true,label:String="") -> void:
	var text:String=label if label!="" else str(JOBS[id][0])
	options.append({"id":id,"label":text,"enabled":enabled,"hint":hint})

func _in_progress(job:String) -> bool:
	for c in state.crew:
		if c.job==job: return true
	return false

func actions_for(room:String,index:int=-1) -> Array:
	var options:Array=[]
	if not state.cabins.has(room) or state.status!="running": return options
	if not state.cabins[room].door:
		if room=="cargo" and _flag("isolated") and state.stage<4 and state.crew.any(func(c): return c.room=="cargo"):
			_offer(options,"evacuate","用应急气闸撤出货舱内的船员，隔离仍然有效",true,"撤出受困船员")
		_offer(options,"unseal","解除隔离并恢复通行",not (_flag("isolated") and state.stage<4 and room=="cargo"),"开启舱门")
		return options
	var stage:int=state.stage
	var power_room:=_room_for("power","power")
	var life_room:=_room_for("life","life")
	var galley_room:=_room_for("galley","galley")
	var bridge_room:=_room_for("bridge","bridge")
	if stage==1 and room==power_room and not _flag("start"):
		_offer(options,"start","反应堆与电池组装在同一舱内，两人协作启动",_room_for("power")!="")
	if stage==1 and room==power_room and _flag("start"):
		_offer(options,"breaker","短路后要合闸，主电网才能重新上线")
	if room=="life" and stage>=2 and not _flag("repair_water"):
		_offer(options,"repair_water","更换破损水循环滤芯，消耗 1 个零件",state.parts>=1)
	if state.cabins[room].leak:
		_offer(options,"patch","消耗 1 个零件修补裂口，可回收 2 个零件",state.parts>=1)
		_offer(options,"seal","立刻隔离漏气，货舱到引擎阶段重新开放",true,"关闭舱门隔离")
	if room=="cargo":
		_offer(options,"salvage","拆解备用料架，获得 3 个零件；货舱配方额外 +1",state.parts<10)
	if room==galley_room and _room_for("galley")!="" and stage>=2:
		_offer(options,"cook","耗用生活电路，制作 1 份口粮",_room_power(room,"galley") and state.food<12)
		if stage==3 and not _flag("meal"):
			_offer(options,"meal","先烹饪一次，再召集三人到桌边用餐，需要 3 份口粮",_flag("first_meal_ready") and state.food>=3 and _room_power(room,"galley"))
	if stage==4:
		if room=="power":
			if not _flag("diagnose"): _offer(options,"diagnose","检查推进器，列出所需备件")
			elif _flag("parts") and not _flag("repair_engine"): _offer(options,"repair_engine","带上已领取的备件，更换故障组件")
			elif _flag("repair_engine") and not _flag("test_engine"): _offer(options,"test_engine","恢复推进总线，验证新组件",state.buses.drive>0)
			elif _flag("test_engine") and not _flag("vent"): _offer(options,"vent","两人一起疏通冷却回路")
			elif _flag("vent") and not _flag("warmup"):
				_offer(options,"warmup","导航校准后保持推进供电 60 秒",_flag("calibrate") and state.online.drive)
		if room=="cargo" and _flag("diagnose") and not _flag("parts"):
			_offer(options,"parts","从货舱领取 2 个零件供引擎使用",state.parts>=2)
		if room==bridge_room and not _flag("calibrate"):
			_offer(options,"calibrate","同舱安装导航台与控制台，伊莎校准最快",_room_for("bridge")!="" and _room_power(room,"bridge"))
	if stage==5:
		if room=="cargo":
			if not _flag("fuel_can"): _offer(options,"fuel_can","从固定燃料罐回收 40% 燃料")
			elif not _flag("repair_pump"): _offer(options,"repair_pump","利用罐体接头修复输送泵，接通主储罐")
			elif not _flag("pump"): _offer(options,"pump","主储罐提供余下 60%，需推进总线供电",state.online.drive)
		if room==bridge_room:
			_offer(options,"ignite","四个目标房间在线，燃料达到 100% 后发射",_launch_ready())
	if room==_room_for("bunks"):
		var tired:int=index if index>=0 else _best_worker("rest",room)
		if tired>=0 and state.crew[tired].energy<95:_offer(options,"rest","安排疲劳船员休息，恢复精力")
	if room==galley_room and _room_for("galley")!="" and state.food>0:
		var hungry:int=index if index>=0 else _best_worker("eat",room)
		if hungry>=0 and state.crew[hungry].hunger<95:_offer(options,"eat","安排饥饿船员用餐，消耗 1 份口粮",_room_power(room,"galley"))
	if room=="med" or room==_room_for("med"):
		var has_bed:bool=state.cabins[room].items.any(func(m): return m.id=="medbed" and not m.broken and not m.installing)
		var injured:bool=state.crew.any(func(c): return c.hp<95 and c!=state.crew[1])
		if injured and has_bed:
			_offer(options,"heal","由医护船员接回伤员，在医疗床上治疗",(index==1 or index<0) and state.crew[1].hp>0)
		if has_bed and state.crew[1].hp<=0 and index!=1:
			_offer(options,"firstaid","由其他船员送医并紧急复苏")
	for item in state.cabins[room].items:
		if item.installing and not _task_at("install",room,item.x,item.y):
			var key:="finish_%d_%d"%[item.x,item.y]
			_offer(options,key,"继续完成已投料的安装",true,"继续安装"+str(modules[item.id].name))
	var occupied:Dictionary={}
	for c in state.crew:
		if c.job!="": occupied[c.job]=true
	for option in options:
		if occupied.has(option.id) and option.id not in ["rest","eat","salvage","cook"]:
			option.enabled=false
			option.hint="船员正在执行"
	return options

func command(action:String,payload:Dictionary={}) -> bool:
	if Activity.file == null:
		return _command(action, payload)
	var previous:String = state.get("message", "")
	var name := "chapter." + action
	Activity.begin(name, payload)
	var ok := _command(action, payload)
	var result := {"ok":ok, "paused":state.get("paused", false), "speed":state.get("speed", 1)}
	if state.get("message", "") != previous:
		result.message = state.message
	Activity.finish(name, result)
	return ok

func _command(action:String,payload:Dictionary) -> bool:
	if state.status!="running": return false
	var room:String=str(payload.get("room",""))
	var team_order:=not payload.has("index")
	var ix:int=int(payload.get("index",state.selected))
	if ix<0 or ix>=state.crew.size(): return false
	match action:
		"duty":
			var id:String=payload.get("id","")
			if not Duties.DIRECTIONS.has(id):return false
			state.duty=id
			_notice("舰务调整为"+str(Duties.DIRECTIONS[id].name)+"。")
			return true
		"rescue":
			return Rescue.dispatch(self,int(payload.get("patient",-1)))
		"select":
			state.selected=ix
			return true
		"inspect":
			if room=="power" and state.stage==0: _advance(1)
			return state.cabins.has(room)
		"pause":
			state.paused=not bool(state.paused)
			return true
		"speed":
			state.speed=clampi(int(payload.get("value",1)),1,3)
			return true
		"priority":
			var group:String=payload.get("group","")
			if not state.crew[ix].priority.has(group): return false
			state.crew[ix].priority[group]=not bool(state.crew[ix].priority[group])
			return true
		"bus":
			var bus:String=payload.get("bus","")
			if not state.buses.has(bus): return false
			state.buses[bus]=clampi(int(payload.get("value",100)),0,100)
			_power_tick(0)
			_set_goal()
			return true
		"ignite":
			var task:={"room":_room_for("bridge","bridge"),"job":"ignite"}
			if not team_order:task.index=ix
			return command("work",task)
	if not state.cabins.has(room): return false
	match action:
		"door":
			return _door(room)
		"move":
			var x:=int(payload.get("x",_door_cell(room).x))
			var y:=int(payload.get("y",_door_cell(room).y))
			if not _get_item(room,x,y).is_empty(): return _reject("模块占据了这格，请选择旁边的地板。")
			return _assign(ix,"move",{"room":room,"x":x,"y":y})
		"place":
			var module:String=payload.get("module","")
			var x:=int(payload.get("x",-1))
			var y:=int(payload.get("y",-1))
			var reason:=can_place(room,module,x,y,-1 if team_order else ix)
			if reason!="": return _reject(reason)
			var item:=_item(module,x,y)
			item.installing=true
			state.cabins[room].items.append(item)
			_layout_changed()
			var dest:={"room":room,"x":x,"y":y}
			if team_order:ix=_best_worker("install",room,module,_approach(room,item))
			if ix<0 or not _assign(ix,"install",dest):
				state.cabins[room].items.erase(item)
				_layout_changed()
				return _reject("合格的施工员到不了设备操作位。") if ix<0 else false
			state.parts-=modules[module].cost
			_notice("%s 已接单：安装%s。" % [state.crew[ix].name,modules[module].name])
			_set_goal()
			return true
		"cancel_build":
			var item:=_get_item(room,int(payload.get("x",-1)),int(payload.get("y",-1)))
			if item.is_empty() or not item.installing:return _reject("这里没有待取消的施工。")
			var dest:={"room":room,"x":item.x,"y":item.y}
			for j in state.crew.size():
				var c:Dictionary=state.crew[j]
				if c.job=="install" and _job_key(c.job,c.dest)==_job_key("install",dest):_interrupt(j)
			state.resume_jobs.erase(_job_key("install",dest))
			state.cabins[room].items.erase(item)
			state.parts+=int(modules[item.id].cost)
			_layout_changed();_set_goal()
			_notice("已取消施工并退回 %d 个零件。"%int(modules[item.id].cost))
			return true
		"remove":
			var item:=_get_item(room,int(payload.get("x",-1)),int(payload.get("y",-1)))
			if item.is_empty(): return _reject("这格没有可拆除的模块。")
			if _task_at("remove",room,item.x,item.y) or _task_at("install",room,item.x,item.y):
				return _reject("该模块正在施工。")
			if team_order:
				ix=_best_worker("remove",room,"",_approach(room,item))
				if ix<0:return _reject("目前没有能抵达拆除位置的船员。")
			return _assign(ix,"remove",{"room":room,"x":item.x,"y":item.y})
		"work":
			var job:String=payload.get("job","")
			for option in actions_for(room,-1 if team_order else ix):
				if option.id!=job: continue
				if not option.enabled: return _reject(option.hint)
				if job=="seal" or job=="unseal": return _door(room)
				if job=="evacuate": return _evacuate()
				if job.begins_with("finish_"):
					var parts:=job.split("_")
					if team_order:
						var item:=_get_item(room,int(parts[1]),int(parts[2]))
						ix=_best_worker("install",room,item.id,_approach(room,item))
						if ix<0:return _reject("目前没有能赶到工地、建造等级达标的船员。")
					return _assign(ix,"install",{"room":room,"x":int(parts[1]),"y":int(parts[2])})
				if team_order:
					ix=_best_worker(job,room)
					if ix<0:return _reject("目前没有可抵达的空闲船员，请等待当前任务完成。")
				return _begin_job(ix,room,job)
			return _reject("当前阶段或舱室无法执行这项工作。")
	return false

func _task_at(job:String,room:String,x:int,y:int) -> bool:
	for crew in state.crew:
		if crew.job==job and crew.dest.get("room","")==room and crew.dest.get("x",-20)==x and crew.dest.get("y",-20)==y: return true
	return false

func _door(room:String) -> bool:
	var cabin:Dictionary=state.cabins[room]
	if not cabin.door and _flag("isolated") and state.stage<4 and room=="cargo": return _reject("货舱仍有裂口，推进系统维修阶段可解除隔离。")
	cabin.door=not bool(cabin.door)
	_layout_changed()
	if not cabin.door:
		for i in state.crew.size():
			var c:Dictionary=state.crew[i]
			if c.dest.get("room","")==room and c.room!=room: _interrupt(i)
	if not cabin.door and cabin.leak:
		cabin.leak=false
		_set_flag("isolated")
		_set_flag("leak_resolved")
		_notice("老 K · 舱门封住了漏点。省下了抢修时间，货舱物资暂时无法取用。",true)
	else: _notice("%s舱门已%s。" % [_room_defs[room].name,"开启" if cabin.door else "关闭"])
	_set_goal()
	return true

func _evacuate() -> bool:
	# The one-way escape hatch never reconnects the leaking cargo compartment.
	for i in state.crew.size():
		var c:Dictionary=state.crew[i]
		if c.room!="cargo": continue
		_interrupt(i)
		c.wx=float(_global_cell("cargo",_door_cell("cargo").x,0).x)
		c.wy=3.0
		_position(c)
		c.energy=maxf(0.0,float(c.energy)-10.0)
	_notice("应急气闸已重新密封，货舱内船员已撤往走廊。")
	_set_goal()
	return true

func _begin_job(ix:int,room:String,job:String) -> bool:
	var needs_parts:int={"repair_water":1,"patch":1,"parts":2}.get(job,0)
	var dest:={"room":room}
	if job in ["heal","firstaid"]:
		var lowest:=100.0
		for j in state.crew.size():
			if j!=ix and float(state.crew[j].hp)<lowest and not Rescue.attending(self,j):
				lowest=state.crew[j].hp
				dest.patient=j
		if not dest.has("patient"): return false
		if job=="firstaid":
			if Rescue.attending(self,1):return _reject("已经有同伴在救治老周。")
			dest.patient=1
		var patient:Dictionary=state.crew[int(dest.patient)]
		if patient.hp<=0:
			dest.medical_room=room
			dest.room=patient.room
			dest.pickup=true
	var resume_key:=_job_key(job,dest)
	if state.resume_jobs.has(resume_key): needs_parts=0
	if state.parts<needs_parts: return _reject("零件不足，先去货舱拆解备用件。")
	var helper:=-1
	var diners:Array=[]
	if job=="meal":
		for j in state.crew.size():
			if j==ix: continue
			var fellow:Dictionary=state.crew[j]
			if fellow.hp<=0: return _reject("有船员倒地，打开「船员求救」安排急救。")
			if fellow.job!="" and not fellow.auto: return _reject("请等待其他船员完成手头的工作，再召集用餐。")
			if _route(fellow,room,_waypoints(room,job,dest))==null: return _reject("有船员无法抵达食堂，检查隔离舱门。")
			diners.append(j)
	if job in REQUIRED_CREW:
		for j in state.crew.size():
			var c:Dictionary=state.crew[j]
			if j!=ix and c.hp>0 and c.priority.repair and (c.job=="" or c.auto) and _route(c,room,_waypoints(room,job,dest))!=null:
				helper=j
				break
		if helper<0: return _reject("需要另一名可到场的空闲船员；请打开其「修理」工作开关。")
	if not _assign(ix,job,dest): return false
	state.parts-=needs_parts
	if helper>=0:
		_assign(helper,"assist",{"room":room,"lead":ix,"lead_job":job})
		state.crew[helper].helping=ix
	for j in diners:
		_assign(j,"assist",{"room":room,"lead":ix,"lead_job":"meal"})
		state.crew[j].helping=ix
	_notice("%s%s开始%s。" % [state.crew[ix].name,("、"+str(state.crew[helper].name)) if helper>=0 else "",JOBS[job][0]])
	_set_goal()
	return true

func _job_key(job:String,dest:Dictionary) -> String:
	return "%s:%s:%s:%s"%[job,dest.get("room",""),dest.get("x",""),dest.get("y","")]

func _assign(ix:int,job:String,dest:Dictionary,automatic:bool=false) -> bool:
	var crew:Dictionary=state.crew[ix]
	var build_seconds:=0.0
	if job=="install":
		var site:=_get_item(dest.room,dest.x,dest.y)
		if site.is_empty() or not site.installing:return _reject("工地已不存在。")
		var issue:=BuildRules.reason(crew,ix,site.id)
		if issue!="":return _reject(issue)
		build_seconds=BuildRules.seconds(site.id,BuildRules.level(crew,ix))
	if crew.hp<=0: return _reject("这名船员已倒地，打开「船员求救」安排急救。") if not automatic else false
	if crew.job=="remove": return _reject("拆除作业进行中，完成后可以改派。") if not automatic else false
	var points:Array
	if job=="assist": points=_waypoints(dest.room,dest.lead_job,dest)
	else: points=_waypoints(dest.room,job,dest)
	var path:Variant=_route(crew,dest.room,points,job=="move")
	if path==null: return _reject("通路受阻。请检查舱门以及模块周围的空格。") if not automatic else false
	_interrupt(ix)
	crew.job=job
	crew.task="移动" if job=="move" else ("协助"+str(JOBS[dest.lead_job][0]) if job=="assist" else JOBS[job][0])
	crew.dest=dest
	crew.route=path
	crew.blocked=false
	crew.revision=_layout_revision
	crew.auto=automatic
	crew.work=0.0
	crew.duration=1.0 if job in ["move","assist"] else float(JOBS[job][1])
	if job=="install":crew.duration=build_seconds
	var key:=_job_key(job,dest)
	if state.resume_jobs.has(key):
		var saved:Dictionary=state.resume_jobs[key]
		if job=="install" and saved.has("duration"):
			crew.work=float(saved.work)/maxf(0.1,float(saved.duration))*crew.duration
		else:crew.work=float(saved.work)*(0.5 if float(state.elapsed)-float(saved.at)>120.0 else 1.0)
		state.resume_jobs.erase(key)
	crew.progress=clampf(crew.work/crew.duration,0,1)
	return true

func _interrupt(ix:int) -> void:
	var c:Dictionary=state.crew[ix]
	if c.job in Rescue.MEDICAL_JOBS:
		var patient:int=c.dest.get("patient",-1)
		if patient>=0 and patient<state.crew.size() and state.crew[patient].hp<=0:
			state.crew[patient].erase("rescue_seen")
	if c.job=="assist":
		var lead:int=c.helping
		if lead>=0 and (state.crew[lead].job in REQUIRED_CREW or state.crew[lead].job=="meal"):
			_clear_job(ix)
			_interrupt(lead)
			return
	for j in state.crew.size():
		if state.crew[j].helping==ix: _clear_job(j)
	if c.job not in ["","assist","move","eat","rest","meal","cook","salvage","heal","firstaid","stabilize"]:
		state.resume_jobs[_job_key(c.job,c.dest)]={"work":c.work,"at":state.elapsed,"duration":c.duration}
	_clear_job(ix)

func _clear_job(ix:int) -> void:
	var c:Dictionary=state.crew[ix]
	c.job=""
	c.task="待命" if c.hp>0 else "倒地"
	c.route=[]
	c.dest={}
	c.progress=0.0
	c.work=0.0
	c.auto=false
	c.helping=-1

func step(delta:float) -> void:
	if state.status!="running" or state.paused or delta<=0: return
	if state.notice_pause>0:
		var waiting:=minf(delta,state.notice_pause)
		state.notice_pause-=waiting
		delta-=waiting
	var left:=delta*int(state.speed)
	# Limit simulation substeps so fast forwarding and restored frame stalls
	# still give walking, transitions and power arbitration the same order.
	while left>0.00001 and state.status=="running":
		var dt:=minf(left,0.25)
		left-=dt
		state.elapsed+=dt
		_power_tick(dt)
		var speeds:=Traffic.prepare_step(state.crew,_crew_step_allowed,true)
		for i in state.crew.size(): _crew_tick(i,dt,speeds[i])
		_environment(dt)
		_quarter+=dt
		if _quarter>=0.5:
			_quarter=0.0
			_story()
			_auto_jobs()
			_set_goal()

func _power_tick(dt:float) -> void:
	if not _flag("breaker"):
		state.online={"life":false,"hab":false,"drive":false}
		return
	if _electrical.is_empty(): _measure_electrical()
	var output:float=_electrical.output
	var hab_load:float=_electrical.hab
	for c in state.crew:
		if c.job=="cook" or c.job=="meal": hab_load+=1.5
	var drive_load:=4.0 if _in_progress("warmup") or _in_progress("pump") else 0.3
	var loads:={"life":_electrical.life,"hab":hab_load,"drive":drive_load}
	var total:=0.0
	var online:={}
	for key in ["life","hab","drive"]:
		var selected:float=float(state.buses[key])/100
		var bus_capacity:=maxf(output,6.0) if state.power>0.01 else output
		online[key]=selected>0 and selected*bus_capacity>=float(loads[key])
		if online[key]: total+=float(loads[key])
	if state.power<=0.01 or state.get("load_shed",false):
		state.load_shed=state.power<10 and total>output
		for key in ["drive","hab","life"]:
			if total<=output: break
			if online[key]:
				online[key]=false
				total-=float(loads[key])
				if state.online.get(key,false): _notice("老 K · 总负载过高，%s电路跳闸。请调节配电。" % {"life":"生命","hab":"生活","drive":"推进"}[key])
	state.online=online
	if _electrical.battery:
		state.power=clampf(float(state.power)+(output-total)*dt,0.0,100.0)
	else: state.power=0.0

func _measure_electrical() -> void:
	_electrical={"output":0.0,"battery":false,"life":0.0,"hab":0.5,"air_boost":1.0}
	for id in ROOM_IDS:
		var info:=room_info(id)
		var factor:float=info.factor
		if info.recipe=="life":
			_electrical.air_boost=maxf(_electrical.air_boost,1.0+0.2*factor)
		for item in state.cabins[id].items:
			if item.installing or item.broken: continue
			if item.id=="reactor":
				_electrical.output+=6.0*(1.0+(0.25*factor if info.recipe=="power" else 0.0))
			elif item.id=="battery": _electrical.battery=true
			elif BASE_LOAD.has(item.id):
				var cost:float=BASE_LOAD[item.id]
				if info.recipe=="storage": cost*=1.1
				if info.recipe=="life": cost*=1.0-0.1*factor
				_electrical[MODULE_BUS[item.id]]+=cost

func _crew_tick(ix:int,dt:float,passing_speed:float=1.0) -> void:
	var c:Dictionary=state.crew[ix]
	if c.hp<=0: return
	c.hunger=maxf(0.0,float(c.hunger)-dt*0.1)
	c.energy=maxf(0.0,float(c.energy)-dt/15.0)
	var oxygen:float=state.oxygen if c.room=="hall" else state.cabins[c.room].oxygen
	var reserve:=float(c.get("reserve_air",0.0))
	if reserve>0:c.reserve_air=maxf(0.0,reserve-dt)
	if oxygen<=0.25 and reserve<dt: _damage(ix,5.0*(dt-reserve))
	if c.hunger<=0: _damage(ix,0.2*dt)
	if c.hp<=0 or c.job=="": return
	var room:String=c.dest.room
	if c.get("revision",-1)!=_layout_revision:
		var points:=_waypoints(room,c.dest.lead_job if c.job=="assist" else c.job,c.dest)
		var path:Variant=_route(c,room,points,c.job=="move")
		c.revision=_layout_revision
		c.blocked=path==null
		if c.blocked and c.job in Rescue.MEDICAL_JOBS:
			state.crew[int(c.dest.patient)].erase("rescue_seen")
		if path!=null: c.route=path
	if c.get("blocked",false): return
	var rate:float=(2.5 if ix==2 else 2.0)*(0.5 if c.energy<=0 else 1.0)
	var distance:=rate*dt*passing_speed
	while distance>0 and not c.route.is_empty():
		var p:Array=c.route[0]
		var target:=Vector2(float(p[0]),float(p[1]))
		var old:=Vector2(c.wx,c.wy)
		var remaining:=old.distance_to(target)
		var pos:=old.move_toward(target,distance)
		var reached:=remaining<=distance+0.00001
		if reached:pos=target
		c.wx=pos.x
		c.wy=pos.y
		_position(c)
		if c.dest.get("carrying",false):
			var patient:Dictionary=state.crew[int(c.dest.patient)]
			patient.wx=c.wx
			patient.wy=c.wy
			_position(patient)
		distance-=remaining
		if reached:c.route.pop_front()
	if not c.route.is_empty(): return
	if c.dest.get("pickup",false):
		c.dest.pickup=false
		c.dest.carrying=true
		c.dest.room=c.dest.medical_room
		c.revision=-1
		c.task="转运伤员到医疗室"
		return
	if c.job=="move":
		_clear_job(ix)
		return
	if c.job=="assist":
		if c.helping>=0: c.progress=state.crew[c.helping].progress
		return
	if c.job in REQUIRED_CREW or c.job=="meal":
		var present:=0
		for other in state.crew:
			if other.helping==ix and other.route.is_empty() and not other.get("blocked",false) and other.hp>0:
				present+=1
		if present<(2 if c.job=="meal" else 1): return
	if c.job in ["warmup","pump","test_engine"] and not state.online.drive: return
	if c.job in ["cook","meal","eat"] and not _room_power(room,"galley"): return
	var multiplier:=0.5 if c.energy<=0 else 1.0
	if ix==0 and c.job in ["repair_water","repair_engine","patch","test_engine","vent"]: multiplier*=1.4
	if ix==1 and c.job=="cook": multiplier*=1.3
	if ix==2 and c.job=="calibrate": multiplier*=1.5
	if c.job in ["cook","calibrate","heal","rest"]:
		var rec:String={"cook":"galley","calibrate":"bridge","heal":"med","rest":"bunks"}[c.job]
		if _room_for(rec)==room:
			multiplier*=1.0+float(RECIPES[rec][3])*float(room_info(room).factor)/100.0
	if c.job not in REQUIRED_CREW and c.job!="meal":
		for other in state.crew:
			if other.helping==ix and other.route.is_empty() and not other.get("blocked",false):
				multiplier*=1.5
				break
	c.work+=dt*multiplier
	c.progress=clampf(c.work/c.duration,0,1)
	if c.job=="warmup": state.warmup=100.0*c.progress
	if c.job=="pump": state.fuel=maxf(state.fuel,40.0+60.0*c.progress)
	if c.work>=c.duration: _finish(ix)

func _damage(ix:int,hp:float) -> void:
	var c:Dictionary=state.crew[ix]
	if c.hp<=0: return
	if hp>=INJURY_THRESHOLD and not c.get("damaged",false):
		c.damaged=true
		state.injuries+=1
	c.hp=maxf(0.0,float(c.hp)-hp)
	if c.hp<=0:
		_interrupt(ix)
		c.task="倒地"
		c.erase("rescue_seen")
		_notice("%s 已倒地。打开「船员求救」可立即派同伴施救。" % c.name,true)

func downed_crew() -> Array:
	return Rescue.patients(self)

func _finish(ix:int) -> void:
	var c:Dictionary=state.crew[ix]
	var job:String=c.job
	var dest:Dictionary=c.dest
	var room:String=dest.room
	var note:=""
	match job:
		"install":
			var item:=_get_item(room,int(dest.x),int(dest.y))
			if not item.is_empty():
				item.installing=false
				BuildRules.award(c,ix)
				_layout_changed()
				var info:=room_info(room)
				note="%s安装完成 · %s，%s。" % [modules[item.id].name,info.name,info.bonus]
		"remove":
			var item:=_get_item(room,int(dest.x),int(dest.y))
			if not item.is_empty():
				state.cabins[room].items.erase(item)
				_layout_changed()
				var refund:=ceili(float(modules[item.id].cost)*0.5)
				state.parts=mini(10,int(state.parts)+refund)
				note="已拆除%s，返还 %d 个零件。" % [modules[item.id].name,refund]
		"salvage":
			var count:=4 if room_info(room).recipe=="cargo" else 3
			state.parts=mini(10,int(state.parts)+count)
			note="拆解完成，回收 %d 个零件。" % count
		"start":
			_set_flag("start")
			note="老 K · 反应堆转起来了！短路保护触发，回到配电盘重新合闸。"
		"breaker":
			_set_flag("breaker")
			_power_tick(0)
			note="供电恢复。走廊的灯一盏接一盏亮起。"
		"repair_water":
			for item in state.cabins[room].items:
				if item.id=="recycler": item.broken=false
			_set_flag(job)
			_layout_changed()
			note="水循环已修复，配齐生命维持模块后即可供氧。"
		"patch":
			state.cabins[room].leak=false
			_set_flag("leak_resolved")
			state.parts=mini(10,int(state.parts)+2)
			c.energy=maxf(0.0,c.energy-15.0)
			note="裂口已封住，从舱壁夹层回收了 2 个零件。"
		"cook":
			state.food=mini(12,int(state.food)+1)
			_set_flag("first_meal_ready")
			note="热腾腾的口粮已出锅。"
		"meal":
			var served:=0
			for person in state.crew:
				if person.hp>0 and state.food>0:
					state.food-=1
					person.hunger=minf(100.0,person.hunger+55.0)
					served+=1
			_set_flag("meal",served==3)
			note="轮班用餐结束，%d 名船员恢复饱食。" % served
		"eat":
			if state.food>0:
				state.food-=1
				c.hunger=minf(100.0,c.hunger+55.0)
		"rest": c.energy=minf(100.0,c.energy+55.0)
		"stabilize":
			var patient_index:=int(dest.patient)
			Rescue.restore_vitals(self,patient_index,60.0 if ix==1 else 40.0)
			note="%s 已恢复行动，随身氧瓶还能供氧 35 秒。"%state.crew[patient_index].name
		"heal","firstaid":
			var patient:Dictionary=state.crew[int(dest.patient)]
			patient.hp=80.0 if job=="heal" else 40.0
			patient.hunger=maxf(35.0,patient.hunger)
			patient.energy=maxf(35.0,patient.energy)
			patient.fainted=false
			patient.damaged=false
			_interrupt(int(dest.patient))
			var bedcell:=_global_cell(room,_door_cell(room).x,_door_cell(room).y)
			patient.wx=bedcell.x
			patient.wy=bedcell.y
			_position(patient)
			note="%s 已转运至医疗室并恢复行动。" % patient.name
		"fuel_can":
			_set_flag(job)
			state.fuel=40.0
			note="已接入备用燃料罐。燃料 40%，可用罐体接头修复输送泵。"
		"repair_pump":
			_set_flag(job)
			note="燃料泵通过测试，主储罐已接通。"
		"pump":
			_set_flag(job)
			state.fuel=100.0
			note="燃料已满，可以前往驾驶舱点火。"
		"ignite":
			if _launch_ready(): _end(true)
			else: note="点火中断，先恢复目标房间与燃料供应。"
		_:
			_set_flag(job)
			var lines:={"diagnose":"主引擎诊断完成。去货舱领取 2 个备件。","parts":"备件已送到维修台，可更换引擎组件。","repair_engine":"新组件就位，进行通电测试。","test_engine":"推进器有响应。冷却回路堵塞，需要双人泄压。","vent":"泄压完成，校准导航后可以开始预热。","calibrate":"导航校准完成，跃迁坐标已锁定。","warmup":"引擎预热完成。"}
			note=lines.get(job,"作业完成。")
	for j in state.crew.size():
		if state.crew[j].helping==ix: _clear_job(j)
	_clear_job(ix)
	if note!="": _notice(note)
	_story()
	_set_goal()

func _environment(dt:float) -> void:
	var lifesupport:=_room_for("life")
	var oxygenated:bool=lifesupport!="" and state.online.life
	var avg:float=state.oxygen
	var sum:=0.0
	for id in ROOM_IDS:
		var cabin:Dictionary=state.cabins[id]
		var change:=0.0
		if cabin.door:
			# Ventilation and an open hatch equalise pressure with the ship.
			change+=(avg-float(cabin.oxygen))*0.01
		if oxygenated and (id==lifesupport or cabin.door):
			change+=20.0/60.0*(float(_electrical.get("air_boost",1.0)) if id==lifesupport else 1.0)
		for crew in state.crew:
			if crew.room==id and crew.hp>0: change-=8.0/60.0
		if cabin.leak or (not cabin.door and id=="cargo" and _flag("isolated") and state.stage<4):
			change-=30.0/60.0
		cabin.oxygen=clampf(float(cabin.oxygen)+dt*change,0,100)
		sum+=float(cabin.oxygen)
	state.oxygen=sum/8.0
	state.airless_for=(float(state.airless_for)+dt) if state.oxygen<0.25 else 0.0
	if state.event_in>=0 and not _flag("meteor"):
		state.event_in-=dt
		if state.event_in<=0:
			_set_flag("meteor")
			state.cabins.cargo.door=true
			state.cabins.cargo.leak=true
			_layout_changed()
			_notice("微陨石击穿货舱！派人补漏，或立即关门隔离。",true)
			_set_goal()

func _auto_jobs() -> void:
	for i in state.crew.size():
		var c:Dictionary=state.crew[i]
		if c.hp<=0: continue
		if c.hunger<10 and not c.fainted and not _flag("hypoglycemia") and randf()<0.12:
			_set_flag("hypoglycemia")
			c.fainted=true
			_damage(i,100.0)
			continue
		if c.job!="": continue
		var galley:=_room_for("galley")
		if c.priority.life and c.hunger<25 and state.food>0 and galley!="" and state.online.hab:
			_assign(i,"eat",{"room":galley},true)
		elif c.priority.life and c.energy<20 and _room_for("bunks")!="":
			_assign(i,"rest",{"room":_room_for("bunks")},true)
		else:
			_help_with_orders(i)
	_chapter_duties()
	if state.stage>=1 and state.elapsed>=state.false_alarm_at:
		state.false_alarm_at=state.elapsed+float(randi_range(300,390))
		_notice("老 K · 警告，侦测到不明物体……是老周的锅。解除警报。",true)

func _chapter_duties() -> void:
	if state.stage<1:return
	var job:=""
	var room:=""
	match str(state.duty):
		"engineering":
			if state.parts>=6 or not state.cabins.cargo.door:return
			job="salvage"
			room="cargo"
		"logistics":
			room=_room_for("galley")
			if room=="" or state.stage<2 or state.food>=6 or not _room_power(room,"galley"):return
			job="cook"
		"maintenance":
			if state.stage<2 or _flag("repair_water") or not state.cabins.life.door:return
			if state.parts<1 and not state.resume_jobs.has(_job_key("repair_water",{"room":"life"})):return
			job="repair_water"
			room="life"
		_:return
	if _in_progress(job):return
	var worker:=_best_worker(job,room,"",[],true)
	if worker<0:return
	if job=="repair_water":_begin_job(worker,room,job)
	else:_assign(worker,job,{"room":room},true)

func _help_with_orders(ix:int) -> void:
	var helper:Dictionary=state.crew[ix]
	for j in state.crew.size():
		var lead:Dictionary=state.crew[j]
		if lead.job not in ["salvage","parts","patch","repair_engine","repair_water","cook"]: continue
		if not helper.priority.get(JOBS[lead.job][2],false): continue
		if state.crew.any(func(c): return c.helping==j): continue
		if _assign(ix,"assist",{"room":lead.dest.room,"lead":j,"lead_job":lead.job},true):
			helper.helping=j
			return

func _advance(stage:int) -> void:
	state.stage=stage
	var lines:={1:"S1 通电 · 把反应堆靠近电池组安装在同一舱室。",2:"S2 呼吸 · 生命维持已离线，检查氧气装置和损坏的水循环。",3:"S3 吃饭 · 厨房和餐桌配成食堂，安排全员用餐。",4:"S4 引擎 · 推进舱压力异常，先在动力舱诊断主引擎。",5:"S5 起飞 · 货舱的燃料罐可回收 40%，其余从主储罐泵入。"}
	if stage==2:
		for id in ROOM_IDS: state.cabins[id].oxygen=minf(state.cabins[id].oxygen,67.0)
		state.oxygen=67.0
	if stage==4 and _flag("isolated"):
		state.cabins.cargo.door=true
		_layout_changed()
	if lines.has(stage): _notice(lines[stage],true)
	_set_goal()
	_checkpoint=state.duplicate(true)
	_store(checkpoint_path,_checkpoint)
	save_game()

func _story() -> void:
	if state.status!="running": return
	var live:=0
	for c in state.crew:
		if c.hp>0: live+=1
	if live==0 or state.airless_for>=60:
		_end(false)
		return
	match int(state.stage):
		1:
			if _flag("breaker") and _room_for("power")!="": _advance(2)
		2:
			if _room_for("life")!="" and state.online.life and state.event_in<0 and not _flag("meteor"):
				state.event_in=60.0
				_notice("老 K · 生命维持正常。留意仪表，等待全船压力稳定。")
			if _flag("leak_resolved") and state.oxygen>=80 and _room_for("life")!="": _advance(3)
		3:
			if _flag("meal") and _room_for("galley")!="":
				var fed:=true
				for c in state.crew:
					if c.hunger<=50: fed=false
				if fed: _advance(4)
		4:
			if _flag("warmup") and _flag("calibrate"): _advance(5)

func _launch_ready() -> bool:
	if state.stage!=5 or state.fuel<99.99 or not _flag("warmup"): return false
	if not downed_crew().is_empty():return false
	for recipe in ["power","life","galley","bridge"]:
		var room:=_room_for(recipe)
		if room=="" or not _room_power(room,recipe): return false
	return bool(state.online.drive)

func _end(won:bool) -> void:
	state.status="won" if won else "lost"
	state.paused=false
	state.grade=("S" if state.injuries==0 and state.elapsed<=720 else ("A" if state.injuries<=1 else "B")) if won else "—"
	var report:="老 K · 航线已确认。我们回家。"
	if not won:
		report="全员倒地，已无人可以施救。选择「从本阶段重试」返回阶段起点。" if downed_crew().size()==state.crew.size() else "生命维持中断，可从本阶段的自动存档重试。"
	_notice(report,true)
	state.target_room=""
	state.objective="点火成功" if won else "救援中断"
	state.brief="飞船脱离了碎石带。" if won else "检查舱门、氧气和船员的健康状况。"
	save_game()

func _goal(room:String,title:String,brief:String,guide_action:String="") -> void:
	state.target_room=room
	state.guide_action=guide_action
	state.objective=title
	state.brief=brief

func _set_goal() -> void:
	if state.status!="running": return
	match int(state.stage):
		0: _goal("power","检查动力舱","进入动力舱，查看配电设备。","inspect")
		1:
			var engine:=_room_for("power","power")
			if _room_for("power")=="": _build_goal("power","reactor","部署反应堆","保留舱门通道，将 2×2 反应堆放在电池组所在舱室。")
			elif not _flag("start"): _goal(engine,"启动反应堆","选择「启动反应堆」，由两名船员协作。","start")
			else: _goal(engine,"重新合闸","短路保护已触发。点击「重合电闸」，点亮全船。","breaker")
		2:
			var life:=_room_for("life","life")
			if not _flag("repair_water") and state.cabins.life.items.any(func(i): return i.id=="recycler" and i.broken):
				if state.parts<1 and not _in_progress("repair_water"): _goal("cargo","收集维修零件","进入货舱拆解备用件，再返回生命维持舱。","salvage")
				else: _goal("life","修复水循环","在生命维持舱下达维修任务，船员会带上零件更换滤芯。","repair_water")
			elif _room_for("life")=="": _build_goal("life","oxygen","恢复生命维持","将生命维持机与可用的水循环装入同一个舱室。")
			elif not state.online.life: _goal("power","恢复生命供电","在配电盘调高生命总线，检查反应堆与电池组。","bus")
			elif not _flag("meteor"): _goal(life,"等待舱压恢复","观察氧气仪表；可趁此去货舱储备零件。","oxygen")
			elif not _flag("leak_resolved"): _goal("cargo","处置微陨石破口","派人修补舱壁，或关门隔离货舱。","patch")
			else: _goal(life,"恢复全船氧气","保持生命总线供电，氧气恢复至 80% 后继续。","oxygen")
		3:
			if _room_for("galley")=="": _build_goal("galley","kitchen","建立食堂","在餐桌所在舱室放置厨房，完成食堂配方。")
			elif _flag("isolated") and state.crew.any(func(c): return c.room=="cargo"): _goal("cargo","撤出受困船员","使用货舱的应急气闸撤出船员，再召集全员用餐。","evacuate")
			elif state.food<3 or not _flag("first_meal_ready"): _goal(_room_for("galley"),"烹饪第一餐","在食堂下达烹饪任务，为全员准备至少 3 份口粮。","cook")
			else: _goal(_room_for("galley"),"安排全员用餐","保持生活总线供电，安排全员用餐，使三人饱食超过 50。","meal")
		4:
			if not _flag("diagnose"): _goal("power","诊断主引擎","检查故障模块，确定所需备件。","diagnose")
			elif not _flag("parts"): _goal("cargo","领取引擎备件","在货舱领取 2 个零件。不足时先拆解备用件。","parts")
			elif not _flag("repair_engine"): _goal("power","更换引擎组件","在动力舱下达更换任务，船员会安装已领取的备件。","repair_engine")
			elif not _flag("test_engine"): _goal("power","引擎通电测试","为推进总线供电，然后测试新组件。","test_engine")
			elif not _flag("vent"): _goal("power","双人疏通冷却回路","在动力舱执行双人泄压，保持搭档空闲。","vent")
			elif _room_for("bridge")=="": _build_goal("bridge","nav","部署导航台","将 2×3 导航台放在控制台旁的空位。")
			elif not _flag("calibrate"): _goal(_room_for("bridge"),"校准导航","在驾驶舱下达校准任务，领航员可加快进度。","calibrate")
			else: _goal("power","预热主引擎","保持推进供电 60 秒；跳闸时可调低生活总线。","warmup")
		5:
			if not _flag("fuel_can"): _goal("cargo","回收备用燃料","货舱中还存放着一罐燃料。","fuel_can")
			elif not _flag("repair_pump"): _goal("cargo","修复燃料泵","用备用罐接头修复输送泵，接通主储罐。","repair_pump")
			elif not _flag("pump"): _goal("cargo","泵入主储罐燃料","保持推进总线供电，从主储罐泵入余下 60%。","pump")
			elif not _launch_ready(): _goal("power","检查起飞条件","恢复机房、生命维持舱、食堂、驾驶舱及三条总线供电。","bus")
			else: _goal(_room_for("bridge","bridge"),"点火起飞","燃料与导航就绪，前往驾驶舱点火。","ignite")

func _build_goal(room:String,module:String,title:String,brief:String) -> void:
	for item in state.cabins[room].items:
		if item.id!=module or not item.installing:continue
		if _task_at("install",room,item.x,item.y):
			_goal(room,title,"施工已排入船员日程，到场后开始安装。","install/"+module)
		else:
			_goal(room,"继续安装"+str(modules[module].name),"材料已备齐。点击「继续安装」，由建造 Lv.%d 以上的船员接手。"%BuildRules.required(module),"install/"+module)
		return
	if state.parts<int(modules[module].cost) and state.cabins.cargo.door:
		_goal("cargo","补充部署零件","货舱可拆解备用件，补充零件后返回"+str(_room_defs[room].name)+"。","salvage")
	elif state.parts<int(modules[module].cost):
		_goal("bunks","回收闲置模块","货舱暂时封闭。拆除暂时用不到的床或其他模块，回收部署零件。","remove")
	else: _goal(room,title,brief,"install/"+module)

func _store(path:String,snapshot:Dictionary) -> bool:
	var file:=FileAccess.open(path+".tmp",FileAccess.WRITE)
	if file==null: return false
	var serialized := JSON.stringify(snapshot)
	file.store_string(serialized)
	file.flush()
	if file.get_error()!=OK:
		file.close()
		return false
	file.close()
	var target:=ProjectSettings.globalize_path(path)
	var tmp:=target+".tmp"
	var previous:=target+".bak"
	if FileAccess.file_exists(path):
		if FileAccess.file_exists(path+".bak") and DirAccess.remove_absolute(previous)!=OK: return false
		if DirAccess.rename_absolute(target,previous)!=OK: return false
	if DirAccess.rename_absolute(tmp,target)==OK:
		if Activity.file != null:
			Activity.event("save.written", {"slot":path.get_file(), "sha256":serialized.sha256_text()})
		return true
	if FileAccess.file_exists(path+".bak"): DirAccess.rename_absolute(previous,target)
	return false

func _read(path:String) -> Dictionary:
	for suffix in ["",".bak"]:
		var file:=FileAccess.open(path+suffix,FileAccess.READ)
		if file==null or file.get_length()>4000000: continue
		var serialized := file.get_as_text()
		var value:Variant=JSON.parse_string(serialized)
		if value is Dictionary and _valid_save(value):
			if Activity.file != null:
				Activity.event("save.read", {"slot":(path + suffix).get_file(), "sha256":serialized.sha256_text()})
			return value
	return {}

func _valid_save(data:Dictionary) -> bool:
	if int(data.get("version",0))!=VERSION: return false
	if not Duties.DIRECTIONS.has(data.get("duty","balanced")):return false
	for key in ["crew","log"]:
		if not data.get(key) is Array: return false
	for key in ["cabins","flags","buses","online","resume_jobs"]:
		if not data.get(key) is Dictionary: return false
	for key in ["stage","oxygen","elapsed","speed","parts","food","fuel","power","selected","airless_for","event_in","false_alarm_at","injuries","notice_pause","warmup"]:
		if not _is_number(data.get(key)): return false
	if not data.has_all(["message","paused","objective","brief","target_room","grade"]): return false
	if data.get("status","") not in ["running","won","lost"]: return false
	if int(data.stage)<0 or int(data.stage)>5 or int(data.selected)<0 or int(data.selected)>2: return false
	if not data.cabins.has_all(ROOM_IDS) or data.crew.size()!=3: return false
	for bus in ["life","hab","drive"]:
		if not _is_number(data.buses.get(bus)) or not data.online.has(bus): return false
	for id in ROOM_IDS:
		var cab:Variant=data.cabins[id]
		if not cab is Dictionary or not cab.has_all(["door","oxygen","leak","items"]) or not cab.items is Array: return false
		if not _is_number(cab.oxygen): return false
		for item in cab.items:
			if not item is Dictionary or not item.has_all(["id","x","y","broken","installing"]): return false
			if not modules.has(item.id) or not _is_number(item.x) or not _is_number(item.y): return false
	for c in data.crew:
		if not c is Dictionary or not c.has_all(["name","role","task","job","room","auto","fainted"]): return false
		if c.has("build_xp") and (not _is_number(c.build_xp) or c.build_xp<0 or c.build_xp>12 or int(c.build_xp)!=c.build_xp):return false
		if c.room!="hall" and c.room not in ROOM_IDS: return false
		if not c.get("priority") is Dictionary or not c.priority.has_all(["repair","life","haul"]): return false
		if not c.get("dest") is Dictionary or not c.get("route") is Array: return false
		for key in ["hp","hunger","energy","x","y","wx","wy","progress","work","duration","helping"]:
			if not _is_number(c.get(key)): return false
		if c.job!="" and c.job!="move" and c.job!="assist" and not JOBS.has(c.job): return false
		if c.job!="" and c.dest.get("room","") not in ROOM_IDS and c.dest.get("room","")!="hall": return false
		if c.job=="assist" and (not JOBS.has(c.dest.get("lead_job","")) or c.helping<0 or c.helping>=3): return false
		if c.job in ["install","remove","move"] and not c.dest.has_all(["x","y"]): return false
		if c.job in Rescue.MEDICAL_JOBS and (not _is_number(c.dest.get("patient")) or c.dest.patient<0 or c.dest.patient>=3 or int(c.dest.patient)!=c.dest.patient): return false
		if not _is_number(c.get("reserve_air",0.0)) or float(c.get("reserve_air",0.0))<0:return false
	return true

func _is_number(value:Variant) -> bool:
	return (typeof(value)==TYPE_FLOAT or typeof(value)==TYPE_INT) and is_finite(float(value))

func has_save() -> bool:
	return FileAccess.file_exists(save_path) or FileAccess.file_exists(save_path+".bak")

func load_backup_game() -> bool:
	var snapshot:=_read(save_path+".bak")
	if snapshot.is_empty():return false
	_restore(snapshot)
	return true

func save_game() -> bool:
	if state.stage==0 and not _checkpoint.is_empty(): _store(checkpoint_path,_checkpoint)
	var ok := _store(save_path,state)
	if not ok:Activity.event("save.failed", {"slot":save_path.get_file()})
	return ok

func _restore(source:Dictionary) -> void:
	state=source.duplicate(true)
	state["duty"]=state.get("duty","balanced")
	_layout_changed()
	for i in state.crew.size():state.crew[i].build_xp=BuildRules.xp(state.crew[i],i)
	for c in state.crew:
		c.revision=-1
		c.blocked=false
	_quarter=0
	_set_goal()

func load_game() -> bool:
	var snapshot:=_read(save_path)
	if snapshot.is_empty(): return false
	_checkpoint=_read(checkpoint_path)
	if _checkpoint.is_empty(): _checkpoint=snapshot.duplicate(true)
	_restore(snapshot)
	return true

func retry_stage() -> bool:
	if _checkpoint.is_empty(): _checkpoint=_read(checkpoint_path)
	if _checkpoint.is_empty(): return false
	_restore(_checkpoint)
	# Older saves may only have the failed snapshot as their fallback checkpoint.
	if state.status=="lost" or downed_crew().size()==state.crew.size() or state.airless_for>=60.0:
		state.status="running"
		state.airless_for=0.0
		state.oxygen=maxf(45.0,state.oxygen)
		for cabin in state.cabins.values():cabin.oxygen=maxf(45.0,cabin.oxygen)
		for i in state.crew.size():
			_interrupt(i)
			if state.crew[i].hp<=0:Rescue.restore_vitals(self,i,40.0)
		_set_goal()
	state.paused=false
	_notice("已恢复到%s阶段开始时的状态。" % STAGES[int(state.stage)])
	return save_game()
