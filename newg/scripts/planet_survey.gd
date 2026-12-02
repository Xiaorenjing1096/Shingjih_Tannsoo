extends RefCounted

const Activity = preload("res://scripts/dev_activity.gd")
## Planet geometry is derived from the run seed. Only discoveries and carried cargo are saved.

const Workshop = preload("res://scripts/dock_workshop.gd")
const Team = preload("res://scripts/landing_team.gd")
const MATERIAL := Workshop.MATERIALS
const CAPACITY := 16
const PROFILES := [
	["矿脊荒原","craters","cd996e",["ore","ice","silica"],["磁砂平原","露天铁脊","凝霜坑底","石英熔沟"],"失联的采矿架","矿架的抓斗仍嵌在岩层里。"],
	["冰封海盆","ice","86d4dc",["ice","fiber","silica"],["冰缘浅滩","蓝冰陡坡","休眠藻池","晶盐冰洞"],"冻海漂流舱","冰层间有一具漂流舱，冷凝器仍在运转。"],
	["硅晶峡谷","ridges","b89ddc",["silica","ice","ore"],["背风岩棚","六棱晶台","低温渗井","赤铁断崖"],"谐振阵列","古老的阵列在风中振动，露出一排完整的晶芯。"],
	["孢林湿地","forest","9dca88",["fiber","ice","ore"],["浮根洲","纤维菌毯","冻露盆地","含铁根床"],"荒废的育种棚","育种棚的菌丝桥已经延伸到裂谷对岸。"]
]
const CREW := ["经手铁矿、硅晶时多得 2 单位，适合采集。","经手水冰和纤维时多得 2 单位；支援或救护同伴时更有效。","组队担任勘探员时，首次采样多得 1 单位；主持事件时回收多得 2 单位，工程少用 1 格电池。"]
const FIELD_WORK := [
	["rig","修复采矿架","此后在本星体的主矿脊采集，每次多得 2 铁矿。",2,0],
	["condenser","架设极地充能站","立即充满地表电池，此后登陆该星体时，电池容量增加 2 格。",1,0],
	["trail","标定峡谷捷径","永久开通着陆点与事件地点间的 1 格电池步道，并补回 2 格电池。",1,2],
	["garden","培育共生菌床","此后在本星体的含冰、含铁采集点，每次采集都能额外收获 2 生物纤维。",1,0]
]

static func empty_cargo() -> Dictionary:
	return {"ore":0,"ice":0,"silica":0,"fiber":0}

static func amount(cargo:Dictionary) -> int:
	var total:=0
	for key in MATERIAL:total+=int(cargo.get(key,0))
	return total

static func valid_cargo(value:Variant) -> bool:
	if not value is Dictionary or value.size()!=4:return false
	for key in MATERIAL:
		var n:Variant=value.get(key)
		if typeof(n) not in [TYPE_INT,TYPE_FLOAT] or n<0 or n>CAPACITY or int(n)!=n:return false
	return amount(value)<=CAPACITY

static func contents(cargo:Dictionary) -> String:
	var lines:=PackedStringArray()
	for m in MATERIAL:
		if int(cargo.get(m,0))>0:lines.append("%s ×%d" % [MATERIAL[m],int(cargo[m])])
	return "空舱" if lines.is_empty() else "、".join(lines)

