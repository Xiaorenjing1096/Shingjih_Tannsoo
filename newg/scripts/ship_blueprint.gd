extends RefCounted
const Passage = preload("res://scripts/door_passage.gd")
const Workshop = preload("res://scripts/dock_workshop.gd")
## A portable ship plan. The file contains geometry and fittings only.

const FORMAT := "star-drifter-layout"
const VERSION := 1
const MAX_BYTES := 256*1024
const MAX_NAME := 60
const STEPS := [Vector2i.UP,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT]

static func integer(value:Variant,low:int,high:int) -> bool:
	if typeof(value)!=TYPE_INT and typeof(value)!=TYPE_FLOAT:return false
	return is_finite(float(value)) and float(value)>=low and float(value)<=high and floor(float(value))==float(value)

static func _title(value:String) -> String:
	var clean:=""
	for c in value:
		var code:=c.unicode_at(0)
		if code>=32 and code!=127 and code!=0x2028 and code!=0x2029:clean+=c
		if clean.length()>=MAX_NAME:break
	clean=clean.strip_edges()
	return clean if not clean.is_empty() else "我的飞船"

static func encode(model,title:String) -> String:
	var result:={"format":FORMAT,"version":VERSION,"name":_title(title),"cells":[],"modules":[],"decorations":[]}
	for key:String in model.data.cells:
		var xy:=key.split(",")
		var cell:Array=[int(xy[0]),int(xy[1]),model.data.cells[key]]
		if cell[2]=="door":cell.append(bool(model.data.doors.get(key,true)))
		result.cells.append(cell)
	for item in model.data.modules:
		result.modules.append({"id":item.id,"x":int(item.x),"y":int(item.y),"rot":int(item.rot)})
	for item in model.data.decorations:
		result.decorations.append({"id":item.id,"x":int(item.x),"y":int(item.y),"rot":int(item.rot),"edge":item.edge,"color":item.color})
	return JSON.stringify(result)

static func _fail(reason:String) -> Dictionary:
	return {"ok":false,"error":reason,"affordable":false}

static func _xy(x:int,y:int) -> String:
	return "%d,%d"%[x,y]

static func _coord(key:String) -> Vector2i:
	var parts:=key.split(",")
	return Vector2i(int(parts[0]),int(parts[1]))

static func _keys(value:Variant,keys:Array) -> bool:
	return value is Dictionary and value.size()==keys.size() and value.has_all(keys)

static func _inside(model,x:Variant,y:Variant) -> bool:
	return integer(x,model.LIMITS.min_x,model.LIMITS.max_x) and integer(y,model.LIMITS.min_y,model.LIMITS.max_y)

static func _component(tiles:Dictionary,start:String,door_axes:Dictionary={}) -> Dictionary:
	var seen:Dictionary={start:true}
	var queue:Array[Vector2i]=[_coord(start)]
	var i:=0
	while i<queue.size():
		var cell:=queue[i]
		var previous:=_xy(cell.x,cell.y)
		i+=1
		for d:Vector2i in STEPS:
			var next:=cell+d
			var key:=_xy(next.x,next.y)
			if tiles.has(key) and not seen.has(key) and Passage.allowed(door_axes,previous,key,d):
				seen[key]=true
				queue.append(next)
	return seen

static func _partition_value(cells:Dictionary) -> int:
	var total:=0
	for kind in cells.values():
		if kind=="door":total+=2
		elif kind=="wall":total+=1
	return total

