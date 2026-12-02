extends RefCounted

const Trace = preload("res://scripts/dev_activity.gd")
## Star routes and the landing party share supplies with the ship's live deck.
signal bulletin(line:String)
const Survey = preload("res://scripts/planet_survey.gd")
const Team = preload("res://scripts/landing_team.gd")
const Medical = preload("res://scripts/ship_medical.gd")
const Field = preload("res://scripts/field_ops.gd")
const Mission = preload("res://scripts/field_mission.gd")
const Refits = preload("res://scripts/ship_refits.gd")
const ShipWorks = preload("res://scripts/ship_work_orders.gd")
const Freight = preload("res://scripts/freight_contracts.gd")
const Navigation = preload("res://scripts/free_navigation.gd")
const Encounters = preload("res://scripts/flight_encounters.gd")

const PORTS := {
	"dock":{"name":"栖灯母港","kind":"补给港","pos":[0.13,0.56],"color":"80d9c2","description":"停靠浮标为飞船补充燃料。港务处正在招募能把中继阵列运到外环的工程船。"},
	"wreck":{"name":"断环船坞","kind":"残骸带","pos":[0.38,0.27],"color":"e9b26e","description":"断裂的旧船坞仍系着一只货箱。导航扫描显示其中装有中继线圈与可用的船体零件。"},
	"grove":{"name":"苔原温室","kind":"农业站","pos":[0.40,0.75],"color":"8fc978","description":"轨道温室愿意为途经的维修队提供口粮、燃料和少量建材。"},
	"planet":{"name":"琥珀星","kind":"可登陆行星","pos":[0.69,0.55],"color":"e0a773","description":"盐原下有压电晶体。派船员驾驶登陆艇，沿地面路线勘探，再带样本返航。"},
	"relay":{"name":"守夜中继站","kind":"外环信标","pos":[0.85,0.22],"color":"a59ee8","description":"停机的信标需要线圈、晶体和一块能运输阵列的新增甲板。重新点亮它，外环航线就能恢复。"}
}
const LINKS := [["dock","wreck",12],["dock","grove",10],["wreck","planet",16],["grove","planet",12],["wreck","relay",18],["planet","relay",14]]
const SITES := {
	"landing":{"name":"登陆坪","pos":[0.15,0.65],"color":"84dcc4","description":"着陆艇停靠在背风的岩台。随时可以在这里返船。"},
	"ridge":{"name":"橙砾山脊","pos":[0.35,0.31],"color":"d79964","description":"风把一段旧输电线露了出来。顺着山脊可以找到有价值的残件。"},
	"spring":{"name":"雾泉营地","pos":[0.45,0.76],"color":"78bcb4","description":"守泉人洛珀在水汽中架起了避风棚。可以与它交谈，也能在此为地表电池充电。"},
	"vein":{"name":"晶脉裂谷","pos":[0.77,0.40],"color":"c7a5ed","description":"突出岩层的晶簇发出稳定的谐振信号，正适合修复中继阵列。"}
}
const TRAILS := [["landing","ridge",1],["landing","spring",1],["ridge","vein",2],["spring","vein",1]]
const BEARINGS := {"east":[1,0,"东"],"west":[-1,0,"西"],"north":[0,-1,"北"],"south":[0,1,"南"]}
const CLIMATES := [
	["碎铁环","磁性矿石密集，残骸回收量高。","铁砂原","炼渣脊","蒸汽绿洲","辉铁矿脉","cfa078","金属雨"],
	["冰泉湾","彗冰富集，采冰能换来大量航行燃料。","冷凝台","冰脊","热泉站","冰晶洞","8bd5de","彗冰云"],
	["风暴眼","磁风干扰引擎，每次区内跃迁还要消耗 3% 电量。","静风台","雷鸣岭","屏蔽营地","磁晶断层","b19bcc","磁暴残响"],
	["绿潮海","菌毯和温室密布，勘探与贸易的食物产量高。","浮岩台","菌岩坡","孢泉营地","辉苔深谷","9abd80","孢潮群"]
]
const SURFACE_COSTS := [[1,2,1,2],[2,1,3,1],[2,1,3,2],[1,1,2,1]]
const SALVAGE_OFFERS := [
	["拆解漂浮矿架","一支勘探队可带回 15 个零件。"],
	["捕集彗冰","蒸馏设备能提取 40% 燃料，另可回收 3 个零件。"],
	["回收风暴探针","探针上还剩 10 个零件和 12% 应急燃料。"],
	["采集漂流菌群","满载可得 12 份食物和 4 个零件。"]
]
const ROUTE_STEMS := ["霜灯","望潮","青砂","渡鸦","晚钟","赤礁","远帆","蓝灰","长汀","渡火","沧海","白鲸","星汐","木铃","银湾","铁羽","石榴","风琴","螺旋","灰曜"]
const LESSONS := [
	["unlock","启用星际船坞","在起航区母港的星图面板校准公共船坞，或在其他轨道建造自己的船坞。"],
	["dock","进入船坞","选中当前驻地，在星图中停靠星际船坞。"],
	["hull","试铺新甲板","打开船体编辑器，在现有船体边缘铺设至少一格新甲板。"],
	["decor","安装外缘装饰","选择外缘装饰，在外壳朝向太空的一侧安装附件。"],
	["blueprint","保存船体蓝图","在船坞的蓝图库中导出当前布局，方便以后载入或分享。"],
	["import","应用船体蓝图","在蓝图库选中保存的蓝图，预览布局和零件费用，确认后应用到飞船。"],
	["leave","离坞试航","离开船坞，选择一条相邻航线并跃迁。"],
	["owned","建造自有船坞","在起航母港以外的轨道打开星图，投入 12 个零件与 4% 燃料建造自己的船坞。"]
]
var data: Dictionary={}
var message: String=""
var trace_flight_action := 0
var trace_landing_action := 0
var trace_salvage_action := 0
var _ports:Dictionary={}
var _links:Array=[]
var _sites:Dictionary={}
var _trails:Array=[]
var _climate:int=0
var _sector_label:String=""
var _bodies:Dictionary={}

func contact_record() -> Dictionary:
	return {"met":false,"map":false,"traded":false,"aided":false}

func trails() -> Array:
	var edges:Array=_bodies[_active_body()].trails
	if data.get("contact",{}).get("map",false):edges=edges+[["spring","ridge",1]]
	if data.get("surveyed",{}).get("signal_effect","")=="trail":edges=edges+[["landing","signal",1]]
	return edges

func start(ship:Dictionary,mode:String="legacy",seed_value:int=0) -> void:
	trace_flight_action = 0
	trace_landing_action = 0
	trace_salvage_action = 0
	data={"version":1,"port":"dock","dest":"","flight":0.0,"duration":0.0,"jumps":0,"claimed":{},"landed":false,"site":"landing","charge":6,"explorer":0,"surveyed":{},"crystal":false,"coil":false,"beacon":false,"commission":false,"baseline":ship.cells.size(),"visited":{"dock":true}}
	data.contact=contact_record()
	data.team=[];data.last_team=[];data.last_origin="";data.event_support=-1;data.recalling=false
	_init_universe(mode,seed_value)
	if is_ship_start():
		data.port="origin"
		data.visited={"origin":true}
		ShipWorks.start(ship)
		if free_enabled():
			Navigation.attach(self,"origin",ship)
	sync_team(ship)
	sync_yard(ship)
	message="进入%s，可以自由选择航路与建设地点。" % sector_name() if is_sandbox() else "已抵达栖灯母港。港务处委托你运送中继阵列。"

