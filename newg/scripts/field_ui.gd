extends RefCounted
## Cargo, landing manifests and the dock workshop share the same material icons.

const Icons = preload("res://scripts/construction_icon.gd")
const FreightUI = preload("res://scripts/freight_ui.gd")
const Team = preload("res://scripts/landing_team.gd")
const USES := {"ore":"甲板与机架","ice":"推进剂与补给","silica":"电子设备","fiber":"生活设备与口粮"}
const OUTPUT := {"parts":"零件","fuel":"推进剂","food":"口粮","power":"蓄电"}
const SKILL_LABELS := ["矿石、硅晶采样 +2","水冰、纤维采样 +2 · 急救","组队勘探 +1 · 事件回收 +2"]
const PHASES := {"idle":"待命","walking":"行进","working":"作业","stopping":"就近停靠","rescuing":"赶往伤员","treating":"现场急救","carrying":"护送伤员","returning":"返回登陆艇","injured":"受伤待救","aboard":"已上艇","winch":"绞盘回收"}
const JOBS := {"walk":["map","前往"],"survey":["inspect","勘探"],"gather":["ore","采集"],"support":["crew","架保护绳"],"salvage":["rack","回收样品"],"map":["workshop","现场工程"],"contact":["crew","交谈"],"rescue_member":["medbed","救援"],"discard_excess":["leave_yard","卸下超量"],"cancel":["undo","撤回指令"]}

static func total(stock:Dictionary) -> int:
	var result:=0
	for id in stock:result+=int(stock[id])
	return result

static func picture(parent:Control,id:String,height:int,paint:String="mint") -> TextureRect:
	var art:=TextureRect.new()
	art.texture=Icons.sample(id,paint)
	art.texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	art.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.custom_minimum_size=Vector2(height,height)
	art.mouse_filter=Control.MOUSE_FILTER_IGNORE
	parent.add_child(art)
	return art

static func supply_row(ui,parent:Control,materials:Array,stock:Dictionary,large:bool=false,stock_source:String="") -> void:
	var h=ui.host
	var row=h.row(parent,5)
	for id in materials:
		var tile=h.panel(row,h.DARK,h.LINE,3,4)
		h.expand(tile)
		var v=h.stack(tile,1)
		picture(v,id,40 if large else 24)
		var txt:String=ui.model.MATERIALS[id]
		if stock.has(id):txt+=" ×%d" % int(stock[id])
		var label=h.label(v,txt,14 if large else 12,h.PAPER)
		label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		if stock_source!="" and is_instance_valid(h.desk):
			h.desk.stock_labels.append({"label":label,"material":id,"source":stock_source})
		if large:
			var use=h.label(v,USES[id],12,h.DIM)
			use.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER

