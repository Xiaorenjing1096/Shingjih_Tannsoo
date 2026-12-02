extends RefCounted

const MEDICAL_JOBS := ["stabilize","heal","firstaid"]

static func patients(sim) -> Array:
	var result:Array=[]
	for i in sim.state.crew.size():
		if sim.state.crew[i].hp<=0:result.append(i)
	return result

static func attending(sim,patient:int) -> bool:
	for who in sim.state.crew:
		if who.hp>0 and who.job in MEDICAL_JOBS and int(who.dest.get("patient",-1))==patient and not who.get("blocked",false):
			return true
	return false

static func plan(sim,patient:int) -> Dictionary:
	var crew:Array=sim.state.crew
	if patient<0 or patient>=crew.size() or crew[patient].hp>0:return {}
	var victim:Dictionary=crew[patient]
	var best:Dictionary={}
	var rank:=INF
	var living:=false
	for i in crew.size():
		var who:Dictionary=crew[i]
		if who.hp<=0:continue
		living=true
		if who.job in MEDICAL_JOBS and not who.get("blocked",false):
			if int(who.dest.get("patient",-1))==patient:
				return {"mode":"active","rescuer":i,"patient":patient}
			continue
		if who.job=="remove":continue
		var dest:={"room":victim.room,"patient":patient}
		var path:Variant=sim._route(who,dest.room,sim._waypoints(dest.room,"stabilize",dest))
		if path==null:continue
		var treatment:=5.0 if i==1 else 9.0
		var score:float=treatment+path.size()/(2.5 if i==2 else 2.0)
		if who.job!="" and not who.auto:score+=3
		if score<rank:
			rank=score
			best={"mode":"crew","rescuer":i,"patient":patient,"seconds":treatment}
	if not best.is_empty():return best
	return {"mode":"pod" if living else "retry","patient":patient}

static func restore_vitals(sim,index:int,health:float) -> void:
	var who:Dictionary=sim.state.crew[index]
	sim._clear_job(index)
	who.hp=health
	who.hunger=maxf(40.0,who.hunger)
	who.energy=maxf(40.0,who.energy)
	who.task="待命"
	who.fainted=false
	who.damaged=false
	who.erase("rescue_seen")
	who["reserve_air"]=35.0

static func dispatch(sim,patient:int) -> bool:
	var offer:=plan(sim,patient)
	if offer.is_empty():return sim._reject("伤员已经恢复行动。")
	var victim:Dictionary=sim.state.crew[patient]
	match offer.mode:
		"crew":
			var i:=int(offer.rescuer)
			var dest:={"room":victim.room,"patient":patient}
			for j in sim.state.crew.size():
				var old:Dictionary=sim.state.crew[j]
				if old.job in MEDICAL_JOBS and int(old.dest.get("patient",-1))==patient:sim._interrupt(j)
			if not sim._assign(i,"stabilize",dest):return false
			victim["rescue_seen"]=true
			var who:Dictionary=sim.state.crew[i]
			who.duration=offer.seconds
			sim._notice("%s 正赶往%s身边施救。"%[who.name,victim.name],true)
		"pod":
			# The independent recovery rail stays available behind a sealed bulkhead.
			for i in sim.state.crew.size():
				var worker:Dictionary=sim.state.crew[i]
				if worker.job in MEDICAL_JOBS and int(worker.dest.get("patient",-1))==patient:
					sim._interrupt(i)
			victim.wx=float(2+7*patient);victim.wy=3.0
			sim._position(victim)
			restore_vitals(sim,patient,40.0)
			sim._notice("应急救生舱已接回%s并供氧，船员可以重新接受指令。"%victim.name,true)
		"active":return sim._reject("救援已经出发。")
		_:return sim._reject("全员失去行动能力，请恢复本阶段进度。")
	return true

static func show(host) -> void:
	var sim=host.sim
	var down:=patients(sim)
	if down.is_empty():return
	var box=host.dialog("船员求救",554)
	host.paragraph(box,"时间已暂停。确认救援后，能及时赶到的船员会自动前往。",15)
	for index in down:
		var patient:int=index
		var who:Dictionary=sim.state.crew[patient]
		who["rescue_seen"]=true
		var offer:=plan(sim,patient)
		var row=host.row(box,10)
		host.icon(row,"",40,host.CREW_COLORS[patient],patient)
		var info=host.stack(row,0);host.expand(info)
		var location: String="公共走廊" if who.room=="hall" else host.room_name(who.room)
		host.label(info,"%s   ·   %s"%[who.name,location],18,host.PAPER)
		match offer.mode:
			"crew":
				var helper:Dictionary=sim.state.crew[offer.rescuer]
				var detail:="%s 将赴现场，急救约 %d 秒。"%[helper.name,int(offer.seconds)]
				if helper.job!="" and not helper.auto:detail+=" 将暂时改派其当前工作。"
				host.paragraph(info,detail,14)
				host.button(row,"启动救援",func():issue(host,patient),"gold",40).set_meta("rescue_patient",patient)
			"pod":
				host.paragraph(info,"同伴暂时无法到场，救生轨道可将伤员送至走廊复苏。",14)
				host.button(row,"启动救生舱",func():issue(host,patient),"gold",40)
			"active":
				var helper:Dictionary=sim.state.crew[offer.rescuer]
				var status:="正在赶往现场" if not helper.route.is_empty() else "急救进度 %d%%"%roundi(100*float(helper.progress))
				host.paragraph(info,"%s  ·  %s"%[helper.name,status],14,host.MINT)
			"retry":
				host.paragraph(info,"当前全员倒地，可从阶段起点恢复。",14)
	if down.size()==sim.state.crew.size():
		host.button(box,"从本阶段重试",host.retry,"gold")
	else:
		host.button(box,"返回甲板",host.close_overlay,"ghost")
	host.persist()

static func issue(host,patient:int) -> void:
	if not host.issue("rescue",{"patient":patient}):return
	host.close_overlay()
	# The button explicitly dispatches emergency aid and resumes the simulation.
	host.sim.state.paused=false
	host.persist()
	host.refresh_play()
