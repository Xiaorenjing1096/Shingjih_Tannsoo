extends RefCounted

const Icons=preload("res://scripts/construction_icon.gd")
const Slot=preload("res://scripts/terminal_slot.gd")
const Field=preload("res://scripts/field_ui.gd")
const Medical=preload("res://scripts/ship_medical.gd")
const Duties=preload("res://scripts/ship_duties.gd")
const FlightPlan=preload("res://scripts/flight_plan_ui.gd")
const Calendar=preload("res://scripts/game_calendar.gd")
const Construction=preload("res://scripts/construction_rules.gd")
const FEATURES={"tasks":["舰务任务","workshop"],"crew":["船员","crew"],"cargo":["我的货仓","rack"],"plan":["航行计划表","map"],"refit":["甲板改造","hull"],"log":["航行日志","blueprint"]}
const RESOURCES={"parts":["零件","parts"],"fuel":["燃料","fuel"],"power":["电力","power"],"oxygen":["氧气","oxygen"],"food":["食物","food"]}
const DEFAULTS=["tasks","crew","cargo"]
const BG=Color("#101e25f5")
const PANEL=Color("#172830f4")
const LINE=Color("#395458")
const MINT=Color("#9ee2c8")
const GOLD=Color("#edbe76")
const SOFT=Color("#b4c7c7")
const WARN=Color("#f29e81")

var owner:WeakRef
var ui:
	get:return owner.get_ref()
var host:
	get:return ui.host
var ship:Dictionary:
	get:return ui.model.data
var page:=""
var issue_id:=""
var chosen:Array=[]
var slots:Array=DEFAULTS.duplicate()
var pinning:=""
var drawer:PanelContainer
var content:VBoxContainer
var scroll:ScrollContainer
var scene:Control
var scene_overlay:Control
var tile_panel:PanelContainer
var resource_tip:PanelContainer
var tip_label:Label
var resource_key:=""
var pinned_resource:=""
var pause_button:Button
var speed_button:Button
var calendar_label:Label
var depart_button:Button
var footer_slots:HBoxContainer
var resource_labels:Dictionary={}
var last_stamp:=""
var live_status:Label
var timer_label:Label
var guide_badge:PanelContainer
var display_notice:Label
var notice_seen:=""
var notice_until:=0
var refit_group:="structure"
var flight_readouts:Dictionary={}

func _init(screen) -> void:
	owner=weakref(screen)
	var saved=host.config.get_value("ship_terminal","shortcuts",DEFAULTS)
	if saved is Array and saved.size()==3:
		var distinct:Dictionary={}
		for id in saved:
			if FEATURES.has(id):distinct[id]=true
		if distinct.size()==3:slots=saved.duplicate()

func compact(b:Button,active:bool=false) -> void:
	b.add_theme_font_size_override("font_size",13)
	b.add_theme_stylebox_override("normal",host.style(Color("#284441") if active else Color("#192a30"),MINT if active else LINE,4,6,4))
	b.add_theme_stylebox_override("hover",host.style(Color("#2a4648"),MINT,4,6,4))
	b.add_theme_stylebox_override("pressed",host.style(Color("#344e4c"),GOLD,4,6,4))
	b.add_theme_constant_override("icon_max_width",20)

func button(parent:Control,title:String,cb:Callable,icon_id:String="",active:bool=false) -> Button:
	var b:Button=host.button(parent,title,cb,"teal" if active else "ghost",31)
	compact(b,active)
	if icon_id!="":b.icon=Icons.sample(icon_id)
	return b

func clear(parent:Control) -> void:
	for n in parent.get_children():
		parent.remove_child(n)
		n.queue_free()