func _init_universe(mode:String,seed_value:int) -> void:
	data.mode="sandbox" if mode in ["sandbox","ship_sandbox","free_sandbox"] else "tutorial"
	if mode in ["ship_sandbox","free_sandbox"]:
		data.ship_start=true
		data.ship_time=0.0
	if mode=="free_sandbox":data.nav=Navigation.fresh()
	data.seed=_run_seed(seed_value)
	data.sector="0,0"
	data.sector_to=""
	data.charts={}
	data.sectors_seen=1
	data.origin_story=not is_sandbox()
	data.yards={}
	data.operations={}
	data.refits=Refits.empty_record()
	data.freight={}
	data.freight_coach="first" if is_sandbox() else "off"
	data.mission=Mission.empty()
	data.flight_plan=[]
	data.cargo=Survey.empty_cargo()
	data.last_haul=Survey.empty_cargo()
	data.trip_sites={}
	data.tutorial_enabled=not is_sandbox()
	data.guide={}
	data.docked=false
	# Existing v0.4 captains already commissioned their ship at the public dock.
	if mode=="legacy":
		data.yards.dock="public"
		data.docked=data.port=="dock" and data.dest=="" and not data.landed
		data.guide.unlock=true
		if data.docked: data.guide.dock=true
	_build_chart()

func is_sandbox() -> bool:
	return data.get("mode","tutorial")=="sandbox"

func is_ship_start() -> bool:
	return data.get("ship_start",false)

func free_enabled() -> bool:
	return data.has("nav")

func nav_targets() -> Array[String]:
	var result:Array[String]=[]
	for id in _ports:
		if id!="space":result.append(str(id))
	return result

func nav_position() -> Vector2:
	return Navigation.vector(data.nav.pos)

func nav_position_of_at(target:String,at_time:float) -> Vector2:
	return Navigation.body_position(self,target,at_time)

func nav_position_of(target:String) -> Vector2:
	return nav_position_of_at(target,float(data.ship_time))

func nav_body_id(id:String) -> String:
	return "%d/%s/%s"%[int(data.seed),data.sector,id]

func nav_known(cell:Vector2i) -> bool:
	return data.nav.explored.get(data.sector,{}).has("%d,%d"%[cell.x,cell.y])

func nav_plan(target:String,ship:Dictionary) -> Dictionary:
	return Navigation.plan(self,target,ship)

func _signal_baseline() -> Vector2:
	return nav_position_of_at("origin" if _ports.has("origin") else "relay",0.0)

func flight_contacts(ship:Dictionary) -> Array:
	if not free_enabled():return []
	return Encounters.visible(data.nav,int(data.seed),data.sector,_signal_baseline(),nav_position_of_at("planet",0),nav_position(),ship)

func scan_flight_contacts(ship:Dictionary,from:Vector2,to:Vector2) -> bool:
	var messages:=Encounters.scan(data.nav,int(data.seed),data.sector,_signal_baseline(),nav_position_of_at("planet",0),from,to,ship)
	for line in messages:note(line)
	return not messages.is_empty()

func trace_nav_event(event:String,fields:Dictionary) -> void:
	if not fields.has("leg_id"):fields.leg_id=data.nav.leg_id
	Trace.event(event,fields,trace_flight_action)

func can_refit() -> bool:
	return is_ship_start() or yard_access()

func freight_size() -> int:
	return Freight.SIGNAL_SIZE if Freight.is_signal(self) else Freight.ORDER_SIZE

func freight_destination() -> String:
	return str(data.freight.get("destination","planet" if Freight.is_signal(self) else "wreck"))

func freight_destination_name() -> String:
	if data.freight.has("destination_name"):return str(data.freight.destination_name)
	if not data.freight.is_empty() and data.freight.sector!=data.sector:
		return legacy_freight_port_name("wreck",data.freight.sector)
	return str(_ports[freight_destination()].name)

func freight_source_label() -> String:
	if data.freight.has("issuer"):return str(data.freight.issuer)
	if not data.freight.is_empty() and data.freight.sector!=data.sector:
		return legacy_freight_port_name("dock",data.freight.sector)
	return Freight.issuer(self)

func legacy_freight_port_name(port:String,sector:String) -> String:
	if sector=="0,0" and data.origin_story:return str(PORTS[port].name)
	var gen:=sector_generator(sector)
	gen.randi_range(0,CLIMATES.size()-1)
	var stem:String=ROUTE_STEMS[gen.randi_range(0,ROUTE_STEMS.size()-1)]
	return stem+("锚地" if port=="dock" else "废港")

func freight_summary(ship:Dictionary) -> Dictionary:
	return Freight.summary(self,ship)

func freight_coach_stage() -> String:
	return str(data.get("freight_coach","off"))

func _restore_freight_coach() -> bool:
	if data.has("freight_coach"):
		return data.freight_coach in ["first","handoff","off"]
	# Older saves have receipts but no tutorial flag. Respect experience from any chart.
	var experienced:bool=data.operations.get("bulk_completed",false) or int(data.freight.get("delivered",0))>0
	for chart in data.charts.values():
		if chart.operations.get("bulk_completed",false):
			experienced=true
			break
	data.freight_coach="first" if is_sandbox() and not experienced else "off"
	return true

func _advance_freight_coach(action:String) -> void:
	var before:=freight_coach_stage()
	if before=="first" and action=="deliver_bulk":
		data.freight_coach="handoff"
		data.freight_handoff_port=data.port
	elif before=="handoff" and (data.port!=data.get("freight_handoff_port","wreck") or data.dest!=""):
		data.freight_coach="off"
	if before!=freight_coach_stage():
		Trace.event("freight.guide_stage",{"from":before,"to":freight_coach_stage(),"trigger":action})

func _run_seed(value:int) -> int:
	return randi_range(1,2147483646) if value==0 else maxi(1,value & 0x7fffffff)

func to_sandbox(ship:Dictionary,seed_value:int=0) -> bool:
	if is_sandbox():return fail("当前已是无尽探索。")
	data.mode="sandbox"
	data.freight_coach="first"
	data.origin_story=true
	data.tutorial_enabled=false
	if seed_value!=0:data.seed=_run_seed(seed_value)
	_build_chart()
	if data.landed:Field.init(self)
	sync_yard(ship)
	return note("飞船和当前星区已记入无尽航图。在中继站可选择新的星区航向。")

func ports() -> Dictionary:return _ports
func links() -> Array:return _links
func _active_body() -> String:return "moon" if data.port=="moon" else "planet"
func sites() -> Dictionary:return _bodies[_active_body()].sites
func planet_info(port:String) -> Dictionary:return _bodies.get(port,{})
func crew_bonus(index:int) -> String:return Survey.CREW[index] if index>=0 and index<Survey.CREW.size() else ""
func surface_event() -> Dictionary:return Survey.surface_event(self)
func surface_actions(ship:Dictionary) -> Array:return Survey.surface_actions(self,ship)

func field_position(index:int) -> Vector2:return Field.position(self,index)
func field_actions(index:int,site:String,ship:Dictionary) -> Array:return Field.actions(self,index,site,ship)
func field_capacity(count:int=-1) -> int:
	var n:int=data.team.size() if count<0 else count
	var base:=8 if data.surveyed.get("signal_effect","")=="condenser" else 6
	if not is_sandbox():return base
	return base+3*maxi(0,n-1)+(2 if data.refits.installed.has("field_pack") else 0)

func refit_offers(ship:Dictionary) -> Array:
	var options:Array=[]
	if is_sandbox():
		for id in Refits.DESIGNS:options.append(Refits.offer(self,id,ship))
	return options