static func inventory(ui,feedback:String="") -> void:
	var h=ui.host
	var ship:Dictionary=ui.model.data
	var docked:bool=ui.route.yard_access()
	var box=h.dialog("材料工坊" if docked else "材料货舱",620)
	supply_row(ui,box,ui.model.MATERIALS.keys(),ship.materials,true,"ship")
	FreightUI.attach(ui,box)
	if feedback!="":h.paragraph(box,feedback,15,h.GOLD)
	if not docked:
		h.paragraph(box,"原料随船运送。在星际船坞停靠后，可以铺甲板、制造设备或加工补给。",15)
		if ui.route.data.landed:
			h.label(box,"登陆艇待卸货",16,h.MINT)
			supply_row(ui,box,ui.model.MATERIALS.keys(),ui.route.data.cargo,false,"lander")
		else:
			h.button(box,"查看星区航图",func():h.dismiss_tool("cargo");ui.show_tab("map"),"teal")
		if not ui.route.data.get("last_team",[]).is_empty():
			h.button(box,"上次返航清单",func():h.dismiss_tool("cargo");manifest(ui),"ghost")
		return
	ui.payment_picker(box,func():ui.cargo_dialog())
	var build=h.row(box,7)
	h.expand(h.button(build,"铺设甲板",func():ui.choose_deck_tool("cargo","hull"),"teal",35))
	h.expand(h.button(build,"挑选设备",func():
		h.dismiss_tool("cargo")
		if ui.tab!="deck":ui.show_tab("deck")
		ui.catalog(),"teal",35))
	if not ui.route.data.get("last_team",[]).is_empty():
		h.expand(h.button(build,"上次返航清单",func():h.dismiss_tool("cargo");manifest(ui),"ghost",35))
	h.divider(box)
	h.label(box,"加工补给",17,h.MINT)
	var recipes:=GridContainer.new();recipes.columns=2
	recipes.add_theme_constant_override("h_separation",8);recipes.add_theme_constant_override("v_separation",6);box.add_child(recipes)
	h.expand(recipes)
	for r in ui.model.workshop_recipes():
		var recipe:Dictionary=r
		var tile=h.panel(recipes,h.DARK,h.LINE,8,5)
		h.expand(tile)
		var line=h.row(tile,8)
		var product:String=recipe.outputs.keys()[0]
		picture(line,product,27)
		var col=h.stack(line,0);h.expand(col)
		var unit:="%" if product in ["fuel","power"] else ""
		h.label(col,"%s +%d%s" % [OUTPUT.get(product,recipe.name),int(recipe.outputs[product]),unit],14,h.PAPER)
		h.label(col,ui.model.cost_text(recipe.inputs),12,h.DIM)
		var button=h.button(line,"加工",func():
			ui.apply_model("craft",{"recipe":recipe.id})
			inventory(ui,ui.notice),"ghost",32)
		button.disabled=not recipe.enabled
		button.tooltip_text=str(recipe.reason) if button.disabled else str(recipe.name)
		if button.disabled:
			var reason=h.paragraph(col,str(recipe.reason),12,h.GOLD)
			reason.tooltip_text=str(recipe.reason)

static func landing(ui) -> void:
	var h=ui.host
	var e=ui.route
	var info:Dictionary=e.planet_info(e.data.port)
	var box=h.dialog("地表行动",610)
	h.label(box,str(info.name)+"  ·  "+str(info.biome),19,h.PAPER)
	supply_row(ui,box,info.resources,{})
	var roster=h.paragraph(box,"",15,h.MINT)
	var specs=h.label(box,"",14,h.DIM)
	medical_strip(ui,box)
	var controls:Dictionary={}
	var missions:=[["survey","inspect","区域勘探"],["gather","rack","资源采集"],["standby","map","自主选点"]]
	if e.Freight.pickup_site(e)!="":
		var material:String=e.data.freight.material
		missions.push_front(["freight",material,"运单采集 · "+str(ui.model.MATERIALS[material])])
	for item in missions:
		var direction:String=item[0]
		var row=h.row(box,9)
		picture(row,item[1],32)
		var text=h.stack(row,1);h.expand(text)
		h.label(text,item[2],16,h.PAPER)
		var description=h.paragraph(text,"",13,h.DIM)
		var launch=h.button(row,"出发",func():
			h.dismiss_tool("landing")
			ui.route_action("land",{"auto_team":true,"objective":direction}),"teal" if direction!="standby" else "ghost",38)
		launch.set_meta("launch_goal",direction)
		controls[direction]={"label":description,"button":launch}
	var refresh:=func():
		if not e.planet_info(e.data.port).is_empty() and not e.data.landed:
			update_launch(ui,info,roster,specs,controls)
	refresh.call()
	var clock:=Timer.new()
	clock.wait_time=0.5;clock.timeout.connect(refresh);box.add_child(clock);clock.start()