func build(base:VBoxContainer) -> void:
	flight_readouts.clear()
	for side in ["left","right"]:host.page.add_theme_constant_override("margin_"+side,10)
	for side in ["top","bottom"]:host.page.add_theme_constant_override("margin_"+side,7)
	base.add_theme_constant_override("separation",5)
	if page=="field" and ui.tab!="surface":page=""
	if page=="plan" and ui.tab!="map":page=""
	if page=="refit" and ui.tab!="deck":page=""
	if ui.tab=="surface" and page=="":page="field"
	if not ship.get("time_started",true) and page=="":page="prepare"
	resource_labels.clear()
	resource_key="";pinned_resource="";tile_panel=null;resource_tip=null;tip_label=null
	var head=host.row(base,5)
	host.label(head,"星际探索",16,MINT)
	host.label(head,"／ 无尽航行",13,SOFT)
	host.spring(head)
	for entry in [["deck","我的飞船","hull"],["map","星际航图","map"],["surface","地表探索","inspect"]]:
		var id:String=entry[0]
		if id=="surface" and not ui.route.data.landed:continue
		button(head,entry[1],func():
			page="plan" if id=="map" else ("field" if id=="surface" else "")
			ui.show_tab(id),entry[2],id==ui.tab)
	calendar_label=host.label(head,"",12,SOFT,true)
	calendar_label.set_meta("game_calendar",true)
	calendar_label.tooltip_text="游戏内 24 小时 = 现实 20 分钟（1×）"
	depart_button=button(head,"开始航行",start_flight)
	depart_button.set_meta("preflight_start",true)
	pause_button=button(head,"暂停",func():ui.apply_model("pause"))
	pause_button.set_meta("terminal_pause",true)
	speed_button=button(head,"1×",ui.cycle_speed)
	speed_button.set_meta("terminal_speed",true)
	button(head,"菜单",ui.menu)
	var body=host.row(base,5)
	host.expand(body,true)
	var frame=host.panel(body,Color("#101c25cc"),LINE,0,0)
	host.expand(frame,true)
	ui.attach_canvas(frame)
	scene=ui.board if ui.tab=="deck" else ui.chart
	scene_overlay=Control.new()
	scene.add_child(scene_overlay)
	scene_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scene_overlay.mouse_filter=Control.MOUSE_FILTER_IGNORE
	guide_badge=host.panel(scene_overlay,Color("#15232ae6"),LINE,6,4)
	guide_badge.mouse_filter=Control.MOUSE_FILTER_IGNORE
	guide_badge.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	guide_badge.offset_left=8;guide_badge.offset_bottom=-5;guide_badge.offset_top=-31
	ui.labels.log_heading=host.label(guide_badge,"",12,GOLD)
	guide_badge.hide()
	var scene_bar=HBoxContainer.new()
	scene_overlay.add_child(scene_bar)
	scene_bar.position=Vector2(8,7)
	if ui.tab=="deck":
		for d in [["−",0.8],["＋",1.25],["全览",0.0]]:
			var z:float=d[1]
			button(scene_bar,d[0],func():
				if z==0.0:ui.board.fit_deck()
				else:ui.board.zoom_by(z))
	display_notice=host.paragraph(scene_overlay,"",13,GOLD)
	display_notice.mouse_filter=Control.MOUSE_FILTER_IGNORE
	display_notice.autowrap_mode=TextServer.AUTOWRAP_OFF
	display_notice.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	display_notice.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	display_notice.offset_left=170
	display_notice.offset_top=8
	display_notice.offset_right=-8
	display_notice.offset_bottom=33
	drawer=host.panel(body,BG,LINE,7,7)
	resize_drawer()
	base.resized.connect(resize_drawer)
	var shell=host.stack(drawer,5)
	var cap=host.row(shell,5)
	host.label(cap,"舰载终端",16,MINT)
	host.spring(cap)
	button(cap,"收起",close).set_meta("terminal_close",true)
	var split=host.row(shell,5)
	host.expand(split,true)
	scroll=ScrollContainer.new()
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	split.add_child(scroll)
	host.expand(scroll,true)
	content=host.stack(scroll,5)
	host.expand(content)
	ui.sidebar=content
	ui.panel_scroll=scroll
	var directory=host.stack(split,3)
	for id in FEATURES:
		var item=slot_button(directory,id,-1)
		item.custom_minimum_size=Vector2(60,40)
		item.set_meta("terminal_feature",id)
	var footer=host.row(base,5)
	var stock=host.row(host.panel(footer,PANEL,LINE,5,3),4)
	for id in RESOURCES:
		var b=button(stock,"",toggle_resource.bind(id))
		b.set_meta("terminal_resource",id)
		b.custom_minimum_size=Vector2(64,42)
		b.icon=Icons.sample(RESOURCES[id][1])
		b.mouse_entered.connect(hover_resource.bind(id))
		b.mouse_exited.connect(leave_resource.bind(id))
		resource_labels[id]=b
	host.spring(footer)
	footer_slots=host.row(host.panel(footer,PANEL,LINE,4,3),4)
	build_slots()
	ui.setup_floating(base)
	refresh(true)
	readouts()

func resize_drawer() -> void:
	if is_instance_valid(drawer):drawer.custom_minimum_size.x=clampf(host.size.x*0.33,322,430)

func slot_button(par:Control,id:String,index:int) -> Button:
	var b=Slot.new()
	b.feature=id
	b.slot=index
	b.text=FEATURES[id][0]
	b.icon=Icons.sample(FEATURES[id][1])
	b.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
	b.vertical_icon_alignment=VERTICAL_ALIGNMENT_TOP
	b.tooltip_text=FEATURES[id][0]+" · 拖至底部快捷位"
	b.pressed.connect(func():host.activate_button(b,slot_pressed.bind(id,index)))
	b.pinned.connect(pin)
	host.button_skin(b,"ghost")
	compact(b,page==id)
	b.add_theme_font_size_override("font_size",11)
	b.add_theme_constant_override("icon_max_width",16)
	par.add_child(b)
	return b

func build_slots() -> void:
	clear(footer_slots)
	for i in slots.size():
		var b=slot_button(footer_slots,slots[i],i)
		b.set_meta("terminal_shortcut",slots[i])
		b.custom_minimum_size=Vector2(62,42)
	var menu=button(footer_slots,"",func():
		if page=="menu":close()
		else:open("menu"))
	var img:=Image.create(22,22,false,Image.FORMAT_RGBA8)
	img.fill(Color.TRANSPARENT)
	for y in [4,10,16]:img.fill_rect(Rect2i(2,y,18,2),MINT)
	menu.icon=ImageTexture.create_from_image(img)
	menu.set_meta("terminal_menu",true)
	menu.tooltip_text="完整功能目录"
	menu.custom_minimum_size=Vector2(40,42)

func slot_pressed(id:String,index:int) -> void:
	if pinning!="" and index>=0:pin(pinning,index)
	elif page==id and index>=0:close()
	else:open(id)

func pin(id:String,index:int) -> void:
	if not FEATURES.has(id) or index<0 or index>=slots.size():return
	var previous:=slots.find(id)
	if previous!=-1:slots[previous]=slots[index]
	slots[index]=id
	host.config.set_value("ship_terminal","shortcuts",slots.duplicate())
	host.save_settings()
	pinning=""
	build_slots()
	refresh(true)
	ui.note("%s 已固定到快捷位 %d。"%[FEATURES[id][0],index+1])
	readouts()