func sync_team(ship:Dictionary) -> void:
	var away:Array=[]
	if data.landed:
		for m in data.team:away.append(int(m.index))
	ship.away_team=away
	ship.away_crew=-1 if away.is_empty() else int(away.front())

func sector_name() -> String:return _sector_label
func sector_summary() -> String:
	if _home_story():return "外环起航区，联络各站点可获取工程物资。"
	return "%s  ·  %s" % [CLIMATES[_climate][0],CLIMATES[_climate][1]]

func _home_story() -> bool:
	return bool(data.get("origin_story",false)) and data.get("sector","0,0")=="0,0"

func sector_generator(key:String) -> RandomNumberGenerator:
	var gen:=RandomNumberGenerator.new()
	gen.seed=("%d/%s" % [int(data.seed),key]).hash()
	return gen

func _build_chart() -> void:
	var key:String=data.sector
	var gen:=sector_generator(key)
	_climate=gen.randi_range(0,CLIMATES.size()-1)
	var stem:String=ROUTE_STEMS[gen.randi_range(0,ROUTE_STEMS.size()-1)]
	_sector_label="外环起航区" if _home_story() else "%s%s（%s）" % [stem,CLIMATES[_climate][0],key]
	_ports=PORTS.duplicate(true)
	_links=LINKS.duplicate(true)
	_sites=SITES.duplicate(true)
	_trails=TRAILS.duplicate(true)
	if _home_story():
		_climate=0
		if is_sandbox():
			_ports.dock.description="曾为中继工程提供补给的母港。工程班在此提供燃料、岸电与船坞服务。"
			_ports.wreck.description="断裂的船坞仍留有旧式货柜。扫清打捞区也能在这里建自己的轨道设施。"
			_ports.planet.description="琥珀星的盐原下有压电晶体，守泉人仍驻守在雾泉营地。"
			_ports.relay.kind="跨区星门"
			_ports.relay.description="沙盒航行图已接入守夜中继站。选择东、西、南、北任一航向，可穿越至相邻星区。"
			_sites.vein.description="岩层中的矿样可以换取飞船扩建所需的零件。"
		_build_bodies()
		return
	var names:={"dock":stem+"锚地","wreck":stem+"废港","grove":stem+"补给站","planet":stem+"星","relay":stem+"星门"}
	var descriptions:={"dock":"岸电与燃料软管随时待命，可安全整备飞船。","wreck":"废港的封存货仓还保存着旧零件。","grove":"补给合作社出售货运舱，同时为过往船员备有一批补给。","planet":"可以派遣登陆队寻找物资和当地居民。","relay":"从这里可驶向东、西、南、北相邻星区，也可以返回沿途建造的船坞。"}
	if is_ship_start():
		names.dock=stem+"补给浮标"
		names.wreck=stem+"残骸带"
		_ports.dock.kind="无人补给浮标"
		descriptions.dock="与无人浮标对接，可补充燃料和船电。"
		descriptions.relay="通往相邻星区的航道信标。"
		if key=="0,0":names.planet="紫砂星"
	elif key=="0,0":descriptions.dock+=" 工程班可用 4 个零件校准船坞，签发本局施工许可。"
	for id in _ports:
		_ports[id].name=names[id];_ports[id].description=descriptions[id]
		_ports[id].pos=[float(_ports[id].pos[0])+gen.randf_range(-0.035,0.035),float(_ports[id].pos[1])+gen.randf_range(-0.060,0.060)]
	_ports.planet.color=CLIMATES[_climate][6]
	_ports.relay.kind="跨区星门"
	_ports.anomaly={"name":stem+str(CLIMATES[_climate][7]),"kind":"异常信号","color":"e7c079","pos":[gen.randf_range(0.64,0.75),gen.randf_range(0.82,0.90)],"description":"信号窗口只够执行一项任务。%s也可用这次机会测绘本区航道，此后每次区内跃迁少耗 3%% 燃料。" % str(SALVAGE_OFFERS[_climate][1])}
	var extra_edge:Array=[["dock","planet"],["grove","wreck"],["grove","relay"]][gen.randi_range(0,2)]
	_links.append([extra_edge[0],extra_edge[1],14])
	_links.append(["anomaly","planet",9]);_links.append(["anomaly",["grove","dock","relay"][gen.randi_range(0,2)],13])
	for edge in _links:edge[2]=clampi(int(edge[2])+gen.randi_range(-3,4),6,22)
	if is_ship_start() and key=="0,0":
		_ports.origin={"name":"启航坐标","kind":"深空航点","pos":[0.44,0.50],"color":"84d9ca","description":"飞船进入星区时记录的导航坐标。紫砂星就在一个航段之外。"}
		_links.append_array([["origin","planet",10],["origin","dock",7],["origin","moon",8]])
	for i in _trails.size():_trails[i][2]=SURFACE_COSTS[_climate][i]
	if gen.randi_range(0,3)==0:_trails.append(["landing","vein",3])
	for i in 4:_sites[["landing","ridge","spring","vein"][i]].name=CLIMATES[_climate][2+i]
	_sites.landing.description="小艇停靠在%s的避风处。返船可为下一次地表远征重整电池。" % _ports.planet.name
	_sites.ridge.description="裸露的岩脊上散布着可拆解金属，工程师能回收更多。"
	_sites.vein.description="这里有可开采的当地矿层，样本与可用零件会运回船上。"
	_sites.spring.description="泉边有一处守泉人驿站，可以交易并打听当地步道。"
	_build_bodies()
	if free_enabled():
		_ports.space={"name":"深空坐标","kind":"自由空间","color":"9fd6ca","pos":[0.5,0.5],"description":"飞船的实际位置由航图格坐标确定。"}

func _build_bodies() -> void:
	var gen:=RandomNumberGenerator.new()
	gen.seed=("%d/%s/surface" % [int(data.seed),data.sector]).hash()
	var home:bool=data.sector=="0,0"
	var primary:=_climate
	if is_ship_start() and home:primary=2
	elif is_sandbox() and home and primary==0:primary=3
	_bodies={"planet":Survey.body("planet",_ports.planet.name,primary,gen,_sites,_trails,_home_story())}
	if not is_sandbox():return
	var moon_type:int=0 if home else (primary+gen.randi_range(1,3))%4
	var moon_name:String=_ports.planet.name.trim_suffix("星")+["铁卫","冰卫","晶卫","苔卫"][moon_type]
	var moon_paths:=TRAILS.duplicate(true)
	for i in moon_paths.size():moon_paths[i][2]=SURFACE_COSTS[moon_type][i]
	var moon:=Survey.body("moon",moon_name,moon_type,gen,SITES,moon_paths,false)
	if home and "fiber" not in _bodies.planet.resources:
		moon.resources=moon.resources.duplicate()
		moon.resources[1]="fiber";moon.deposits.spring.material="fiber"
		moon.sites.spring.name="霜苔洼地";moon.sites.spring.material="fiber"
		moon.sites.spring.description="低洼岩层的霜苔可提供生物纤维。"
	_bodies.moon=moon
	_ports.moon={"name":moon.name,"kind":"可登陆卫星","pos":[gen.randf_range(0.16,0.23),gen.randf_range(0.16,0.23)],
		"color":moon.color,"description":moon.description}
	_links.append(["dock","moon",gen.randi_range(6,9)])
	_links.append(["moon","planet",gen.randi_range(8,12)])

func _switch_body(next_port:String) -> void:
	var prior:=_active_body()
	var next:="moon" if next_port=="moon" else "planet"
	if prior==next:return
	var bodies:Dictionary=data.operations.get("bodies",{})
	bodies[prior]={"surveyed":data.surveyed,"contact":data.contact}
	var record:Dictionary=bodies.get(next,{})
	data.surveyed=record.get("surveyed",{})
	data.contact=record.get("contact",contact_record())
	bodies.erase(next)
	data.operations.bodies=bodies