static func update_launch(ui,info:Dictionary,roster:Label,specs:Label,controls:Dictionary) -> void:
	var assembly:=Team.auto_prepare(ui.model.data)
	var crew:Array=assembly.get("team",[])
	var names:=PackedStringArray()
	for p in crew:names.append(str(ui.model.data.crew[p.index].name))
	var ready:bool=not crew.is_empty() and ui.model.data.power>=2
	roster.text=assembly.error if crew.is_empty() else "可出勤 %d 人  ·  "%crew.size()+"、".join(names)
	roster.add_theme_color_override("font_color",ui.host.MINT if ready else ui.host.GOLD)
	specs.text="船电不足 2%，请充电后再出发。" if ui.model.data.power<2 else "船电 2%%  ·  电池 %d 格  ·  载荷 %d" % [ui.route.field_capacity(crew.size()),int(info.capacity)]
	for direction in controls:
		var targets:=PackedStringArray()
		if direction!="standby":
			for site in ui.route.Mission.launch_sites(ui.route,direction,ui.model.data):targets.append(str(info.sites[site].name))
		var item:Dictionary=controls[direction]
		item.button.text="缩编出发" if not ui.model.Medical.patients(ui.model.data).is_empty() and not crew.is_empty() else "出发"
		item.button.disabled=not ready or (direction!="standby" and targets.is_empty())
		if direction=="standby":item.label.text="登陆后由你在地表指定行动目标。"
		elif targets.is_empty():item.label.text="资源点均已完成首次勘探。"
		else:item.label.text="、".join(targets)+"  ·  完成后返航"

static func medical_strip(ui,box:Control) -> void:
	var h=ui.host
	var line=h.row(box,8)
	var bed_icon=picture(line,"medbed",32)
	var label=h.paragraph(line,"",14,h.PAPER)
	h.expand(label)
	label.tooltip_text="伤员归舰后自动护理。通电的医疗室需医疗床和药柜，照护船员到场后每级医护技能再加快 25% 治疗速度。倒计时按当前舰时估算。"
	bed_icon.tooltip_text=label.tooltip_text
	label.set_meta("medical_status",true)
	var wait_button=h.button(line,"等候康复",ui.apply_model.bind("medical_wait"),"ghost",38)
	wait_button.set_meta("medical_wait",true)
	var refresh:=func():
		var patients:Array=ui.model.Medical.patients(ui.model.data)
		line.visible=not patients.is_empty()
		if patients.is_empty():return
		var lines:=PackedStringArray()
		for index in patients:
			lines.append(str(ui.model.data.crew[index].name)+" · "+ui.model.Medical.describe(ui.model,index))
		label.text="\n".join(lines)
		wait_button.visible=not ui.route.data.landed
		wait_button.text="结束等候" if ui.model.data.has("medical_wait") else "等候康复"
		wait_button.tooltip_text="以 3 倍舰时等候，首位伤员康复时恢复原速。可以随时缩编出发。"
	refresh.call()
	var clock:=Timer.new()
	clock.wait_time=0.25;clock.timeout.connect(refresh);line.add_child(clock);clock.start()

static func readiness_strip(ui, parent:Control) -> void:
	var h=ui.host
	var strip=h.row(parent,6)
	var status=h.label(strip,"",14,h.MINT)
	status.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	status.set_meta("crew_readiness",true)
	var wait_button=h.button(strip,"等候康复",ui.apply_model.bind("medical_wait"),"ghost",32)
	wait_button.set_meta("wait_for_crew",true)
	wait_button.tooltip_text="以 3 倍舰时等候，到首名伤员可以出勤时恢复原速。"
	var recall=h.button(strip,"召回全队治疗",ui.route_action.bind("return_ship"),"teal",32)
	recall.set_meta("crew_recall",true)
	recall.tooltip_text="结束普通作业并集合，所有人上艇对接后开始治疗。"
	ui.labels.crew_strip=strip
	ui.labels.crew_readiness=status
	ui.labels.crew_wait=wait_button
	ui.labels.crew_recall=recall