func open(id:String) -> void:
	if id=="cargo":ui.model.mark_setup("resources_seen")
	if id=="refit":ui.model.mark_setup("refit_seen")
	if id in ["cargo","refit"]:ui.store()
	page=id;pinning=""
	if (id=="plan" and ui.tab!="map") or (id=="refit" and ui.tab!="deck"):
		ui.show_tab("map" if id=="plan" else "deck")
		return
	scroll.scroll_vertical=0
	refresh(true)

func close() -> void:
	page="";pinning=""
	refresh(true)

func open_issue(id:String) -> void:
	issue_id=id;chosen=[]
	clear_tile()
	open("issue")

func clear_tile() -> void:
	if is_instance_valid(tile_panel):tile_panel.hide();tile_panel.queue_free()
	tile_panel=null

func show_tile(cell:Vector2i) -> void:
	clear_tile()
	var room:Dictionary=ui.model.room_at(cell.x,cell.y)
	var item:Dictionary=ui.model.item_at(cell.x,cell.y)
	var coord: String="%d,%d"%[cell.x,cell.y]
	var tile:String=ship.cells.get(coord,"")
	tile_panel=host.panel(scene_overlay,Color("#122329e8"),LINE,9,6)
	tile_panel.set_meta("terminal_tile",coord)
	tile_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	tile_panel.grow_horizontal=Control.GROW_DIRECTION_BEGIN
	tile_panel.grow_vertical=Control.GROW_DIRECTION_BEGIN
	tile_panel.offset_left=-194;tile_panel.offset_top=-71
	tile_panel.offset_right=-8;tile_panel.offset_bottom=-7
	var box=host.stack(tile_panel,3)
	var header=host.row(box,3)
	var title:String=ui.model.blueprints[item.id].name if not item.is_empty() else {"":"船外空间","floor":"甲板地面","door":"隔离舱门","wall":"舱内隔墙"}.get(tile,"甲板")
	host.label(header,title,15,MINT)
	host.spring(header);button(header,"×",clear_tile)
	host.label(box,"%s  ·  (%d, %d)"%[room.get("name","船体外缘"),cell.x,cell.y],12,SOFT)
	if ui.route.free_enabled() and (room.get("type")=="bridge" or item.get("id")=="nav"):
		button(box,"驾驶台 · 规划航向",open.bind("plan"),"map",true).set_meta("nav_control","bridge")
	if not item.is_empty():
		var ident:int=item.uid
		if item.has("site"):button(box,"取消施工",func():ui.apply_model("cancel_build",{"uid":ident});show_tile(cell))
		elif ship.get("hauls",{}).has(str(ident)):
			button(box,"取消搬运",func():ui.apply_model("cancel_move",{"uid":ident});show_tile(cell))
		else:
			button(box,"搬移设备",func():
				ui.reset_tool();ui.tool="move_module";ui.uid=ident;ui.module_id=item.id;ui.rot=int(item.rot);ui.sync_board()
				clear_tile();open("refit"))
	elif tile=="door":button(box,"切换舱门",func():ui.apply_model("toggle_door",{"x":cell.x,"y":cell.y}))

func hover_resource(id:String) -> void:
	if pinned_resource=="":show_resource(id)

func leave_resource(id:String) -> void:
	if pinned_resource=="" and resource_key==id:hide_resource()

func toggle_resource(id:String) -> void:
	ui.model.mark_setup("resources_seen")
	ui.store()
	if pinned_resource==id:hide_resource();return
	pinned_resource=id
	show_resource(id)

func hide_resource() -> void:
	if is_instance_valid(resource_tip):resource_tip.hide();resource_tip.queue_free()
	resource_tip=null;tip_label=null;resource_key="";pinned_resource=""

func show_resource(id:String) -> void:
	if is_instance_valid(resource_tip):resource_tip.hide();resource_tip.queue_free()
	resource_key=id
	resource_tip=host.panel(scene_overlay,BG,LINE,9,7)
	resource_tip.set_meta("terminal_resource_detail",id)
	resource_tip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	resource_tip.grow_vertical=Control.GROW_DIRECTION_BEGIN
	resource_tip.offset_left=8;resource_tip.offset_top=-79;resource_tip.offset_right=270;resource_tip.offset_bottom=-6
	var box=host.stack(resource_tip,3)
	var head=host.row(box,4)
	host.label(head,RESOURCES[id][0],15,MINT);host.spring(head)
	if pinned_resource!="":button(head,"×",hide_resource)
	tip_label=host.paragraph(box,resource_text(id),13,SOFT)

