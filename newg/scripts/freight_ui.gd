extends RefCounted
## Shared contract actions for the voyage sidebar, return manifest and inventory.

const Freight = preload("res://scripts/freight_contracts.gd")
const Icons = preload("res://scripts/construction_icon.gd")
const Team = preload("res://scripts/landing_team.gd")

static func first_guidance(ui) -> bool:
	return ui.route.freight_coach_stage()=="first" and not ui.route.data.tutorial_enabled and ui.host.config.get_value("tutorial","visual",true)

static func batch_choice(ui) -> String:
	var route=ui.route
	var order:Dictionary=route.data.freight
	if order.is_empty() or order.get("expired",false) or order.sector!=route.data.sector or route.data.landed or route.data.dest!="":return ""
	var material:String=ui.model.MATERIALS[order.material]
	var remaining:=int(ui.route.freight_size())-int(order.delivered)
	var aboard:=int(order.aboard)
	if route.data.port==route.freight_destination() and aboard>0:
		return "本站可交 %d %s，签收后运单还差 %d。"%[aboard,material,remaining-aboard]
	var target:=mini(remaining,Freight.capacity(ui.model.data))
	var ready:=aboard+Freight.load_size(ui.model.data,order)
	var shortage:=maxi(0,target-ready)
	var end:="可交齐运单" if remaining==target else "可装满本批"
	if Freight.source_site(route,route.data.port,order.material)=="":
		if aboard>0:
			if shortage>0:return "现可送 %d %s，到产地再采 %d %s。"%[aboard,material,shortage,end]
			if ready>aboard:return "现可送 %d %s，到产地另可封装 %d。"%[aboard,material,ready-aboard]
			return "已封装 %d %s，可送到%s。"%[aboard,material,route.freight_destination_name()]
		if shortage>0:return "本批目标 %d %s，还需采 %d。"%[target,material,shortage]
		return "本批原料已备齐，到产地轨道可封装 %d %s。"%[ready,material]
	if ready==0:return "本批目标 %d %s，登陆采集后可封装。"%[target,material]
	if shortage==0:return "本批已备齐，可送 %d %s。"%[ready,material]
	return "本批可送 %d %s，再采 %d %s。"%[ready,material,shortage,end]

static func crew_choice(ui) -> String:
	var patients:Array=ui.model.Medical.patients(ui.model.data)
	if patients.is_empty():return ""
	var ready:Array=Team.auto_prepare(ui.model.data).get("team",[])
	if ready.is_empty():return "当前可出勤 0 人，可等候首位伤员康复。"
	return "%d 人可缩编出勤，%d 名伤员留舰治疗。也可等候康复。"%[ready.size(),patients.size()]

static func pickup_remaining(ui) -> int:
	var order:Dictionary=ui.route.data.freight
	if order.is_empty() or ui.route.Freight.pickup_site(ui.route)=="":return 0
	var capacity_left:=mini(Freight.capacity(ui.model.data), int(ui.route.freight_size())-int(order.delivered))-int(order.aboard)
	return maxi(0,capacity_left-int(ui.model.data.materials[order.material]))

static func gather_text(ui,again:bool=false) -> String:
	var crew:Array=Team.auto_prepare(ui.model.data).get("team",[])
	var task:="再采一趟" if again else "运单采集"
	if crew.size()<ui.model.data.crew.size():task="缩编采集"
	return "%s · %d人"%[task,crew.size()]

static func launch_reason(ui) -> String:
	if ui.route._yard_busy(ui.model.data):return "等待船坞施工完成。"
	if ui.model.data.power<2:return "船电不足 2%，等候充电后可出发。"
	return str(Team.auto_prepare(ui.model.data).get("error",""))

static func run_step(ui,id:String) -> void:
	match id:
		"gather":ui.route_action("land",{"auto_team":true,"objective":"freight"})
		"load_bulk":
			var before:=int(ui.route.data.freight.get("aboard",0))
			ui.route_action(id)
			if int(ui.route.data.freight.get("aboard",0))>before and ui.route.data.port!=ui.route.freight_destination():ui.mark_course(ui.route.freight_destination())
		"accept_bulk","deliver_bulk","reclaim_bulk":ui.route_action(id)
		_:ui.mark_course(id.trim_prefix("course_"))

static func step_button(ui,parent:Control,id:String,title:String,icon:String,reason:String="") -> Button:
	var b:Button=ui.host.button(parent,title,run_step.bind(ui,id),"teal",33)
	b.icon=Icons.sample(icon)
	b.add_theme_constant_override("icon_max_width",19)
	b.disabled=reason!=""
	b.tooltip_text=reason
	b.set_meta("freight_step",id)
	match id:
		"accept_bulk":b.set_meta("freight_guidance_anchor","accept")
		"gather":b.set_meta("freight_guidance_anchor","gather")
		"deliver_bulk":b.set_meta("freight_guidance_anchor","deliver")
	return b

