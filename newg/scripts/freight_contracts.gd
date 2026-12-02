extends RefCounted
## Signed consignments travel with the ship and are settled at their receiving orbit.

const Workshop = preload("res://scripts/dock_workshop.gd")
const Activity = preload("res://scripts/dev_activity.gd")
const ORDER_SIZE := 32
const SIGNAL_SIZE := 6
const SIGNAL_SECONDS := 20 * 60
const COMPLETION_BONUS := 8
const DECK_CAPACITY := 4

static func valid(record:Variant) -> bool:
	if not record is Dictionary:return false
	if record.is_empty():return true
	if not record.get("sector") is String or not Workshop.MATERIALS.has(record.get("material")):return false
	for key in ["aboard","delivered"]:
		if not Workshop.quantity(record.get(key)):return false
	var kind:Variant=record.get("kind","bulk")
	if kind not in ["signal","bulk"]:return false
	if record.has("kind"):
		if record.get("destination") not in ["wreck","planet"]:return false
		for field in ["issuer","destination_name"]:
			if not record.get(field) is String or record[field].is_empty():return false
	if kind=="signal":
		if record.material!="silica" or record.destination!="planet":return false
		if typeof(record.get("deadline")) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(record.deadline)) or record.deadline<0:return false
	elif record.has("deadline") or record.get("expired",false):return false
	if not record.get("expired",false) is bool:return false
	if record.get("expired",false) and record.aboard==0:return false
	var size:=order_size(record)
	return int(record.delivered)<size and int(record.aboard)+int(record.delivered)<=size

static func capacity(ship:Dictionary) -> int:
	var racks:Dictionary={}
	for item in ship.modules:
		if item.id=="rack" and not item.broken and not item.has("site"):racks[int(item.uid)]=true
	var spaces:=DECK_CAPACITY
	for room in ship.rooms:
		if room.get("type","")!="cargo":continue
		var count:=0
		for uid in room.modules:
			if racks.has(int(uid)):count+=1
		spaces+=room_slots(int(room.area),count)
	return spaces

static func room_slots(area:int,racks:int) -> int:
	return mini(area,4*racks) if racks>=2 else 0

static func order_size(record:Dictionary) -> int:
	return SIGNAL_SIZE if record.get("kind","bulk")=="signal" else ORDER_SIZE

static func is_signal(route) -> bool:
	if not route.data.freight.is_empty():return route.data.freight.get("kind","bulk")=="signal"
	return route.is_ship_start() and route.data.sector=="0,0" and not route.data.operations.get("signal_closed",false)

static func issuer(route) -> String:
	if is_signal(route):return "紫砂星补给浮标"
	return "星区货运联络网" if route.is_ship_start() else str(route.ports().dock.name)

static func summary(route,ship:Dictionary) -> Dictionary:
	var order:Dictionary=route.data.freight
	var signal_order:=is_signal(route)
	var arrived:bool=order.is_empty() and route.data.operations.get("bulk_completed",false)
	var remaining:float=maxf(0,float(order.deadline)-float(route.data.ship_time)) if order.has("deadline") else (float(SIGNAL_SECONDS) if signal_order else -1.0)
	return {"sector":order.get("sector",route.data.sector),"title":"紫砂星应急补给" if signal_order else "星区大宗货运","issuer":route.freight_source_label(),
		"destination":route.freight_destination(),"destination_name":route.freight_destination_name(),
		"material":material(route),"required":route.freight_size(),"delivered":int(order.get("delivered",ORDER_SIZE if arrived else 0)),
		"aboard":int(order.get("aboard",0)),"remaining_time":remaining,"completed":arrived,"expired":order.get("expired",false),
		"capacity":capacity(ship),"reward_text":"每单位 2 零件，交齐共 12 零件" if signal_order else "每单位 1 零件，交齐另付 %d 零件"%COMPLETION_BONUS}

static func material(route) -> String:
	if not route.data.freight.is_empty():return str(route.data.freight.material)
	if is_signal(route):return "silica"
	if route.data.sector=="0,0":return "ore"
	return str(route.planet_info("planet").resources.front())

static func source_site(route,port:String,ore:String) -> String:
	var body:Dictionary=route.planet_info(port)
	for site in body.get("deposits",{}):
		if body.deposits[site].material==ore:return site
	return ""

static func load_size(ship:Dictionary,record:Dictionary) -> int:
	var free:=maxi(0,capacity(ship)-int(record.aboard))
	if record.get("expired",false):return 0
	var left:=order_size(record)-int(record.delivered)-int(record.aboard)
	return mini(left,mini(free,int(ship.materials[record.material])))

static func pickup_site(route) -> String:
	var order:Dictionary=route.data.freight
	if order.is_empty() or order.sector!=route.data.sector:return ""
	if order.get("expired",false) or int(order.aboard)+int(order.delivered)>=order_size(order):return ""
	return source_site(route,route.data.port,order.material)