func resource_text(id:String) -> String:
	match id:
		"parts":
			var reserved:=0
			for device in ship.modules:
				if device.has("site") and device.site.payment=="parts":reserved+=int(ui.model.blueprints[device.id].cost)
			return "可用 %d 件  ·  在建预付 %d 件\n设备开工时预付，取消施工可退回。"%[ship.parts,reserved]
		"fuel":
			var e:Dictionary=ui.route.data
			var route_text:="尚未选定航线"
			if ui.route.free_enabled() and e.sector_to=="":
				var target:String=e.nav.target if e.nav.mode!="idle" else ui.port_selection
				if target!="" and target!="space":
					var estimate:Dictionary=ui.route.nav_plan(target,ship)
					if not estimate.is_empty():
						route_text="至%s %.1f%%  ·  往返余 %.1f%%"%[FlightPlan.target_name(ui.route,target),estimate.outbound,estimate.margin]
			elif e.dest!="":
				var later:=0
				for i in range(1,e.flight_plan.size()):later+=ui.route.cost(e.flight_plan[i-1],e.flight_plan[i])
				route_text="本段已扣 %d%% · 后续 %d%% · 抵达余 %.0f%%"%[ui.route.cost(e.port,e.dest),later,ship.fuel-later]
			elif ui.route.ports().has(ui.port_selection) and ui.port_selection!=e.port:
				var path:Array=ui.yard_course(ui.port_selection)
				if ui.route.cost(e.port,ui.port_selection)>0:path=[e.port,ui.port_selection]
				if path.size()>1:
					var fare:int=ui.route.course_cost(path.slice(1))
					route_text="去程 %d%% · 往返 %d%% · 往返余 %.0f%%"%[fare,2*fare,ship.fuel-2*fare]
			return "主油箱 %.0f%%  ·  备用罐 %d%%\n%s"%[ship.fuel,ship.reserve_fuel,route_text]
		"power":return "发电 %.2f  ·  实际耗电 %.2f / 秒\n电池净变化 %+.2f / 秒"%[ship.production,ship.power_used,ship.production-ship.power_used]
		"oxygen":return "供氧 %.2f  ·  消耗 %.2f / 秒\n船内 %d 人  ·  滤芯%s"%[ship.air_output*0.48,ship.crew_demand*3.1+ship.area*0.003,ship.crew_demand,"堵塞" if ship.filter_dirty else "畅通"]
		"food":
			var made:=int(ship.food_produced)
			var eaten:=int(ship.food_consumed)
			var forecast:="等待首次烹饪或用餐，尚无周期样本。"
			if eaten+made>0 and ship.elapsed>0:
				var used:float=(eaten-made)/float(ship.elapsed)
				forecast="周期净耗为零，库存稳定。" if is_zero_approx(used) else ("产量高于消耗，库存有盈余。" if used<0 else "按本航程平均用量，约可维持 %.1f 分钟。"%(ship.food/used/60.0))
			return "库存 %d 份 · 累计制作 %d / 用餐 %d\n%s"%[ship.food,made,eaten,forecast]
	return ""

func readouts() -> void:
	if not is_instance_valid(pause_button):return
	for id in resource_labels:
		resource_labels[id].text="%s %d%s"%[RESOURCES[id][0],roundi(ship[id]),"%" if id in ["fuel","power","oxygen"] else ""]
	pause_button.text="暂停" if not bool(ship.get("time_started",true)) else ("继续" if ship.paused else "暂停")
	speed_button.text="%d×"%ship.speed
	var started:bool=bool(ship.get("time_started",true))
	calendar_label.text=Calendar.compact(float(ship.get("calendar_seconds",Calendar.START_SECONDS))) if started else "首航准备  ·  时间暂停"
	pause_button.disabled=not started
	speed_button.disabled=not started
	depart_button.visible=not started and bool(ship.get("shipboard_work",false))
	if depart_button.visible:
		var reason:String=ui.model.time_ready_reason()
		depart_button.disabled=reason!=""
		depart_button.tooltip_text="完成首航准备后开始计时。" if reason!="" else "开始首航计时"
	if is_instance_valid(tip_label):tip_label.text=resource_text(resource_key)
	if is_instance_valid(live_status) and page=="issue":
		var order:Dictionary=ui.model.work_order(issue_id)
		if not order.is_empty():live_status.text=work_state(order)
	if is_instance_valid(timer_label) and page=="tasks":
		var summary:Dictionary=ui.route.freight_summary(ship)
		timer_label.text=deadline(summary)
	if page=="plan" and ui.route.free_enabled():FlightPlan.update(self)
	if ui.notice!=notice_seen:
		notice_seen=ui.notice;notice_until=Time.get_ticks_msec()+4700
	var guide_active:bool=is_instance_valid(host.coach) and host.coach.target.has_area()
	display_notice.text=notice_seen if Time.get_ticks_msec()<notice_until and not guide_badge.visible and not guide_active else ""
	if is_instance_valid(host.desk):
		host.desk.refresh_readouts()
		if host.desk.windows.has("refit"):ui.Refits.refresh(ui)

func refresh(force:bool=false) -> void:
	if not is_instance_valid(drawer):return
	drawer.visible=page!=""
	if page=="":return
	var e:Dictionary=ui.route.data
	var state:Array=[page,issue_id,pinning,ship.get("time_started",true),ship.get("setup",{}),ship.get("calendar_seconds",0.0)]
	match page:
		"tasks","issue","crew":
			for order in ui.model.work_orders():
				state.append([order.id,order.state,order.blocked,order.assigned])
			for i in ship.crew.size():
				var c:Dictionary=ship.crew[i]
				state.append([c.job,c.get("task",""),Duties.can_mobilize(ship,i),c.has("care")])
			state.append([e.freight,e.port,e.dest,ship.materials,ship.parts,ship.get("hauls",{}).keys()])
		"cargo":state.append([ship.materials,ship.spare_filters,ship.reserve_fuel,e.freight])
		"refit":state.append([refit_group,ui.tool,ui.module_id,ui.paint,ui.decor_id,ship.parts,ship.materials,ship.modules.size(),ship.cells.size(),ui.rot])
		"field":
			state.append([ui.site_selection,e.mission,e.cargo,e.recalling,e.surveyed,e.trip_sites])
			for p in e.team:state.append([p.phase,p.status,p.job,p.site,p.target])
		"plan":
			state.append([ui.port_selection,e.port,e.dest,e.landed,e.flight_plan,e.freight,e.refits,ship.materials])
			if ui.route.free_enabled():
				state.append([e.nav.mode,e.nav.anchor,e.nav.target,e.nav.auto_target,e.sector_to,ui.route.needs_tow(ship),ship.power>=2])
				for contact in ui.route.flight_contacts(ship):state.append([contact.id,contact.state,contact.can_act])
			else:state.append(roundi(ship.fuel))
		"log":state.append(ship.log)
	var stamp:=str(state)
	if not force and stamp==last_stamp:return
	last_stamp=stamp
	var y:=scroll.scroll_vertical
	clear(content)
	flight_readouts.clear()
	live_status=null;timer_label=null
	if pinning!="":host.paragraph(content,"选择底部快捷位，固定「%s」。"%FEATURES[pinning][0],13,GOLD)
	if FEATURES.has(page):
		var head=host.row(content,3)
		host.label(head,FEATURES[page][0],17,MINT);host.spring(head)
		button(head,"固定",func():pinning=page;refresh(true)).tooltip_text="固定到快捷位"
	match page:
		"prepare":prepare()
		"menu":
			host.label(content,"完整功能菜单",18,MINT)
			host.paragraph(content,"从右侧选择功能。长按图标拖到底部，可替换快捷位。",14,SOFT)
		"tasks":tasks()
		"issue":issue()
		"crew":crew()
		"cargo":cargo()
		"refit":refit()
		"log":
			var lines:Array=ship.log.duplicate()
			lines.reverse()
			for line in lines:host.paragraph(content,str(line),13,SOFT)
			if lines.is_empty():host.label(content,"暂无航行记录",14,SOFT)
		"plan":plan()
		"field":ui.surface_side()
	scroll.set_deferred("scroll_vertical",y)