static func _fit_modules(model,plan:Dictionary,input:Array) -> String:
	# Match identical positions before relocating other modules of the same type.
	# This preserves IDs and damage even when a blueprint reorders its records.
	var exact:Dictionary={}
	var spares:Dictionary={}
	var used:Dictionary={}
	for old in model.data.modules:
		exact["%s:%d,%d"%[old.id,int(old.x),int(old.y)]]=old
		if not spares.has(old.id):spares[old.id]=[]
		spares[old.id].append(old)
	for spec in input:
		if not _keys(spec,["id","x","y","rot"]):return "设备记录字段不完整或含有额外数据。"
		if not spec.id is String or not model.blueprints.has(spec.id):return "布局中有未知的设备。"
		if not _inside(model,spec.x,spec.y) or not integer(spec.rot,0,3):return "设备坐标或朝向超出范围。"
		var size:Vector2i=model._size(spec.id,int(spec.rot))
		for dy in size.y:
			for dx in size.x:
				var key:=_xy(int(spec.x)+dx,int(spec.y)+dy)
				if plan.cells.get(key,"")!="floor":return "设备覆盖舱门、隔墙或船体外部。"
				if plan.occupied.has(key):return "布局中存在重叠的设备。"
				plan.occupied[key]=true
		var m:={"id":spec.id,"x":int(spec.x),"y":int(spec.y),"rot":int(spec.rot),"w":size.x,"h":size.y,"uid":0,"broken":false}
		var old:Dictionary=exact.get("%s:%d,%d"%[m.id,m.x,m.y],{})
		if not old.is_empty():
			m.uid=int(old.uid)
			m.broken=bool(old.broken)
			if old.get("stocked",false):m["stocked"]=true
			used[m.uid]=true
		plan.modules.append(m)
	for m in plan.modules:
		if m.uid!=0:continue
		var pool:Array=spares.get(m.id,[])
		while not pool.is_empty() and used.has(int(pool.back().uid)):pool.pop_back()
		if pool.is_empty():
			m.uid=int(plan.next_uid)
			plan.next_uid+=1
			var bill:Dictionary=model.build_cost("install",m.id,1,"combined")
			plan.cost+=int(bill.get("parts",0))
			for key in bill:
				if key!="parts":plan.materials[key]=int(plan.materials.get(key,0))+int(bill[key])
		else:
			var old:Dictionary=pool.pop_back()
			m.uid=int(old.uid)
			m.broken=bool(old.broken)
			if old.get("stocked",false):m["stocked"]=true
			used[m.uid]=true
	return ""

static func _crew_positions(model,plan:Dictionary,walkable:Dictionary) -> Array:
	var available:Dictionary={}
	for key in walkable:
		if plan.cells[key]=="floor" or plan.doors.get(key,false):available[key]=true
	if available.size()<model.data.crew.size():return []
	var positions:Array=[]
	positions.resize(model.data.crew.size())
	# Reserve every retained position before assigning displaced crew.
	for index in model.data.crew.size():
		var c:Dictionary=model.data.crew[index]
		var start:=Vector2i(roundi(float(c.x)),roundi(float(c.y)))
		var key:=_xy(start.x,start.y)
		if available.has(key):
			positions[index]=start
			available.erase(key)
	for index in positions.size():
		if positions[index]!=null:continue
		var c:Dictionary=model.data.crew[index]
		var start:=Vector2i(roundi(float(c.x)),roundi(float(c.y)))
		var nearest:=Vector2i.ZERO
		var distance:=INF
		for candidate:String in available:
			var pos:=_coord(candidate)
			var dist:=start.distance_squared_to(pos)
			if dist<distance:
				nearest=pos
				distance=dist
		available.erase(_xy(nearest.x,nearest.y))
		positions[index]=nearest
	return positions

static func _operating_deck(model,plan:Dictionary) -> Dictionary:
	var door_axes:=Passage.axes(plan.cells,plan.doors)
	var walkable:Dictionary={}
	for key in plan.cells:
		if plan.cells[key]!="wall" and not plan.occupied.has(key):walkable[key]=true
	var decks:Array=[]
	var deck_at:Dictionary={}
	var module_counts:Array[int]=[]
	for key:String in walkable:
		if deck_at.has(key):continue
		var tiles:=_component(walkable,key,door_axes)
		for cell in tiles:deck_at[cell]=decks.size()
		decks.append(tiles)
		module_counts.append(0)
	# An unfinished wing or a sealed void is legal in the in-game editor.
	# All machines must be serviceable from the same deck as the crew.
	for module in plan.modules:
		var reachable:Dictionary={}
		for cell in model._perimeter(module):
			if deck_at.has(cell):reachable[deck_at[cell]]=true
		for index in reachable:module_counts[index]+=1
	var best:Dictionary={}
	for index in decks.size():
		if module_counts[index]!=plan.modules.size():continue
		var deck:Dictionary=decks[index]
		if deck.size()<=best.size():continue
		var safe_tiles:=0
		for k in deck:
			if plan.cells[k]=="floor" or plan.doors.get(k,false):safe_tiles+=1
		if safe_tiles>=model.data.crew.size():best=deck
	return best