static func body(id:String, name:String, type:int, gen:RandomNumberGenerator, base_sites:Dictionary, base_trails:Array, authored:bool) -> Dictionary:
	var profile:Array=PROFILES[type]
	var sites:Dictionary=base_sites.duplicate(true)
	var paths:Array=base_trails.duplicate(true)
	var resources:Array=profile[3]
	var deposits:Dictionary={}
	for i in 3:
		var key:String=["ridge","spring","vein"][i]
		deposits[key]={"material":resources[i],"survey":5 if i==0 else gen.randi_range(3,5),"gather":4 if i==0 else gen.randi_range(2,4)}
	for i in 4:
		var id_site:String=["landing","ridge","spring","vein"][i]
		if not authored:
			sites[id_site].name=profile[4][i]
			sites[id_site].pos=[float(sites[id_site].pos[0])+gen.randf_range(-0.07,0.07),float(sites[id_site].pos[1])+gen.randf_range(-0.055,0.055)]
			sites[id_site].description="着陆艇可从任何地点接回队员，只有对接后材料才会进入船舱。" if i==0 else "%s附近可采集%s。" % [sites[id_site].name,MATERIAL[resources[i-1]]]
		if i>0:
			sites[id_site].material=resources[i-1]
	var event_id:String=resources[0]
	sites.signal={"name":profile[5],"pos":[gen.randf_range(0.70,0.82),gen.randf_range(0.75,0.81)],"color":"f0c77b","description":profile[6]}
	paths.append(["spring","signal",1]);paths.append(["vein","signal",1])
	var work:Array=FIELD_WORK[type]
	var event:={"title":profile[5],"text":profile[6],"material":event_id,"yield":gen.randi_range(5,7),
		"effect":work[0],"work_label":work[1],"benefit":work[2],"work_cost":work[3],"refund":work[4]}
	return {"id":id,"name":name,"biome":profile[0],"description":"%s的出勘资源以%s为主，可在返船后用于飞船改装。" % [profile[0],MATERIAL[resources[0]]],
		"pattern":profile[1],"color":profile[2],"resources":resources,"deposits":deposits,"capacity":CAPACITY,
		"sites":sites,"trails":paths,"event":event,"phase":gen.randf_range(0,TAU)}

static func bonus(explorer:int,material:String) -> int:
	if explorer==0 and material in ["ore","silica"]:return 2
	if explorer==1 and material in ["ice","fiber"]:return 2
	return 0

static func surface_event(e) -> Dictionary:
	if not e.data.landed:return {}
	var actor:=Team.worker(e.data.team,"survey")
	if e.is_sandbox():
		var present:Array=e.data.team.filter(func(m):return m.site=="signal" and m.path.is_empty())
		if present.is_empty():return {}
		actor=Team.worker(present,"survey")
	elif e.data.site!="signal":return {}
	return event_detail(e,actor)

static func event_detail(e,actor:int) -> Dictionary:
	var event:Dictionary=e.planet_info(e.data.port).event
	var choice:String=e.data.surveyed.get("signal_choice","")
	var supported:bool=e.data.event_support!=-1
	var reward:int=int(event.yield)+(2 if actor==2 else 0)+(1 if supported else 0)
	var outcome:String=e.data.surveyed.get("signal_result","")
	var work_cost:=maxi(0,int(event.work_cost)-(1 if actor==2 else 0))
	var context:="%s 回收耗 2 格电池，得 %d 单位%s。%s耗 %d 格电池，%s" % [event.text,reward,MATERIAL[event.material],event.work_label,work_cost,event.benefit]
	if e.is_sandbox():
		if supported:context+=" 同伴已架好保护绳，回收时伤害减轻。"
		else:context+=" 强行回收会使操作员受伤。可先请同伴架保护绳，或选现场工程安全处理。"
	return {"title":event.title,"text":context+" 只能执行一项。","resolved":choice!="","result":outcome,"reward":reward,
		"effect":event.effect,"work_label":event.work_label,"work_cost":work_cost,"refund":event.refund,"material":event.material,"actor":actor,"supported":supported}

static func harvest(data:Dictionary,deposit:Dictionary,action:String,actor:int=-1,site:String="",space:int=-1) -> Dictionary:
	var effect:String=data.surveyed.get("signal_effect","")
	if actor<0:actor=Team.worker(data.team,action)
	if site=="":site=data.site
	var n:=int(deposit[action])+bonus(actor,deposit.material)
	if action=="survey" and actor==2 and data.team.size()>1 and data.team.any(func(m):return m.index==2 and m.role=="survey"):n+=1
	if action=="gather" and effect=="rig" and site=="ridge":n+=2
	if space<0:space=CAPACITY-amount(data.cargo)
	var yields:Dictionary={deposit.material:mini(space,n)}
	if action=="gather" and effect=="garden" and deposit.material!="fiber" and space>n:
		yields.fiber=mini(2,space-n)
	return yields