func prepare() -> void:
	host.label(content,"首航准备",19,host.MINT)
	host.paragraph(content,"时间目前冻结。这里没有预建舱室或甲板。先在黑色网格上画出一小片船体，再把床和设备自由摆进去。",13,SOFT)
	var setup:Dictionary=ship.get("setup",{})
	var beds:int=0
	for item in ship.modules:
		if item.id=="bed" and not item.has("site"):beds+=1
	host.divider(content)
	for row_data in [
		["refit_seen","打开甲板改造","选择铺甲板、设备或外饰"],
		["deck_built","画出第一片甲板","从任意位置起步，后续甲板需要连成一片"],
		["beds","放下三张初始床","床已计入库存，不需要额外零件"]
	]:
		var key:String=row_data[0]
		var done:bool=beds>=3 if key=="beds" else bool(setup.get(key,false))
		var mark: String = "✓" if done else "○"
		var color: Color = host.MINT if done else host.GOLD
		host.paragraph(content,"%s  %s\n%s"%[mark,row_data[1],row_data[2]],13,color)
	host.divider(content)
	host.label(content,"开局库存",14,host.GOLD)
	for id in ["parts","fuel","power","oxygen","food"]:
		host.label(content,"%s   %d%s"%[RESOURCES[id][0],roundi(float(ship[id])),"%" if id in ["fuel","power","oxygen"] else ""],13,SOFT)
	host.label(content,"其余基础设备   各库存 1 台",13,host.MINT)
	host.label(content,"初始床   %d / 3"%beds,13,host.GOLD if beds<3 else host.MINT)
	var shortcuts: HBoxContainer = host.row(content,5)
	button(shortcuts,"查看我的货仓",open.bind("cargo"),"rack")
	button(shortcuts,"打开甲板改造",open.bind("refit"),"hull")
	var reason:String=ui.model.time_ready_reason()
	if reason!="":host.paragraph(content,reason,13,WARN)
	var start=button(content,"开始首航计时",start_flight,"map",true)
	start.set_meta("preflight_start",true)
	start.disabled=reason!=""

func start_flight() -> void:
	if not ui.apply_model("start_time"):return
	page=""
	ui.store()
	refresh(true)

func work_state(o:Dictionary) -> String:
	match o.state:
		"walking":return "已指派 · 正在前往%s"%o.room
		"working":return "处理中 · 剩余约 %d 秒"%ceili(o.remaining)
		"done":return "已恢复 · "+str(o.result)
	return "待派工 · %d 人 / 约 %d 秒"%[o.required,ceili(o.duration)]

func deadline(info:Dictionary) -> String:
	var left:=float(info.get("remaining_time",-1))
	if info.get("expired",false):return "信号已过期"
	if info.get("completed",false):return "已完成交付"
	if left<0:return "长期运单"
	return "交付时限  %02d:%02d"%[int(left)/60,int(left)%60]

