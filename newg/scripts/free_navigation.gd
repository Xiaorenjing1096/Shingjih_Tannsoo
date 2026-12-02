extends RefCounted
## Navigation coordinates are measured in chart cells. Fuel and time are continuous simulation units.

const Encounters = preload("res://scripts/flight_encounters.gd")
const Instance = preload("res://scripts/ship_work_orders.gd")
const LIMIT := Vector2i(31,19)
const SPEED := 1.30
const BASE_RATE := 1.12
const EPSILON := 0.00001

static func fresh() -> Dictionary:
	return {"version":1,"pos":[0.0,0.0],"anchor":"","home":"","mode":"idle","target":"","auto_target":"",
		"leg_id":"","leg_from":[0.0,0.0],"endpoint":[0.0,0.0],"leg_length":0.0,"leg_progress":0.0,"rate":BASE_RATE,
		"distance":0.0,"fuel_spent":0.0,"explored":{},"encounters":{}}

static func pack(p:Vector2) -> Array:
	return [p.x,p.y]

static func vector(a:Array) -> Vector2:
	return Vector2(a[0],a[1])

static func numeric(n:Variant) -> bool:
	return typeof(n) in [TYPE_FLOAT,TYPE_INT] and is_finite(float(n))

static func valid_point(a:Variant) -> bool:
	return a is Array and a.size()==2 and numeric(a[0]) and numeric(a[1]) and a[0]>=0 and a[0]<=LIMIT.x and a[1]>=0 and a[1]<=LIMIT.y

static func grid(text:String) -> Vector2i:
	if text.begins_with("@"):
		var xy:=text.substr(1).split(",")
		if xy.size()==2 and xy[0].is_valid_int() and xy[1].is_valid_int():
			var p:=Vector2i(int(xy[0]),int(xy[1]))
			if token(p)==text and p.x>=0 and p.y>=0 and p.x<=LIMIT.x and p.y<=LIMIT.y:return p
	return Vector2i(-1,-1)

static func token(p:Vector2i) -> String:
	return "@%d,%d"%[p.x,p.y]

static func target_valid(r,id:String) -> bool:
	return (id!="space" and r.ports().has(id)) or grid(id).x>=0

static func body_position(r,id:String,at_time:float) -> Vector2:
	if id.begins_with("@"):return Vector2(grid(id))
	if id=="space":return vector(r.data.nav.pos)
	var body:Dictionary=r.ports().get(id,{})
	if body.is_empty():return Vector2(-1,-1)
	var base:=vector(body.pos)*Vector2(LIMIT)
	if id not in ["planet","moon"]:return base
	var hash_key:=absi(("%s/%s/%s"%[int(r.data.seed),r.data.sector,id]).hash())
	var phase:float=(hash_key%360)*PI/180.0
	var period:float=225.0+float(hash_key%85) if id=="planet" else 103.0+float(hash_key%46)
	var radius:=1.08 if id=="planet" else 0.74
	var angle:=phase+TAU*fmod(at_time,period)/period
	var offset:=Vector2(cos(angle)-cos(phase),(sin(angle)-sin(phase))*0.76)*radius
	return (base+offset).clamp(Vector2.ZERO,Vector2(LIMIT))

static func intercept(r,id:String,origin:Vector2,at_time:float) -> Vector2:
	var p:=body_position(r,id,at_time)
	if id in ["planet","moon"]:
		for i in 5:p=body_position(r,id,at_time+origin.distance_to(p)/SPEED)
	return p

static func fuel_rate(r) -> float:
	var rate:=BASE_RATE
	if r.data.operations.get("mapped",false):rate*=0.85
	if r.data.refits.installed.has("fuel_valve"):rate*=0.88
	return rate

static func plan(r,target:String,ship:Dictionary) -> Dictionary:
	var n:Dictionary=r.data.nav
	var from:=vector(n.pos)
	var home:String=n.anchor if n.anchor!="" else n.home
	var result:={"arrival":from,"distance":0.0,"outbound":0.0,"return_cost":0.0,"margin":float(ship.fuel),"seconds":0.0,"return_to":home,"reason":""}
	if not target_valid(r,target):
		result.reason="请在航图范围内选择坐标或天体。"
		return result
	var endpoint:=intercept(r,target,from,r.data.ship_time)
	var length:=from.distance_to(endpoint)
	var rate:=fuel_rate(r)
	var seconds:=length/SPEED
	var back:=intercept(r,home,endpoint,float(r.data.ship_time)+seconds)
	result.arrival=endpoint;result.distance=length;result.seconds=seconds;result.outbound=rate*length
	result.return_cost=rate*endpoint.distance_to(back)
	result.margin=float(ship.fuel)-result.outbound-result.return_cost
	if r.data.sector_to!="":result.reason="星门转移中，抵达后可以再选航向。"
	elif r.data.landed:result.reason="请先让登陆队返回飞船。"
	elif length<=EPSILON:result.reason="飞船已在此处。"
	elif result.outbound>float(ship.fuel)+EPSILON:result.reason="去程需要 %.2f 燃料，当前 %.2f。可以改选更近的坐标或呼叫牵引。"%[result.outbound,ship.fuel]
	else:result.reason=r._drive_reason(ship)
	return result