static func course_button(ui,parent:Control,port:String,purpose:String) -> void:
	var path:Array=ui.yard_course(port)
	if path.size()<2:return
	var cost:=0
	for i in range(1,path.size()):cost+=ui.route.cost(path[i-1],path[i])
	var title:="%s · %s · %d%%"%[purpose,ui.route.ports()[port].name,cost]
	var b:=step_button(ui,parent,"course_"+port,title,"map")
	b.tooltip_text="预览 %d 跳航线，预计耗油 %d%%。"%[path.size()-1,cost]

static func task_card(ui) -> void:
	var r=ui.route
	var e:Dictionary=r.data
	var order:Dictionary=e.freight
	var port:String=e.port
	var planning:bool=ui.tab=="map" and (ui.port_selection!=port or ui.yard_destination!="")
	if order.is_empty():
		if e.landed or e.dest!="" or planning:return
		if e.operations.get("bulk_completed",false):
			if port==r.freight_destination():
				var receipt=ui.host.label(ui.sidebar,"本区运单已交齐 · %d/%d"%[int(ui.route.freight_size()),int(ui.route.freight_size())],15,ui.MINT)
				receipt.set_meta("freight_guidance_anchor","progress")
				course_button(ui,ui.sidebar,"relay","新区接单")
			return
		if not r.is_ship_start() and port!="dock":return
		var stock_name:String=ui.model.MATERIALS[Freight.material(r)]
		var take:=step_button(ui,ui.sidebar,"accept_bulk","接取货运 · %s ×%d"%[stock_name,int(ui.route.freight_size())],"rack")
		var reward:String=r.freight_summary(ui.model.data).reward_text
		take.tooltip_text="%s 发出 · %s签收，%s。"%[r.freight_source_label(),r.freight_destination_name(),reward]
		ui.host.paragraph(ui.sidebar,"%s签收 · %s"%[r.freight_destination_name(),reward],13,ui.SOFT)
		return
	var card=ui.host.stack(ui.host.panel(ui.sidebar,ui.INK,ui.LINE,8,5),3)
	if order.get("expired",false):
		step_button(ui,card,"reclaim_bulk","回收封装余货","rack","材料库存已满" if int(ui.model.data.materials[order.material])>=Freight.Workshop.CAP else "")
		return
	var material:String=ui.model.MATERIALS[order.material]
	var progress=ui.host.label(card,"运单 · %s　已交 %d/%d"%[material,order.delivered,int(ui.route.freight_size())],15,ui.MINT)
	progress.set_meta("freight_guidance_anchor","progress")
	var capacity:=Freight.capacity(ui.model.data)
	var aboard:=int(order.aboard)
	var raw:=int(ui.model.data.materials[order.material])
	ui.host.label(card,"本批封装 %d/%d　船存 %d"%[aboard,capacity,raw],13,ui.SOFT)
	if e.dest!="" or planning or e.landed:return
	if order.sector!=e.sector:
		ui.host.paragraph(card,"回到签约星区（%s）可继续交货。"%order.sector,13,ui.GOLD)
		if port!="relay":course_button(ui,card,"relay","星门")
		return
	var teaching:=first_guidance(ui)
	if teaching:
		var batch=ui.host.paragraph(card,batch_choice(ui),14,ui.GOLD)
		batch.set_meta("freight_guidance_anchor","batch")
	if port==r.freight_destination() and aboard>0:
		step_button(ui,card,"deliver_bulk","签收本批 · %d 单位"%aboard,"rack")
		return
	var site:=Freight.source_site(r,port,order.material)
	if site!="" and pickup_remaining(ui)>0:
		var reason:=launch_reason(ui)
		var action:=step_button(ui,card,"gather",gather_text(ui),order.material,reason)
		var local_site:String=r.planet_info(port).sites[site].name
		var detail:="%s · 本批还可采 %d"%[local_site,pickup_remaining(ui)]
		if teaching:
			var crew:=crew_choice(ui)
			detail=local_site if crew=="" else crew
		ui.host.paragraph(card,detail if reason=="" else reason,13,ui.SOFT if reason=="" else ui.GOLD)
		if reason=="":action.tooltip_text="自动编组，完成本次采集后返艇。"
	if site!="" and Freight.load_size(ui.model.data,order)>0:
		var n:=Freight.load_size(ui.model.data,order)
		step_button(ui,card,"load_bulk","封装 %d · 本站交货"%n if port==r.freight_destination() else "封装 %d · 标记交货港"%n,"rack")
	elif aboard>0:
		course_button(ui,card,r.freight_destination(),"交货")
	if site=="" and aboard<mini(capacity,int(ui.route.freight_size())-int(order.delivered)):
		var purpose:="装货" if raw+aboard>=mini(capacity,int(ui.route.freight_size())-int(order.delivered)) else "采集"
		var sources=ui.host.stack(card,3)
		sources.set_meta("freight_guidance_anchor","sources")
		for body in ["moon","planet"]:
			if Freight.source_site(r,body,order.material)!="":course_button(ui,sources,body,purpose)

