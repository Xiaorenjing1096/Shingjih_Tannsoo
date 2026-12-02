extends RefCounted

const Duties = preload("res://scripts/ship_duties.gd")
const Trace = preload("res://scripts/dev_activity.gd")
const Layout = preload("res://scripts/ship_blueprint.gd")
const SPECS := {
	"low-fuel":{"title":"主油箱燃料偏低","module":"reactor","room":"机房","required":2,"duration":18.0},
	"oxygen-filter":{"title":"供氧滤芯堵塞","module":"oxygen","room":"生命维持舱","required":1,"duration":12.0}
}
const FUEL_WARNING := 35.0
const FILTER_SERVICE := 720.0

static func start(ship:Dictionary) -> void:
	if ship.get("shipboard_work",false) and ship.has("work_orders"):return
	ship.shipboard_work=true
	ship.reserve_fuel=25.0
	ship.fuel=30.0
	ship.spare_filters=1
	ship.food_consumed=0
	ship.food_produced=0
	ship.filter_dirty=true
	ship.filter_age=0.0
	ship.oxygen=88.0
	ship.air_output=float(ship.get("air_output",0.0))*0.45
	for room in ship.rooms:
		room.oxygen=88.0
		room.air_output=float(room.get("air_output",0.0))*0.45
	ship.work_orders={}
	ship.hauls={}
	for id in SPECS:
		ship.work_orders[id]={"assigned":[],"work":0.0,"result":"","instance_id":""}

static func new_instance_id() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()

static func valid_instance_id(value:Variant) -> bool:
	return value is String and value.length()==32 and value.is_valid_hex_number(false)

static func readings(ship:Dictionary,id:String) -> Dictionary:
	if id=="low-fuel":
		return {"fuel":float(ship.fuel),"reserve_fuel":float(ship.reserve_fuel)}
	return {"spare_filters":int(ship.spare_filters),"filter_dirty":ship.filter_dirty,"oxygen":float(ship.oxygen),"air_output":float(ship.air_output)}

static func valid(s:Dictionary) -> bool:
	if not s.get("shipboard_work",false) is bool:return false
	if not s.get("shipboard_work",false):return not s.has("work_orders") and not s.has("hauls")
	if not s.get("filter_dirty") is bool or not s.get("work_orders") is Dictionary:return false
	if not Layout.integer(s.get("spare_filters"),0,2147483647) or not number(s.get("reserve_fuel"),100.0) or not number(s.get("filter_age"),FILTER_SERVICE):return false
	if not s.get("hauls") is Dictionary or s.work_orders.size()!=SPECS.size():return false
	if not Layout.integer(s.get("food_consumed"),0,2147483647) or not Layout.integer(s.get("food_produced"),0,2147483647):return false
	var people:={}
	for id in SPECS:
		var r:Variant=s.work_orders.get(id)
		if not r is Dictionary or not r.get("assigned") is Array or not r.get("result") is String or not number(r.get("work"),SPECS[id].duration):return false
		if not r.assigned.is_empty() and r.assigned.size()!=SPECS[id].required:return false
		if (not r.assigned.is_empty() or r.get("instance_id","")!="") and not valid_instance_id(r.get("instance_id")):return false
		if r.assigned.is_empty() and r.work!=0:return false
		var station_uid:=-1
		for i in r.assigned:
			if not Layout.integer(i,0,2) or people.has(int(i)) or int(i) in s.get("away_team",[]):return false
			var c:Dictionary=s.crew[int(i)]
			if c.job!="ship_work" or c.target.get("issue")!=id or c.has("care"):return false
			if not Layout.integer(c.target.get("uid"),1,2147483647):return false
			if station_uid!=-1 and station_uid!=int(c.target.uid):return false
			station_uid=int(c.target.uid)
			people[int(i)]=true
		if station_uid!=-1 and not s.modules.any(func(m):return int(m.uid)==station_uid and m.id==SPECS[id].module and not m.has("site")):return false
	for key in s.hauls:
		var h:Variant=s.hauls[key]
		if not h is Dictionary or not Layout.integer(h.get("uid"),1,2147483647) or key!=str(int(h.uid)):return false
		if not valid_instance_id(h.get("instance_id")):return false
		if not Layout.integer(h.get("x"),-40,66) or not Layout.integer(h.get("y"),-28,38) or not Layout.integer(h.get("rot"),0,3):return false
		if not Layout.integer(h.get("builder"),-1,2) or h.get("leg") not in ["queue","pickup","carry"]:return false
		if not number(h.get("work"),30) or not number(h.get("seconds"),30) or h.seconds<=0 or h.work>h.seconds:return false
		if not s.modules.any(func(m):return int(m.uid)==int(h.uid) and not m.has("site")):return false
		if h.leg=="queue":
			if h.builder!=-1 or h.work!=0:return false
		else:
			if h.builder<0 or people.has(int(h.builder)) or int(h.builder) in s.get("away_team",[]) or s.crew[int(h.builder)].job!="haul" or int(s.crew[int(h.builder)].target.get("uid",-1))!=int(h.uid):return false
			people[int(h.builder)]=true
	for i in s.crew.size():
		if s.crew[i].job in ["ship_work","haul"] and not people.has(i):return false
	return true

