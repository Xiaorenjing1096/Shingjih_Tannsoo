extends RefCounted

const Activity = preload("res://scripts/dev_activity.gd")

const Survey=preload("res://scripts/planet_survey.gd")
const Team=preload("res://scripts/landing_team.gd")
const DURATIONS={"survey":4.0,"gather":5.0,"support":2.5,"salvage":4.0,"map":5.0}
const LABELS={"walk":"前往","survey":"勘探","gather":"采集","support":"架保护绳","salvage":"回收样品","map":"现场工程"}
const MOVING=["walking","stopping","rescuing","carrying","returning","winch"]
const SPEED=0.13

static func reset(m:Dictionary,site:String) -> void:
	m.erase("individual_walk")
	m.merge({"site":site,"target":site,"phase":"idle","path":[],"edge":0.0,"job":"","progress":0.0,"patient":-1,"load":{},"work_cost":0},true)

static func init(e) -> void:
	e.data.recalling=false
	for m in e.data.team:
		reset(m,"landing" if m.status=="escorted" else str(e.data.site))
		if m.status=="escorted":m.phase="aboard"
		elif m.status=="injured":m.phase="injured"

static func member(e,index:int) -> Dictionary:
	for m in e.data.team:
		if int(m.index)==index:return m
	return {}

static func point(e,site:String) -> Vector2:
	var p:Array=e.sites()[site].pos
	return Vector2(p[0],p[1])

static func distance(a:Vector2,b:Vector2) -> float:
	return ((a-b)*Vector2(1.55,1.0)).length()

static func position(e,index:int) -> Vector2:
	var m:=member(e,index)
	if m.is_empty():return Vector2.ZERO
	if m.phase=="injured":
		for helper in e.data.team:
			if helper.phase=="carrying" and int(helper.patient)==index:return position(e,int(helper.index))
	var p:=point(e,m.site)
	return p if m.path.is_empty() else p.lerp(point(e,m.path[0]),m.edge)

# Weighted paths use battery cost for ordinary orders and physical distance for rescue.
static func path(e,start:String,to:String,quickest:bool=false) -> Array:
	var costs:={start:0.0}
	var previous:={}
	var pending:Array=[start]
	while not pending.is_empty():
		var best:String=pending[0]
		for id in pending:
			if costs[id]<costs[best]:best=id
		pending.erase(best)
		if best==to:break
		for trail in e.trails():
			var next:String=trail[1] if trail[0]==best else (trail[0] if trail[1]==best else "")
			if next=="":continue
			var step_cost:=distance(point(e,best),point(e,next)) if quickest else float(trail[2])
			var score:float=costs[best]+step_cost
			if score>=float(costs.get(next,INF)):continue
			costs[next]=score;previous[next]=best
			if next not in pending:pending.append(next)
	var result:Array=[]
	if not costs.has(to):return result
	var cursor:=to
	while cursor!=start:
		result.push_front(cursor);cursor=previous[cursor]
	return result

static func path_length(e,at:Vector2,steps:Array) -> float:
	var length:=0.0
	for site in steps:
		var next:=point(e,site)
		length+=distance(at,next);at=next
	return length

static func redirect(e,m:Dictionary,to:String,phase:String) -> void:
	# Turn around smoothly even if a recall interrupts a walker midway along an edge.
	var at:=position(e,int(m.index))
	var tail:=path(e,m.site,to,true)
	if not m.path.is_empty() and m.edge>0:
		var next:String=m.path[0]
		var forward:Array=[next]+path(e,next,to,true)
		var reverse:Array=[m.site]+tail
		if path_length(e,at,forward)<=path_length(e,at,reverse):tail=forward
		else:
			m.site=next;m.edge=1.0-m.edge;tail=reverse
	else:m.edge=0.0
	m.target=to;m.path=tail;m.phase=phase;m.progress=0.0

static func release(e,m:Dictionary) -> void:
	e.data.charge=mini(e.field_capacity(),int(e.data.charge)+int(m.work_cost))
	m.erase("individual_walk")
	m.work_cost=0;m.load={};m.job="";m.progress=0.0

static func unused_fare(e,m:Dictionary) -> int:
	# Older party walks paid one shared fare. An individual walker cannot refund it.
	if m.job=="walk" and not m.get("individual_walk",false):return 0
	var refund:=0
	var here:String=m.site
	for step in m.path.size():
		var next:String=m.path[step]
		if step>0 or m.edge==0.0:refund+=e.cost(here,next,e.trails())
		here=next
	return refund

