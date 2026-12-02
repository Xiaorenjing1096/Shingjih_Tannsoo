extends RefCounted

const Activity = preload("res://scripts/dev_activity.gd")

const Voyage = preload("res://scripts/voyage_sim.gd")
const Library = preload("res://scripts/blueprint_library.gd")
const Deck = preload("res://scripts/voyage_board.gd")
const Expedition = preload("res://scripts/expedition.gd")
const Chart = preload("res://scripts/nav_chart.gd")
const FreeChart = preload("res://scripts/free_star_chart.gd")
const GroundField = preload("res://scripts/surface_field.gd")
const Keeper = preload("res://scripts/keeper_portrait.gd")
const Card = preload("res://scripts/construction_card.gd")
const Construction = preload("res://scripts/construction_rules.gd")
const Field = preload("res://scripts/field_ui.gd")
const FloatingPanels = preload("res://scripts/floating_panels.gd")
const ShipOrders = preload("res://scripts/ship_orders_ui.gd")
const Refits = preload("res://scripts/refit_ui.gd")
const ShipTerminal = preload("res://scripts/ship_terminal_ui.gd")
const Calendar = preload("res://scripts/game_calendar.gd")
const MINT := Color("#89ddc4")
const GOLD := Color("#f0bf72")
const SOFT := Color("#afc1bb")
const PAPER := Color("#edf0df")
const DIM := Color("#879e9e")
const INK := Color("#102028")
const LINE := Color("#39575a")
const WARN := Color("#f59a7f")
const NONE := Vector2i(-9999,-9999)
const TOOLS := {"trim":"裁切船体","decorate":"安装外饰","remove_decor":"拆除外饰","inspect":"查看","hull":"铺甲板","wall":"立内墙","door":"装舱门","erase":"拆隔断","install":"安装设备","move_module":"搬移设备"}
const HINTS := {
	"trim":"点船体外缘的空格裁切轮廓，回收 1 个零件。已装设备须先搬开。",
	"decorate":"点船体外缘的亮边安装。同一边可换款式或涂装。",
	"remove_decor":"点外缘已有的装饰进行拆除。",
	"inspect":"点选舱室或设备查看状态。",
	"hull":"点选甲板会铺设一格；按住鼠标拖动可一次铺成一排甲板。",
	"wall":"点空地竖起内墙，或按住鼠标拖动一次修成一排墙。操作区不能被墙体占用。",
	"door":"点内墙或空地安装舱门。门隔开房间，也能供船员穿行。",
	"erase":"点内墙或舱门拆掉隔断，相邻空间会重新划分。",
	"install":"点目标位置安装，可先旋转占地。",
	"move_module":"点新位置搬移设备，保留设备和建造材料。"}

var host
var model = Voyage.new()
var route = Expedition.new()
var board
var chart
var tab := "deck"
var tool := "inspect"
var module_id := ""
var rot := 0
var uid := -1
var library
var decor_id:="window"
var paint:="mint"
var selected_edge:=""
var selected := NONE
var anchor := NONE
var rectangle := false
var port_selection := ""
var site_selection := ""
var yard_destination := ""
var notice := ""
var hover_reason := ""
var sidebar:VBoxContainer
var sidebar_key := ""
var labels: Dictionary={}
var tool_buttons:Dictionary={}
var elapsed_ui:=0.0
var elapsed_save:=0.0
var last_message:=""
var panel_scroll:ScrollContainer
var terminal

func _init(owner) -> void:
	host=owner
	library=Library.new()

func begin(fitted:bool,seed_value:int=0,dock_lesson:bool=false,ship_start:bool=false) -> void:
	if fitted:
		host.sim.reset()
		# A new chartered ship has the same fittings as a repaired campaign ship.
		var state:Dictionary=host.sim.state
		for it in state.cabins.life.items: it.broken=false
		for m in [["power","reactor",0,1],["life","oxygen",4,0],["galley","kitchen",3,1],["bridge","nav",3,0],["med","cabinet",3,1]]:
			state.cabins[m[0]].items.append({"id":m[1],"x":m[2],"y":m[3],"broken":false,"installing":false})
		state.power=90.0; state.fuel=100.0; state.parts=12; state.food=9
		state.stage=5; state.status="won"; state.grade="—"
		state.flags={"start":true,"breaker":true,"repair_water":true,"warmup":true,"calibrate":true}
		state.online={"life":true,"hab":true,"drive":true}
	model=Voyage.new()
	model.from_prologue(host.sim)
	route=Expedition.new()
	var mode:="sandbox" if fitted and not dock_lesson else "tutorial"
	if mode=="sandbox" and ship_start:
		mode="free_sandbox"
		model.data.clock_phase=0.0
	route.start(model.data,mode,seed_value)
	if mode=="free_sandbox":
		model.configure_blank_start()
		route.data.baseline=model.data.cells.size()
		model.data.time_started=false
		model.data.paused=true
		model.data.calendar_seconds=Calendar.START_SECONDS
		model.data.setup={"resources_seen":false,"refit_seen":false,"deck_built":false}
	open_chapter()
	if ship_start:note("已收到紫砂星近轨浮标信号。可打开舰务任务接收，也可自行选航。")
	else:note("母港正在收购铁矿。可在运单上接单并查看产地，也可自由启航。" if route.is_sandbox() else "已抵达起航港。可在「船坞服务」校准机械臂，也可直接打开星图启航。")
	store()

func resume(ship_data:Variant,journey:Variant) -> bool:
	if not ship_data is Dictionary or not journey is Dictionary: return false
	var v=Voyage.new()
	var e=Expedition.new()
	if not v.restore(ship_data) or not e.restore(journey): return false
	if e.is_ship_start()!=bool(v.data.get("shipboard_work",false)):return false
	model=v; route=e
	route.sync_team(model.data)
	open_chapter()
	note("航行记录已恢复。")
	return true

func open_chapter() -> void:
	terminal=ShipTerminal.new(self) if model.data.get("shipboard_work",false) else null
	if not route.bulletin.is_connected(record_bulletin):route.bulletin.connect(record_bulletin)
	route.sync_yard(model.data)
	yard_destination=str(host.sim.state.get("yard_destination",""))
	if not route.ports().has(yard_destination):yard_destination=""
	selected_edge=""
	reset_tool()
	selected=NONE
	port_selection=str(route.data.dest) if route.data.dest!="" else str(route.data.port)
	if yard_destination!="" and route.data.dest=="":
		var remaining:=yard_course(yard_destination)
		if remaining.size()>1:port_selection=remaining[1]
		else:yard_destination=""
	site_selection=str(route.data.site); elapsed_save=0
	var stored_tab:=str(host.sim.state.get("voyage_tab","deck"))
	tab="surface" if route.data.landed else (stored_tab if stored_tab in ["deck","map"] else "deck")
	show_tab(tab)

func store() -> bool:
	host.sim.state["voyage"]=model.data
	host.sim.state["expedition"]=route.data
	host.sim.state["voyage_tab"]=tab
	host.sim.state["yard_destination"]=yard_destination
	elapsed_save=0
	var ok:bool=host.sim.save_game()
	if not ok: notice="无法写入航行存档，请检查存储空间。"
	return ok