func tasks() -> void:
	host.label(content,"舰内工作",14,GOLD)
	var orders:Array=ui.model.work_orders()
	if orders.is_empty():host.paragraph(content,"目前没有待处理的舱内异常。",13,SOFT)
	for o in orders:
		var b=button(content,str(o.title),open_issue.bind(str(o.id)),"workshop")
		b.set_meta("issue_open",o.id)
		host.paragraph(content,"%s · %s"%[o.room,work_state(o)],12,SOFT)
	for haul in ship.get("hauls",{}).values():
		host.paragraph(content,"设备搬运 · %s"%{"queue":"等待搬运员","pickup":"前往设备","carry":"运往新位置"}.get(haul.leg,haul.leg),13,SOFT)
	host.divider(content)
	var info:Dictionary=ui.route.freight_summary(ship)
	host.label(content,"通讯信号 / 货运委托",14,GOLD)
	if not info.is_empty():
		host.paragraph(content,str(info.get("title","货运委托")),15,MINT).set_meta("freight_guidance_anchor","progress")
		host.paragraph(content,"%s  ·  %s ×%d\n交付地点  %s\n签收 %d  /  船载封装 %d\n报酬  %s"%[info.get("issuer",""),ui.model.MATERIALS.get(info.get("material",""),""),info.get("required",0),info.get("destination_name",""),info.get("delivered",0),info.get("aboard",0),info.get("reward_text","")],13,SOFT)
		timer_label=host.label(content,deadline(info),13,GOLD)
	for opt in ui.route.Freight.offers(ui.route,ship):
		var b=button(content,opt.label,ui.route_action.bind(opt.id,opt.args),"blueprint",opt.enabled)
		b.set_meta("freight_action",opt.id)
		b.set_meta("freight_guidance_anchor",{"accept_bulk":"accept","load_bulk":"batch","deliver_bulk":"deliver"}.get(opt.id,""))
		b.disabled=not opt.enabled
		if not opt.enabled and opt.hint!="":host.paragraph(content,opt.hint,12,SOFT)
	if not info.is_empty() and not info.get("expired",false) and not info.get("completed",false):
		var mat:String=info.get("material","silica")
		if info.get("sector",ui.route.data.sector)!=ui.route.data.sector:
			host.paragraph(content,"先返回签约星区 "+str(info.sector),13,GOLD)
			button(content,"标记星区中继",ui.focus_port.bind("relay"),"map")
			return
		var ports:Array=ui.route.ports().keys()
		if ui.route.is_ship_start() and "planet" in ports:ports.erase("planet");ports.push_front("planet")
		for port in ports:
			if ui.route.Freight.source_site(ui.route,port,mat)!="":
				button(content,"标记产地 · "+str(ui.route.ports()[port].name),ui.focus_port.bind(port),"map")
				break
		var dest:String=info.get("destination","")
		if ui.route.ports().has(dest):button(content,"标记交货点 · "+str(ui.route.ports()[dest].name),ui.focus_port.bind(dest),"map").set_meta("freight_step","course_"+dest)

func issue() -> void:
	var o:Dictionary=ui.model.work_order(issue_id)
	if o.is_empty():
		host.paragraph(content,"该工单已关闭。",14,MINT)
		button(content,"返回舰务",open.bind("tasks"));return
	host.paragraph(content,o.title,18,GOLD)
	host.paragraph(content,"%s   ·   %s"%[o.room,o.reading],13,SOFT)
	live_status=host.paragraph(content,work_state(o),14,MINT)
	live_status.set_meta("issue_state",issue_id)
	host.divider(content)
	host.paragraph(content,"原因  "+str(o.cause),13,SOFT)
	host.paragraph(content,"影响  "+str(o.impact),13,SOFT)
	host.paragraph(content,"处理  "+str(o.remedy),14,MINT).set_meta("issue_remedy",issue_id)
	host.paragraph(content,"所需  %d 人  ·  约 %d 秒\n耗材  %s"%[o.required,ceili(o.duration),o.cost],13,GOLD)
	if o.state=="open":
		if o.blocked!="":
			host.paragraph(content,str(o.blocked),13,WARN)
			if issue_id=="oxygen-filter" and ship.spare_filters<1:
				var make=button(content,"制作滤芯 · 1 零件 + 1 纤维",func():ui.apply_model("make_filter"),"workshop")
				make.disabled=ship.parts<1 or ship.materials.get("fiber",0)<1
			button(content,"查看航行补给",open.bind("plan"),"map")
		var available:Array=[]
		for c in o.crew:
			if c.available:available.append(int(c.index))
		chosen=chosen.filter(func(i):return i in available)
		for c in o.crew:
			var index:int=c.index
			var b=button(content,("%s  %s · %s"%["✓" if index in chosen else "选",c.name,c.role]) if c.available else ("%s · %s"%[c.name,c.reason]),toggle_crew.bind(index),"crew",index in chosen)
			b.disabled=not c.available
			b.set_meta("issue_crew",index)
		var auto=button(content,"自动选人",func():chosen=available.slice(0,int(o.required));refresh(true))
		auto.set_meta("issue_auto",true)
		auto.disabled=available.size()<o.required
		var dispatch=button(content,"派遣 %d / %d 人"%[chosen.size(),o.required],func():ui.apply_model("dispatch_work",{"id":issue_id,"crew":chosen.duplicate()}),"workshop",true)
		dispatch.set_meta("issue_dispatch",true)
		dispatch.disabled=o.blocked!="" or chosen.size()!=o.required
	elif o.state!="done":
		var names:=PackedStringArray()
		for index in o.assigned:
			if index>=0 and index<ship.crew.size():names.append(ship.crew[index].name)
		host.paragraph(content,"现场人员  "+"、".join(names),13,SOFT)
	button(content,"返回舰务任务",open.bind("tasks"))

func toggle_crew(index:int) -> void:
	if index in chosen:chosen.erase(index)
	else:
		var o:Dictionary=ui.model.work_order(issue_id)
		if chosen.size()>=o.required:chosen.pop_front()
		chosen.append(index)
	refresh(true)

func crew() -> void:
	var free:=0
	for i in ship.crew.size():
		var c:Dictionary=ship.crew[i]
		var status:String=c.task
		if ui.model.is_away(i):status="地表出勤"
		elif c.has("care"):status=Medical.describe(ui.model,i)
		elif Duties.can_mobilize(ship,i):free+=1;status="可调度 · "+status
		host.paragraph(content,"%s   ·   %s\n%s"%[c.name,c.role,status],14,SOFT)
	host.label(content,"可调度  %d / %d"%[free,ship.crew.size()],14,MINT)
	if not Medical.patients(ship).is_empty():Field.medical_strip(ui,content)