static func surface_actions(e,ship:Dictionary) -> Array:
	var list:Array=[]
	if not e.data.landed:return list
	var excess:=overflow(ship,e.data.cargo)
	if amount(excess)>0:e._offer(list,"discard_excess","卸下超出船仓容量的样品 · "+contents(excess))
	if Team.has_injured(e.data.team):
		for m in e.data.team:
			if m.status!="injured":continue
			var helper:=Team.worker(e.data.team,"support",int(m.index))
			var rescuer:String=ship.crew[helper].name if helper>=0 else "登陆艇绞盘"
			e._offer(list,"rescue_member","%s护送%s回艇"%[rescuer,ship.crew[int(m.index)].name],true,"救援不消耗地表电池。",{"index":int(m.index)})
		return list
	if Team.worker(e.data.team,"survey")<0:return list
	var site:String=e.data.site
	var planet:Dictionary=e.planet_info(e.data.port)
	if site=="spring" and e.data.port=="planet":e._offer(list,"contact","与守泉人交谈")
	if planet.deposits.has(site):
		var deposit:Dictionary=planet.deposits[site]
		for action in ["survey","gather"]:
			if (action=="survey" and e.data.surveyed.has(site)) or (action=="gather" and e.data.trip_sites.has(site)):continue
			var charge:=1 if action=="survey" else 2
			var room:=CAPACITY-amount(e.data.cargo)
			var actor:=Team.worker(e.data.team,action)
			var button:="%s · %s / %d 格电池" % ["首次勘探" if action=="survey" else "采集",contents(harvest(e.data,deposit,action)),charge]
			if e.data.team.size()>1:button+=" · "+str(ship.crew[actor].name)
			var hint:="货舱已满，返船卸货后再出勘。" if room==0 else "地表电池不足，请返船整备。"
			e._offer(list,action,button,room>0 and e.data.charge>=charge,hint)
	elif site=="signal":
		var event:=surface_event(e)
		if not event.resolved:
			var helper:=Team.support(e.data)
			if e.is_sandbox() and helper>=0 and not event.supported:
				e._offer(list,"support_event",str(ship.crew[helper].name)+"架设保护绳",true,"同伴掩护回收，多取 1 单位材料并减轻伤害。")
			var room:=CAPACITY-amount(e.data.cargo)
			e._offer(list,"surface_event","回收 · %s ×%d / 2 格电池" % [MATERIAL[event.material],event.reward],e.data.charge>=2 and room>=event.reward,"需要 2 格电池及 %d 格空货舱。" % event.reward,{"choice":"salvage"})
			e._offer(list,"surface_event","%s · %d 格电池" % [event.work_label,event.work_cost],e.data.charge>=event.work_cost,"此项施工需要 %d 格电池。" % event.work_cost,{"choice":"map"})
	return list

static func collect(e,action:String) -> bool:
	var data:Dictionary=e.data
	if not data.landed:return e.fail("请先派遣登陆队。")
	var planet:Dictionary=e.planet_info(data.port)
	if not planet.deposits.has(data.site):return e.fail("当前不是采样地点。")
	var seen:Dictionary=data.surveyed if action=="survey" else data.trip_sites
	if seen.has(data.site):return e.fail("此地已完成首次调查。" if action=="survey" else "本次采集已经完成，返船后可再次出勘。")
	var cost:=1 if action=="survey" else 2
	if data.charge<cost:return e.fail("地表电池不足，请召回登陆艇。")
	var deposit:Dictionary=planet.deposits[data.site]
	var yields:=harvest(data,deposit,action)
	if amount(yields)<=0:return e.fail("登陆艇货舱已满，请返船卸货。")
	seen[data.site]=true
	for key in yields:data.cargo[key]+=yields[key]
	data.charge-=cost
	return e.note("已在%s装载%s。登陆艇占用 %d/%d 格，返船后入库。" % [planet.sites[data.site].name,contents(yields),amount(data.cargo),CAPACITY])