static func number(v:Variant,limit:float) -> bool:
	return typeof(v) in [TYPE_FLOAT,TYPE_INT] and is_finite(float(v)) and v>=0 and v<=limit

static func active(s:Dictionary,id:String) -> bool:
	return s.fuel<=FUEL_WARNING if id=="low-fuel" else s.filter_dirty

static func station(model,id:String) -> Dictionary:
	var r:Dictionary=model.data.work_orders[id]
	if not r.assigned.is_empty():
		var uid:=int(model.data.crew[int(r.assigned[0])].target.get("uid",-1))
		var index:int=model._module_index(uid,model.data.modules)
		return model.data.modules[index] if index>=0 else {}
	var fallback:Dictionary={}
	for m in model.data.modules:
		if m.id!=SPECS[id].module or m.has("site"):continue
		if not m.broken and not model.data.hauls.has(str(int(m.uid))):return m
		fallback=m
	return fallback

static func material_reason(s:Dictionary,id:String) -> String:
	if id=="low-fuel" and s.reserve_fuel<=0:return "备用舱已空。查看航行计划，缩短航程或补充燃料。"
	if id=="oxygen-filter" and s.spare_filters<1:return "缺少备用滤芯。用 1 零件和 1 生物纤维制作新滤芯。"
	return ""

static func crew_rows(model,m:Dictionary) -> Array:
	var result:Array=[]
	for i in model.data.crew.size():
		var c:Dictionary=model.data.crew[i]
		var reason:=""
		if model.is_away(i):reason="地表出勤"
		elif c.has("care") or c.hp<=0:reason="治疗中"
		elif c.job!="" or not c.path.is_empty():reason=c.task
		elif not Duties.can_mobilize(model.data,i):reason="已接施工任务"
		elif not m.is_empty() and not model.can_reach_workstation(i,m):reason="舱门关闭或通道不通"
		result.append({"index":i,"name":c.name,"role":c.role,"available":reason=="","reason":reason})
	return result