func advance(delta:float) -> void:
	if host.blocking_dialog(): return
	var dt:=minf(delta,0.3)
	var away:bool=route.is_sandbox() and route.data.landed
	var departing:String=route.data.dest
	var changed:bool
	if route.free_enabled():
		changed=advance_free_clock(dt)
	else:
		model.step(dt)
		changed=route.step(dt,model.data)
	if changed and away:
		note(route.message)
		if not route.data.landed:
			port_selection=route.data.port
			show_tab("map")
			Field.manifest(self)
		update_readouts();refresh_side();store()
	elif changed:
		if not route.free_enabled() or (departing!="" and route.data.dest==""):
			port_selection=route.data.port if route.data.dest=="" else route.data.dest
		if yard_destination!="":
			var path:=yard_course(yard_destination)
			if path.size()>1:port_selection=path[1]
			else:yard_destination=""
		route.sync_yard(model.data)
		if tab=="map" and is_instance_valid(chart):chart.configure(route,false,port_selection)
		note(route.message); host.sound.event("stage"); store(); refresh_side(true)
	elapsed_save+=dt
	if elapsed_save>=18: store()
	elapsed_ui+=dt
	if elapsed_ui>=0.18:
		elapsed_ui=0
		update_readouts()
		refresh_side()

## One clock drives the orbital map, landing team, and inhabited deck. A medical wait
## can change speed mid-frame, so convert only the wall time needed for the next tick.
func advance_free_clock(wall_seconds:float) -> bool:
	if not model.data.get("time_started",true) or model.data.paused:return false
	model.data.calendar_seconds=Calendar.advance(float(model.data.calendar_seconds),wall_seconds,float(model.data.speed))
	var changed:=false
	var remaining:=wall_seconds
	while remaining>0.0 and not model.data.paused:
		var rate:=float(model.data.speed)
		var until_tick:float=(Voyage.SHIP_TICK-float(model.data.get("clock_phase",0.0)))/rate
		if remaining+0.000000001<until_tick:
			model.data.clock_phase=float(model.data.get("clock_phase",0.0))+remaining*rate
			break
		remaining=maxf(0.0,remaining-until_tick)
		model.data.clock_phase=0.0
		model.step_game_time(Voyage.SHIP_TICK)
		var touched:bool=route.step_game_time(Voyage.SHIP_TICK,model.data)
		changed=changed or touched
	return changed

func note(text:String) -> void:
	notice=text
	if is_instance_valid(labels.get("log")): labels.log.text=text
	last_message=str(model.data.get("message",""))

func record_bulletin(line:String) -> void:
	model.data.log.append(line)
	if model.data.log.size()>60:model.data.log.pop_front()

func reset_tool() -> void:
	tool="inspect"; module_id=""; uid=-1; rot=0; anchor=NONE; rectangle=false

func show_tab(which:String) -> void:
	if which=="surface" and not route.data.landed: return
	tab=which
	var base:VBoxContainer=host.reset_page("voyage")
	host.sky.menu=false
	labels.clear(); tool_buttons.clear(); sidebar_key=""
	board=null; chart=null
	if terminal!=null:
		terminal.build(base)
		return
	var head:HBoxContainer=host.header(base,"无尽探索" if route.is_sandbox() else "教学航程")
	host.spring(head)
	if route.data.tutorial_enabled:host.tutorial_switch(head)
	for def in [["deck","自由甲板"],["map","星区航图"],["surface","地表勘探"]]:
		if def[0]=="surface" and not route.data.landed: continue
		var key:String=def[0]
		host.button(head,def[1],func(): show_tab(key),"teal" if key==tab else "ghost",38)
	host.button(head,"菜单",menu,"ghost",38)
	host.divider(base)
	var gauges:HBoxContainer=host.row(base,8)
	for spec in [["parts","零件","parts",GOLD],["fuel","燃料","fuel",Color("#bdade1")],["power","电力","power",GOLD],["oxygen","氧气","oxygen",MINT],["food","食物","food",Color("#e9aa80")]]:
		var tile=host.panel(gauges,INK,LINE,9,5); host.expand(tile)
		var line=host.row(tile,6);host.icon(line,spec[2],17,spec[3]);host.label(line,spec[1],14,SOFT);host.spring(line)
		labels[spec[0]]=host.label(line,"",17,PAPER,true)
	labels.hold=host.button(gauges,"材料货舱",cargo_dialog,"ghost",32)
	labels.hold.tooltip_text="查看船载原料与船坞配方"
	if route.is_sandbox():
		labels.refit=host.button(gauges,"远航改装",refit_dialog,"ghost",32)
		labels.refit.icon=Field.Icons.sample("workshop")
		labels.refit.add_theme_constant_override("icon_max_width",18)
		labels.refit.tooltip_text="选择远航改装，查看采样地点与装配进度"
		labels.refit.set_meta("refit_board",true)
	var body:HBoxContainer=host.row(base,10);host.expand(body,true)
	var left=host.panel(body,Color("#102029d0"),LINE,10,8);host.expand(left,true)
	var frame=host.stack(left,4)
	var titlebar=host.row(frame,7);host.icon(titlebar,"map" if tab=="deck" else "target",18,MINT)
	labels.title=host.label(titlebar,"",18,PAPER)
	host.spring(titlebar)
	if tab=="deck":
		host.button(titlebar,"−",func(): board.zoom_by(0.80),"ghost",34)
		host.button(titlebar,"＋",func(): board.zoom_by(1.25),"ghost",34)
		host.button(titlebar,"全览",func(): board.fit_deck(),"ghost",34)
	else: labels.location=host.label(titlebar,"",14,MINT)
	host.divider(frame)
	attach_canvas(frame)
	var hint_line=host.row(frame,6)
	labels.map_hint=host.label(hint_line,"",14,DIM)
	host.expand(labels.map_hint)
	labels.map_hint.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	if route.is_sandbox():Field.readiness_strip(self,hint_line)
	if tab=="surface" and route.is_sandbox():Field.party_strip(self,frame)
	var panel=host.panel(body,Color("#182a30"),LINE,12,10)
	panel.custom_minimum_size.x=295
	panel_scroll=ScrollContainer.new()
	panel_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(panel_scroll)
	sidebar=host.stack(panel_scroll,7);host.expand(sidebar)
	var footer=host.row(base,9)
	labels.log_heading=host.label(footer,"航行记录",14,GOLD)
	labels.log=host.label(footer,notice,15,SOFT); host.expand(labels.log)
	labels.log.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	labels.pause=host.button(footer,"暂停",func():apply_model("pause"),"ghost",36)
	labels.speed=host.button(footer,"1×",cycle_speed,"ghost",36)
	setup_floating(base)
	refresh_side(true); update_readouts()

func attach_canvas(frame:Container) -> void:
	if tab=="deck":
		board=Deck.new();host.expand(board,true);frame.add_child(board)
		board.set_view(model)
		board.cell_action.connect(func(c:Vector2i,edge:String,secondary:bool):
			Activity.interact("ui.deck_cell", {"x":c.x, "y":c.y, "edge":edge, "secondary":secondary, "tool":tool}, cell_action.bind(c,edge,secondary)))
		board.cell_hovered.connect(func(_c,_e,reason): hover_reason=reason)
		board.line_action.connect(func(start:Vector2i,finish:Vector2i):
			Activity.interact("ui.line_build",{"tool":tool,"from":[start.x,start.y],"to":[finish.x,finish.y]},line_build.bind(start,finish)))
		board.rotation_changed.connect(func(r): rot=int(r);refresh_side(true))
		if terminal!=null:board.connect("issue_requested",open_ship_issue)
		sync_board()
	else:
		if tab=="map" and route.free_enabled():
			chart=FreeChart.new()
			chart.ship=model.data
		else:
			chart=GroundField.new() if tab=="surface" and route.is_sandbox() else Chart.new()
		host.expand(chart,true);frame.add_child(chart)
		chart.configure(route,tab=="surface",site_selection if tab=="surface" else port_selection)
		chart.picked.connect(func(place:String):
			Activity.interact("ui.map_pick", {"id":place}, select_destination.bind(place)))