static func prepare(model,text:String) -> Dictionary:
	if text.is_empty() or text.length()>MAX_BYTES or text.to_utf8_buffer().size()>MAX_BYTES:
		return _fail("布局文件为空或超过 256 KiB。")
	var parser:=JSON.new()
	if parser.parse(text)!=OK:return _fail("无法解析布局 JSON，请检查文件格式。")
	var bp:Variant=parser.data
	if not _keys(bp,["format","version","name","cells","modules","decorations"]):return _fail("需要星际探索的纯布局文件。")
	if not bp.format is String or bp.format!=FORMAT or not integer(bp.version,VERSION,VERSION):return _fail("布局文件的格式或版本不受支持。")
	if not bp.name is String or bp.name.is_empty() or bp.name!=_title(bp.name):return _fail("布局名为空、过长或包含无效字符。")
	if not bp.cells is Array or bp.cells.is_empty() or bp.cells.size()>model.LIMITS.max_cells:return _fail("船体格数超出范围。")
	if not bp.modules is Array or bp.modules.size()>bp.cells.size():return _fail("设备数量超出范围。")
	if not bp.decorations is Array or bp.decorations.size()>model.MAX_DECORATIONS:return _fail("外缘挂件数量超出范围。")
	var plan:={"cells":{},"doors":{},"modules":[],"occupied":{},"decorations":[],"crew_positions":[],
		"next_uid":int(model.data.next_uid),"cost":0,"materials":Workshop.empty_materials()}
	for row in bp.cells:
		if not row is Array or row.size()<3 or row.size()>4 or not _inside(model,row[0],row[1]):return _fail("船体坐标超出范围或记录不完整。")
		if not row[2] is String or row[2] not in ["floor","wall","door"]:return _fail("布局中存在未知船体材料。")
		var key:=_xy(int(row[0]),int(row[1]))
		if plan.cells.has(key):return _fail("布局中有重复的船体格。")
		plan.cells[key]=row[2]
		if row[2]=="door":
			if row.size()!=4 or not row[3] is bool:return _fail("舱门缺少有效的开关状态。")
			plan.doors[key]=row[3]
		elif row.size()!=3:return _fail("普通地板或隔墙记录含额外数据。")
	if _component(plan.cells,plan.cells.keys()[0]).size()!=plan.cells.size():return _fail("所有船体必须沿边连接，同一张布局不能含分离的船段。")
	var error:=_fit_modules(model,plan,bp.modules)
	if error!="":return _fail(error)
	var deck:=_operating_deck(model,plan)
	if deck.is_empty():return _fail("请为每名船员预留安全落脚格，并用通道或舱门连接所有设备操作位。")
	plan.crew_positions=_crew_positions(model,plan,deck)
	var mounts:Dictionary={}
	for raw in bp.decorations:
		if not model.valid_decoration(raw,plan.cells):return _fail("外饰必须位于朝向太空的船体边缘，并使用已知配件和涂装。")
		var key:String=model._mount_key(raw)
		if mounts.has(key):return _fail("同一外缘安装位上有多个挂件。")
		mounts[key]=true
		plan.decorations.append({"id":raw.id,"x":int(raw.x),"y":int(raw.y),"rot":int(raw.rot),"edge":raw.edge,"color":raw.color})
	plan.cost+=maxi(0,plan.cells.size()-model.data.cells.size())
	plan.cost+=maxi(0,_partition_value(plan.cells)-_partition_value(model.data.cells))
	plan.cost+=maxi(0,plan.decorations.size()-model.data.decorations.size())
	var material_error:String=Workshop.material_error(model.data.materials,plan.materials)
	return {"ok":true,"error":"","name":bp.name,"cells":plan.cells.size(),"modules":plan.modules.size(),
		"decorations":plan.decorations.size(),"cost":plan.cost,"materials":plan.materials,"material_error":material_error,
		"affordable":int(model.data.parts)>=int(plan.cost) and material_error=="","plan":plan}
