extends RefCounted
## Live instrument readings update independently of the navigation buttons.

static func target_name(route, id: String) -> String:
	if id.begins_with("@"): return "方格 " + id.trim_prefix("@")
	return str(route.ports().get(id,{}).get("name","深空"))

static func build(t) -> void:
	var ui = t.ui
	var route = ui.route
	var nav: Dictionary = route.data.nav
	var chosen: String = ui.port_selection
	var anchored: bool = nav.anchor != "" and chosen == nav.anchor and nav.mode == "idle"
	var plotted := chosen != "" and chosen != "space"
	var transit: bool = route.data.sector_to != ""
	if transit:
		t.host.paragraph(t.content,"穿越星门 · 前往星区 " + str(route.data.sector_to),16,t.GOLD)
		t.flight_readouts.eta = t.host.label(t.content,"",14,t.MINT)
		return
	var pilot: String = {"idle":"待命","auto":"自动航行","manual":"手动驾驶"}.get(nav.mode,"待命")
	var from_text := target_name(route,nav.anchor) if nav.anchor != "" else "深空"
	if nav.mode == "idle":
		t.host.label(t.content,"%s  ·  %s" % [from_text,pilot],14,t.MINT)
	else:
		t.host.paragraph(t.content,"%s  →  %s" % [pilot,target_name(route,nav.target)],15,t.MINT)
	if route.data.landed:
		t.button(t.content,"查看登陆队",func():t.page="field";ui.show_tab("surface"),"crew")
		return
	if plotted:
		t.host.paragraph(t.content,target_name(route,chosen),18,t.GOLD)
	if anchored or (nav.mode == "idle" and not plotted):
		if anchored:
			var planet: Dictionary = route.planet_info(chosen)
			if not planet.is_empty():
				t.host.paragraph(t.content,"%s · %s" % [planet.biome,planet.event.title],13,t.SOFT)
				t.Field.supply_row(ui,t.content,planet.resources,{})
		t.port_services()
		t.host.paragraph(t.content,"点星体或空白方格，规划下一程。",13,t.SOFT)
	elif plotted:
		t.flight_readouts.range = t.host.paragraph(t.content,"",13,t.SOFT)
		var readings := GridContainer.new()
		readings.columns = 2
		readings.add_theme_constant_override("h_separation",10)
		t.content.add_child(readings)
		for pair in [["outbound","去程油耗"],["return_cost","返程油耗"],["margin","往返后余油"],["seconds","去程用时"]]:
			t.host.label(readings,pair[1],13,t.SOFT)
			var value: Label = t.host.label(readings,"",14,t.MINT)
			value.set_meta("flight_readout",pair[0])
			t.flight_readouts[pair[0]] = value
		t.flight_readouts.warning = t.host.paragraph(t.content,"",13,t.WARN)
		if nav.mode != "auto" or nav.target != chosen:
			var go = t.button(t.content,"自动启航" if nav.mode == "idle" else "改为自动航行",ui.route_action.bind("nav_auto",{"target":chosen}),"map",true)
			go.set_meta("sail_course",chosen)
			t.flight_readouts.go = go
		var manual_label := "手动接管" if nav.mode == "auto" else ("转向所选方格" if nav.mode == "manual" else "手动驾驶")
		if nav.mode != "manual" or chosen != nav.target:
			var manual = t.button(t.content,manual_label,ui.route_action.bind("nav_manual",{"target":chosen}),"console")
			manual.set_meta("nav_control","manual")
			t.flight_readouts.manual = manual
	if nav.auto_target != "" and nav.mode != "auto":
		var resume = t.button(t.content,"恢复自动 · " + target_name(route,nav.auto_target),ui.route_action.bind("nav_resume"),"map",true)
		resume.set_meta("nav_control","resume")
	if nav.mode != "idle":
		t.button(t.content,"就地悬停",ui.route_action.bind("nav_hold")).set_meta("nav_control","hold")
	if nav.home != "" and not (nav.home == nav.anchor and nav.mode == "idle"):
		t.button(t.content,"规划返航 · " + target_name(route,nav.home),ui.select_destination.bind(nav.home),"map").set_meta("nav_control","return")
	if not anchored and plotted and route.needs_tow(t.ship):
		t.button(t.content,"呼叫牵引 · 返回补给浮标",ui.route_action.bind("tow"),"map")
	for contact in route.flight_contacts(t.ship):
		t.host.divider(t.content)
		t.host.paragraph(t.content,contact.label,15,t.WARN if contact.kind=="storm" else t.GOLD)
		t.host.paragraph(t.content,contact.detail,13,t.SOFT)
		if contact.state != "seen": continue
		var at := Vector2i(Vector2(contact.position).round())
		var locate = t.button(t.content,"标记位置 · %d, %d" % [at.x,at.y],ui.select_destination.bind("@%d,%d" % [at.x,at.y]),"map")
		locate.set_meta("nav_contact_point",contact.id)
		var act = t.button(t.content,contact.action_label,ui.route_action.bind("flight_encounter",{"id":contact.id,"choice":contact.choice}),"inspect")
		act.set_meta("nav_contact_action",contact.id)
		act.disabled = not contact.can_act
	update(t)

static func update(t) -> void:
	var values: Dictionary = t.flight_readouts
	if values.is_empty(): return
	var route = t.ui.route
	if values.has("eta"):
		values.eta.text = "预计 %.1f 秒后到达" % route.data.flight
		return
	if not values.has("range"): return
	var chosen: String = t.ui.port_selection
	var nav: Dictionary = route.data.nav
	var plan: Dictionary = route.nav_plan(chosen,t.ship)
	if plan.is_empty(): return
	values.range.text = "%.1f 格   ·   返程至%s" % [plan.distance,target_name(route,plan.return_to)]
	for id in ["outbound","return_cost","margin"]: values[id].text = "%.1f%%" % plan[id]
	values.seconds.text = "%.1f 秒" % plan.seconds
	values.margin.add_theme_color_override("font_color",t.WARN if plan.margin < 0 else t.MINT)
	var warning: String = plan.reason
	if warning == "" and plan.margin < 0: warning = "往返燃料不足，可缩短航程或先补给。"
	values.warning.text = warning
	values.warning.visible = warning != ""
	var unavailable: bool = plan.reason != "" or plan.distance < 0.001
	if values.has("go"): values.go.disabled = unavailable
	if values.has("manual"):
		values.manual.disabled = unavailable and not (nav.mode=="auto" and chosen==nav.target)
