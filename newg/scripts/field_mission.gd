extends RefCounted
## The captain chooses objectives. FieldOps retains travel, reservations and rescue.

const Ops = preload("res://scripts/field_ops.gd")
const Survey = preload("res://scripts/planet_survey.gd")
const TITLES := {"survey":"勘探","gather":"采集","support":"安全架绳","salvage":"样品回收","map":"现场工程","walk":"前往联络"}

static func empty() -> Dictionary:
	return {"goals":[],"return_after":false,"active":false,"report":""}

static func valid(e) -> bool:
	var m:Variant=e.data.mission
	if not m is Dictionary or not m.get("goals") is Array or not m.get("return_after") is bool or not m.get("active") is bool or not m.get("report") is String:return false
	if m.goals.size()>9 or m.active==m.goals.is_empty() or (m.active and (not e.data.landed or not e.is_sandbox() or e.data.recalling)):return false
	var seen:Array=[]
	for g in m.goals:
		if not g is Dictionary or not e.sites().has(g.get("site")) or not TITLES.has(g.get("job")):return false
		var site:String=g.site
		var job:String=g.job
		if job in ["survey","gather"] and not e.planet_info(e.data.port).get("deposits",{}).has(site):return false
		if job in ["support","salvage","map"] and site!="signal":return false
		if job=="walk" and (site!="spring" or e.data.port!="planet"):return false
		if [site,job] in seen:return false
		seen.append([site,job])
	return true

static func goal(to:String,job:String) -> Dictionary:
	return {"site":to,"job":job}

static func completed(e,g:Dictionary) -> bool:
	match str(g.job):
		"survey":return e.data.surveyed.has(g.site)
		"gather":return e.data.trip_sites.has(g.site)
		"support":return e.data.event_support!=-1 or e.data.surveyed.has("signal_choice")
		"walk":return e.data.team.any(func(p):return p.site==g.site and p.phase=="idle" and p.status=="ready")
	return e.data.surveyed.has("signal_choice")

static func assigned(e,g:Dictionary) -> bool:
	return e.data.team.any(func(p):return p.job==g.job and p.target==g.site)

static func crew_choice(e,g:Dictionary,omit:int=-1) -> Dictionary:
	var best:Dictionary={}
	var highest:=-INF
	var reason:="小队正忙，空闲后继续。"
	for p in e.data.team:
		if int(p.index)==omit or p.phase!="idle" or p.status!="ready":continue
		var bill:=Ops.plan(e,int(p.index),g.site,g.job)
		if bill.error!="":
			reason=bill.error
			continue
		var value:=Survey.amount(bill.load)
		var cost:=int(bill.travel+bill.work)
		var score:=value*4.0-cost*2.0-Ops.path_length(e,Ops.point(e,p.site),bill.path)
		if p.role==g.job:score+=1.0
		if g.job=="support" and int(p.index)==1:score+=4.0
		if g.job=="map" and int(p.index)==2:score+=1.0
		if score>highest:
			highest=score;best={"index":int(p.index),"bill":bill,"error":""}
	return {"error":reason} if best.is_empty() else best

static func protected_plan(e) -> Dictionary:
	if e.data.event_support!=-1:return crew_choice(e,goal("signal","salvage"))
	var helper:=crew_choice(e,goal("signal","support"))
	if helper.error!="":return helper
	var operator:=crew_choice(e,goal("signal","salvage"),int(helper.index))
	if operator.error!="":return {"error":"安全回收需要两名空闲队员，并预留回收所需电量和载荷。"}
	var bill:Dictionary=operator.bill.duplicate(true)
	bill.travel+=int(helper.bill.travel)+int(helper.bill.work)
	for material in bill.load:bill.load[material]+=1
	if int(bill.travel)+int(bill.work)>int(e.data.charge):return {"error":"剩余电量不足以完成架绳和回收。"}
	if Survey.amount(bill.load)>Ops.available_space(e):return {"error":"登陆艇载荷不足以接收安全回收的样品。"}
	return {"bill":bill,"error":""}

static func launch_sites(e,direction:String,ship:Dictionary) -> Array:
	var body:Dictionary=e.planet_info(e.data.port)
	if direction=="freight":
		var target:String=e.Freight.pickup_site(e)
		return [target] if target!="" else []
	if direction=="gather":
		for id in e.Refits.DESIGNS:
			if e.data.refits.active!=id:continue
			var design:Dictionary=e.Refits.DESIGNS[id]
			var material:String=design.material
			if int(ship.get("materials",{}).get(material,0))>=int(design.need):break
			for site in body.deposits:
				if body.deposits[site].material==material:return [site]
	var sites:Array=[]
	for site in body.deposits:
		if direction!="survey" or not e.data.surveyed.has(site):sites.append(site)
	sites.sort_custom(func(a,b):
		var near_a:=Ops.path_length(e,Ops.point(e,"landing"),Ops.path(e,"landing",a))
		var near_b:=Ops.path_length(e,Ops.point(e,"landing"),Ops.path(e,"landing",b))
		return near_a<near_b)
	return sites.slice(0,2)