func _coordinate_valid(value:Variant) -> bool:
	if not value is String:return false
	var xy:PackedStringArray=value.split(",")
	if xy.size()!=2 or not xy[0].is_valid_int() or not xy[1].is_valid_int():return false
	return (str(int(xy[0]))+","+str(int(xy[1])))==value

func _local_record() -> Dictionary:
	return {"claimed":data.claimed.duplicate(true),"surveyed":data.surveyed.duplicate(true),
		"visited":data.visited.duplicate(true),"contact":data.contact.duplicate(true),
		"yards":data.yards.duplicate(true),"operations":data.operations.duplicate(true)}

func _record_valid(record:Variant) -> bool:
	if not record is Dictionary:return false
	for key in ["claimed","surveyed","visited","contact","yards","operations"]:
		if not record.get(key) is Dictionary:return false
	return record.operations.get("bulk_completed",false) is bool and record.operations.get("signal_closed",false) is bool

func _arrive_sector() -> void:
	data.charts[data.sector]=_local_record()
	var next:String=data.sector_to
	var remembered:bool=data.charts.has(next)
	var record:Dictionary=data.charts.get(next,{})
	data.sector=next;data.sector_to=""
	if remembered:data.charts.erase(next)
	else:data.sectors_seen+=1
	for key in ["claimed","surveyed","visited","yards","operations"]:data[key]=record.get(key,{})
	data.contact=record.get("contact",contact_record())
	data.docked=false
	_build_chart()

func has_yard() -> bool:
	return data.get("yards",{}).has(data.port)

func yard_access() -> bool:
	return has_yard() and bool(data.get("docked",false)) and data.dest=="" and not data.landed

func sync_yard(ship:Dictionary) -> void:
	ship["yard_access"]=yard_access()

func record_edit(action:String) -> void:
	if not yard_access():return
	if action=="hull":data.guide.hull=true
	elif action in ["decorate","decoration","decor","place_decor"]:data.guide.decor=true
	elif action=="blueprint_export":data.guide.blueprint=true
	elif action=="blueprint_import":data.guide["import"]=true

func guidance() -> Dictionary:
	var done:=0
	var next:Array=[]
	for step in LESSONS:
		if data.guide.get(step[0],false):done+=1
		elif next.is_empty():next=step
	return {"title":"船坞教学已完成" if next.is_empty() else next[1],"text":"工程记录已归档，继续探索和改造飞船。" if next.is_empty() else next[2],"done":done,"total":LESSONS.size(),"complete":next.is_empty(),"next":"" if next.is_empty() else next[0]}

func lesson() -> String:return str(guidance().text)

func restore(saved:Variant) -> bool:
	trace_flight_action = 0
	trace_landing_action = 0
	trace_salvage_action = 0
	if not saved is Dictionary or int(saved.get("version",0))!=1: return false
	if not saved.has_all(["port","dest","flight","duration","jumps","claimed","landed","site","charge","explorer","surveyed","crystal","coil","beacon","baseline","visited"]): return false
	if not SITES.has(saved.site) and saved.site!="signal": return false
	if not saved.claimed is Dictionary or not saved.surveyed is Dictionary or not saved.visited is Dictionary: return false
	if not Team.index_valid(saved.explorer) or int(saved.baseline)<1 or float(saved.flight)<0: return false
	data=saved.duplicate(true)
	if not data.get("ship_start",false) is bool:return false
	if is_ship_start():
		if data.get("mode","")!="sandbox" or typeof(data.get("ship_time")) not in [TYPE_INT,TYPE_FLOAT]:return false
		if not is_finite(float(data.ship_time)) or float(data.ship_time)<0:return false
	data.refits=data.get("refits",Refits.empty_record())
	data.freight=data.get("freight",{})
	if not Freight.valid(data.freight):return false
	if not data.freight.is_empty() and not _coordinate_valid(data.freight.sector):return false
	data.mission=data.get("mission",Mission.empty())
	if not Refits.valid(data.refits):return false
	data.cargo=data.get("cargo",Survey.empty_cargo())
	data.last_haul=data.get("last_haul",Survey.empty_cargo())
	data.trip_sites=data.get("trip_sites",{})
	if not Survey.valid_cargo(data.cargo) or not Survey.valid_cargo(data.last_haul) or not data.trip_sites is Dictionary:return false
	if not data.landed and Survey.amount(data.cargo)>0:return false
	data["commission"]=data.get("commission",false)
	var keeper:Variant=data.get("contact",{})
	if not keeper is Dictionary:return false
	data.contact=contact_record()
	for key in data.contact:data.contact[key]=bool(keeper.get(key,false))
	if not data.has("sector"):
		_init_universe("legacy",int(19381+float(data.baseline)))
	else:
		if not _coordinate_valid(data.sector) or not data.has_all(["seed","mode","charts","yards","operations","guide","docked","sectors_seen","sector_to","origin_story","tutorial_enabled"]):return false
		if data.mode not in ["sandbox","tutorial"] or not data.charts is Dictionary or not data.yards is Dictionary or not data.operations is Dictionary or not data.guide is Dictionary:return false
		for key in data.charts:
			if not _coordinate_valid(key) or not _record_valid(data.charts[key]):return false
		if not data.operations.get("bulk_completed",false) is bool or not data.operations.get("signal_closed",false) is bool:return false
		if not data.freight.is_empty():
			if not is_sandbox():return false
			var origin:String=data.freight.sector
			if origin!=data.sector and not data.charts.has(origin):return false
			var port_record:Dictionary=data.operations if origin==data.sector else data.charts[origin].operations
			if port_record.get("bulk_completed",false):return false
			if data.freight.get("kind","bulk")=="signal":
				if not is_ship_start() or origin!="0,0":return false
				if bool(port_record.get("signal_closed",false))!=bool(data.freight.get("expired",false)):return false
		if data.sector_to!="" and (not _coordinate_valid(data.sector_to) or data.dest!="relay" or data.port!="relay"):return false
		if not _restore_freight_coach():return false
		_build_chart()
	if free_enabled() and (not is_ship_start() or not Navigation.valid(self,data.nav)):return false
	if not _ports.has(data.port) or (data.dest!="" and not _ports.has(data.dest)):return false
	data.flight_plan=data.get("flight_plan",[])
	if not data.flight_plan is Array:return false
	if not data.flight_plan.is_empty():
		if not is_sandbox() or data.sector_to!="" or data.dest!=data.flight_plan.front() or course_cost(data.flight_plan)<0:return false
	if data.landed and (not _bodies.has(data.port) or not sites().has(data.site) or data.dest!=""):return false
	var leader:=int(data.explorer)
	data.team=data.get("team",[Team.member(leader,Team.DEFAULT_ROLES[leader])] if data.landed else [])
	data.last_team=data.get("last_team",[])
	data.last_origin=data.get("last_origin","")
	if not data.last_origin is String:return false
	data.event_support=data.get("event_support",-1)
	if not Team.valid(data.team) or not Team.valid(data.last_team):return false
	if data.landed==data.team.is_empty():return false
	if data.landed and int(data.team.front().index)!=leader:return false
	if data.event_support!=-1 and (not data.landed or not Team.index_valid(data.event_support) or Field.member(self,int(data.event_support)).is_empty()):return false
	if not Field.restore(self) or not Mission.valid(self):return false
	message="已接续航行记录。"
	return true