func cargo() -> void:
	for id in ui.model.MATERIALS:
		if ship.materials.get(id,0)<=0:continue
		var line=host.row(content,6)
		Field.picture(line,id,22)
		host.label(line,ui.model.MATERIALS[id],14,SOFT);host.spring(line)
		host.label(line,"× %d"%ship.materials[id],15,MINT)
	if ship.reserve_fuel>0:host.label(content,"备用燃料   %d%%"%ship.reserve_fuel,14,SOFT)
	if ship.spare_filters>0:host.label(content,"备用滤芯   × %d"%ship.spare_filters,14,SOFT)
	var info:Dictionary=ui.route.freight_summary(ship)
	if int(info.get("aboard",0))>0:host.label(content,"封装货物  × %d"%info.aboard,14,GOLD)

func plan() -> void:
	if ui.route.free_enabled():
		FlightPlan.build(self)
		return
	var e:Dictionary=ui.route.data
	var port:String=ui.port_selection if ui.route.ports().has(ui.port_selection) else str(e.port)
	var target:Dictionary=ui.route.ports()[port]
	host.paragraph(content,"%s  ·  %s"%[target.name,target.kind],15,GOLD)
	if e.dest!="":
		host.paragraph(content,"航行中 → "+str(ui.route.ports()[e.dest].name),14,MINT)
		if e.flight_plan.size()>1:button(content,"下站停靠",ui.route_action.bind("stop_course"))
		return
	if e.landed:
		button(content,"查看登陆队",func():page="field";ui.show_tab("surface"),"crew");return
	var planet:Dictionary=ui.route.planet_info(port)
	if not planet.is_empty():
		host.paragraph(content,"%s  ·  %s"%[planet.biome,planet.event.title],13,SOFT)
		Field.supply_row(ui,content,planet.resources,{})
	if port!=e.port:
		var path:Array=ui.yard_course(port)
		if ui.route.cost(e.port,port)>0:path=[e.port,port]
		if path.size()<2:host.paragraph(content,"航点之间尚未建立连接。",13,WARN);return
		var outward:int=ui.route.course_cost(path.slice(1))
		var return_cost:=0
		for i in range(path.size()-1,0,-1):return_cost+=ui.route.cost(path[i],path[i-1])
		if is_instance_valid(ui.chart):ui.chart.course=path;ui.chart.queue_redraw()
		host.paragraph(content,"去程 %d%%  ·  返程 %d%%\n往返后余量 %d%%"%[outward,return_cost,floori(ship.fuel)-outward-return_cost],14,MINT)
		var reason:String=ui.route.travel_reason(path[1],ship)
		if outward>ship.fuel:reason="去程燃料不足，先安排补给。"
		var b=button(content,"出航至"+str(target.name),ui.start_cruise.bind(port),"map",true)
		b.disabled=reason!=""
		b.set_meta("sail_course",port)
		if reason!="":host.paragraph(content,reason,13,WARN)
		if ui.route.needs_tow(ship):button(content,"呼叫牵引 · 返回补给浮标",ui.route_action.bind("tow"),"map")
		return
	if is_instance_valid(ui.chart):ui.chart.course=[];ui.chart.queue_redraw()
	port_services()

func port_services() -> void:
	for opt in ui.route.port_actions(ship):
		if opt.id in ["accept_bulk","load_bulk","deliver_bulk","reclaim_bulk","unlock_yard","dock_yard","leave_yard","build_yard"]:continue
		var cb:Callable=ui.landing_dialog if opt.id=="land" else ui.route_action.bind(opt.id,opt.args)
		var b=button(content,opt.label,cb,"crew" if opt.id=="land" else "map",opt.enabled)
		if opt.id=="land":b.set_meta("freight_guidance_anchor","gather")
		b.disabled=not opt.enabled
		if not opt.enabled and opt.hint!="":host.paragraph(content,opt.hint,12,SOFT)
	button(content,"舰务与交货",open.bind("tasks"),"workshop")