static func support_event(e,ship:Dictionary) -> bool:
	var event:=surface_event(e)
	if not e.is_sandbox() or event.is_empty() or event.resolved or event.supported:return e.fail("当前无需布设保护绳。")
	var helper:=Team.support(e.data)
	if helper<0:return e.fail("此处需要另一名可行动的队员支援。")
	e.data.event_support=helper
	return e.note("%s已为%s架好保护绳。" % [ship.crew[helper].name,ship.crew[int(event.actor)].name])

static func decide(e,choice:String,ship:Dictionary,operator_index:int=-1,prepaid:bool=false) -> bool:
	var event:=surface_event(e) if operator_index<0 else event_detail(e,operator_index)
	if event.is_empty() or event.resolved:return e.fail("当前没有待处理的地表事件。")
	var result:=""
	match choice:
		"salvage":
			if (not prepaid and e.data.charge<2) or CAPACITY-amount(e.data.cargo)<event.reward:return e.fail("电池或登陆艇剩余容量不足。")
			if not prepaid:e.data.charge-=2
			e.data.cargo[event.material]+=event.reward
			result="已将 %d 单位%s装入登陆艇。" % [event.reward,MATERIAL[event.material]]
			if e.is_sandbox():
				var i:=int(event.actor)
				var operator:Dictionary=ship.crew[i]
				var damage:=24 if not event.supported else (4 if int(e.data.event_support)==1 else 9)
				operator.hp=maxf(1,float(operator.hp)-damage)
				var hurt:bool=not event.supported or operator.hp<=10
				for m in e.data.team:
					if int(m.index)==i:
						m.field_wound=true
						if hurt:m.status="injured"
						Activity.event("surface.injured", {"crew":i, "site":"signal", "hp":operator.hp, "protected":event.supported, "needs_escort":hurt}, e.trace_salvage_action)
						break
				result+=" %s%s，生命降至 %d。"%[operator.name,"受伤待护送" if hurt else "在保护绳掩护下撤出",ceili(operator.hp)]
		"map":
			if not prepaid and e.data.charge<event.work_cost:return e.fail("当前地表电池不足。")
			if not prepaid:e.data.charge-=event.work_cost
			e.data.surveyed.signal_effect=event.effect
			e.data.charge=e.field_capacity() if event.effect=="condenser" else mini(e.field_capacity(),int(e.data.charge)+int(event.refund))
			result="已%s。%s" % [event.work_label,e.planet_info(e.data.port).event.benefit]
		_:return e.fail("请选择回收或测绘。")
	e.data.surveyed.signal_choice=choice;e.data.surveyed.signal_result=result
	e.data.event_support=-1
	return e.note(result)

static func overflow(ship:Dictionary,cargo:Dictionary) -> Dictionary:
	var stock:Dictionary=ship.get("materials",empty_cargo())
	var excess:=empty_cargo()
	for key in MATERIAL:
		excess[key]=maxi(0,int(stock.get(key,0))+int(cargo.get(key,0))-Workshop.CAP)
	return excess

static func discard_excess(e,ship:Dictionary) -> bool:
	if not e.data.landed:return e.fail("只有登陆队可以卸下地表样品。")
	var excess:=overflow(ship,e.data.cargo)
	if amount(excess)==0:return e.fail("船仓能够接收全部样品。")
	for key in excess:e.data.cargo[key]-=excess[key]
	return e.note("已在地面留下超出船仓容量的样品 · "+contents(excess)+"。")

static func settle(e,ship:Dictionary) -> bool:
	var cargo:Dictionary=e.data.cargo
	var stock:Dictionary=ship.get("materials",empty_cargo())
	if not Workshop.can_receive(stock,cargo):return e.fail("船仓余量不足，请先卸下超出容量的样品。")
	for key in MATERIAL:stock[key]=int(stock.get(key,0))+int(cargo[key])
	ship.materials=stock
	e.data.last_haul=cargo.duplicate()
	e.data.cargo=empty_cargo();e.data.trip_sites={}
	return true