static func cancel(e,index:int) -> bool:
	var m:=member(e,index)
	if m.is_empty() or e.data.recalling or m.status!="ready" or m.phase not in ["walking","working"]:
		return e.fail("当前没有可撤回的个人指令。")
	var fare:=unused_fare(e,m)
	var refund:=mini(e.field_capacity()-int(e.data.charge),fare+int(m.work_cost))
	release(e,m)
	e.data.charge=mini(e.field_capacity(),int(e.data.charge)+fare)
	var result:="已撤回指令，退回 %d 格电池。"%refund
	if m.path.is_empty() or m.edge==0.0:
		reset(m,m.site)
	else:
		# Finish the current stretch at its closest endpoint, preserving the world position.
		var next:String=m.path[0]
		if m.edge<=0.5:
			next=m.site;m.site=m.path[0];m.edge=1.0-m.edge
		m.target=next;m.path=[next];m.phase="stopping"
		result+=" 抵达%s后可重新派工。"%e.sites()[next].name
	return e.note(result)

static func available_space(e) -> int:
	var free:=Survey.CAPACITY-Survey.amount(e.data.cargo)
	for m in e.data.team:free-=Survey.amount(m.load)
	return free

static func plan(e,index:int,to:String,job:String) -> Dictionary:
	var m:=member(e,index)
	if m.is_empty() or e.data.recalling:return {"error":"当前无法派工。"}
	if m.status!="ready" or m.phase!="idle":return {"error":"船员正在执行任务或等待救治。"}
	if not e.sites().has(to) or not LABELS.has(job):return {"error":"请选择地表目标。"}
	if job=="walk" and m.site==to:return {"error":"已经抵达此处。"}
	var steps:=path(e,m.site,to)
	if steps.is_empty() and m.site!=to:return {"error":"没有可通行的步道。"}
	var energy:=0
	var here:String=m.site
	for id in steps:
		energy+=e.cost(here,id,e.trails());here=id
	var work:=0
	var loadout:Dictionary={}
	var body:Dictionary=e.planet_info(e.data.port)
	var free:=available_space(e)
	if job in ["survey","gather"]:
		if not body.deposits.has(to):return {"error":"这里没有可采样的资源点。"}
		var spent:Dictionary=e.data.surveyed if job=="survey" else e.data.trip_sites
		if spent.has(to):return {"error":"已完成此处的首次勘探。" if job=="survey" else "本趟已采集，下次登陆可再采。"}
		for other in e.data.team:
			if other.job==job and other.target==to:return {"error":"同伴已领取此项作业。"}
		if free<=0:return {"error":"登陆艇没有空余载荷。"}
		loadout=Survey.harvest(e.data,body.deposits[to],job,index,to,free)
		work=1 if job=="survey" else 2
	elif job in ["support","salvage","map"]:
		if to!="signal" or e.data.surveyed.has("signal_choice"):return {"error":"此地没有待处理的事件。"}
		for other in e.data.team:
			if other.job in ["salvage","map"] or (job=="support" and other.job=="support"):return {"error":"同伴正在处理此事件。"}
		if job=="support":
			if e.data.team.size()<2 or e.data.event_support!=-1:return {"error":"需要两名队员协作且只需架绳一次。"}
		else:
			if int(e.data.event_support)==index:return {"error":"请由另一名队员操作设施。"}
			for other in e.data.team:
				if other.job=="support":return {"error":"请等同伴架好保护绳。"}
			var event:=Survey.event_detail(e,index)
			if job=="salvage":
				if free<int(event.reward):return {"error":"登陆艇剩余载荷不足。"}
				work=2;loadout={event.material:int(event.reward)}
			else:work=int(event.work_cost)
	var issue:="电池不足，召回可免费返艇。" if energy+work>int(e.data.charge) else ""
	return {"path":steps,"travel":energy,"work":work,"load":loadout,"error":issue}