func cost(a:String,b:String,edges:Array=[]) -> int:
	for link in edges if not edges.is_empty() else _links:
		if (a==link[0] and b==link[1]) or (b==link[0] and a==link[1]):
			if edges.is_empty() and is_sandbox():
				var discount:=3 if data.operations.get("mapped",false) else 0
				if data.refits.installed.has("fuel_valve"):discount+=2
				return maxi(4,int(link[2])-discount)
			return int(link[2])
	return -1

func extra(ship:Dictionary) -> int:
	return maxi(0,ship.cells.size()-int(data.baseline))

## Stops exclude the current port. Check every leg before authorizing any fuel use.
func course_cost(stops:Variant) -> int:
	if not stops is Array or stops.is_empty() or stops.size()>=_ports.size():return -1
	var previous:String=data.port
	var visited:Array=[previous]
	var total:=0
	for port in stops:
		if not port is String or not _ports.has(port) or port in visited:return -1
		var price:=cost(previous,port)
		if price<0:return -1
		total+=price
		visited.append(port)
		previous=port
	return total

func depart(to:String,ship:Dictionary) -> bool:
	if free_enabled():return Navigation.steer(self,ship,to,"auto")
	var reason:=travel_reason(to,ship)
	if reason!="":return fail(reason)
	var amount:=cost(data.port,to)
	ship.fuel-=amount
	_undock(ship)
	ship.power=maxf(0.0,float(ship.power)-(6.0 if not _home_story() and _climate==2 else 3.0))
	data.dest=to
	data.duration=4.0+amount*0.16
	data.flight=data.duration
	data.jumps+=1
	if data.guide.get("undocked",false):data.guide.leave=true
	return note("已进入前往%s的航道，消耗 %d%% 燃料。" % [_ports[to].name,amount])

func goal(ship:Dictionary) -> String:
	if is_sandbox():
		if data.tutorial_enabled:return lesson()
		if not data.flight_plan.is_empty():
			return "已确认航行至%s，下一站%s。"%[_ports[data.flight_plan.back()].name,_ports[data.dest].name]
		if not data.freight.is_empty():
			var order:Dictionary=data.freight
			var progress:="%s运单 · 已交 %d/%d，已封装 %d。"%[Survey.MATERIAL[order.material],order.delivered,freight_size(),order.aboard]
			if order.get("expired",false):return "信号已过期，请在舰务任务中收回封装余货。"
			if order.sector!=data.sector:return progress+"签约星区为 "+str(order.sector)+"。"
			if order.aboard>0:return progress+"本批交货港为"+freight_destination_name()+"。"
			return progress+"可从运单选择产地，派队采集并在产地轨道封装。"
		if data.refits.active!="":
			var project:=Refits.offer(self,data.refits.active,ship)
			return "%s · %s"%[project.title,project.hint]
		if freight_coach_stage()=="first" and is_ship_start():return "舰上已收到%s的信号，可以接单或自行选择航线。"%freight_source_label()
		if freight_coach_stage()=="first" and data.port=="dock" and data.dest=="":
			return "%s正在收购%s，可在甲板或航图接单并查看产地。"%[_ports.dock.name,Survey.MATERIAL[Freight.material(self)]]
		return "%s  ·  已访问 %d 个星区。由星门选择下一片星域。" % [sector_name(),data.sectors_seen]
	if data.beacon: return "外环信标已上线，自由探索与扩建已开放。"
	if extra(ship)<6: return "为运输中继阵列增设甲板（%d / 6 格）。" % extra(ship)
	if not data.coil: return "飞往断环船坞，回收中继线圈。"
	if not data.crystal: return "登陆琥珀星，在晶脉裂谷采集晶体。"
	return "飞往守夜中继站，安装阵列并恢复信标。"

func travel_reason(to:String,ship:Dictionary) -> String:
	if free_enabled():return nav_plan(to,ship).reason
	if data.dest!="": return "正在跃迁。"
	if data.landed: return "先把登陆队接回飞船。"
	if _yard_busy(ship):return "船坞还有设备在施工，请先完工或取消工单。"
	if not _ports.has(to) or to==data.port: return "已停靠在此。"
	var fuel_cost:=cost(data.port,to)
	if fuel_cost<0: return "没有直达航线，请沿星图连线中转。"
	if float(ship.fuel)<fuel_cost: return "燃料不足，可先转供备用油或选择较短航段。没有可飞航段时，可呼叫应急牵引。" if is_ship_start() else "燃料不足，可呼叫应急拖船返港。"
	return _drive_reason(ship)

func _drive_reason(ship:Dictionary) -> String:
	if float(ship.power)<5: return "跃迁需要至少 5% 电量，可在甲板修整或呼叫拖船。"
	var navigation:Dictionary={}
	for room in ship.rooms:
		if room.powered:
			for station in room.modules: navigation[int(station)]=true
	var nav:=false
	var helm:=false
	for item in ship.modules:
		if item.broken or item.has("site") or not navigation.has(int(item.uid)):continue
		if ship.get("hauls",{}).get(str(int(item.uid)),{}).get("leg","")=="carry":continue
		if item.id=="nav":nav=true
		if item.id=="console":helm=true
	if not nav or not helm:return "跃迁需要已供电的导航台和控制台。可在甲板重新布置设备。"
	return ""

func needs_tow(ship:Dictionary) -> bool:
	if data.port=="dock" or data.dest!="" or data.landed:return false
	if _drive_reason(ship)!="":return true
	if free_enabled():
		return float(ship.fuel)+Navigation.EPSILON<float(nav_plan("dock",ship).outbound)
	for edge in _links:
		var other:String=edge[1] if edge[0]==data.port else edge[0]
		if edge[0]!=data.port and edge[1]!=data.port:continue
		if cost(data.port,other)<=ship.fuel:return false
	return true

func _yard_busy(ship:Dictionary) -> bool:
	if is_ship_start() or not yard_access():return false
	for item in ship.modules:
		if item.has("site"):return true
	return false

func _undock(ship:Dictionary) -> void:
	if data.docked:
		data.docked=false
		data.guide.undocked=true
	sync_yard(ship)

func _neighbor(direction:String) -> String:
	var xy:PackedStringArray=str(data.sector).split(",")
	var move:Array=BEARINGS[direction]
	return "%d,%d" % [int(xy[0])+int(move[0]),int(xy[1])+int(move[1])]

func _offer(list:Array,id:String,label:String,enabled:bool=true,hint:String="",args:Dictionary={}) -> void:
	list.append({"id":id,"label":label,"args":args,"enabled":enabled,"hint":hint})