func open_ship_issue(id:String) -> void:
	if terminal!=null:terminal.open_issue(id)

func setup_floating(base:Control) -> void:
	if not is_instance_valid(host.desk):host.desk=FloatingPanels.new()
	base.add_child(host.desk)
	host.desk.setup(self)
	host.desk.visible=terminal==null

func update_readouts() -> void:
	if terminal!=null:
		terminal.readouts()
		return
	if labels.is_empty(): return
	if is_instance_valid(host.desk):
		host.desk.refresh_readouts()
		if route.is_sandbox():Refits.refresh(self)
		ShipOrders.refresh(self)
		refresh_catalog()
	host.get_tree().call_group(&"deck_tool_choices",&"refresh_selection")
	var s:Dictionary=model.data
	for key in ["parts","fuel","power","oxygen","food"]:
		labels[key].text=str(roundi(s[key]))+("%" if key in ["fuel","power","oxygen"] else "")
	labels.pause.text="继续" if s.paused else "暂停"
	labels.speed.text="%d×" % s.speed
	labels.hold.text="材料货舱  %d" % Field.total(s.materials)
	if last_message!=str(s.get("message","")):
		last_message=str(s.get("message","")); notice=last_message
	labels.log.text=notice
	if tab=="deck":
		labels.title.text=("%s  ·  %d 格" % ["船坞改造" if route.yard_access() else "自由甲板",s.cells.size()])
		if selected!=NONE and tool=="inspect":
			labels.map_hint.text="选中 (%d, %d)    ·    滚轮或双指缩放，拖动平移" % [selected.x,selected.y]
		else: labels.map_hint.text=hover_reason if hover_reason!="" else str(HINTS.get(tool,""))
	elif tab=="map":
		labels.title.text=route.sector_name()
		labels.location.text="跃迁中" if route.data.dest!="" else "驻留  /  "+str(route.ports()[route.data.port].name)
		labels.map_hint.text="点选目的地查看航线。可确认全程，也可只飞到首站。" if route.is_sandbox() else "沿虚线选择相邻星体，航线数字为跃迁所需燃料。"
	else:
		labels.title.text=str(route.ports()[route.data.port].name)+"  ·  地表勘探"
		labels.location.text="电池  %d / %d" % [route.data.charge,lander_capacity()]
		if route.is_sandbox():
			chart.animation_speed=0.0 if s.paused else float(s.speed)
			labels.location.text+="   ·   %d 人   ·   载荷 %d / %d" % [route.data.team.size(),Field.total(route.data.cargo),route.planet_info(route.data.port).capacity]
			Field.update_party_strip(self)
		labels.map_hint.text="点选地点设定小队任务，队员会按专长分工。" if route.is_sandbox() else "点选地标设定小队目的地。步道数字为电池消耗。"
	if route.is_sandbox():Field.update_readiness(self)
	for key in tool_buttons:
		var active:bool=key==tool
		var b:Button=tool_buttons[key]
		if not b.has_meta("active") or b.get_meta("active")!=active:
			b.set_meta("active",active);host.button_skin(b,"teal" if active else "ghost")

func sync_board() -> void:
	if not is_instance_valid(board):return
	if tool=="decorate":board.set_decor_tool(decor_id,rot,paint)
	else:board.set_tool(tool,module_id,rot,uid)
	board.set_selection(selected,selected_edge)
	if anchor==NONE: board.clear_anchor()
	else: board.set_build_anchor(anchor)

func choose_deck_tool(origin:String,key:String,device:String="") -> void:
	host.dismiss_tool(origin)
	if tab!="deck":show_tab("deck")
	select_tool(key,device)

func can_refit() -> bool:
	return model.can_refit_here() if terminal!=null else route.yard_access()

func select_tool(key:String,device:String="") -> void:
	if key!="inspect" and not can_refit():yard_dialog();return
	reset_tool();tool=key;module_id=device;hover_reason=""
	sync_board();refresh_side(true);update_readouts()

func apply_model(action:String,args:Dictionary={}) -> bool:
	var ok:bool=model.command(action,args)
	note(str(model.data.get("message","操作完成" if ok else "无法操作该位置。")))
	host.sound.event(("build" if action in ["hull","install","wall","door","move_module"] else "tap") if ok else "error")
	if ok:
		route.record_edit(action)
		if action=="undo": selected=NONE;selected_edge="";reset_tool()
		sync_board()
		store()
	refresh_side(true);update_readouts()
	return ok

func cell_action(cell:Vector2i,edge:String,secondary:bool) -> void:
	if host.blocking_dialog():return
	if secondary: select_tool("inspect")
	selected=cell;selected_edge=edge
	var args:={"x":cell.x,"y":cell.y}
	if tool in ["decorate","remove_decor"]:
		args["edge"]=edge
		if tool=="decorate":args.merge({"id":decor_id,"rot":rot,"color":paint})
		apply_model(tool,args)
	elif tool=="hull" and rectangle:
		if anchor==NONE:
			anchor=cell;sync_board();note("已标记起点，点选矩形的对角格。");refresh_side(true);return
		args={"x":mini(anchor.x,cell.x),"y":mini(anchor.y,cell.y),"w":absi(anchor.x-cell.x)+1,"h":absi(anchor.y-cell.y)+1}
		if apply_model("hull",args): anchor=NONE
	elif tool=="install":
		args["module"]=module_id;args["rot"]=rot
		if apply_model(tool,args): select_tool("inspect")
	elif tool=="move_module":
		args["uid"]=uid;args["rot"]=rot
		if apply_model(tool,args): select_tool("inspect")
	elif tool!="inspect":apply_model(tool,args)
	sync_board();refresh_side(true);update_readouts()
	if terminal!=null and tool=="inspect":terminal.show_tile(cell)

func line_build(start:Vector2i,finish:Vector2i) -> void:
	if host.blocking_dialog() or tool not in ["hull","wall"]:return
	var cells:Array[Vector2i]=board._line_cells(start,finish)
	if cells.is_empty():return
	if tool=="hull":
		var low:Vector2i=cells[0]
		var high:Vector2i=cells[cells.size()-1]
		apply_model("hull",{"x":mini(low.x,high.x),"y":mini(low.y,high.y),
			"w":absi(low.x-high.x)+1,"h":absi(low.y-high.y)+1})
	else:
		for cell in cells:
			if not apply_model("wall",{"x":cell.x,"y":cell.y}):break
	selected=cells.back()
	sync_board();refresh_side(true);update_readouts()

func select_destination(id:String) -> void:
	if tab=="surface":site_selection=id
	else:
		if yard_destination!="" and port_selection!=id:yard_destination=""
		port_selection=id
	if is_instance_valid(chart):chart.selected=id
	if terminal!=null:terminal.open("field" if tab=="surface" else "plan")
	refresh_side(true)