static func next_manifest_action(ui) -> Dictionary:
	var order:Dictionary=ui.route.data.freight
	if not order.is_empty() and order.sector==ui.route.data.sector:
		for offer in Freight.offers(ui.route,ui.model.data):
			if offer.id=="load_bulk" and offer.enabled:
				var n:=Freight.load_size(ui.model.data,order)
				return {"id":"load_bulk","text":"封装 %d · 本站交货"%n if ui.route.data.port==ui.route.freight_destination() else "封装 %d · 标记交货港"%n}
		if order.aboard>0 and not order.get("expired",false):
			if ui.route.data.port==ui.route.freight_destination():return {"id":"deliver_bulk","text":"本站签收本批"}
			return {"id":"course_"+str(ui.route.freight_destination()),"text":"标记交货航线"}
	if ui.route.is_ship_start():return {"id":"map","text":"查看星区航图"}
	return {"id":"yard","text":"标记返坞航线"}

static func manifest_footer(ui,box:Control) -> void:
	var batch=ui.host.paragraph(box,"",15,ui.GOLD)
	batch.set_meta("freight_guidance_anchor","batch")
	var crew=ui.host.paragraph(box,"",14,ui.SOFT)
	crew.set_meta("freight_guidance_anchor","crew")
	var buttons=ui.host.row(box,8)
	ui.host.expand(ui.host.button(buttons,"查看材料货舱",func():ui.host.dismiss_tool("manifest");ui.cargo_dialog(),"teal"))
	var choices=ui.host.row(buttons,8)
	ui.host.expand(choices)
	choices.set_meta("freight_guidance_anchor","choices")
	var gather:Button=ui.host.button(choices,"",func():
		if pickup_remaining(ui)<=0 or launch_reason(ui)!="":return
		ui.host.dismiss_tool("manifest")
		run_step(ui,"gather"),"teal",36)
	ui.host.expand(gather)
	gather.set_meta("freight_step","gather")
	var shown:=next_manifest_action(ui)
	var activate:=func():
		var next:=next_manifest_action(ui)
		if next!=shown:return
		ui.host.dismiss_tool("manifest")
		match next.id:
			"load_bulk","deliver_bulk":run_step(ui,next.id)
			"map":ui.show_tab("map")
			"yard":ui.navigate_to_yard()
			_:ui.mark_course(str(next.id).trim_prefix("course_"))
	var button:Button=ui.host.button(choices,shown.text,activate,"gold")
	ui.host.expand(button)
	button.set_meta("manifest_action",shown.id)
	var timer:=Timer.new()
	timer.wait_time=0.5
	var update:=func():
		shown.merge(next_manifest_action(ui),true)
		button.set_meta("manifest_action",shown.id)
		button.text=shown.text
		gather.visible=not ui.route.data.landed and pickup_remaining(ui)>0
		choices.size_flags_stretch_ratio=2.0 if gather.visible else 1.0
		if gather.visible:
			gather.text=gather_text(ui,true)
			gather.tooltip_text=launch_reason(ui)
			gather.disabled=gather.tooltip_text!=""
		var comparison:=batch_choice(ui) if first_guidance(ui) else ""
		batch.text=comparison
		batch.visible=comparison!=""
		crew.text=crew_choice(ui) if batch.visible else ""
		crew.visible=crew.text!=""
	update.call()
	timer.timeout.connect(update)
	button.add_child(timer)
	timer.start()

static func attach(ui,parent:Control) -> void:
	if not ui.route.is_sandbox():return
	var h=ui.host
	var panel=h.stack(h.panel(parent,h.DARK,h.LINE,8,5),3)
	var title=h.row(panel,6)
	var icon:=TextureRect.new()
	icon.texture=Icons.sample("rack")
	icon.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size=Vector2(25,25)
	title.add_child(icon)
	h.label(title,"大宗货运委托",16,h.MINT)
	var progress=h.paragraph(panel,"",14,h.PAPER)
	progress.set_meta("freight_guidance_anchor","progress")
	var hint=h.paragraph(panel,"",13,h.DIM)
	var bar=h.row(panel,5)
	var buttons:Dictionary={}
	for key in ["accept_bulk","load_bulk","deliver_bulk","reclaim_bulk","course_dock","course_moon","course_planet","course_wreck","course_relay"]:
		var id:String=key
		var b=h.button(bar,"",func():
			if id.begins_with("course_"):
				navigate(ui,id.trim_prefix("course_"))
			else:
				ui.route_action(id)
				refresh(ui,progress,hint,buttons),"ghost",34)
		b.set_meta("freight_action",id)
		b.icon=Icons.sample("map" if id.begins_with("course_") else "rack")
		b.add_theme_constant_override("icon_max_width",16)
		buttons[id]=b
	refresh(ui,progress,hint,buttons)
	var timer:=Timer.new()
	timer.wait_time=0.6
	timer.timeout.connect(func():refresh(ui,progress,hint,buttons))
	panel.add_child(timer)
	timer.start()