static func mark(r,ship:Dictionary,from:Vector2,to:Vector2) -> void:
	var sectors:Dictionary=r.data.nav.explored
	if not sectors.has(r.data.sector):sectors[r.data.sector]={}
	var known:Dictionary=sectors[r.data.sector]
	var radius:float=Encounters.sensor_range(ship)
	var lo:=Vector2i((from.min(to)-Vector2.ONE*radius).floor()).max(Vector2i.ZERO)
	var hi:=Vector2i((from.max(to)+Vector2.ONE*radius).ceil()).min(LIMIT)
	for y in range(lo.y,hi.y+1):
		for x in range(lo.x,hi.x+1):
			var p:=Vector2(x,y)
			var k:="%d,%d"%[x,y]
			if known.has(k):continue
			var nearest:=from if from.is_equal_approx(to) else Geometry2D.get_closest_point_to_segment(p,from,to)
			if p.distance_squared_to(nearest)<=radius*radius:known[k]=true

static func attach(r,id:String,ship:Dictionary) -> void:
	var n:Dictionary=r.data.nav
	var pos:=body_position(r,id,r.data.ship_time)
	n.pos=pack(pos);n.anchor=id;n.home=id;n.auto_target=""
	clear_leg(r)
	mark(r,ship,pos,pos)

static func clear_leg(r) -> void:
	var n:Dictionary=r.data.nav
	n.mode="idle";n.target="";n.leg_id="";n.leg_progress=0.0;n.leg_length=0.0;n.leg_from=n.pos.duplicate();n.endpoint=n.pos.duplicate()
	r.data.dest="";r.data.duration=0.0;r.data.flight=0.0;r.data.flight_plan.clear()

static func steer(r,ship:Dictionary,target:String,mode:String) -> bool:
	var n:Dictionary=r.data.nav
	var quote:=plan(r,target,ship)
	if quote.reason!="":return r.fail(quote.reason)
	if n.mode==mode and n.target==target:return r.fail("飞船正在执行这一航向。")
	var previous_leg:String=n.leg_id
	r.trace_flight_action=r.Trace.current_action()
	r.trace_landing_action=0
	var departing:bool=n.anchor!=""
	if departing:n.home=n.anchor
	r._undock(ship)
	r._switch_body("space")
	r.data.port="space";n.anchor=""
	n.leg_id=Instance.new_instance_id()
	n.leg_from=n.pos.duplicate();n.endpoint=pack(quote.arrival);n.leg_length=quote.distance;n.leg_progress=0.0;n.rate=fuel_rate(r)
	n.mode=mode;n.target=target
	if mode=="auto":n.auto_target=target
	r.data.dest=target if r.ports().has(target) else "space"
	r.data.duration=quote.seconds;r.data.flight=quote.seconds;r.data.flight_plan.clear()
	if departing:r.data.jumps+=1
	r.trace_nav_event("navigation.course",{"mode":mode,"target":target,"replaces":previous_leg,"from":n.leg_from,"endpoint":n.endpoint,"outbound":quote.outbound,"return":quote.return_cost,"margin":quote.margin})
	return r.note("已设定%s航向，去程约 %.2f 格，预计耗油 %.2f。"%["自动" if mode=="auto" else "手动",quote.distance,quote.outbound])

static func stop(r) -> bool:
	if r.data.nav.mode=="idle" or r.data.sector_to!="":return r.fail("当前没有可以中止的本地航段。")
	r.trace_flight_action=r.Trace.current_action()
	r.trace_nav_event("navigation.held",{"position":r.data.nav.pos})
	clear_leg(r)
	r.trace_flight_action=0
	return r.note("飞船已在当前坐标待命。")