static func update_readiness(ui) -> void:
	var ship:Dictionary=ui.model.data
	var patients:Array=ui.model.Medical.patients(ship)
	var away:int=ui.route.data.team.size() if ui.route.data.landed else 0
	var on_lander:=PackedStringArray()
	for member in ui.route.data.team:
		if member.phase=="aboard" and (member.status=="escorted" or member.get("field_wound",false)):
			on_lander.append(str(ship.crew[int(member.index)].name))
	var pending_care:bool=not patients.is_empty() or not on_lander.is_empty()
	var status:Label=ui.labels.crew_readiness
	var strip:HBoxContainer=ui.labels.crew_strip
	strip.visible=pending_care or ui.tab!="surface"
	ui.labels.crew_wait.visible=not patients.is_empty() and away==0
	ui.labels.crew_wait.text="结束等候" if ship.has("medical_wait") else "等候康复"
	ui.labels.crew_recall.visible=not on_lander.is_empty() and not ui.route.data.recalling
	# Let important construction feedback keep its line while a patient is healing.
	var has_tool:bool=ui.tab=="deck" and ui.tool!="inspect"
	ui.labels.map_hint.visible=not pending_care or has_tool
	strip.size_flags_horizontal=Control.SIZE_EXPAND_FILL if pending_care else Control.SIZE_SHRINK_END
	status.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	status.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS if pending_care else TextServer.OVERRUN_NO_TRIMMING
	if not strip.visible:return
	var roster:Array=Team.auto_prepare(ship).get("team",[])
	var summary:String="%d 人出勤中"%away if away>0 else "可出勤 %d/%d"%[roster.size(),ship.crew.size()]
	var details:=PackedStringArray()
	if not on_lander.is_empty():
		summary="、".join(on_lander)+"已上艇 · "
		if ui.route.data.recalling:summary+="全队集合后对接治疗"
		elif ui.route.data.mission.return_after:summary+="完工后全队自动返舰治疗"
		else:summary+="召回全队并对接后开始治疗"
	for index in patients:
		details.append(str(ship.crew[index].name)+" · "+ui.model.Medical.describe(ui.model,index))
	if not details.is_empty():
		summary+="    "+details[0]
		if details.size()>1:summary+="  等 %d 名伤员"%details.size()
		if ship.has("medical_wait"):summary+="  ·  等候中 3×"
	status.text=summary
	status.tooltip_text=summary if details.size()<2 else "\n".join(details)
	status.add_theme_color_override("font_color",ui.host.GOLD if pending_care else ui.host.MINT)

static func member_activity(ui,person:Dictionary) -> String:
	var crew:Array=ui.model.data.crew
	var site:String=ui.route.sites()[person.site].name
	var job:String=JOBS.get(person.job,["",""])[1]
	match str(person.phase):
		"walking":
			var target:String=ui.route.sites()[person.target].name
			return "前往"+target if person.job=="walk" else "前往%s%s"%[target,job]
		"working":return "%s · %s %d%%"%[site,job,floori(person.progress*100)]
		"rescuing":return "前往接应"+str(crew[int(person.patient)].name)
		"treating":return "为%s急救"%crew[int(person.patient)].name
		"carrying":return "护送%s返艇"%crew[int(person.patient)].name
		"injured":
			for helper in ui.route.data.team:
				if int(helper.patient)!=int(person.index):continue
				var name:String=crew[int(helper.index)].name
				match str(helper.phase):
					"rescuing":return "受伤 · "+name+"正赶来"
					"treating":return "受伤 · "+name+"正在急救"
					"carrying":return "由"+name+"护送返艇"
			return "受伤 · 等待接应"
		"winch":return "登陆艇绞盘接回中"
		"aboard":return "伤员已上艇" if person.status=="escorted" else "已上艇"
		"idle":return site+"待命"
	return PHASES.get(person.phase,"待命")

static func party_strip(ui,parent:Control) -> void:
	var h=ui.host
	var strip=h.row(parent,5)
	ui.labels.field_status={}
	ui.labels.field_health={}
	for person in ui.route.data.team:
		var i:=int(person.index)
		var tile=h.panel(strip,h.DARK,h.LINE,5,2);h.expand(tile)
		var line=h.row(tile,5)
		h.icon(line,"",28,h.CREW_COLORS[i],i)
		var col=h.stack(line,0);h.expand(col)
		h.expand(col)
		var heading=h.row(col,4)
		h.expand(h.label(heading,"%s · %s" % [ui.model.data.crew[i].name,Team.ROLES[person.role]],13,h.PAPER))
		ui.labels.field_health[i]=h.label(heading,"",12,h.DIM)
		ui.labels.field_status[i]=h.label(col,"",12,h.MINT)
		ui.labels.field_status[i].text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS

static func update_party_strip(ui) -> void:
	if not ui.labels.has("field_status"):return
	for person in ui.route.data.team:
		var i:=int(person.index)
		var label:Label=ui.labels.field_status.get(i)
		if not is_instance_valid(label):continue
		label.text=member_activity(ui,person)
		label.tooltip_text=label.text
		var hp:=roundi(ui.model.data.crew[i].hp)
		ui.labels.field_health[i].text="生命 %d"%hp
		var rescue:bool=person.status!="ready" or person.phase in ["rescuing","treating","carrying"]
		label.add_theme_color_override("font_color",ui.host.GOLD if rescue else ui.host.MINT)

static func goal_card(ui,grid:Control,site:String,job:String,icon:String,title:String) -> void:
	var route=ui.route
	var actual:="salvage" if job=="protected" else job
	var reason:String=route.Mission.request_reason(route,site,actual)
	if reason=="" and job=="protected" and route.data.event_support==-1:reason=route.Mission.request_reason(route,site,"support")
	var worker:Dictionary={}
	if reason=="":worker=route.Mission.protected_plan(route) if job=="protected" else route.Mission.crew_choice(route,route.Mission.goal(site,actual))
	var card=ui.Card.add(ui.host,grid,icon,title,func():ui.route_action("mission_goal",{"to":site,"job":job}),63,false,"mint",false)
	card.set_meta("field_action",job)
	if worker.has("bill"):
		var bill:Dictionary=worker.bill
		card.cost={"power":"−%d"%int(bill.travel+bill.work)}
		for id in bill.load:card.cost[id]="+%d"%int(bill.load[id])
	elif reason=="" and worker.has("error") and (job=="protected" or route.data.team.all(func(p):return p.phase in ["idle","aboard"])):reason=worker.error
	card.disabled=reason!=""
	card.set_meta("action_reason",reason)
	card.tooltip_text=reason if reason!="" else "将此项加入小队目标。"

static func commands(ui,site:String) -> void:
	var h=ui.host
	var route=ui.route
	var e:Dictionary=route.data
	var body:Dictionary=route.planet_info(e.port)
	var material:String=body.deposits.get(site,{}).get("material","")
	var title=h.row(ui.sidebar,8)
	picture(title,material if material!="" else ("leave_yard" if site=="landing" else "workshop"),36)
	var caption=h.stack(title,1)
	h.label(caption,route.sites()[site].name,18,h.GOLD)
	if material!="":
		h.label(caption,ui.model.MATERIALS[material]+" · 每处初勘一次，每趟采集一次",12,h.DIM)
	elif site=="landing":h.label(caption,"选择地表地点可追加小队目标",13,h.DIM)
	if site=="signal":
		ui.summary(str(e.surveyed.get("signal_result",body.event.text)),13)
		if not e.surveyed.has("signal_choice"):
			ui.summary("直接回收可能受伤。安全回收先布绳，再由同伴作业。",13,h.GOLD)
			ui.summary(str(body.event.work_label)+" · "+str(body.event.benefit),13,h.MINT)
	var grid:=GridContainer.new();grid.columns=2;ui.sidebar.add_child(grid)
	if material!="":
		goal_card(ui,grid,site,"survey","inspect","勘探")
		goal_card(ui,grid,site,"gather",material,"采集")
	if site=="signal" and not e.surveyed.has("signal_choice"):
		if e.event_support==-1 and e.team.size()>1:goal_card(ui,grid,site,"protected","crew","安全回收")
		goal_card(ui,grid,site,"salvage","rack","回收样品")
		goal_card(ui,grid,site,"map","workshop",body.event.work_label)
	if site=="spring" and e.port=="planet":
		if e.team.any(func(p):return p.site==site and p.phase=="idle" and p.status=="ready"):
			var contact=ui.Card.add(h,grid,"crew","联系守泉人",func():ui.keeper_dialog(""),63,false,"mint",false)
			contact.set_meta("field_action","contact")
		else:goal_card(ui,grid,site,"walk","crew","前往联络")
	var reasons:=PackedStringArray()
	for card in grid.get_children():
		var reason:String=card.get_meta("action_reason","")
		if reason!="" and reason not in reasons:reasons.append(reason)
	for reason in reasons:ui.summary(reason,12,h.DIM)
	h.divider(ui.sidebar)
	var plan:Dictionary=e.mission
	var active:bool=plan.active or e.team.any(func(p):return p.phase in ["walking","working"])
	h.label(ui.sidebar,"小队目标",16,h.MINT)
	var list:=PackedStringArray()
	for g in plan.goals:list.append("%s · %s"%[route.sites()[g.site].name,route.Mission.TITLES[g.job]])
	if not list.is_empty():ui.summary("\n".join(list),13)
	elif e.recalling:ui.summary("正在集合并卸货。",13)
	elif active:ui.summary("队员正在接续已有任务。",13)
	else:ui.summary(plan.report if plan.report!="" else "小队待命，可从地图选点。",13)
	var controls=h.row(ui.sidebar,5)
	var toggle=h.button(controls,"完工返艇" if plan.return_after else "完工待命",func():ui.route_action("mission_return"),"teal" if plan.return_after else "ghost",32)
	h.expand(toggle);toggle.disabled=e.recalling;toggle.set_meta("field_action","mission_return")
	toggle.tooltip_text="切换小队完成全部目标后的安排"
	var stop=h.button(controls,"停止任务",func():ui.route_action("mission_stop"),"ghost",32)
	h.expand(stop);stop.disabled=not active or e.recalling;stop.set_meta("field_action","cancel")
	var reserved:int=body.capacity-total(e.cargo)-route.Field.available_space(route)
	var meter:="登陆艇载荷   %d / %d"%[total(e.cargo),body.capacity]
	if reserved>0:meter+="   ·   待装 %d"%reserved
	h.label(ui.sidebar,meter,14,h.MINT)
	supply_row(ui,ui.sidebar,ui.model.MATERIALS.keys(),e.cargo)
	if route.Survey.amount(route.Survey.overflow(ui.model.data,e.cargo))>0:
		var unload=h.button(ui.sidebar,"留下超出船仓容量的样品",func():ui.route_action("discard_excess"),"teal",32)
		unload.set_meta("field_action","discard_excess")
	var recall=ui.Card.add(h,ui.sidebar,"leave_yard","正在集合" if e.recalling else "召回全队",func():ui.route_action("return_ship"),52,false,"mint",false)
	recall.set_meta("field_action","return_ship");recall.disabled=e.recalling
	recall.tooltip_text="中止普通作业，全队抵达登陆艇后统一入库。"