func refit() -> void:
	if not ui.can_refit():host.paragraph(content,"当前航行状态不能进行施工。",14,WARN);return
	var tabs=host.row(content,3)
	for item in [["structure","结构"],["devices","设备"],["decor","外饰"]]:
		var key:String=item[0]
		var tab=button(tabs,item[1],func():
			refit_group=key
			refresh(true)
			if is_instance_valid(scroll):scroll.set_deferred("scroll_vertical",0),"",refit_group==key)
		tab.set_meta("build_group",key)
	if refit_group!="devices":
		var payments=host.row(content,3)
		for mode in ["parts","materials"]:
			var method:String=mode
			var choose=button(payments,"零件" if mode=="parts" else "勘探原料",func():
				ui.model.set_build_payment(method);ui.sync_board();ui.store();refresh(true),"",ship.build_payment==method)
			choose.set_meta("build_payment",mode)
	else:
		host.paragraph(content,"设备造价同时消耗零件与勘探原料；标记为库存的设备优先免费放置。",13,MINT)
	if ui.tool in ["hull","door","wall","install"]:
		var bill:Dictionary=ui.model.build_cost(ui.tool,ui.module_id,1,"combined" if ui.tool=="install" else "")
		host.paragraph(content,"用料  "+ui.model.cost_text(bill),13,GOLD)
		var inventory:Dictionary=ship.materials.duplicate()
		inventory.parts=ship.parts
		var shortage:String=ui.model.DockWorkshop.material_error(inventory,bill)
		if shortage!="":host.paragraph(content,shortage,13,WARN)
	if ui.tool!="inspect":
		host.paragraph(content,str(ui.TOOLS.get(ui.tool,ui.tool))+"  ·  "+str(ui.HINTS.get(ui.tool,"")),13,GOLD)
		if ui.tool=="hull":
			var shape=button(content,"切换到逐格铺设" if ui.rectangle else "框选矩形铺设",func():
				ui.rectangle=not ui.rectangle
				ui.anchor=Vector2i(-9999,-9999)
				ui.sync_board()
				refresh(true))
			shape.set_meta("build_shape_toggle",true)
		button(content,"结束工具",ui.select_tool.bind("inspect"))
	var grid:=GridContainer.new()
	grid.columns=2;content.add_child(grid)
	var choices:Dictionary=ui.model.blueprints if refit_group=="devices" else (ui.model.DECORATIONS if refit_group=="decor" else {"hull":"铺甲板","trim":"裁切","wall":"内墙","door":"舱门","erase":"拆隔断","remove_decor":"拆外饰"})
	for key in choices:
		var id:String=key
		var label:String=choices[id].name if refit_group=="devices" else str(choices[id])
		var stock:int=ui.model.module_stock_count(id) if refit_group=="devices" else 0
		if stock>0:label+=" · 库存×%d"%stock
		var fn:Callable
		match refit_group:
			"devices":fn=ui.select_tool.bind("install",id)
			"decor":fn=func():ui.decor_id=id;ui.select_tool("decorate")
			_:fn=ui.select_tool.bind(id)
		var b=button(grid,label,fn,id)
		b.vertical_icon_alignment=VERTICAL_ALIGNMENT_TOP;b.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
		b.add_theme_constant_override("icon_max_width",26)
		b.custom_minimum_size=Vector2(75,50);b.add_theme_font_size_override("font_size",12)
		b.set_meta("terminal_build",id)
		if refit_group=="devices":
			var builder:int=ui.model.best_builder(id)
			var bill:Dictionary=ui.model.build_cost("install",id,1,"combined")
			var inventory:Dictionary=ship.materials.duplicate()
			inventory.parts=ship.parts
			var shortage:String=ui.model.DockWorkshop.material_error(inventory,bill)
			var ready:bool=stock>0 or shortage==""
			var level_text:String="工人建造 Lv%d"%Construction.required(id)
			b.disabled=builder<0 or not ready
			if stock>0:b.tooltip_text="%s · 已有库存 %d 台，放置不消耗资源。"%[level_text,stock]
			elif builder<0:b.tooltip_text="%s · 当前没有等级达标且可到场的工人。"%level_text
			elif shortage!="":b.tooltip_text="%s · %s"%[level_text,shortage]
			else:b.tooltip_text="%s · %s"%[level_text,ui.model.cost_text(bill)]
	if refit_group=="decor":
		var colors=host.row(content,3)
		for value in ui.model.PAINTS:
			var paint_id:String=value
			var color=button(colors,"",func():ui.paint=paint_id;ui.sync_board();refresh(true))
			color.icon=Icons.sample("swatch",paint_id);color.tooltip_text=ui.model.PAINTS[paint_id]
	if ui.tool in ["decorate","install","move_module"]:button(content,"旋转 · R",func():ui.board.rotate_tool())
	button(content,"船体蓝图 · 导入 / 导出",ui.library.open.bind(ui),"blueprint")
	button(content,"远航改装项目",ui.refit_dialog,"workshop")
	button(content,"撤销上次改动",func():ui.apply_model("undo"),"undo")

func guide(focus,coach,stage:String) -> void:
	var e:Dictionary=ui.route.data
	if resource_key!="" or is_instance_valid(tile_panel):return
	if page in ["issue","crew","cargo","log","refit"]:return
	if e.freight.get("expired",false):return
	var dest:String=ui.route.freight_destination()
	if stage=="handoff":
		if page=="tasks":focus.point(coach,"handoff","首批已签收，下一程由你选",focus.anchor(focus.META,"progress"))
		return
	if page=="tasks":
		if e.freight.is_empty():focus.point(coach,"accept","接收近轨信号，查看报酬与交货地点",focus.anchor(focus.META,"accept"));return
		if focus.point(coach,"deliver","签收本批货物，剩余可分次交付",focus.anchor(focus.META,"deliver")):return
		if focus.point(coach,"batch","封装本批船存，或继续登陆采集",focus.anchor(focus.META,"batch")):return
		focus.point(coach,"source","标记目的地，核对往返油量",focus.anchor(&"freight_step","course_"+dest))
		return
	if page=="field":
		if not e.freight.is_empty():focus.order(coach,ui,"")
		return
	if page=="plan" and not e.freight.is_empty():
		if focus.point(coach,"sail","核对往返油量，再下达出航指令",focus.anchor(&"sail_course",dest)):
			focus.extra=focus.chart_rect(ui,dest);return
		if not e.landed and ui.route.data.port==dest:
			if focus.point(coach,"gather","安排登陆队采集委托物资",focus.anchor(focus.META,"gather")):return
	if page in ["","menu","plan"]:
		if is_instance_valid(footer_slots):
			var target:Button
			for b in footer_slots.get_children():
				if b.get_meta("terminal_shortcut","")=="tasks":target=b;break
				if b.has_meta("terminal_menu"):target=b
			if page=="menu":
				for b in drawer.find_children("*","Button",true,false):
					if b.get_meta("terminal_feature","")=="tasks":target=b;break
			if target!=null:
				focus.gutter_x=target.global_position.x-4
				focus.point(coach,"accept" if e.freight.is_empty() else "source","打开舰务，接收近轨信号" if e.freight.is_empty() else "在舰务中查看本批运单",target)