static func launch(e,direction:String,ship:Dictionary) -> void:
	e.data.mission=empty()
	if direction=="standby":return
	for site in launch_sites(e,direction,ship):e.data.mission.goals.append(goal(site,"gather" if direction=="freight" else direction))
	e.data.mission.active=not e.data.mission.goals.is_empty()
	e.data.mission.return_after=true
	update(e,ship)

static func request_reason(e,to:String,job:String) -> String:
	if e.data.recalling:return "小队正在返艇。"
	if not e.sites().has(to) or not TITLES.has(job):return "请选择有效的行动地点。"
	if job in ["survey","gather"] and not e.planet_info(e.data.port).deposits.has(to):return "此处没有资源点。"
	if job in ["support","salvage","map"] and to!="signal":return "请选择事件地点。"
	if job=="support" and e.data.team.size()<2:return "安全回收需要两名队员配合。"
	if job=="walk" and (to!="spring" or e.data.port!="planet"):return "此处没有联络营地。"
	var g:=goal(to,job)
	if completed(e,g):return "此项目标已完成。"
	if e.data.mission.goals.has(g) or assigned(e,g):return "小队已收到这项目标。"
	if job in ["salvage","map"] and e.data.mission.goals.any(func(prior):return prior.job in ["salvage","map"]):return "小队已在处理事件。"
	if e.data.team.all(func(p):return p.phase in ["idle","aboard","injured"]):
		var worker:=crew_choice(e,g)
		if worker.error!="":return worker.error
	return ""

static func request(e,to:String,job:String,ship:Dictionary) -> bool:
	var safe:=job=="protected"
	var main:="salvage" if safe else job
	var reason:=request_reason(e,to,main)
	if reason!="":return e.fail(reason)
	if safe and e.data.event_support==-1:
		var estimate:=protected_plan(e)
		if estimate.error!="":return e.fail(estimate.error)
		var support:=goal(to,"support")
		if not e.data.mission.goals.has(support) and not assigned(e,support):
			reason=request_reason(e,to,"support")
			if reason!="":return e.fail(reason)
			e.data.mission.goals.append(support)
	if job=="walk":e.data.mission.return_after=false
	e.data.mission.goals.append(goal(to,main))
	e.data.mission.active=true
	e.data.mission.report=""
	update(e,ship)
	return true

static func stop(e) -> bool:
	if e.data.recalling:return e.fail("小队正在返艇。")
	e.data.mission=empty()
	var cancelled:=false
	for p in e.data.team:
		if p.phase in ["walking","working"]:
			Ops.cancel(e,int(p.index));cancelled=true
	return e.note("小队已停止普通作业，途中队员会在就近地点待命。" if cancelled else "已清空待执行目标，队员原地待命。")

static func finish(e,ship:Dictionary,report:String) -> void:
	var plan:Dictionary=e.data.mission
	plan.goals.clear();plan.active=false;plan.report=report
	if plan.return_after:
		if Ops.recall(e,ship):e.note(report+" 全队正在返艇。")
		else:plan.report=report+" "+e.message
	else:e.note(report)

static func update(e,ship:Dictionary) -> void:
	var plan:Dictionary=e.data.mission
	if not plan.active or e.data.recalling:return
	for patient in e.data.team:
		if patient.phase=="injured" and not Ops.has_helper(e,int(patient.index)):Ops.rescue(e,int(patient.index),ship)
	plan.goals=plan.goals.filter(func(g):return not completed(e,g))
	if plan.goals.is_empty():
		finish(e,ship,"本次行动目标已完成。")
		return
	var reason:="无可执行目标。"
	for g in plan.goals:
		if assigned(e,g):continue
		if g.job=="salvage" and plan.goals.has(goal("signal","support")):continue
		var worker:=crew_choice(e,g)
		if worker.error!="":
			reason=worker.error
			continue
		Ops.order(e,worker.index,g.site,g.job)
	if e.data.team.any(func(p):return p.phase not in ["idle","injured","aboard"]):return
	finish(e,ship,"任务提前结束 · "+reason)