static func manifest(ui) -> void:
	var h=ui.host
	var box=h.dialog("登陆艇已返航",572)
	var e:Dictionary=ui.route.data
	var members:Array=e.get("last_team",[])
	var origin:String=e.get("last_origin","")
	var header=h.row(box,8)
	h.expand(h.label(header,"返航船员  ·  %d 人" % members.size(),17,h.MINT))
	if origin!="":h.label(header,"出勘星体  ·  "+origin,15,h.DIM)
	for row in members:
		var i:=int(row.index)
		var line=h.row(box,8)
		h.icon(line,"",30,h.CREW_COLORS[i],i)
		h.expand(h.label(line,"%s · %s"%[ui.model.data.crew[i].name,Team.ROLES[row.role]],16,h.PAPER))
		var result:="已归队"
		if row.status=="escorted":
			var rescuer:=int(row.get("rescuer",-1))
			result="由%s救回"%ui.model.data.crew[rescuer].name if rescuer>=0 else "由登陆艇救回"
		elif row.get("field_wound",false):result="轻伤归队"
		h.label(line,result,15,h.GOLD if row.status=="escorted" else h.MINT)
	medical_strip(ui,box)
	h.divider(box)
	h.paragraph(box,"本次带回 %d 单位材料，已转入飞船货舱。" % total(e.last_haul),16)
	var carried:Array=[]
	for id in e.last_haul:
		if int(e.last_haul[id])>0:carried.append(id)
	if not carried.is_empty():supply_row(ui,box,carried,e.last_haul,true)
	for offer in ui.route.refit_offers(ui.model.data):
		if offer.tracked:
			var stock_label:="%s %d / %d"%[ui.model.MATERIALS[offer.material],offer.have,offer.need]
			h.label(box,offer.title+"  ·  "+stock_label,16,h.MINT)
			h.paragraph(box,offer.hint,14,h.DIM)
			break
	FreightUI.manifest_footer(ui,box)