static func describe(model,id:String) -> Dictionary:
	var s:Dictionary=model.data
	if not s.get("shipboard_work",false) or not SPECS.has(id):return {}
	var spec:Dictionary=SPECS[id]
	var r:Dictionary=s.work_orders[id]
	var m:=station(model,id)
	var origin:Dictionary=s.origins.get("power" if id=="low-fuel" else "life",{})
	var pos:=Vector2i(int(m.get("x",origin.get("x",0))),int(m.get("y",origin.get("y",0))))
	var crew:=crew_rows(model,m)
	var blocked:=material_reason(s,id)
	if blocked=="" and m.is_empty():blocked="缺少作业设备，请先安装"+("反应堆。" if id=="low-fuel" else "生命维持机。")
	elif blocked=="" and s.hauls.has(str(int(m.uid))):blocked="作业设备正在搬运，请等设备固定后派员。"
	elif blocked=="" and m.broken:blocked="作业设备已损坏。待船员完成维修后可派员。"
	var state:="open" if active(s,id) else "done"
	if state=="done":blocked=""
	if not r.assigned.is_empty():
		state="working" if on_site(model,r,m) else "walking"
	if state=="open" and blocked=="":
		var avail:=crew.filter(func(c):return c.available).size()
		if avail<int(spec.required):
			var remedy:="打开舱门或留出可通行的操作位。" if crew.any(func(c):return c.reason=="舱门关闭或通道不通") else "可等待忙碌船员归队。"
			blocked="需 %d 人，可到岗 %d 人，还缺 %d 人。%s"%[spec.required,avail,int(spec.required)-avail,remedy]
	var fuel:=id=="low-fuel"
	var amount:=minf(25.0,float(s.reserve_fuel))
	var cabin:Dictionary=model.room_at(pos.x,pos.y)
	var home:Dictionary=model.room_at(int(origin.get("x",0)),int(origin.get("y",0)))
	var room:String=spec.room if home.get("index")==cabin.get("index") else str(cabin.get("name",spec.room))
	return {"id":id,"title":spec.title,"room":room,"cell":pos,"required":spec.required,"duration":spec.duration,
		"remaining":maxf(0.0,spec.duration-float(r.work)) if state!="done" else 0.0,"state":state,"phase":state,"assigned":r.assigned.duplicate(),"crew":crew,"blocked":blocked,"result":r.result,
		"reading":("主油箱 %.1f%% · 警戒线 35%%"%s.fuel) if fuel else ("舱内氧气 %.1f%% · 滤芯 %d 枚"%[cabin.get("oxygen",s.oxygen),s.spare_filters]),
		"cause":("主油箱达到燃料警戒线，备用舱有 %.1f 单位燃料。"%s.reserve_fuel) if fuel else "进气滤芯堵塞，生命维持机的有效产氧量降低。",
		"impact":"远距离航线可能缺少返程燃料。" if fuel else "船员继续耗氧，封闭舱段的氧气恢复减慢。",
		"remedy":material_reason(s,id) if material_reason(s,id)!="" else ("派两人到机房开阀、启泵，转供 %.1f 单位备用燃料。"%amount if fuel else "安排一名船员到生命维持机，更换滤芯并恢复供氧。"),
		"cost":("%.1f 单位备用燃料"%amount) if fuel else "1 枚备用滤芯"}

static func on_site(model,r:Dictionary,m:Dictionary) -> bool:
	if r.assigned.is_empty() or m.is_empty():return false
	for i in r.assigned:
		var c:Dictionary=model.data.crew[int(i)]
		if not c.path.is_empty() or not model._perimeter(m).has(model._key(roundi(c.x),roundi(c.y))):return false
	return true

static func dispatch(model,args:Dictionary) -> bool:
	var id:String=args.get("id","")
	var row:=describe(model,id)
	if row.is_empty() or row.state!="open":return model._reject("该工单已派出或已经恢复。")
	if row.blocked!="":return model._reject(row.blocked)
	var m:=station(model,id)
	var choices:Variant=args.get("crew")
	var auto:=not args.has("crew")
	if not auto and (not choices is Array or choices.size()!=int(row.required)):return model._reject("请选足 %d 名船员。"%row.required)
	var ids:Array=[]
	if auto:
		for person in row.crew:
			if person.available:ids.append(person.index)
	else:ids=choices
	var routes:Dictionary={}
	for raw in ids:
		if not Layout.integer(raw,0,2) or routes.has(int(raw)):return model._reject("请指派不同的有效船员。")
		var i:=int(raw)
		if not row.crew[i].available:return model._reject("%s：%s。"%[row.crew[i].name,row.crew[i].reason])
		var path:Variant=model._path(i,model._perimeter(m))
		if path==null:
			if auto:continue
			return model._reject("%s 到不了操作位，请先打开舱门或留出通道。"%row.crew[i].name)
		routes[i]=path
		if routes.size()==int(row.required):break
	if routes.size()!=int(row.required):return model._reject("可抵达操作位的人员不足，请检查舱门和通道。")
	var r:Dictionary=model.data.work_orders[id]
	r.assigned=routes.keys();r.work=0.0;r.result="";r.instance_id=new_instance_id()
	for ix in routes:
		# Earlier crew now have destinations, so subsequent workers can choose distinct spots.
		var path:Variant=model._path(ix,model._perimeter(m))
		model._order(ix,"ship_work",{"uid":int(m.uid),"issue":id},path if path!=null else routes[ix],row.duration)
		model.data.crew[ix].task=row.title
	model._notice("已派 %d 名船员处理%s，到场后开始作业。"%[r.assigned.size(),row.title])
	Trace.event("work.assigned",{"order":id,"instance_id":r.instance_id,"crew":r.assigned.duplicate(),"duration":row.duration,"readings":readings(model.data,id)})
	return true