static func actions(e,index:int,to:String,ship:Dictionary) -> Array:
	var list:Array=[]
	if not e.data.landed or not e.sites().has(to):return list
	var m:=member(e,index)
	if m.is_empty():return list
	for patient in e.data.team:
		if patient.phase=="injured" and patient.site==to and not has_helper(e,int(patient.index)):
			e._offer(list,"rescue_member","接回应急伤员",true,"救援不耗地表电池。",{"index":int(patient.index)})
	var excess:=Survey.overflow(ship,e.data.cargo)
	if Survey.amount(excess)>0:e._offer(list,"discard_excess","卸下超量样品")
	if m.status!="ready" or e.data.recalling:return list
	if m.phase in ["walking","working"]:
		var refund:=mini(e.field_capacity()-int(e.data.charge),unused_fare(e,m)+int(m.work_cost))
		e._offer(list,"field_order","撤回指令",true,"仅撤回该船员的工作，在就近的步道节点待命。",{"index":index,"to":m.target,"job":"cancel"})
		list.back().balance={"power":"+%d"%refund}
		return list
	if m.phase!="idle":return list
	var jobs:Array=["walk"]
	if e.planet_info(e.data.port).deposits.has(to):jobs+=["survey","gather"]
	if to=="signal" and not e.data.surveyed.has("signal_choice"):jobs+=["support","salvage","map"]
	for job in jobs:
		var bill:=plan(e,index,to,job)
		var caption:String=LABELS[job]
		if job=="map":caption=e.planet_info(e.data.port).event.work_label
		if bill.error=="":
			var cost:int=bill.travel+bill.work
			if cost>0:caption+=" · %d 电池"%cost
			if not bill.load.is_empty():caption+=" · "+Survey.contents(bill.load)
		e._offer(list,"field_order",caption,bill.error=="",bill.error,{"index":index,"to":to,"job":job})
		if bill.has("travel"):
			var balance:Dictionary={"power":"−%d"%int(bill.travel+bill.work) if bill.travel+bill.work>0 else "0"}
			for id in bill.load:balance[id]="+%d"%int(bill.load[id])
			list.back().balance=balance
	if to=="spring" and m.site==to and m.phase=="idle" and e.data.port=="planet":
		e._offer(list,"contact","与守泉人交谈")
	return list

static func order(e,index:int,to:String,job:String) -> bool:
	if job=="cancel":return cancel(e,index)
	var bill:=plan(e,index,to,job)
	if bill.error!="":return e.fail(bill.error)
	var m:=member(e,index)
	if job=="walk":m.individual_walk=true
	m.path=bill.path;m.edge=0.0;m.target=to;m.job=job;m.work_cost=bill.work;m.load=bill.load
	m.phase="working" if m.path.is_empty() else "walking"
	m.progress=0.0;e.data.charge-=int(bill.travel)+int(bill.work)
	return e.note("地表指令已下达 · "+LABELS[job]+" "+str(e.sites()[to].name))

static func has_helper(e,patient:int) -> bool:
	for m in e.data.team:
		if int(m.patient)==patient and m.phase in ["rescuing","treating","carrying"]:return true
	return false

static func crew_name(ship:Dictionary,m:Dictionary) -> String:
	return str(ship.crew[int(m.index)].name) if ship.has("crew") else str(Team.ROLES[m.role])+"员"

static func rescue(e,index:int,ship:Dictionary={}) -> bool:
	var patient:=member(e,index)
	if patient.is_empty() or patient.phase!="injured" or has_helper(e,index):return e.fail("伤员已获得接应或无需救援。")
	var best:Dictionary={}
	var minimum:=INF
	for m in e.data.team:
		if m.status!="ready" or m.phase not in ["idle","walking","working","stopping","returning","aboard"]:continue
		var probe:Dictionary=m.duplicate(true)
		redirect(e,probe,patient.site,"rescuing")
		var length:=path_length(e,position(e,int(m.index)),probe.path)
		if length>minimum or (is_equal_approx(length,minimum) and not best.is_empty() and int(m.index)!=1):continue
		minimum=length;best=m
	if best.is_empty():
		redirect(e,patient,"landing","winch")
		Activity.event("surface.rescue_assigned", {"crew":index, "helper":-1, "site":patient.site}, e.trace_salvage_action)
		return e.note("登陆艇已出动救生绞盘接回%s。"%crew_name(ship,patient))
	release(e,best)
	redirect(e,best,patient.site,"rescuing")
	best.patient=index
	Activity.event("surface.rescue_assigned", {"crew":index, "helper":best.index, "site":patient.site}, e.trace_salvage_action)
	return e.note("%s正赶往%s救援%s。"%[crew_name(ship,best),e.sites()[patient.site].name,crew_name(ship,patient)])