func focus_port(id:String) -> void:
	yard_destination=""
	port_selection=id if route.ports().has(id) else str(route.data.port)
	if terminal!=null:terminal.page="plan"
	show_tab("map")

func lander_capacity() -> int:
	if route.is_sandbox():return route.field_capacity()
	return 8 if route.data.surveyed.get("signal_effect","")=="condenser" else 6

func yard_course(target:String) -> Array:
	return shortest_course(route.data.port,target)

func shortest_course(start:String,target:String,ground:bool=false) -> Array:
	var edges:Array=route.trails() if ground else route.links()
	var pending:Array=[start]
	var costs:Dictionary={start:0}
	var via:Dictionary={}
	while not pending.is_empty():
		pending.sort_custom(func(a,b):return costs[a]<costs[b])
		var here:String=pending.pop_front()
		if here==target:break
		for edge in edges:
			if edge[0]!=here and edge[1]!=here:continue
			var next:String=edge[1] if edge[0]==here else edge[0]
			var cost:int=int(costs[here])+(int(edge[2]) if ground else route.cost(here,next))
			if cost>=int(costs.get(next,100000)):continue
			costs[next]=cost;via[next]=here
			if not pending.has(next):pending.append(next)
	if not costs.has(target):return []
	var path:=[target]
	while path[0]!=start:path.push_front(via[path[0]])
	return path

func nearest_yard_course() -> Array:
	var candidates:Array=route.data.yards.keys()
	if route.data.sector=="0,0" and not candidates.has("dock"):candidates.append("dock")
	var best:Array=[]
	var least:=100000
	for target in candidates:
		var path:=yard_course(target)
		if path.is_empty():continue
		var cost:=0
		for i in range(1,path.size()):cost+=route.cost(path[i-1],path[i])
		if cost<least:least=cost;best=path
	return best

func mark_course(target:String) -> void:
	if route.free_enabled():
		focus_port(target)
		return
	var path:=yard_course(target)
	if path.size()<2:
		focus_port(route.data.port)
		return
	yard_destination=target;port_selection=path[1]
	show_tab("map");store()

func start_cruise(target:String) -> void:
	if route.free_enabled():
		route_action("nav_auto",{"target":target})
		return
	var path:=yard_course(target)
	if yard_destination=="" and route.cost(route.data.port,target)>0:
		path=[route.data.port,target]
	if path.size()>1:
		route_action("sail_course",{"stops":path.slice(1)})

func navigate_to_yard() -> void:
	var best:=nearest_yard_course()
	if best.size()<2:
		focus_port(route.data.port)
		note("本站可办理停靠或建坞。" if best.is_empty() else "已在目标轨道，可使用本地船坞服务。")
		return
	mark_course(best.back())

func refit_dialog() -> void:
	Refits.open(self)

func cargo_dialog() -> void:
	Field.inventory(self)

func payment_picker(parent:Control,reopen:Callable) -> void:
	var line=host.row(parent,5)
	host.label(line,"施工用料",14,DIM)
	for mode in ["parts","materials"]:
		var active:bool=model.data.build_payment==mode
		var choice=host.button(line,"库存零件" if mode=="parts" else "勘探原料",func():
			model.set_build_payment(mode)
			sync_board();store();refresh_side(true)
			if reopen.is_valid():reopen.call(),"teal" if active else "ghost",33)
		host.expand(choice)

func cycle_speed() -> void:
	apply_model("speed",{"value":(3 if model.data.speed==1 else 1) if terminal!=null else 1+(int(model.data.speed)%3)})

func keyboard(key:int) -> bool:
	if terminal!=null and key in [KEY_F1,KEY_F2,KEY_F3]:
		terminal.open(terminal.slots[key-KEY_F1]);return true
	match key:
		KEY_SPACE:apply_model("pause")
		KEY_1,KEY_2,KEY_3:apply_model("speed",{"value":key-KEY_1+1})
		KEY_R:
			if tab=="deck" and tool in ["install","move_module","decorate"]: board.rotate_tool()
			else:return false
		KEY_M:show_tab("deck" if tab=="map" else "map")
		KEY_Z:
			if Input.is_key_pressed(KEY_CTRL) and tab=="deck":apply_model("undo")
			else:return false
		_:return false
	return true

func back() -> void:
	if terminal!=null and terminal.page!="":
		terminal.close()
		return
	if tab!="deck":show_tab("deck")
	elif tool!="inspect":select_tool("inspect")
	else:menu()

func menu() -> void:
	var box=host.dialog("航行菜单")
	host.paragraph(box,route.goal(model.data),16,SOFT)
	if route.is_sandbox():host.paragraph(box,"星图种子 %d   ·   星区 %s   ·   已访问 %d 个星区" % [int(route.data.seed),route.data.sector,route.data.sectors_seen],14,GOLD)
	host.button(box,"继续航行",host.close_overlay,"gold")
	if route.is_sandbox():host.tutorial_switch(box)
	host.button(box,"船坞教学   ·   "+("收起提示" if route.data.tutorial_enabled else "开启提示"),func():host.close_overlay();route_action("tutorial_toggle"))
	if not route.is_sandbox():host.button(box,"带这艘船进入无尽探索",confirm_conversion,"teal")
	host.button(box,"航行日志",logbook)
	host.button(box,"设置",host.show_settings)
	host.button(box,"保存并返回标题",func():
		if store():host.show_menu()
		else:host.close_overlay();note("未能保存，请检查存储空间。"),"ghost")

func confirm_conversion() -> void:
	var box=host.dialog("带船进入无尽探索")
	host.paragraph(box,"当前甲板、外饰、船员与物资将随船启航。教学航程会保存在原来的位置。")
	if host.sim.has_slot(true):host.paragraph(box,"现有的无尽探索存档将被替换。",15,GOLD)
	host.button(box,"进入无尽探索",func():
		if not store():return
		var previous:Dictionary=route.data.duplicate(true)
		if not route.to_sandbox(model.data):
			host.close_overlay();note(route.message);return
		host.sim.set_save_slot(true)
		if not store():
			host.sim.set_save_slot(false);route.restore(previous);route.sync_yard(model.data)
			host.close_overlay();note("沙盒存档写入失败，教学航程仍可继续。");return
		open_chapter();note("这艘船已加入无尽探索。前往星门选择新的星区。"),"gold")

func yard_dialog() -> void:
	var box=host.dialog("星际船坞")
	host.paragraph(box,str(route.ports()[route.data.port].name)+"  ·  "+("船体已接入机械臂。" if route.yard_access() else "停靠船坞后，可施工、安装外饰或应用蓝图。"))
	if route.data.dest!="" or route.data.landed:
		host.paragraph(box,"抵达轨道并召回登陆队后可停靠。");return
	for opt in route.port_actions(model.data):
		if opt.id in ["unlock_yard","dock_yard","leave_yard","build_yard","claim","station_refuel"]:
			var b=host.button(box,opt.label,func():host.close_overlay();route_action(opt.id,opt.args),"teal")
			b.disabled=not opt.enabled
			if not opt.enabled:host.paragraph(box,opt.hint,14,GOLD)