static func refresh(ui,progress:Label,hint:Label,buttons:Dictionary) -> void:
	var r=ui.route
	var state:Dictionary=r.data
	var order:Dictionary=state.freight
	var ship:Dictionary=ui.model.data
	var slots:=Freight.capacity(ship)
	var visible_actions:Array=[]
	if order.is_empty() and state.operations.get("bulk_completed",false):
		progress.text="本区 %d 单位已全部交付 · 换个星区可接新单。"%int(ui.route.freight_size())
		hint.text="母舰封装位 %d 格"%slots
		set_visible_actions(buttons,visible_actions)
		return
	var material:=Freight.material(r)
	var stock:String=ui.model.MATERIALS[material]
	var remaining:=int(ui.route.freight_size())-int(order.get("delivered",0))
	var aboard:=int(order.get("aboard",0))
	var batches:=1+ceili(float(maxi(0,remaining-aboard))/slots) if aboard>slots else ceili(float(remaining)/slots)
	progress.text="%s  ·  接收 %d / %d  ·  已封装 %d / %d  ·  预计至少 %d 批"%[stock,int(ui.route.freight_size())-remaining,int(ui.route.freight_size()),aboard,slots,batches]
	if not order.is_empty() and not order.get("expired",false) and state.sector!=order.sector:
		hint.text="货物随船。返回签约星区（%s）的产地装载，送到%s。"%[order.sector,r.freight_destination_name()]
		visible_actions.append(course(ui,buttons,"relay","标记星门"))
		set_visible_actions(buttons,visible_actions)
		return
	hint.text="%s签收 · %s。"%[r.freight_destination_name(),r.freight_summary(ship).reward_text]
	hint.tooltip_text="在产地轨道封装。基础 4 位，正式货舱每架加 4 位，上限为其舱格数。"
	for offer in Freight.offers(r,ship):
		var b:Button=buttons[offer.id]
		visible_actions.append(offer.id)
		b.disabled=not offer.enabled
		b.text=offer.label
		b.tooltip_text=offer.hint
		if not offer.enabled and offer.id=="load_bulk":hint.text=offer.hint
	if order.is_empty():
		if not r.is_ship_start() and state.port!="dock":visible_actions.append(course(ui,buttons,"dock","标记签约港"))
	elif order.get("expired",false):
		hint.text="信号已过期。腾出材料空间后可回收封装的余货。"
	else:
		if aboard>0 and state.port!=r.freight_destination():visible_actions.append(course(ui,buttons,r.freight_destination(),"标记交货港"))
		if aboard<remaining and aboard<slots:
			for port in ["moon","planet"]:
				var site:=Freight.source_site(r,port,material)
				if site=="" or (aboard>0 and port==r.freight_destination() and port!=state.port):continue
				var name:String=r.ports()[port].name
				visible_actions.append(course(ui,buttons,port,"标记"+name if state.port!=port else ("标记资源点" if state.landed else "派遣登陆队")))
				buttons["course_"+port].tooltip_text="%s / %s · %s"%[name,r.planet_info(port).sites[site].name,stock]
	set_visible_actions(buttons,visible_actions)

static func set_visible_actions(buttons:Dictionary,actions:Array) -> void:
	for id in buttons:buttons[id].visible=id in actions

static func course(ui,buttons:Dictionary,port:String,title:String) -> String:
	var b:Button=buttons["course_"+port]
	b.text=title
	b.disabled=ui.route.data.dest!="" or (ui.route.data.landed and ui.route.data.port!=port)
	b.tooltip_text=str(ui.route.ports()[port].name)
	return "course_"+port

static func navigate(ui,port:String) -> void:
	var r=ui.route
	if r.data.dest!="" or (r.data.landed and r.data.port!=port):return
	ui.host.dismiss_tool("cargo")
	if r.data.port!=port or port not in ["moon","planet"]:
		ui.mark_course(port)
	elif r.data.landed:
		ui.show_tab("surface")
		ui.select_destination(Freight.source_site(r,port,Freight.material(r)))
	else:
		ui.landing_dialog()
