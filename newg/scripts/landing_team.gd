extends RefCounted

const Duties=preload("res://scripts/ship_duties.gd")

const ROLES := {"survey":"勘探","gather":"采集","support":"支援"}
const DEFAULT_ROLES := ["gather","support","survey"]

static func index_valid(value:Variant) -> bool:
	return typeof(value) in [TYPE_INT,TYPE_FLOAT] and value>=0 and value<3 and int(value)==value

static func member(index:int,role:String) -> Dictionary:
	return {"index":index,"role":role,"status":"ready"}

static func auto_prepare(ship:Dictionary) -> Dictionary:
	var team:Array=[]
	for i in mini(ship.crew.size(),DEFAULT_ROLES.size()):
		if not Duties.can_mobilize(ship,i):continue
		team.append(member(i,DEFAULT_ROLES[i]))
	return {"error":"没有可出勤的船员，等待船上任务或治疗完成。"} if team.is_empty() else {"team":team}

static func valid(team:Variant) -> bool:
	if not team is Array or team.size()>3:return false
	var indices:Array[int]=[]
	var roles:Array[String]=[]
	for m in team:
		if not m is Dictionary or not index_valid(m.get("index")) or not ROLES.has(m.get("role")):return false
		if m.get("status") not in ["ready","injured","escorted"]:return false
		if m.has("field_wound") and not m.field_wound is bool:return false
		if int(m.index) in indices or m.role in roles:return false
		indices.append(int(m.index));roles.append(m.role)
	for m in team:
		if m.has("rescuer"):
			if m.status!="escorted" or (m.rescuer!=-1 and (not index_valid(m.rescuer) or int(m.rescuer) not in indices or int(m.rescuer)==int(m.index))):return false
	return true

static func prepare(args:Dictionary,ship:Dictionary) -> Dictionary:
	var requested:Variant=args.get("team")
	if not args.has("team"):
		var index:Variant=args.get("index",ship.get("selected",0))
		if not index_valid(index):return {"error":"请选择可出勤的船员。"}
		requested=[{"index":index,"role":DEFAULT_ROLES[int(index)]}]
	if not requested is Array or requested.is_empty() or requested.size()>3:return {"error":"请选择一至三名登陆船员。"}
	var team:Array=[]
	for entry in requested:
		if not entry is Dictionary or not index_valid(entry.get("index")) or not ROLES.has(entry.get("role")):return {"error":"请为每名登陆船员选择有效岗位。"}
		var i:=int(entry.index)
		if i>=ship.crew.size():return {"error":"该船员不在船上。"}
		var who:Dictionary=ship.crew[i]
		if who.has("care"):return {"error":str(who.name)+"仍在返舰治疗，康复后可再次出勤。"}
		if who.hp<=0:return {"error":str(who.name)+"需要先接受治疗。"}
		if who.get("job","")!="" or not who.get("path",[]).is_empty():return {"error":str(who.name)+"正在执行船上任务。"}
		if ship.get("shipboard_work",false) and not Duties.can_mobilize(ship,i):return {"error":str(who.name)+"已有出勤或施工任务。"}
		team.append(member(i,entry.role))
	if not valid(team):return {"error":"每位船员和每项登陆岗位只能选择一次。"}
	return {"team":team}

static func worker(team:Array,role:String,except:int=-1) -> int:
	var fallback:=-1
	var field_worker:=-1
	for m in team:
		if m.status!="ready" or int(m.index)==except:continue
		if m.role==role:return int(m.index)
		if fallback<0:fallback=int(m.index)
		if m.role!="support" and field_worker<0:field_worker=int(m.index)
	return field_worker if role!="support" and field_worker>=0 else fallback

static func has_injured(team:Array) -> bool:
	return team.any(func(m):return m.status=="injured")

static func support(data:Dictionary) -> int:
	var primary:=worker(data.team,"survey")
	return worker(data.team,"support",primary)

static func escort(e,ship:Dictionary,index:Variant) -> bool:
	if not e.data.landed or not index_valid(index):return e.fail("请选择需要救援的队员。")
	for m in e.data.team:
		if int(m.index)!=int(index) or m.status!="injured":continue
		var helper:=worker(e.data.team,"support",int(index))
		var patient:Dictionary=ship.crew[int(index)]
		var name:String="登陆艇救生绞盘" if helper<0 else str(ship.crew[helper].name)
		var aid:=8 if helper==1 else 3
		patient.hp=minf(100,float(patient.hp)+aid)
		m.status="escorted";m.rescuer=helper
		return e.note("%s已将%s护送至登陆艇，止血恢复 %d 生命。全队可一同返船。" % [name,patient.name,aid])
	return e.fail("该队员当前无需救援。")