func structure_dialog() -> void:
	if not can_refit():yard_dialog();return
	var previous:=Card.previous_focus(host)
	var box=host.dialog("结构施工",548)
	payment_picker(box,structure_dialog)
	var grid:=GridContainer.new()
	grid.columns=3
	grid.add_theme_constant_override("h_separation",8)
	grid.add_theme_constant_override("v_separation",8)
	box.add_child(grid)
	for key in ["hull","trim","wall","door","erase","inspect"]:
		var card=Card.add(host,grid,key,TOOLS[key],func():choose_deck_tool("structure",key),92)
		card.follow_selection(func():return tool==key)
		card.tooltip_text=HINTS[key]
		if key in ["hull","door","wall"]:
			card.cost=model.build_cost(key)
			card.tooltip_text+="\n每格  "+model.cost_text(card.cost)
		elif key=="trim":card.footprint="回收 1 零件"
	Card.keyboard_scope(box,previous)

func decor_catalog() -> void:
	if not can_refit():yard_dialog();return
	var previous:=Card.previous_focus(host)
	var box=host.dialog("船体外饰",600)
	var grid:=GridContainer.new();grid.columns=3
	grid.add_theme_constant_override("h_separation",8);grid.add_theme_constant_override("v_separation",8)
	box.add_child(grid)
	for key in model.DECORATIONS:
		var card=Card.add(host,grid,key,model.DECORATIONS[key],func():decor_id=key;decor_catalog(),83,key==decor_id,paint)
		card.tooltip_text=model.DECORATIONS[key]+" · 安装于朝向太空的船体边缘"
	var colors=host.row(box,6)
	for key in model.PAINTS:
		Card.add(host,colors,"swatch",model.PAINTS[key],func():paint=key;decor_catalog(),56,key==paint,key,false)
	var actions=host.row(box,8)
	var mount=Card.add(host,actions,decor_id,"安装"+str(model.DECORATIONS[decor_id])+" · "+str(model.PAINTS[paint]),func():choose_deck_tool("decor","decorate"),66,false,paint,false)
	mount.follow_selection(func():return tool=="decorate")
	mount.tooltip_text="选择后点击船体外缘，新安装消耗 1 零件。更换款式或涂装免费。"
	var remove=Card.add(host,actions,"remove_decor","拆除外饰",func():choose_deck_tool("decor","remove_decor"),66,false,"mint",false)
	remove.follow_selection(func():return tool=="remove_decor")
	Card.keyboard_scope(box,previous)

func logbook() -> void:
	var box=host.dialog("航行日志",520)
	var sc:=ScrollContainer.new();sc.custom_minimum_size.y=230;sc.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED;box.add_child(sc)
	var content=host.stack(sc,8);host.expand(content)
	if is_instance_valid(host.desk):
		host.desk.log_label=host.paragraph(content,"",15,SOFT)
		host.desk.refresh_readouts()
		return
	var lines:Array=model.data.get("log",[]).duplicate()
	lines.reverse()
	for line in lines:host.paragraph(content,str(line),15,SOFT)

func catalog() -> void:
	if not can_refit():yard_dialog();return
	var previous:=Card.previous_focus(host)
	var box=host.dialog("选择设备",712)
	host.paragraph(box,"工程队按资格接单，在船坞完成施工。",14,SOFT)
	payment_picker(box,catalog)
	var grid:=GridContainer.new();grid.columns=4
	grid.add_theme_constant_override("h_separation",7);grid.add_theme_constant_override("v_separation",7);box.add_child(grid)
	var cards:Dictionary={}
	box.set_meta("device_cards",cards)
	for key in host.MODULE_ORDER:
		var id:String=key
		var spec:Dictionary=host.sim.modules[id]
		var card=Card.add(host,grid,id,spec.name,func():choose_deck_tool("devices","install",id),100)
		card.follow_selection(func():return tool=="install" and module_id==id)
		card.footprint="%d×%d · Lv%d"%[spec.w,spec.h,Construction.required(id)]
		cards[id]=card
	refresh_catalog()
	Card.keyboard_scope(box,previous)

func refresh_catalog() -> void:
	var panel:Control=host.desk.windows.get("devices")
	if not is_instance_valid(panel):return
	var body:Control=panel.get_node(panel.get_meta("desk_body"))
	var cards:Dictionary=body.get_meta("device_cards",{})
	for id in cards:
		var card=cards[id]
		var builder:int=model.best_builder(id)
		card.cost=model.build_cost("install",id)
		card.disabled=builder<0
		var detail:String=model.cost_text(card.cost)
		if builder>=0:
			var level:=Construction.level(model.data.crew[builder],builder)
			detail+=" · 施工 %.1f 秒"%Construction.seconds(id,level)
		else:detail+=" · 暂无合格的在岗施工员"
		for material in card.cost:
			var stock:int=model.data.parts if material=="parts" else model.data.materials.get(material,0)
			if stock<int(card.cost[material]):
				card.disabled=true;detail+=" · 库存不足";break
		card.tooltip_text=detail

func refresh_side(force:bool=false) -> void:
	if terminal!=null:
		terminal.refresh(force)
		return
	if not is_instance_valid(sidebar):return
	if not force and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):return
	var s:Dictionary=model.data
	var e:Dictionary=route.data
	# Keep buttons alive while the clock runs, so refreshes cannot interrupt a tap.
	var changed:=[selected_edge,e.docked,e.sector,e.tutorial_enabled,s.decorations.size(),tab,tool,selected,anchor,rot,rectangle,uid,module_id,s.get("duty","balanced"),s.cells.size(),s.modules.size(),s.parts,e.port,e.dest,e.site,e.charge,e.coil,e.crystal,e.beacon,e.commission,e.claimed.size(),e.surveyed.size(),port_selection,site_selection]
	var stamp:=str(changed)
	if route.is_sandbox():stamp+=str([e.refits,s.materials,yard_destination])
	if route.is_sandbox() and tab in ["deck","map"]:
		stamp+=str([e.freight,e.operations.get("bulk_completed",false)])
		if not e.freight.is_empty():
			stamp+=str([route.Freight.capacity(s),s.power>=2,Field.Team.auto_prepare(s).get("team",[]).size(),route._yard_busy(s)])
	if tab=="surface" and route.is_sandbox():
		stamp+=str([e.get("mission",{}),e.recalling,e.event_support,e.cargo,e.trip_sites])
		for person in e.team:stamp+=str([person.phase,person.status,person.site,person.target,person.job])
	if selected!=NONE and tab=="deck":
		var selected_item:Dictionary=model.item_at(selected.x,selected.y)
		stamp+=str(selected_item.get("uid",-1))+str(selected_item.has("site"))
	if tab=="map" and route.data.dest=="" and port_selection!=route.data.port and route.ports().has(port_selection):stamp+=route.travel_reason(port_selection,s)
	if not force and stamp==sidebar_key:
		update_live()
		return
	sidebar_key=stamp
	for child in sidebar.get_children():child.hide();child.queue_free()
	labels.erase("live");labels.erase("air");labels.erase("transit");labels.erase("construction")
	if route.is_sandbox() and not e.tutorial_enabled and (tab=="map" or (tab=="deck" and tool=="inspect" and selected==NONE)):
		Field.FreightUI.task_card(self)
	if tab=="deck":deck_side()
	elif tab=="map":map_side()
	else:surface_side()
	update_live()

func heading(text:String,accent:Color=MINT) -> void:
	host.label(sidebar,text,17,accent)

func summary(text:String,pt:int=15,color:Color=SOFT) -> void:
	host.paragraph(sidebar,text,pt,color)

func action(text:String,fn:Callable,strong:bool=false) -> Button:
	return host.button(sidebar,text,fn,"teal" if strong else "ghost",37)