static func advance(r,dt:float,ship:Dictionary) -> bool:
	var n:Dictionary=r.data.nav
	if n.mode=="idle":
		if n.anchor!="":
			n.pos=pack(body_position(r,n.anchor,r.data.ship_time))
		return false
	var start:=vector(n.pos)
	var left:float=n.leg_length-n.leg_progress
	var travel:=maxf(0.0,minf(minf(dt*SPEED,left),float(ship.fuel)/float(n.rate)))
	var spent:=travel*float(n.rate)
	n.leg_progress+=travel;n.distance+=travel;n.fuel_spent+=spent
	ship.fuel=maxf(0.0,float(ship.fuel)-spent)
	var end:=vector(n.leg_from).lerp(vector(n.endpoint),clampf(n.leg_progress/n.leg_length,0.0,1.0))
	n.pos=pack(end);r.data.flight=maxf(0.0,(n.leg_length-n.leg_progress)/SPEED)
	mark(r,ship,start,end)
	var discovered:bool=r.scan_flight_contacts(ship,start,end)
	if left-travel<=EPSILON:
		var target:String=n.target
		var leg:String=n.leg_id
		var station:bool=r.ports().has(target)
		if n.auto_target==target:n.auto_target=""
		clear_leg(r)
		if station:
			r._switch_body(target)
			r.data.port=target;n.anchor=target;r.data.visited[target]=true
			n.pos=pack(body_position(r,target,r.data.ship_time));r.sync_yard(ship)
		r.trace_nav_event("flight.arrived",{"leg_id":leg,"sector":r.data.sector,"port":r.data.port,"target":target,"position":n.pos,"fuel":ship.fuel,"distance":n.distance})
		r.trace_flight_action=0
		return r.note("飞船已抵达%s。"%[r.ports()[target].name if station else target.substr(1)])
	if ship.fuel<=EPSILON:
		r.trace_nav_event("navigation.fuel_empty",{"position":n.pos})
		clear_leg(r)
		r.trace_flight_action=0
		return r.note("燃料耗尽，飞船已停航。可安排备用油转供或呼叫应急牵引。")
	return discovered

static func valid(r,n:Variant) -> bool:
	if not n is Dictionary or n.get("version")!=1:return false
	for key in ["pos","leg_from","endpoint"]:
		if not valid_point(n.get(key)):return false
	for key in ["home","anchor","target","auto_target","mode","leg_id"]:
		if not n.get(key) is String:return false
	for key in ["distance","fuel_spent","rate","leg_length","leg_progress"]:
		if not numeric(n.get(key)) or n[key]<0:return false
	if n.rate<=0 or n.leg_progress>n.leg_length+EPSILON or n.mode not in ["idle","manual","auto"]:return false
	if not target_valid(r,n.home) or not r.ports().has(n.home):return false
	for key in ["anchor","target","auto_target"]:
		if n[key]!="" and not target_valid(r,n[key]):return false
	if n.anchor!="" and (n.anchor!=r.data.port or n.anchor.begins_with("@")):return false
	if n.mode=="idle":
		if n.target!="" or n.leg_id!="" or n.leg_length!=0 or n.leg_progress!=0:return false
		if r.data.sector_to=="" and (r.data.dest!="" or (n.anchor=="" and r.data.port!="space")):return false
		if n.anchor!="" and body_position(r,n.anchor,r.data.ship_time).distance_to(vector(n.pos))>0.0002:return false
	elif n.anchor!="" or r.data.port!="space" or r.data.landed or r.data.sector_to!="" or n.target=="" or n.leg_length<=0:return false
	else:
		if not Instance.valid_instance_id(n.leg_id):return false
		if r.data.dest!=("space" if n.target.begins_with("@") else n.target):return false
		if n.mode=="auto" and n.target!=n.auto_target:return false
		var begin:=vector(n.leg_from)
		var end:=vector(n.endpoint)
		if absf(begin.distance_to(end)-float(n.leg_length))>0.0002:return false
		if begin.lerp(end,float(n.leg_progress)/float(n.leg_length)).distance_to(vector(n.pos))>0.0002:return false
		if absf(float(r.data.duration)-n.leg_length/SPEED)>0.0002 or absf(float(r.data.flight)-(n.leg_length-n.leg_progress)/SPEED)>0.0002:return false
	if not n.get("explored") is Dictionary or not n.explored.has(r.data.sector):return false
	for area in n.explored:
		if not r._coordinate_valid(area) or not n.explored[area] is Dictionary or n.explored[area].size()>640:return false
		for cell in n.explored[area]:
			if not cell is String or grid("@"+cell).x<0 or not is_same(n.explored[area][cell],true):return false
	return Encounters.valid(n.get("encounters"))
