extends RefCounted

const DIRECTIONS := {
	"balanced":{"name":"均衡值勤","icon":"crew","hint":"优先恢复故障设备，维持 4 份口粮和 4 个零件。","chapter_hint":"船员优先响应舱室任务，空闲时协助同伴并照料饮食与休息。","food":4,"parts":4,"jobs":["repair","cook","salvage"]},
	"logistics":{"name":"后勤优先","icon":"kitchen","hint":"优先补给，备足 12 份口粮和 8 个零件。","chapter_hint":"食堂通电后，厨师自动把口粮补至 6 份。","food":12,"parts":8,"jobs":["cook","salvage","repair"]},
	"maintenance":{"name":"维护优先","icon":"recycler","hint":"先维修故障设备，备足 8 个维修零件和 4 份口粮。","chapter_hint":"进入生命维持章节后，工程师优先检修水循环，需 1 个零件。","food":4,"parts":8,"jobs":["repair","salvage","cook"]},
	"engineering":{"name":"工程优先","icon":"hull","hint":"优先为建造备料，备足 16 个零件和 4 份口粮。","chapter_hint":"货舱开放时，空闲船员自动拆解备用料，储备至少 6 个零件。","food":4,"parts":16,"jobs":["salvage","repair","cook"]}
}

static func is_routine(member:Dictionary) -> bool:
	return member.get("routine",false) and member.get("job","") in ["repair","cook","salvage","attend"]

static func can_mobilize(ship:Dictionary,index:int) -> bool:
	if index<0 or index>=ship.crew.size() or index==int(ship.get("away_crew",-1)) or index in ship.get("away_team",[]):return false
	var member:Dictionary=ship.crew[index]
	if member.hp<=0 or member.has("care"):return false
	for module in ship.get("modules",[]):
		if module.has("site") and int(module.site.builder)==index:return false
	return (not ship.get("shipboard_work",false) and is_routine(member)) or (member.get("job","")=="" and member.get("path",[]).is_empty())

static func clear_order(member:Dictionary) -> void:
	member.job=""
	member.task="待命"
	member.target={}
	member.path=[]
	member.work=0.0
	member.time=0.0
	member.progress=0.0
	member.routine=false

static func release_routine(ship:Dictionary,index:int) -> void:
	if is_routine(ship.crew[index]):clear_order(ship.crew[index])

static func preferred(job:String,index:int) -> bool:
	if job in ["calibrate","salvage","parts","pump","fuel_can","remove"]:return index==2
	if job in ["cook","meal","heal","firstaid","stabilize"]:return index==1
	return index==0