func port_actions(ship:Dictionary) -> Array:
	var choices:Array=[]
	if data.is_empty() or data.dest!="" or data.landed:return choices
	var port:String=data.port
	if has_yard():
		if yard_access():_offer(choices,"leave_yard","离开船坞")
		else:_offer(choices,"dock_yard","停靠星际船坞")
	elif not is_ship_start() and data.sector=="0,0" and port=="dock":
		_offer(choices,"unlock_yard","校准公共船坞 · 4 零件",ship.parts>=4,"需 4 个零件。母港工程物资或船员拆解可补足。")
	elif not is_ship_start():
		_offer(choices,"build_yard","建造自有船坞 · 12 零件 / 4% 燃料",ship.parts>=12 and ship.fuel>=4,"需 12 个零件和 4% 燃料。船坞将常驻此轨道。")
	if not is_sandbox():return choices
	choices.append_array(Freight.offers(self,ship))
	if is_ship_start() and needs_tow(ship):
		_offer(choices,"tow","呼叫应急牵引 · 返回补给浮标")
	match port:
		"dock":
			_offer(choices,"refuel","对接浮标 · 加满燃料" if is_ship_start() else "靠港整备 · 加满燃料")
			if not data.claimed.get(port,false):_offer(choices,"claim","领取工程物资")
			if data.sector!="0,0":_offer(choices,"home_tow","长程牵引 · 返回起航区补给浮标" if is_ship_start() else "呼叫长程拖船 · 返回起航区母港")
		"wreck","grove":
			if not data.claimed.get(port,false):_offer(choices,"claim","回收残骸物资" if port=="wreck" else "领取温室补给")
			if port=="grove" and not data.operations.get("cargo",false):
				_offer(choices,"load_freight","接取补给运单 · 2 食物",ship.food>=2,"在残骸带交货可获 9 个零件。")
			if port=="wreck" and data.operations.get("cargo",false) and not data.operations.get("delivered",false):
				_offer(choices,"deliver_freight","交付补给货箱 · 9 零件")
		"anomaly":
			if not data.operations.has("encounter"):
				_offer(choices,"recover_signal",str(SALVAGE_OFFERS[_climate][0])+" · 2 食物",ship.food>=2,str(SALVAGE_OFFERS[_climate][1]))
				_offer(choices,"map_signal","测绘安全航道 · 6% 燃料",ship.fuel>=6,"本区每条航路少耗 3% 燃料。")
		"planet","moon":_offer(choices,"land","派遣登陆队 · 2% 船电",ship.power>=2,"发射登陆艇需要 2% 船电。")
		"relay":
			var drive_issue:=_drive_reason(ship)
			for direction in BEARINGS:
				var xy:=_neighbor(direction)
				var known:bool=data.charts.has(xy)
				_offer(choices,"sector_jump",("%s · %s（%s）" % [BEARINGS[direction][2],"回访" if known else "探索",xy]),ship.fuel>=16 and drive_issue=="",drive_issue if drive_issue!="" else "跨区航行需要 16% 燃料。",{"direction":direction})
	if has_yard() and port!="dock":
		_offer(choices,"station_refuel","船坞燃料补给 · 2 零件",ship.parts>=2 and ship.fuel<100,"用 2 个零件交换 36% 燃料。")
	return choices

func act(action:String,args:Dictionary,ship:Dictionary) -> bool:
	var name := "route." + action
	var action_id := Trace.begin(name, args)
	var ok := _act(action, args, ship)
	if ok:_advance_freight_coach(action)
	if ok and action == "land":
		trace_landing_action = action_id
		trace_salvage_action = 0
	elif ok and ((action in ["mission_goal", "field_order"] and args.get("job") in ["salvage", "protected"]) or (action == "surface_event" and args.get("choice") == "salvage")):
		trace_salvage_action = action_id
	elif ok and action in ["jump", "sail_course", "sector_jump"]:
		trace_flight_action = action_id
		trace_landing_action = 0
	elif ok and action in ["tow", "home_tow"]:
		trace_flight_action = 0
		trace_landing_action = 0
	Trace.finish(name, {"ok":ok, "message":message})
	return ok

