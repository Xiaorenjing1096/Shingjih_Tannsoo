extends RefCounted
## Cargo, fabrication recipes and raw-material construction in the shipyard.

const CAP := 2147483647
const MATERIALS := {"ore":"铁矿","ice":"水冰","silica":"硅晶","fiber":"生物纤维"}
const STORES := {"parts":"零件","fuel":"燃料","food":"食物","power":"电力"}
const EQUIPMENT := {
	"reactor":{"ore":2,"silica":2}, "battery":{"ore":1,"silica":2},
	"oxygen":{"ore":1,"ice":1,"silica":1}, "recycler":{"ore":1,"ice":1,"fiber":1},
	"kitchen":{"ore":2,"silica":1}, "table":{"ore":1},
	"medbed":{"ore":1,"fiber":2}, "cabinet":{"ore":1,"fiber":1},
	"nav":{"ore":1,"silica":3}, "console":{"ore":1,"silica":1},
	"bed":{"ore":1,"fiber":1}, "rack":{"ore":1}
}
const RECIPES := {
	"parts":{"name":"冶炼工程零件","inputs":{"ore":2},"outputs":{"parts":2}},
	"fuel":{"name":"水冰制推进剂","inputs":{"ice":2},"outputs":{"fuel":18}},
	"food":{"name":"加工航行口粮","inputs":{"fiber":2,"ice":1},"outputs":{"food":3}},
	"power":{"name":"制作补能电池","inputs":{"silica":1,"ice":1},"outputs":{"power":18}}
}

static func empty_materials() -> Dictionary:
	return {"ore":0,"ice":0,"silica":0,"fiber":0}

static func quantity(value:Variant) -> bool:
	if typeof(value)!=TYPE_INT and typeof(value)!=TYPE_FLOAT:return false
	return is_finite(float(value)) and float(value)>=0 and float(value)<=CAP and floor(float(value))==float(value)

static func valid_materials(stock:Variant) -> bool:
	if not stock is Dictionary or stock.size()!=MATERIALS.size():return false
	for id in MATERIALS:
		if not quantity(stock.get(id)):return false
	return true

static func can_receive(stock:Variant,cargo:Variant) -> bool:
	if not valid_materials(stock) or not cargo is Dictionary:return false
	for id in cargo:
		if not MATERIALS.has(id) or not quantity(cargo[id]) or int(stock[id])+int(cargo[id])>CAP:return false
	return true

static func cost_text(cost:Dictionary) -> String:
	var entries:=PackedStringArray()
	for id in cost:
		var label:String=MATERIALS.get(id,STORES.get(id,str(id)))
		entries.append("%s %d%s"%[label,int(cost[id]),"%" if id in ["fuel","power"] else ""])
	return "、".join(entries)

static func build_cost(action:String,module_id:String,count:int,payment:String,blueprints:Dictionary) -> Dictionary:
	if payment not in ["parts","materials","combined"] or count<1 or count>1500:return {}
	if action in ["hull","wall"]:return {"ore":count} if payment=="materials" else {"parts":count}
	if action=="door":return {"ore":count,"silica":count} if payment=="materials" else {"parts":2*count}
	if action!="install" or not EQUIPMENT.has(module_id) or not blueprints.has(module_id):return {}
	if payment=="parts":return {"parts":count*int(blueprints[module_id].cost)}
	if payment=="combined":
		var combined:Dictionary={"parts":count*int(blueprints[module_id].cost)}
		for id in EQUIPMENT[module_id]:combined[id]=int(EQUIPMENT[module_id][id])*count
		return combined
	var bill:Dictionary=EQUIPMENT[module_id].duplicate()
	for id in bill:bill[id]=int(bill[id])*count
	return bill

static func material_error(stock:Dictionary,bill:Dictionary) -> String:
	var missing:Dictionary={}
	for id in bill:
		var shortfall:=int(bill[id])-int(stock[id])
		if shortfall>0:missing[id]=shortfall
	if missing.is_empty():return ""
	return "原料不足，还缺%s。"%cost_text(missing)

static func craft_error(ship:Dictionary,recipe:Variant) -> String:
	if not ship.get("yard_access",true):return "需要停靠已解锁的星际船坞。"
	if not recipe is String or not RECIPES.has(recipe):return "请选择已有的船坞配方。"
	var spec:Dictionary=RECIPES[recipe]
	var missing:=material_error(ship.materials,spec.inputs)
	if missing!="":return missing
	for id in spec.outputs:
		var limit:int=100 if id in ["fuel","power"] else CAP
		if float(ship[id])+int(spec.outputs[id])>limit:
			return "%s库存余量不足，无法接收完整批次。"%STORES[id]
	return ""
