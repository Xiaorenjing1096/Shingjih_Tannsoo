extends RefCounted
## Permanent equipment for the lander and jump drive. Sources point to deposits in
## the current sector. Refits belong to the ship, so moving sectors keeps the order.

const Workshop = preload("res://scripts/dock_workshop.gd")
const DESIGNS := {
	"field_pack": {"title":"野外电池托架","material":"ore","need":4,"preferred":"moon","benefit":"每次登陆多带 2 格电池"},
	"fuel_valve": {"title":"晶控节流器","material":"silica","need":4,"preferred":"planet","benefit":"区内跃迁少耗 2% 燃料，每段最低 4%"}
}

static func empty_record() -> Dictionary:
	return {"active":"","installed":{}}

static func valid(record:Variant) -> bool:
	if not record is Dictionary or not record.get("active") is String or not record.get("installed") is Dictionary:return false
	for id in record.installed:
		if not DESIGNS.has(id) or not record.installed[id] is bool or not record.installed[id]:return false
	return record.active=="" or (DESIGNS.has(record.active) and not record.installed.has(record.active))

static func source(route,design:Dictionary) -> Dictionary:
	for port in [design.preferred,"moon" if design.preferred=="planet" else "planet"]:
		var body:Dictionary=route.planet_info(port)
		for site in body.deposits:
			if body.deposits[site].material==design.material:
				return {"port":port,"site":site,"source_sector":route.data.sector,
					"source_body":body.name,"source_site":body.sites[site].name}
	return {}

static func offer(route,id:String,ship:Dictionary) -> Dictionary:
	var design:Dictionary=DESIGNS[id]
	var row:=source(route,design)
	var material:String=design.material
	var need:int=design.need
	var have:=int(ship.materials[material])
	var aboard:=int(route.data.cargo[material])
	var completed:bool=route.data.refits.installed.has(id)
	var tracked:bool=route.data.refits.active==id
	var step:="source"
	var hint:String
	if completed:
		step="done";hint="已装配 · "+str(design.benefit)
	elif have>=need and route.can_refit():
		step="install";hint="船载材料已齐，可在舰上装配。" if route.is_ship_start() else "已停靠船坞，可交付材料装配。"
	elif have+aboard>=need:
		step="return"
		if route.data.landed:hint="召回全队，将样品卸入飞船货舱。"
		elif route.has_yard():hint="停靠当前船坞，交料装配。"
		elif route.data.sector=="0,0" and route.data.port=="dock":hint="校准公共船坞，再停靠装配。"
		else:hint="货舱备料已齐，可在任一已停靠的船坞装配。"
	else:
		hint="到%s的%s勘探或采集，还需 %d 单位%s。"%[row.source_body,row.source_site,need-have-aboard,Workshop.MATERIALS[material]]
	row.merge({"id":id,"title":design.title,"material":material,"need":need,"have":have,"aboard":aboard,
		"benefit":design.benefit,"completed":completed,"tracked":tracked,
		"can_deliver":tracked and step=="install","step":step,"hint":hint})
	return row

static func track(route,id:String) -> bool:
	if not route.is_sandbox() or not DESIGNS.has(id):return route.fail("请选择有效的船坞改装项目。")
	if route.data.refits.installed.has(id):return route.fail("这项改装已在飞船上生效。")
	route.data.refits.active=id
	return route.note("正在追踪："+str(DESIGNS[id].title)+"。")

static func install(route,id:String,ship:Dictionary) -> bool:
	if not route.is_sandbox() or not DESIGNS.has(id) or route.data.refits.active!=id or route.data.refits.installed.has(id):
		return route.fail("请先追踪一项尚未完成的改装。")
	if not route.can_refit():return route.fail("停靠船坞后才能装配。")
	var design:Dictionary=DESIGNS[id]
	var material:String=design.material
	var need:int=design.need
	var have:=int(ship.materials[material])
	if have<need:return route.fail("船载%s还缺 %d 单位。"%[Workshop.MATERIALS[material],need-have])
	ship.materials[material]=have-need
	route.data.refits.installed[id]=true
	route.data.refits.active=""
	return route.note("%s已装配，交付%s ×%d。%s。"%[design.title,Workshop.MATERIALS[material],need,design.benefit])