func _act(action:String,args:Dictionary,ship:Dictionary) -> bool:
	if data.is_empty(): return false
	if free_enabled():
		match action:
			"nav_auto","nav_manual":
				return Navigation.steer(self,ship,str(args.get("target",data.nav.target)),"manual" if action=="nav_manual" else "auto")
			"nav_resume":
				if data.nav.auto_target=="":return fail("请先在航图中指定自动航行目的地。")
				return Navigation.steer(self,ship,data.nav.auto_target,"auto")
			"nav_hold":return Navigation.stop(self)
			"flight_encounter":
				if data.landed or data.sector_to!="":return fail("请在本星区由舰上处理航行信号。")
				var result:=Encounters.resolve(data.nav,int(data.seed),data.sector,_signal_baseline(),nav_position_of_at("planet",0),nav_position(),ship,str(args.get("id","")),str(args.get("choice","")))
				return note(result.message) if result.ok else fail(result.message)
			"sail_course":
				var stops:Variant=args.get("stops")
				if not stops is Array or stops.is_empty() or not stops.back() is String:return fail("请选择航图目的地。")
				return Navigation.steer(self,ship,stops.back(),"auto")
			"jump":return Navigation.steer(self,ship,str(args.get("to","")),"auto")
	if action=="stop_course":
		if data.flight_plan.size()<2:return fail("当前航程已驶向最后一站。")
		data.flight_plan.clear()
		return note("已取消后续航段，将停靠%s。"%_ports[data.dest].name)
	if is_ship_start():
		if action in ["unlock_yard","build_yard","dock_yard","tutorial_toggle"]:return fail("舰内建造和蓝图管理可直接从我的飞船进入。")
		if action=="install_refit":return Refits.install(self,str(args.get("id","")),ship)
	if action=="tutorial_toggle":
		data.tutorial_enabled=not bool(data.tutorial_enabled)
		return note("已开启船坞教学。" if data.tutorial_enabled else "已收起船坞教学。")
	if action=="track_refit":return Refits.track(self,str(args.get("id","")))
	if data.dest!="": return fail("跃迁中，抵达后再操作。")
	if is_sandbox() and data.landed:
		match action:
			"mission_goal":return Mission.request(self,str(args.get("to","")),str(args.get("job","")),ship)
			"mission_stop":return Mission.stop(self)
			"mission_return":
				if data.recalling:return fail("小队正在返艇。")
				data.mission.return_after=not data.mission.return_after
				return note("完成目标后自动返航。" if data.mission.return_after else "完成目标后原地待命。")
			"field_order":
				if not Team.index_valid(args.get("index")):return fail("请选择地表船员。")
				return Field.order(self,int(args.index),str(args.get("to","")),str(args.get("job","")))
			"rescue_member":
				if not Team.index_valid(args.get("index")):return fail("请选择伤员。")
				return Field.rescue(self,int(args.index),ship)
			"return_ship":
				if not Field.recall(self,ship):return false
				data.mission=Mission.empty()
				return true
			"walk","survey","gather","support_event","surface_event":return Field.party_order(self,action,args)
	if action in ["jump","sector_jump","tow","home_tow","leave_yard","land"] and _yard_busy(ship):
		return fail("船坞还有设备在施工，请先完工或取消工单。")
	if data.landed and action not in ["walk","survey","gather","surface_event","support_event","rescue_member","contact","return_ship","discard_excess"]: return fail("登陆队仍在地表。")
	if not is_sandbox() and data.landed and action in ["walk","survey","gather","contact","support_event","surface_event"]:
		if Team.has_injured(data.team):return fail("有队员受伤，请先将伤员护送至登陆艇。")
		if Team.worker(data.team,"survey")<0:return fail("全部队员均已撤至登陆艇，请返船。")
	match action:
		"accept_bulk","load_bulk","deliver_bulk","reclaim_bulk":return Freight.act(self,ship,action)
		"install_refit":return Refits.install(self,str(args.get("id","")),ship)
		"unlock_yard":
			if data.sector!="0,0" or data.port!="dock" or has_yard():return fail("只有起航区母港提供这项校准委托。")
			if ship.parts<4:return fail("校准机械臂需 4 个零件。")
			ship.parts-=4;data.yards.dock="public";data.guide.unlock=true
			return note("已更换 4 组机械臂接头，港务处开放了公共星际船坞。停靠后即可改造飞船。")
		"build_yard":
			if has_yard():return fail("这片轨道已有船坞。")
			if data.sector=="0,0" and data.port=="dock":return fail("母港已设公共施工平台，请先校准机械臂。")
			if ship.parts<12 or ship.fuel<4:return fail("建造需要 12 个零件和 4% 燃料。")
			ship.parts-=12;ship.fuel-=4;data.yards[data.port]="owned";data.guide.unlock=true;data.guide.owned=true
			return note("%s轨道船坞已建成，重访本星区仍可停靠。" % _ports[data.port].name)
		"dock_yard":
			if not has_yard() or data.docked:return fail("当前轨道没有可停靠的空闲船坞。")
			data.docked=true;data.guide.dock=true;sync_yard(ship)
			return note("船坞锁臂已对接，可进入船体编辑器。")
		"leave_yard":
			if not yard_access():return fail("当前没有停靠船坞。")
			_undock(ship);return note("锁臂已释放，飞船恢复航行状态。")
		"station_refuel":
			if not has_yard() or data.port=="dock" or ship.parts<2 or ship.fuel>=100:return fail("自有船坞可用 2 个零件补充 36% 燃料。")
			ship.parts-=2;ship.fuel=minf(100,float(ship.fuel)+36)
			return note("轨道船坞已交付推进剂。")
		"sector_jump":
			var dir:=str(args.get("direction",""))
			if not is_sandbox() or data.port!="relay" or not BEARINGS.has(dir):return fail("请在星门选择相邻星区的航向。")
			if ship.fuel<16:return fail("跨区航行需要 16% 燃料。")
			var why:=_drive_reason(ship)
			if why!="":return fail(why)
			_undock(ship)
			ship.fuel-=16;ship.power=maxf(0,ship.power-3)
			data.dest="relay";data.sector_to=_neighbor(dir);data.duration=7.5;data.flight=7.5;data.jumps+=1
			if data.guide.get("undocked",false):data.guide.leave=true
			return note("星门航道已开启，前往星区 "+str(data.sector_to)+"。")
		"recover_signal","map_signal":
			if not is_sandbox() or data.port!="anomaly" or data.operations.has("encounter"):return fail("当前没有可处理的异常信号。")
			if action=="map_signal":
				if ship.fuel<6:return fail("测绘需 6% 燃料。")
				ship.fuel-=6;data.operations.encounter=action;data.operations.mapped=true
				return note("航线测绘完毕。本星区的每段航行节约 3% 燃料。")
			if ship.food<2:return fail("勘探小队需要 2 份食物。")
			ship.food-=2;data.operations.encounter=action
			var yields:Array=[[15,0,0],[3,0,40],[10,0,12],[4,12,0]][_climate]
			ship.parts+=yields[0];ship.food+=yields[1];ship.fuel=minf(100.0,ship.fuel+yields[2])
			return note("勘探小队带回 %d 个零件、%d 份食物和 %d%% 燃料。" % yields)
		"load_freight":
			if not is_sandbox() or data.port!="grove" or data.operations.get("cargo",false) or ship.food<2:return fail("需在补给站备齐 2 份食物，且还有未接取货单。")
			ship.food-=2;data.operations.cargo=true
			return note("补给货箱已装载，送往本区废港可结算 9 个零件。")
		"deliver_freight":
			if not is_sandbox() or data.port!="wreck" or not data.operations.get("cargo",false) or data.operations.get("delivered",false):return fail("没有可交付的本区货单。")
			ship.parts+=9;data.operations.delivered=true
			return note("补给货箱完成交接，零件 +9。")
		"jump":
			return depart(str(args.get("to","")),ship)
		"sail_course":
			var stops:Variant=args.get("stops")
			var needed:=course_cost(stops)
			if not is_sandbox() or needed<0:return fail("请选择本星区内相连的航段。")
			if ship.fuel<needed:return fail("全程需要 %d%% 燃料，可先选择单段航行到补给港。"%needed)
			if not depart(stops.front(),ship):return false
			data.flight_plan=stops.duplicate()
			return true
		"tow":
			if data.port=="dock": return fail("目前已可直接对接补给。")
			if free_enabled() and not needs_tow(ship):return fail("当前余油足以航行至本区补给浮标。")
			_undock(ship);_switch_body("dock");data.port="dock"; data.visited.dock=true
			if free_enabled():Navigation.attach(self,"dock",ship)
			ship.fuel=maxf(12,float(ship.fuel))
			return note("港务拖船已将飞船带回%s。" % _ports.dock.name)
		"home_tow":
			if not is_sandbox() or data.port!="dock" or data.sector=="0,0":return fail("可在外地锚地呼叫返乡拖船。")
			_undock(ship)
			data.sector_to="0,0"
			_arrive_sector()
			data.port="dock";data.visited.dock=true
			if free_enabled():Navigation.attach(self,"dock",ship)
			ship.fuel=maxf(12.0,ship.fuel)
			sync_yard(ship)
			return note("长程拖船已将飞船送回%s，沿途航线已记入星图。" % _ports.dock.name)
		"refuel":
			if data.port!="dock": return fail("%s提供免费整备。" % _ports.dock.name)
			ship.fuel=100.0; ship.power=maxf(float(ship.power),65.0)
			for room in ship.rooms:room.oxygen=maxf(float(room.oxygen),85.0)
			ship.oxygen=maxf(float(ship.oxygen),85.0)
			return note("整备完毕，燃料已加满，岸电和供氧已接通。")
		"claim":
			var port:String=data.port
			if port not in ["dock","wreck","grove"]: return fail("此处没有可领取的物资。")
			if data.claimed.get(port,false): return fail("这批物资已经领取。")
			data.claimed[port]=true
			if port=="dock":
				ship.parts+=8
				return note("港务工程物资已入库，零件 +8。" if is_sandbox() else "领取工程预付款，零件 +8。增铺 6 格甲板后可在母港交付改装。")
			if port=="wreck":
				if is_sandbox():
					var gain:=16 if _climate==0 else 11
					ship.parts+=gain
					return note("残骸回收完成，零件 +%d。" % gain)
				data.coil=true; ship.parts+=12
				return note("回收中继线圈与拆船件，零件 +12。")
			var rations:=12 if is_sandbox() and _climate==3 else 8
			ship.food+=rations; ship.parts+=4; ship.fuel=minf(100.0,float(ship.fuel)+25.0)
			return note("温室补给已入库，食物 +%d、零件 +4、燃料 +25%%。" % rations)
		"commission":
			if is_sandbox():return fail("这是外环教学航线的委托。")
			if data.port!="dock" or data.commission or extra(ship)<6: return fail("在母港完成至少 6 格船体扩建即可领取一次尾款。")
			data.commission=true; ship.parts+=12
			return note("新甲板通过验收，港务处支付 12 个零件。")
		"land":
			if not _bodies.has(data.port): return fail("请前往可登陆的行星或卫星派遣船员。")
			var automatic:bool=args.get("auto_team",false)==true
			var objective:=str(args.get("objective","standby"))
			if automatic and objective not in ["standby","survey","gather","freight"]:return fail("未知的登陆任务。")
			if objective=="freight" and (not automatic or not is_sandbox() or Freight.pickup_site(self)==""):
				return fail("当前地点没有需要采集的运单原料。")
			if automatic and is_sandbox() and objective=="survey" and Mission.launch_sites(self,"survey",ship).is_empty():return fail("已调查此星的全部资源点。")
			var launch:=Team.auto_prepare(ship) if automatic else Team.prepare(args,ship)
			if launch.has("error"):return fail(launch.error)
			if is_sandbox() and ship.power<2:return fail("发射登陆艇需要 2% 船电。")
			if is_sandbox():ship.power-=2
			if automatic:
				for person in launch.team:Team.Duties.release_routine(ship,int(person.index))
			var recovering:=Medical.patients(ship)
			if not recovering.is_empty():
				Trace.event("medical.short_departure",{"recovering":recovering,"departing":launch.team.map(func(m):return m.index)})
			Medical.stop_wait(ship,"departed")
			_undock(ship);data.landed=true;data.team=launch.team;data.explorer=int(data.team[0].index);data.site="landing";data.event_support=-1
			data.charge=field_capacity()
			if is_sandbox():Field.init(self)
			data.cargo=Survey.empty_cargo();data.trip_sites={}
			sync_team(ship)
			if is_sandbox():Mission.launch(self,objective if automatic else "standby",ship)
			var names:=PackedStringArray()
			for m in data.team:names.append(str(ship.crew[int(m.index)].name))
			return note("%s 已抵达%s，共用 %d 格电池和 16 格货舱。" % ["、".join(names),sites().landing.name,data.charge])
		"walk":
			var to:=str(args.get("to",""))
			if not data.landed or not sites().has(to): return fail("先选择地面路线。")
			var energy:=cost(data.site,to,trails())
			if energy<0: return fail("两个地点之间没有步道。")
			if data.charge<energy: return fail("电池不足，呼叫登陆艇接回。")
			data.charge-=energy; data.site=to
			return note("抵达%s，地表电池剩余 %d 格。" % [sites()[to].name,data.charge])
		"gather":return Survey.collect(self,"gather")
		"discard_excess":return Survey.discard_excess(self,ship)
		"surface_event":return Survey.decide(self,str(args.get("choice","")),ship)
		"support_event":return Survey.support_event(self,ship)
		"rescue_member":return Team.escort(self,ship,args.get("index"))
		"survey":
			if not Survey.collect(self,"survey"):return false
			if is_sandbox():return true
			match str(data.site):
				"vein":
					data.crystal=true; ship.parts+=4
					return note(message+" 中继晶体已找到，另得 4 个零件。")
				"spring":
					data.charge=6; ship.food+=5 if data.explorer==1 else 3
					return note(message+" 营地给电池充满电，并交付了密封口粮。")
				"ridge":
					var amount:=8 if data.explorer==0 else 5
					ship.parts+=amount
					return note(message+" 拆下废弃输电线，零件 +%d。" % amount)
		"return_ship":
			if not data.landed: return fail("登陆队已在船上。")
			for patient in data.team:
				if patient.status=="injured":Team.escort(self,ship,int(patient.index))
			return finish_landing(ship)
		"contact":
			if not data.landed or data.port!="planet":return fail("守泉人在本区主行星的营地。")
			if is_sandbox():
				if not data.team.any(func(m):return m.site=="spring" and m.phase=="idle"):return fail("需要一名船员抵达营地。")
			elif data.site!="spring":return fail("守泉人在本区主行星的营地。")
			var topic:=str(args.get("topic",""))
			if topic=="greet":
				if data.contact.met:return note("洛珀敲了两下水管，向你打招呼。")
				data.contact.met=true
				return note("守泉人洛珀用指节敲了两下水管。翻译器把这声音记为「欢迎」。")
			if not data.contact.met:return fail("先向守泉人打个招呼。")
			match topic:
				"route":
					if data.contact.map:return fail("营地与山脊之间的近路已经记入地图。")
					data.contact.map=true
					return note("守泉人画出了藏在雾里的石阶。从营地前往%s只需 1 格电量。" % sites().ridge.name)
				"trade":
					if data.contact.traded:return fail("洛珀今天带来的金属件都已交给你。")
					if ship.food<3:return fail("交换需要 3 份食物。")
					ship.food-=3;ship.parts+=8;data.contact.traded=true
					return note("洛珀换走 3 份口粮，把 8 个可用于扩建的金属件装上了登陆艇。")
				"assist":
					if data.contact.aided:return fail("泉泵已经修好。")
					if ship.parts<2:return fail("维修泉泵需要 2 个零件。")
					ship.parts-=2;ship.food+=6;data.charge=field_capacity();data.contact.aided=true
					return note("泉水重新涌出。洛珀给电池充满电，又送来 6 份干粮。")
			return fail("请选择交谈内容。")
		"activate":
			if is_sandbox():return fail("当前星门已开放，可选择相邻星区航向。")
			if data.beacon: return fail("中继站已恢复运行。")
			if data.port!="relay" or not data.coil or not data.crystal or extra(ship)<6: return fail("需要停靠中继站、携带线圈与晶体，并增设至少 6 格甲板。")
			data.beacon=true; ship.parts+=24
			return note("守夜中继站上线。外环收到回波，工程队交付 24 个零件。")
	return fail("当前没有可执行的指令。")