static func recall(e,ship:Dictionary) -> bool:
	if e.data.recalling:return e.fail("正在集合返艇。")
	if Survey.amount(Survey.overflow(ship,e.data.cargo))>0:return e.fail("船仓余量不足，请先卸下超量样品。")
	e.data.recalling=true
	for m in e.data.team:
		if m.phase=="injured" and not has_helper(e,int(m.index)):rescue(e,int(m.index),ship)
	for m in e.data.team:
		if m.phase in ["injured","rescuing","treating","carrying","winch","aboard"]:continue
		release(e,m)
		redirect(e,m,"landing","returning")
	return e.note("已呼叫全队集合，抵达登陆艇后统一清点。")

static func board_patient(e,patient:Dictionary,helper:int) -> void:
	reset(patient,"landing");patient.phase="aboard";patient.status="escorted";patient.rescuer=helper
	Activity.event("surface.patient_aboard", {"crew":patient.index, "helper":helper}, e.trace_salvage_action)

static func finish_job(e,m:Dictionary,ship:Dictionary) -> void:
	var job:String=m.job
	var site:String=m.site
	var actor:=int(m.index)
	var goods:Dictionary=m.load
	m.job="";m.phase="idle";m.work_cost=0;m.load={};m.progress=0
	if job in ["survey","gather"]:
		var spent:Dictionary=e.data.surveyed if job=="survey" else e.data.trip_sites
		spent[site]=true
		for material in goods:e.data.cargo[material]+=int(goods[material])
		e.note("%s已完成%s，装载%s。"%[ship.crew[actor].name,LABELS[job],Survey.contents(goods)])
	elif job=="support":
		e.data.event_support=actor;e.note(str(ship.crew[actor].name)+"已架好保护绳。")
	elif job in ["salvage","map"]:
		Survey.decide(e,job,ship,actor,true)
		if m.status=="injured":
			m.phase="injured"
			if e.data.team.size()>1:rescue(e,actor,ship)

static func tick_member(e,m:Dictionary,dt:float,ship:Dictionary) -> bool:
	if m.phase in ["idle","injured","aboard"]:return false
	var prior:String=m.phase
	if m.phase in MOVING:
		while dt>0 and not m.path.is_empty():
			var next:String=m.path[0]
			var speed:=SPEED*(0.65 if m.phase=="carrying" else 1.0)
			var seconds:=maxf(0.1,distance(point(e,m.site),point(e,next))/speed)
			var used:=minf(dt,(1.0-float(m.edge))*seconds)
			m.edge=clampf(float(m.edge)+used/seconds,0,1);dt-=used
			if m.edge>=0.99999:
				m.site=next;m.path.pop_front();m.edge=0.0
			else:break
		if not m.path.is_empty():return false
		match str(m.phase):
			"walking":
				if m.job=="walk":reset(m,m.site)
				else:m.phase="working"
			"stopping":reset(m,m.site)
			"rescuing":
				m.phase="treating"
				Activity.event("surface.first_aid", {"crew":m.patient, "helper":m.index, "site":m.site}, e.trace_salvage_action)
			"returning":m.phase="aboard"
			"carrying":
				var patient:=member(e,int(m.patient))
				board_patient(e,patient,int(m.index))
				e.note("%s已将%s送回登陆艇。"%[crew_name(ship,m),crew_name(ship,patient)])
				m.patient=-1;m.phase="aboard" if e.data.recalling else "idle"
			"winch":
				ship.crew[int(m.index)].hp=minf(100,ship.crew[int(m.index)].hp+3)
				board_patient(e,m,-1)
				e.note("救生绞盘已将%s送回登陆艇。"%crew_name(ship,m))
	if m.phase in ["working","treating"]:
		var duration:=2.0 if m.phase=="treating" else float(DURATIONS.get(m.job,1.0))
		m.progress=minf(1.0,float(m.progress)+dt/duration)
		if m.progress>=1:
			if m.phase=="working":finish_job(e,m,ship)
			else:
				ship.crew[int(m.patient)].hp=minf(100,ship.crew[int(m.patient)].hp+(8 if int(m.index)==1 else 3))
				e.note("%s已为%s止血，正在护送返艇。"%[crew_name(ship,m),crew_name(ship,member(e,int(m.patient)))])
				redirect(e,m,"landing","carrying")
				Activity.event("surface.escort_started", {"crew":m.patient, "helper":m.index, "hp":ship.crew[int(m.patient)].hp}, e.trace_salvage_action)
	return m.phase!=prior

