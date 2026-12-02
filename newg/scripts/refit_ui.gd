extends RefCounted
## Player-selected ship improvements. The expedition owns costs, stock and effects.

static func open(ui) -> void:
	var box=ui.host.dialog("远航改装",580)
	var controls:Dictionary={}
	for offer in ui.route.refit_offers(ui.model.data):
		var id:String=offer.id
		var panel=ui.host.panel(box,ui.INK,ui.LINE,10,7)
		var line=ui.host.row(panel,12)
		ui.Field.picture(line,"battery" if id=="field_pack" else "fuel",42)
		var column=ui.host.stack(line,3)
		ui.host.expand(column)
		ui.host.label(column,offer.title,18,ui.PAPER)
		ui.host.paragraph(column,offer.benefit,15,ui.MINT)
		var supplies=ui.host.row(column,5)
		ui.Field.picture(supplies,offer.material,22)
		var stock=ui.host.label(supplies,"",14,ui.PAPER)
		var source=ui.host.paragraph(column,"",13,ui.SOFT)
		ui.host.paragraph(column,"这批铁矿也能铺 %d 格甲板。"%offer.need if id=="field_pack" else "硅晶也用于安装导航台和电池组。",13,ui.DIM)
		var button=ui.host.button(column,"追踪这项改装",func():advance(ui,id),"teal",35)
		button.set_meta("refit_action",id)
		controls[id]={"stock":stock,"source":source,"button":button}
	box.set_meta("refit_controls",controls)
	refresh(ui)

static func action_label(ui,offer:Dictionary) -> String:
	if offer.completed:return "已装配"
	if not offer.tracked:return "追踪这项改装"
	var e:Dictionary=ui.route.data
	if e.dest!="" and not (ui.route.is_ship_start() and offer.can_deliver):return "航行中"
	if e.recalling and not (ui.route.is_ship_start() and offer.can_deliver):return "小队返艇中"
	match str(offer.step):
		"install":return "装配 · "+str(ui.model.MATERIALS[offer.material])+" ×%d"%offer.need
		"return":
			if e.landed:return "召回全队并卸货"
			if ui.route.has_yard() or (e.sector=="0,0" and e.port=="dock"):return "办理船坞停靠"
			return "查看返坞航线" if not ui.nearest_yard_course().is_empty() else "查看本地建坞条件"
	if e.landed:
		return "标记地表资源点" if local_deposit(ui,offer)!="" else "查看登陆队"
	if e.port==offer.port:return "派遣登陆队"
	return "标记采样航线"

static func local_deposit(ui,offer:Dictionary) -> String:
	var body:Dictionary=ui.route.planet_info(ui.route.data.port)
	for site in body.get("deposits",{}):
		if body.deposits[site].material==offer.material:return site
	return ""

static func refresh(ui) -> void:
	if not is_instance_valid(ui.host.desk):return
	var panel:Control=ui.host.desk.windows.get("refit")
	var controls:Dictionary={}
	if is_instance_valid(panel):
		var body:Control=panel.get_node(panel.get_meta("desk_body"))
		controls=body.get_meta("refit_controls",{})
	var title:="远航改装"
	for row in ui.route.refit_offers(ui.model.data):
		var name:String=ui.model.MATERIALS[row.material]
		if row.tracked:
			title="改装 · %s %d/%d"%[name,mini(int(row.have+row.aboard),row.need),row.need]
			if row.step=="install":title="改装 · 可装配"
			elif row.step=="return":title="改装 · 待卸货" if ui.route.data.landed else "改装 · 返坞"
		if not controls.has(row.id):continue
		var item:Dictionary=controls[row.id]
		item.stock.text="%s  ·  船仓 %d / %d"%[name,row.have,row.need]+("  ·  待卸 %d"%row.aboard if row.aboard else "")
		item.source.text=("已生效" if row.completed else ("采样地点  ·  %s / %s"%[row.source_body,row.source_site] if row.step=="source" else row.hint))
		item.button.text=action_label(ui,row)
		item.button.disabled=row.completed or (row.tracked and (ui.route.data.dest!="" or ui.route.data.recalling) and not (ui.route.is_ship_start() and row.can_deliver))
	if is_instance_valid(ui.labels.get("refit")):ui.labels.refit.text=title

static func advance(ui,id:String) -> void:
	for row in ui.route.refit_offers(ui.model.data):
		if row.id!=id or row.completed:continue
		if not row.tracked:
			ui.route_action("track_refit",{"id":id})
			return
		if row.can_deliver:
			ui.route_action("install_refit",{"id":id})
			return
		if is_instance_valid(ui.host.desk) and ui.host.desk.windows.has("refit"):
			ui.host.dismiss_tool("refit")
		if row.step=="return":
			if ui.route.data.landed:ui.route_action("return_ship")
			elif ui.route.has_yard() or (ui.route.data.sector=="0,0" and ui.route.data.port=="dock") or ui.nearest_yard_course().is_empty():ui.yard_dialog()
			else:ui.navigate_to_yard()
		elif ui.route.data.landed:
			var site:=local_deposit(ui,row)
			if ui.tab!="surface":ui.show_tab("surface")
			if site!="":ui.select_destination(site)
		elif row.port==ui.route.data.port:ui.landing_dialog()
		else:ui.mark_course(row.port)
		return