static func release(model,id:String,reason:String,completed:bool,before:Dictionary={}) -> void:
	var r:Dictionary=model.data.work_orders[id]
	var members:Array=r.assigned.duplicate()
	for raw in r.assigned:
		var c:Dictionary=model.data.crew[int(raw)]
		if c.job=="ship_work" and c.target.get("issue")==id:model._idle(c)
	r.assigned=[]
	r.work=0.0
	r.result=reason
	model._notice(reason)
	var event:={"order":id,"instance_id":r.instance_id,"crew":members,"result":reason,"after":readings(model.data,id)}
	if not before.is_empty():event.before=before
	Trace.event("work.completed" if completed else "work.released",event)

static func tick(model,dt:float) -> void:
	var s:Dictionary=model.data
	if not s.get("shipboard_work",false):return
	if not s.filter_dirty and s.air_output>0:
		s.filter_age=minf(FILTER_SERVICE,float(s.filter_age)+dt)
		if s.filter_age>=FILTER_SERVICE:
			s.filter_dirty=true;s.work_orders["oxygen-filter"].result=""
			model._notice("生命维持舱的滤芯需要更换。")
	for id in SPECS:
		var r:Dictionary=s.work_orders[id]
		if r.assigned.is_empty():continue
		if not active(s,id):
			release(model,id,"读数已恢复，船员已归队。",false)
			continue
		var m:=station(model,id)
		var interrupted:=m.is_empty() or material_reason(s,id)!=""
		for raw in r.assigned:
			var c:Dictionary=s.crew[int(raw)]
			if c.job!="ship_work" or c.target.get("issue")!=id or c.has("care") or model.is_away(int(raw)) or c.hp<=0:interrupted=true
		if interrupted:
			release(model,id,"工单中止，人员、耗材或作业位置发生变化。可重新安排。",false)
			continue
		if not on_site(model,r,m):continue
		r.work=minf(SPECS[id].duration,float(r.work)+dt)
		for raw in r.assigned:
			var c:Dictionary=s.crew[int(raw)]
			c.work=r.work;c.progress=r.work/float(SPECS[id].duration)
		if r.work<float(SPECS[id].duration):continue
		var before:=readings(s,id)
		if id=="low-fuel":
			var amount:=minf(25.0,minf(float(s.reserve_fuel),100.0-float(s.fuel)))
			s.reserve_fuel-=amount;s.fuel+=amount
			release(model,id,"转供 %.1f 单位备用燃料，主油箱 %.1f%%，备用舱剩余 %.1f。"%[amount,s.fuel,s.reserve_fuel],true,before)
		else:
			s.spare_filters-=1;s.filter_dirty=false;s.filter_age=0.0
			var here:Dictionary=model.room_at(int(m.x),int(m.y))
			if not here.is_empty():here.oxygen=minf(100.0,float(here.oxygen)+8.0)
			model._refresh_power();model._update_totals()
			release(model,id,"已用 1 枚备用滤芯恢复产氧，生命维持舱氧气 %.1f%%。"%float(here.get("oxygen",s.oxygen)),true,before)