static func advance(e,dt:float,ship:Dictionary) -> bool:
	var changed:=false
	while dt>0.00001 and e.data.landed:
		var slice:=minf(dt,0.2);dt-=slice
		for m in e.data.team:
			if tick_member(e,m,slice,ship):changed=true
		e.data.site=e.data.team[0].site
		if e.data.recalling and e.data.team.all(func(m):return m.phase=="aboard"):
			if not e.finish_landing(ship):e.data.recalling=false
			return true
	return changed


static func party_order(e,action:String,args:Dictionary) -> bool:
	if e.data.recalling:return e.fail("小队正在返航。")
	if action=="walk":
		# The old party command is retained for existing callers with a co-located party.
		var to:=str(args.get("to",""))
		var cost:int=e.cost(e.data.site,to,e.trails())
		if cost<0 or cost>int(e.data.charge):return e.fail("步道未连通或电量不足。")
		for m in e.data.team:
			if m.phase!="idle" or m.site!=e.data.site:return e.fail("请分别调度分开的队员。")
		for m in e.data.team:
			m.target=to;m.path=[to];m.edge=0.0;m.job="walk";m.phase="walking"
		e.data.charge-=cost
		return e.note("小队正在沿步道前进。")
	var id:=Team.worker(e.data.team,action if action in ["survey","gather"] else "survey")
	var job:=action
	if action=="support_event":
		id=Team.support(e.data);job="support"
	if action=="surface_event":job=str(args.get("choice",""))
	return order(e,id,str(e.data.site),job)

static func fraction(v:Variant) -> bool:
	return typeof(v) in [TYPE_FLOAT,TYPE_INT] and is_finite(v) and float(v)>=0.0 and float(v)<=1.0

static func restore(e) -> bool:
	e.data.recalling=e.data.get("recalling",false)
	if not e.data.recalling is bool:return false
	if not e.is_sandbox() or not e.data.landed:return not e.data.recalling
	# v0.8 kept one site for the whole party. Already rescued members were on the boat.
	if e.data.team.all(func(m):return not m.has("phase")):
		init(e)
		if e.data.team.size()>1:
			for m in e.data.team:
				if m.phase=="injured":rescue(e,int(m.index))
		return true
	var sites:Dictionary=e.sites()
	var reserved:Dictionary={}
	for m in e.data.team:
		if not m.has_all(["phase","path","site","target","edge","job","progress","load","patient","work_cost"]):return false
		if not sites.has(m.site) or not sites.has(m.target) or not fraction(m.edge) or not fraction(m.progress):return false
		if m.phase not in MOVING+["idle","working","treating","injured","aboard"] or not m.path is Array or m.path.size()>sites.size()+1:return false
		if m.job!="" and not LABELS.has(m.job):return false
		if not m.load is Dictionary or typeof(m.work_cost) not in [TYPE_FLOAT,TYPE_INT] or m.work_cost<0 or m.work_cost>3 or int(m.work_cost)!=m.work_cost:return false
		for k in m.load:
			var n:Variant=m.load[k]
			if not Survey.MATERIAL.has(k) or typeof(n) not in [TYPE_FLOAT,TYPE_INT] or int(n)!=n or n<0 or n>Survey.CAPACITY:return false
		if m.phase not in ["working","walking"] and (not m.load.is_empty() or m.job!="" or m.work_cost!=0):return false
		if m.phase in ["working","walking"]:
			if m.job=="" or (m.phase=="working" and m.job=="walk"):return false
			if m.job!="walk":
				var key:String=(m.job if m.job in ["survey","gather"] else "signal")+"/"+m.target
				if reserved.has(key):return false
				reserved[key]=true
		if m.has("individual_walk") and (m.job!="walk" or not m.individual_walk is bool):return false
		var cursor:String=m.site
		for next in m.path:
			if not next is String or not sites.has(next) or e.cost(cursor,next,e.trails())<0:return false
			cursor=next
		if m.path.is_empty() and m.edge!=0:return false
		if m.phase not in MOVING and not m.path.is_empty():return false
		if cursor!=m.target:return false
		if m.phase=="aboard" and m.site!="landing":return false
		if m.phase in ["carrying","rescuing","treating"]:
			if not Team.index_valid(m.patient) or int(m.patient)==int(m.index):return false
			var patient:=member(e,int(m.patient))
			if patient.is_empty() or patient.get("phase","")!="injured":return false
		elif m.patient!=-1:return false
		if (m.status=="injured")!=(m.phase in ["injured","winch"]):return false
		if m.status=="escorted" and m.phase!="aboard":return false
	return available_space(e)>=0