static func offers(route,ship:Dictionary) -> Array:
	var choices:Array=[]
	if not route.is_sandbox() or route.data.landed or route.data.dest!="":return choices
	var record:Dictionary=route.data.freight
	var port:String=route.data.port
	if record.is_empty():
		if (route.is_ship_start() or port=="dock") and not route.data.operations.get("bulk_completed",false):
			var title:="接取补给信号" if is_signal(route) else "接取大宗运单"
			route._offer(choices,"accept_bulk","%s · %d %s"%[title,route.freight_size(),Workshop.MATERIALS[material(route)]])
		return choices
	if record.get("expired",false):
		route._offer(choices,"reclaim_bulk","收回过期运单余货 · %d"%int(record.aboard),int(ship.materials[record.material])<Workshop.CAP,"材料库存已满，请先腾出空间。")
		return choices
	if route.data.sector!=record.sector:return choices
	if source_site(route,port,record.material)!="":
		var n:=load_size(ship,record)
		var reason:="先采集%s并将登陆艇召回卸货。"%Workshop.MATERIALS[record.material]
		if int(record.aboard)>=capacity(ship) or int(record.aboard)+int(record.delivered)>=order_size(record):
			reason="本批已装妥，交货地点为%s。"%route.freight_destination_name()
		elif int(record.aboard)>0 and n==0:
			reason="已封装 %d 单位，可送至%s，也可继续采集。"%[record.aboard,route.freight_destination_name()]
		route._offer(choices,"load_bulk","封装本批 · %s ×%d"%[Workshop.MATERIALS[record.material],n],n>0,reason)
	if port==route.freight_destination():
		route._offer(choices,"deliver_bulk","签收本批 · %d 单位"%int(record.aboard),record.aboard>0,"先在产地轨道将船载原料封装。")
	return choices

static func return_sealed(ship:Dictionary,order:Dictionary) -> int:
	var quantity:=mini(int(order.aboard),Workshop.CAP-int(ship.materials[order.material]))
	ship.materials[order.material]+=quantity
	order.aboard-=quantity
	return quantity

static func expire(route,ship:Dictionary) -> void:
	var order:Dictionary=route.data.freight
	if not order.has("deadline") or order.get("expired",false) or route.data.ship_time<order.deadline:return
	var operations:Dictionary=route.data.operations if route.data.sector==order.sector else route.data.charts[order.sector].operations
	operations.signal_closed=true
	order.expired=true
	var returned:=return_sealed(ship,order)
	Activity.event("freight.expired",details(route,order,ship,returned))
	var stored:="%d 单位已回到材料库存。"%returned
	if order.aboard==0:route.data.freight={}
	else:stored+=" 库存已满，%d 单位暂存封装位，可在舰务任务中收回。"%order.aboard
	route.note("紫砂星补给信号已到期。"+stored)

static func act(route,ship:Dictionary,id:String) -> bool:
	var option:Dictionary={}
	for item in offers(route,ship):
		if item.id==id:option=item
	if option.is_empty():return route.fail("当前航程或驻地无法办理这项货运业务。")
	if not option.enabled:return route.fail(option.hint)
	if id=="accept_bulk":
		var fresh:Dictionary={"sector":route.data.sector,"material":material(route),"aboard":0,"delivered":0}
		if route.is_ship_start():
			var signal_order:=is_signal(route)
			fresh.merge({"kind":"signal" if signal_order else "bulk","issuer":issuer(route),
				"destination":route.freight_destination(),"destination_name":route.freight_destination_name()})
			if signal_order:fresh.deadline=float(route.data.ship_time)+SIGNAL_SECONDS
		route.data.freight=fresh
		Activity.event("freight.accepted",details(route,fresh,ship,0))
		return route.note("运单已签订。采集%s，在产地轨道封装后送至%s，可分批签收。"%[Workshop.MATERIALS[fresh.material],route.freight_destination_name()])
	var order:Dictionary=route.data.freight
	if id=="reclaim_bulk":
		var returned:=return_sealed(ship,order)
		Activity.event("freight.reclaimed",details(route,order,ship,returned))
		if int(order.aboard)==0:route.data.freight={}
		return route.note("已将 %d 单位过期运单余货放回材料库存。"%returned)
	if id=="load_bulk":
		var n:=load_size(ship,order)
		ship.materials[order.material]-=n
		order.aboard+=n
		Activity.event("freight.loaded",details(route,order,ship,n))
		return route.note("已封装 %d 单位%s。本船载货 %d / %d，交货地点为%s。"%[n,Workshop.MATERIALS[order.material],order.aboard,capacity(ship),route.freight_destination_name()])
	var batch:=int(order.aboard)
	var required:=order_size(order)
	var complete:bool=int(order.delivered)+batch==required
	var signal_order:=is_signal(route)
	var payment:=batch*2 if signal_order else batch+(COMPLETION_BONUS if complete else 0)
	if int(ship.parts)>Workshop.CAP-payment:return route.fail("零件库存空间不足，本批封装货物仍在船上。")
	order.delivered+=batch
	order.aboard=0
	ship.parts+=payment
	var receipt:=details(route,order,ship,batch)
	receipt["parts"]=payment
	Activity.event("freight.delivered",receipt)
	if complete:
		route.data.operations["signal_closed" if signal_order else "bulk_completed"]=true
		route.data.freight={}
		Activity.event("freight.completed",receipt)
		return route.note("全部 %d 单位已签收，末批结算 %d 零件。"%[required,payment])
	return route.note("本批签收 %d 单位，入账 %d 零件。累计 %d / %d，可继续采集。"%[batch,payment,order.delivered,required])

static func details(route,record:Dictionary,ship:Dictionary,n:int) -> Dictionary:
	return {"contract":"%d/%s/%s"%[int(route.data.seed),record.sector,record.get("kind","bulk")],"material":record.material,
		"sector":record.sector,"port":route.data.port,"destination":record.get("destination","wreck"),"quantity":n,"aboard":record.aboard,
		"delivered":record.delivered,"required":order_size(record),"capacity":capacity(ship)}
