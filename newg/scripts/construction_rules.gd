extends RefCounted

const BASE_XP := [6,0,3]
const XP_STEP := 3
const MAX_LEVEL := 5
const REQUIRED := {"rack":1,"table":1,"bed":1,"cabinet":1,"battery":2,"kitchen":2,"recycler":2,"console":2,"medbed":2,"reactor":3,"oxygen":3,"nav":3}
const WORK := {"rack":5,"table":5,"bed":7,"cabinet":6,"battery":10,"kitchen":12,"recycler":11,"console":10,"medbed":12,"reactor":16,"oxygen":14,"nav":16}

static func xp(crew:Dictionary,index:int) -> int:
	return int(crew.get("build_xp",BASE_XP[clampi(index,0,2)]))

static func level(crew:Dictionary,index:int) -> int:
	return mini(MAX_LEVEL,1+floori(float(xp(crew,index))/XP_STEP))

static func required(module_id:String) -> int:
	return REQUIRED.get(module_id,1)

static func seconds(module_id:String,skill:int) -> float:
	return snappedf(float(WORK.get(module_id,6))/(1.0+0.25*(clampi(skill,1,MAX_LEVEL)-1)),0.1)

static func skill_text(crew:Dictionary,index:int) -> String:
	var lv:=level(crew,index)
	return "建造 Lv.%d · %d/%d 经验" % [lv,xp(crew,index)%XP_STEP,XP_STEP] if lv<MAX_LEVEL else "建造 Lv.%d · 满级" % lv

static func award(crew:Dictionary,index:int) -> void:
	crew.build_xp=mini((MAX_LEVEL-1)*XP_STEP,xp(crew,index)+1)

static func reason(crew:Dictionary,index:int,id:String) -> String:
	if level(crew,index)<required(id):
		return "%s 建造等级 %d，此设备需要 %d 级。请换人或先完成低级设备。" % [crew.name,level(crew,index),required(id)]
	return ""