func finish_landing(ship:Dictionary) -> bool:
	if not data.landed or not Survey.settle(self,ship):return false
	data.last_team=[]
	for m in data.team:
		var record:=Team.member(int(m.index),m.role)
		record.status=m.status
		if m.has("rescuer"):record.rescuer=m.rescuer
		if m.status=="escorted" or m.get("field_wound",false):
			record.field_wound=true
		data.last_team.append(record)
	data.last_origin=str(planet_info(data.port).name)
	data.team=[];data.event_support=-1;data.recalling=false;data.mission=Mission.empty()
	data.landed=false;data.site="landing"
	sync_team(ship)
	Trace.event("surface.unloaded", {"cargo":data.last_haul, "crew":data.last_team.map(func(member):return member.index)}, trace_landing_action)
	trace_landing_action = 0
	trace_salvage_action = 0
	var treatment:=""
	for m in data.last_team:
		if m.get("field_wound",false):
			Medical.admit(ship,int(m.index),m.status!="escorted")
			treatment+=" %s已自动接受返舰治疗。"%ship.crew[int(m.index)].name
	return note("登陆艇已对接，船员归队。此次入库 · "+Survey.contents(data.last_haul)+"。"+treatment)

func step(delta:float,ship:Dictionary) -> bool:
	if data.is_empty() or delta<=0 or ship.get("paused",false):return false
	return step_game_time(delta*int(ship.get("speed",1)),ship)

func step_game_time(dt:float,ship:Dictionary) -> bool:
	if data.is_empty() or dt<=0:return false
	if is_ship_start():
		data.ship_time+=dt
		Freight.expire(self,ship)
	if free_enabled() and data.sector_to=="":
		var nav_changed:=Navigation.advance(self,dt,ship)
		if not data.landed:return nav_changed
	if is_sandbox() and data.landed:
		var changed:=Field.advance(self,dt,ship)
		if changed and data.landed:Mission.update(self,ship)
		return changed
	if data.dest=="":return false
	data.flight=maxf(0,float(data.flight)-dt)
	if data.flight>0: return false
	var next_port:String=data.dest
	if data.get("sector_to","")!="":_arrive_sector()
	_switch_body(next_port)
	data.port=next_port; data.dest=""; data.visited[data.port]=true
	if free_enabled():Navigation.attach(self,next_port,ship)
	sync_yard(ship)
	Trace.event("flight.arrived", {"sector":data.sector, "port":data.port}, trace_flight_action)
	if not data.flight_plan.is_empty():
		data.flight_plan.pop_front()
		if not data.flight_plan.is_empty():
			var next:String=data.flight_plan.front()
			if depart(next,ship):
				Trace.event("flight.continued", {"from":data.port,"to":next,"destination":data.flight_plan.back()},trace_flight_action)
				return true
			data.flight_plan.clear()
			trace_flight_action=0
			return note("已在%s中止后续航段。%s"%[_ports[data.port].name,message])
	trace_flight_action = 0
	return note("飞船抵达%s的%s。" % [sector_name(),_ports[data.port].name])

func note(line:String) -> bool:
	Trace.event("route.notice", {"message":line})
	message=line
	bulletin.emit(line)
	return true

func fail(line:String) -> bool:
	message=line
	return false