func deck_side() -> void:
	var s:Dictionary=model.data
	if route.data.tutorial_enabled and tool=="inspect" and selected==NONE:show_guidance()
	var tile_key:="%d,%d" % [selected.x,selected.y]
	var tile:String=s.cells.get(tile_key,"")
	var obj:Dictionary=model.item_at(selected.x,selected.y) if selected!=NONE else {}
	var area:Dictionary=model.room_at(selected.x,selected.y) if selected!=NONE else {}
	if tool=="inspect" and selected==NONE:
		if route.is_sandbox() and not route.data.tutorial_enabled:
			var active:String=route.data.refits.active
			if active=="" and route.data.freight.is_empty() and route.data.refits.installed.size()<route.Refits.DESIGNS.size():
				heading("下一趟远航",GOLD)
				summary("想在地表多走一段，还是让跃迁更省燃料？",14)
				action("挑选远航改装",refit_dialog,true)
			elif active!="":
				var plan:Dictionary=route.Refits.offer(route,active,s)
				heading(plan.title,GOLD)
				summary(plan.hint,14)
				var next:=action(Refits.action_label(self,plan),func():Refits.advance(self,active),true)
				next.disabled=route.data.dest!="" or route.data.recalling
		heading("船体工程" if route.yard_access() else "航行甲板")
		summary("船体 %d 格   ·   可用地板 %d 格" % [s.cells.size(),s.area])
		if route.yard_access():action("开始扩建",func():select_tool("hull"),true)
		else:action("查看船坞服务",yard_dialog,true)
		if route.is_sandbox() and route.data.freight.is_empty() and route.data.dest=="" and not route.data.landed and route.ports().has("moon"):
			action("在星图标记勘探卫星",func():focus_port("moon"))
	elif tool=="inspect" and selected_edge!="" and not model.decor_at(selected.x,selected.y,selected_edge).is_empty():
		var d:Dictionary=model.decor_at(selected.x,selected.y,selected_edge)
		part_detail(d.id,model.DECORATIONS[d.id],"%s  ·  %d°" % [model.PAINTS[d.color],int(d.rot)*90],d.color)
		if route.yard_access():
			action("更换外饰或涂装",decor_catalog,true)
			action("旋转 90°",func():apply_model("decorate",{"x":selected.x,"y":selected.y,"edge":selected_edge,"id":d.id,"rot":(int(d.rot)+1)%4,"color":d.color}))
			action("拆除此外饰",func():apply_model("remove_decor",{"x":selected.x,"y":selected.y,"edge":selected_edge}))
	elif tool=="inspect" and not obj.is_empty():
		part_detail(obj.id,model.blueprints[obj.id].name,"%d × %d 格  ·  %s" % [obj.w,obj.h,"待完工" if obj.has("site") else ("需要维修" if obj.broken else "设备就位")])
		if obj.has("site"):
			labels.construction=host.paragraph(sidebar,"",15,GOLD)
			action("取消施工，退回用料",func():apply_model("cancel_build",{"uid":obj.uid}))
		elif route.yard_access():
			var line=host.row(sidebar,5)
			host.expand(host.button(line,"搬移设备",func():
				reset_tool();tool="move_module";uid=int(obj.uid);module_id=obj.id;rot=int(obj.rot);sync_board();refresh_side(true);update_readouts(),"teal",36))
			host.expand(host.button(line,"原地旋转",func():apply_model("rotate",{"uid":obj.uid}),"ghost",36))
			action("拆除回收",func():
				var box=host.dialog("拆除"+str(model.blueprints[obj.id].name))
				host.paragraph(box,"拆除后将回收部分零件，房间配方会重新计算。")
				host.button(box,"确认拆除",func():host.close_overlay();apply_model("remove",{"uid":obj.uid}),"danger"))
	elif tool=="inspect":
		heading({"floor":"甲板地面","wall":"舱内隔墙","door":"隔离舱门","":"船外空间"}.get(tile,"甲板"))
		if tile=="door":
			action("关闭舱门" if s.doors.get(tile_key,false) else "打开舱门",func():apply_model("toggle_door",{"x":selected.x,"y":selected.y}),true)
		elif tile=="wall" and route.yard_access():action("换装舱门",func():apply_model("door",{"x":selected.x,"y":selected.y}),true)
		elif tile=="" and route.yard_access():action("在这里铺甲板",func():apply_model("hull",{"x":selected.x,"y":selected.y}),true)
		elif tile=="floor" and route.yard_access():action("选择设备",catalog)
	else:
		if tool not in ["install","move_module","decorate"]:
			heading(str(TOOLS.get(tool,tool)))
		if tool not in ["install","decorate","move_module"]:summary(str(HINTS.get(tool,"")))
		if tool=="hull":
			payment_picker(sidebar,Callable())
			summary("每格 "+model.cost_text(model.build_cost("hull")),14,GOLD)
			action("切换到逐格铺设" if rectangle else "框选矩形铺设",func():
				rectangle=not rectangle;anchor=NONE;sync_board();refresh_side(true),true)
			if rectangle:summary("点第一个角，再点对角。已有船体不重复收费。" if anchor==NONE else "起点 (%d, %d) 已标记，请点对角。" % [anchor.x,anchor.y],14)
		if tool=="decorate":
			part_detail(decor_id,model.DECORATIONS[decor_id],"%s  ·  %d°" % [model.PAINTS[paint],rot*90],paint)
			action("顺时针旋转 90°",func():board.rotate_tool(),true)
			action("选择款式与涂装",decor_catalog)
		if tool in ["install","move_module"]:
			var spec:Dictionary=model.blueprints[module_id]
			var dims:=Vector2i(int(spec.w),int(spec.h))
			if rot%2==1:dims=Vector2i(dims.y,dims.x)
			part_detail(module_id,spec.name,"%d × %d 格  ·  %d°" % [dims.x,dims.y,rot*90])
			if tool=="install":
				var builder:int=model.best_builder(module_id)
				if builder>=0:
					var level:=Construction.level(s.crew[builder],builder)
					summary("工程队 · 建造 Lv%d  /  工时 %.1f 秒"%[level,Construction.seconds(module_id,level)],14)
				else:summary("等待合格的施工员回到岗位。",14,WARN)
				payment_picker(sidebar,Callable())
				summary("用料  "+model.cost_text(model.build_cost("install",module_id)),14,GOLD)
			action("顺时针旋转 90°",func():board.rotate_tool(),true)
		action("完成规划",func():select_tool("inspect"))
	if not area.is_empty():
		host.divider(sidebar);heading(area.name,GOLD)
		summary("%d 格  ·  纯度 %d%%  ·  %s" % [area.area,area.purity,area.bonus],14)
		labels.air=host.paragraph(sidebar,"",14,SOFT)
	host.divider(sidebar)
	heading("舰务任务")
	labels.live=host.paragraph(sidebar,"",14,DIM)
	action("设置全舰工作方向",crew_dialog)
	if not (route.data.tutorial_enabled and tool=="inspect" and selected==NONE):show_guidance()

func part_detail(id:String,title:String,detail:String,paint_id:String="mint") -> void:
	var tile=host.stack(host.panel(sidebar,INK,LINE,6,4),0)
	Field.picture(tile,id,40,paint_id)
	host.label(tile,title,14,PAPER).horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	host.label(tile,detail,12,DIM).horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER

func show_guidance() -> void:
	host.divider(sidebar)
	if route.data.tutorial_enabled:
		var guide:Dictionary=route.guidance()
		heading("船坞教学   %d / %d" % [guide.done,guide.total],GOLD)
		summary(guide.title,16,PAPER);summary(guide.text,14)
		if guide.complete and not route.is_sandbox():action("带船进入无尽探索",confirm_conversion,true)
	elif route.is_sandbox():
		heading("星区记录",GOLD);summary(route.sector_summary(),14)
		summary("已访问 %d 个星区   ·   种子 %d" % [int(route.data.sectors_seen),int(route.data.seed)],13,DIM)
	else:
		heading("中继站委托",GOLD);summary(route.goal(model.data),14)

func update_live() -> void:
	if labels.has("construction"):
		var item:Dictionary=model.item_at(selected.x,selected.y)
		if item.has("site"):
			var job:Dictionary=item.site
			labels.construction.text="%s  ·  %.0f%%   /   剩余施工 %.1f 秒" % [model.data.crew[int(job.builder)].name,100*float(job.work)/maxf(0.1,float(job.seconds)),maxf(0,float(job.seconds)-float(job.work))]
	if labels.has("live"):
		var working:=0
		for i in model.data.crew.size():
			if model.data.crew[i].job!="" and not model.is_away(i):working+=1
		labels.live.text="舰上 %d 人  ·  执行舰务 %d 人"%[model.data.crew.size()-model.away_members().size(),working]
	if labels.has("air"):
		var r:Dictionary=model.room_at(selected.x,selected.y)
		if not r.is_empty():labels.air.text="舱氧 %d%%  ·  %s" % [roundi(r.oxygen),"供电正常" if r.powered else "等待供电"]
	if labels.has("transit") and route.data.dest!="":
		labels.transit.text="距抵达 %s 还有 %.1f 秒" % [route.ports()[route.data.dest].name,float(route.data.flight)]

func crew_dialog() -> void:
	ShipOrders.open(self)

func route_action(id:String,args:Dictionary={}) -> void:
	var ok:bool=route.act(id,args,model.data)
	note(route.message)
	route.sync_yard(model.data)
	if not ok:
		host.sound.event("error");return
	host.sound.event("stage" if id in ["jump","activate","survey"] else "enter")
	if id=="land":
		if terminal!=null:terminal.page="field"
		site_selection="landing"
		if args.get("objective")=="freight":
			site_selection=route.Freight.pickup_site(route)
		else:
			for offer in route.refit_offers(model.data):
				if offer.tracked and offer.step=="source" and offer.port==route.data.port:
					site_selection=offer.site
					break
		show_tab("surface")
	elif id=="return_ship" and not route.data.landed:
		port_selection=route.data.port;show_tab("map")
	elif id in ["dock_yard","leave_yard"]:
		reset_tool();selected=NONE;selected_edge="";show_tab("deck")
	elif id in ["unlock_yard","build_yard"] and tab=="deck":
		yard_dialog()
	elif id in ["jump","sail_course","sector_jump","stop_course"]:
		if id!="jump":yard_destination=""
		reset_tool();port_selection=route.data.dest;show_tab("map")
	elif id in ["nav_auto","nav_manual","nav_resume","nav_hold"]:
		yard_destination=""
		if id!="nav_hold":port_selection=route.data.nav.target
		if tab=="map" and is_instance_valid(chart):chart.selected=port_selection
	elif id in ["tow","home_tow"]:
		yard_destination="";port_selection="dock";show_tab("map")
	elif id=="walk":
		site_selection=route.data.site;chart.selected=site_selection
	store();update_readouts();refresh_side(true)
	if id=="return_ship" and route.is_sandbox() and not route.data.landed:Field.manifest(self)
	if id=="activate":
		var box=host.dialog("外环信标已点亮",510)
		host.paragraph(box,"断续的呼叫恢复成了清晰的回声。第一艘货船通过守夜中继站，向你们闪了两次航灯。",18,PAPER)
		host.paragraph(box,"累计跃迁 %d 次   ·   新增船体 %d 格   ·   获得 24 个零件" % [route.data.jumps,route.extra(model.data)],15,GOLD)
		host.button(box,"继续自由航行",host.close_overlay,"gold",43)

func map_side() -> void:
	var e:Dictionary=route.data
	var port:String=port_selection if route.ports().has(port_selection) else e.port
	var def:Dictionary=route.ports()[port]
	var path:Array=[]
	var target:String=yard_destination if yard_destination!="" else port
	if target!=e.port and (route.is_sandbox() or yard_destination!=""):
		path=[e.port,target] if yard_destination=="" and route.cost(e.port,target)>0 else yard_course(target)
	if not e.flight_plan.is_empty():
		path=[e.port]+e.flight_plan
	if is_instance_valid(chart):chart.course=path;chart.queue_redraw()
	if not e.flight_plan.is_empty():
		heading("航行至"+str(route.ports()[e.flight_plan.back()].name),MINT)
		var remaining:=PackedStringArray()
		for stop in e.flight_plan:remaining.append(str(route.ports()[stop].name))
		summary("余下航段  ·  "+" → ".join(remaining),14)
		if e.flight_plan.size()>1:
			action("下站停靠 · "+str(route.ports()[e.dest].name),func():route_action("stop_course")).set_meta("stop_course",true)
	elif path.size()>1 and (yard_destination!="" or route.cost(e.port,port)<0):
		var stops:=PackedStringArray()
		var fuel:=0
		for i in path.size():
			stops.append(route.ports()[path[i]].name)
			if i>0:fuel+=route.cost(path[i-1],path[i])
		heading("航线  ·  %d 跳  /  %d%% 燃料"%[path.size()-1,fuel],MINT)
		summary(" → ".join(stops),14)
		if fuel>model.data.fuel:summary("全程燃料不足，途中需要补给。",14,WARN)
		if path.size()>2 and route.is_sandbox() and e.dest=="" and not e.landed:
			var sail:=action("航行至"+str(route.ports()[target].name),start_cruise.bind(target),true)
			sail.set_meta("sail_course",target)
			sail.disabled=route.travel_reason(path[1],model.data)!="" or fuel>model.data.fuel
	var port_title:String=def.name
	if path.size()>2 and e.dest=="" and target!=port:
		port_title="首站 · "+port_title
	heading(port_title,GOLD);summary(str(def.kind),14,MINT);summary(str(def.description))
	if route.is_sandbox():
		var order:Dictionary=e.freight
		if not order.is_empty() and order.sector==e.sector:
			if port==route.freight_destination():
				summary("运单交货港  ·  已签收 %d/%d，本船封装 %d"%[order.delivered,route.freight_size(),order.aboard],14,GOLD)
			else:
				var source:String=route.Freight.source_site(route,port,order.material)
				if source!="":
					summary("运单产地  ·  %s采集%s，返回此轨道后封装。"%[route.planet_info(port).sites[source].name,model.MATERIALS[order.material]],14,GOLD)
		var planet:Dictionary=route.planet_info(port)
		if not planet.is_empty():
			heading(str(planet.biome)+"  ·  可采原料")
			Field.supply_row(self,sidebar,planet.resources,{})
			summary("地表信号  ·  "+str(planet.event.title),14,GOLD)
	if e.dest!="":
		labels.transit=host.paragraph(sidebar,"",15,MINT)
	elif e.landed:
		action("返回登陆队",func():show_tab("surface"),true)
	elif port!=e.port:
		var reason:=route.travel_reason(port,model.data)
		var price:=route.cost(str(e.port),port)
		if price>0:summary("航线燃料  ·  %d%%" % price,15,GOLD)
		if price<0 and path.size()>2 and route.is_sandbox():
			var hop:String=path[1]
			var issue:=route.travel_reason(hop,model.data)
			var first:=action("仅飞首站 · "+str(route.ports()[hop].name)+" · %d%%"%route.cost(e.port,hop),func():
				yard_destination=target
				route_action("jump",{"to":hop}),true)
			first.set_meta("route_hop",hop)
			first.disabled=issue!=""
			if first.disabled:summary(issue,14,WARN)
		elif reason=="":
			var hop_label:="跃迁至"+str(def.name)
			if path.size()>2:hop_label+=" · 仅飞首段"
			var hop:=action(hop_label,func():route_action("jump",{"to":port}),true)
			hop.set_meta("sail_course",port)
		else:summary(reason,14,WARN)
	else:
		for entry in route.port_actions(model.data):
			# The pinned order already contains the local contract controls.
			if route.is_sandbox() and not e.tutorial_enabled and entry.id in ["accept_bulk","load_bulk","deliver_bulk"]:continue
			var b:=action(entry.label,func():
				if entry.id=="land":landing_dialog()
				else:route_action(entry.id,entry.args),entry.id in ["dock_yard","unlock_yard","build_yard","land"])
			b.disabled=not entry.enabled
			if not entry.enabled and entry.hint!="":summary(entry.hint,13,DIM)
		if not route.is_sandbox():
			match port:
				"dock":
					if not e.claimed.get("dock",false):action("领取工程物资   +8 零件",func():route_action("claim"),true)
					if not e.commission and route.extra(model.data)>=6:action("提交甲板改装   +12 零件",func():route_action("commission"),true)
					action("靠港整备   ·   加满燃料",func():route_action("refuel"))
				"wreck","grove":
					if not e.claimed.get(port,false):
						action("回收线圈与零件" if port=="wreck" else "接收温室补给",func():route_action("claim"),true)
					else:summary("本站补给已入库。",14,MINT)
				"planet":
					action("派遣登陆队",landing_dialog,true)
				"relay":
					if e.beacon:summary("信标正在向外环持续发射。",15,MINT)
					elif e.crystal and e.coil and route.extra(model.data)>=6:action("修复守夜中继站",func():route_action("activate"),true)
					else:summary("阵列舱位、线圈、晶体全部就绪即可安装。",14,GOLD)
	show_guidance()
	if not route.is_sandbox():
		host.divider(sidebar);heading("中继站委托")
		for pair in [[route.extra(model.data)>=6,"新增甲板   %d / 6 格" % route.extra(model.data)],[e.coil,"回收船坞线圈"],[e.crystal,"采集地表晶体"],[e.beacon,"恢复外环信号"]]:
			summary(("✓   " if pair[0] else "·   ")+str(pair[1]),14,MINT if pair[0] else SOFT)
	if e.port!="dock" and e.dest=="" and not e.landed:
		action("呼叫应急拖船",func():
			var box=host.dialog("返回本区港口")
			host.paragraph(box,"港务拖船会把飞船和已有物资送回本区港口，航行任务进度保留。")
			host.button(box,"确认返港",func():host.close_overlay();route_action("tow"),"teal"))

func landing_dialog() -> void:
	if route.is_sandbox():
		Field.landing(self);return
	var box=host.dialog("地表行动")
	host.paragraph(box,"登陆队将沿步道勘探琥珀星。选择地标后，小队会自行寻找耗电较少的路线。",15)
	host.button(box,"启动地表勘探",func():
		host.close_overlay()
		route_action("land",{"auto_team":true,"objective":"standby"}),"teal",39)

func surface_side() -> void:
	var e:Dictionary=route.data
	var id:String=site_selection if route.sites().has(site_selection) else e.site
	var landmark:Dictionary=route.sites()[id]
	if route.is_sandbox():
		Field.commands(self,id)
		return
	heading(landmark.name,GOLD)
	if id!="signal" or e.site!=id:summary(landmark.description)
	if id!=e.site:
		var path:=shortest_course(e.site,id,true)
		var energy:=0
		for n in range(1,path.size()):energy+=route.cost(path[n-1],path[n],route.trails())
		var go:=action("前往%s   ·   %d 格电池"%[landmark.name,energy],func():
			for n in range(1,path.size()):
				if not route.act("walk",{"to":path[n]},model.data):break
			note(route.message)
			store();update_readouts();refresh_side(true),true)
		go.disabled=path.size()<2 or e.charge<energy
		if e.charge<energy:summary("剩余电池不足，可召回小队。",14,WARN)
	elif id=="signal":
		var event:Dictionary=route.surface_event()
		if not event.is_empty():summary(str(event.result) if event.resolved else str(event.text),14)
		for entry in route.surface_actions(model.data):field_action(entry)
	elif id!="landing":
		if id=="spring":action("与守泉人交谈",func():keeper_dialog(""),true)
		if e.surveyed.get(id,false):summary("该地点已勘探。",15,MINT)
		else:action("勘探此地   ·   1 格电池",func():route_action("survey"),true)
	host.divider(sidebar);heading("地表小队")
	summary("所在位置  ·  %s" % route.sites()[e.site].name,14)
	summary("出勤 %d 人  ·  剩余 %d 格电池" % [e.team.size(),e.charge],15)
	action("召回登陆艇，返回飞船",func():route_action("return_ship"))

func field_action(entry:Dictionary) -> void:
	var b:=action(entry.label,func():
		if entry.id=="contact":keeper_dialog("")
		else:route_action(entry.id,entry.args),entry.enabled)
	b.disabled=not entry.enabled
	b.tooltip_text=str(entry.hint)
	if not entry.enabled and entry.hint!="":summary(entry.hint,13,DIM)

func keeper_dialog(topic:String) -> void:
	var e:Dictionary=route.data
	if not e.landed:return
	if route.is_sandbox():
		if not e.team.any(func(m):return m.site=="spring" and m.phase=="idle"):return
	elif e.site!="spring":return
	var reply:="水泵安静下来时，洛珀会侧耳听远处的风。它把一袋金属件推到你伸手可及的地方。"
	if topic!="" or not e.contact.met:
		var ok:=bool(route.act("contact",{"topic":topic if topic!="" else "greet"},model.data))
		reply=route.message
		note(reply)
		if ok:
			store()
		else:host.sound.event("error")
		refresh_side(true);update_readouts()
	var box=host.dialog(str(route.sites()["spring"].name)+"  ·  守泉人洛珀",532)
	var greeting=host.row(box,14)
	var face:=Keeper.new()
	face.custom_minimum_size=Vector2(94,94);greeting.add_child(face)
	host.paragraph(greeting,reply,17,PAPER)
	if not e.contact.map:host.button(box,"打听路况   ·   标记雾中近路",func():keeper_dialog("route"),"teal")
	if not e.contact.traded:host.button(box,"交换   ·   3 份食物换 8 个零件",func():keeper_dialog("trade"))
	if not e.contact.aided:host.button(box,"修理泉泵   ·   使用 2 个零件",func():keeper_dialog("assist"))
	host.button(box,"告别，返回地表",host.close_overlay,"ghost")
