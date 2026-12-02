extends RefCounted

const Duties=preload("res://scripts/ship_duties.gd")
const Card=preload("res://scripts/construction_card.gd")

static func open(ui) -> void:
	var box=ui.host.dialog("舰务任务",504)
	var line=ui.host.row(box,6)
	for id:String in Duties.DIRECTIONS:
		var entry:Dictionary=Duties.DIRECTIONS[id]
		var key:=Card.add(ui.host,line,entry.icon,entry.name,ui.apply_model.bind("duty",{"id":id}),62)
		key.follow_selection(func():return ui.model.data.duty==id)
		key.tooltip_text=entry.hint
		key.set_meta("ship_duty",id)
	var hint=ui.host.paragraph(box,"",14,ui.MINT)
	var rows:Array=[]
	for who in ui.model.data.crew:
		var strip=ui.host.row(box,10)
		ui.host.label(strip,who.name,16,ui.PAPER)
		ui.host.label(strip,who.role,13,ui.SOFT)
		var state=ui.host.paragraph(strip,"",14,ui.GOLD)
		ui.host.expand(state)
		rows.append(state)
	box.set_meta("duty_hint",hint)
	box.set_meta("duty_rows",rows)
	refresh(ui)

static func refresh(ui) -> void:
	if not is_instance_valid(ui.host.desk):return
	var panel:Control=ui.host.desk.windows.get("crew")
	if not is_instance_valid(panel):return
	var box:Control=panel.get_node(panel.get_meta("desk_body"))
	if not box.has_meta("duty_rows"):return
	var data:Dictionary=ui.model.data
	box.get_meta("duty_hint").text=Duties.DIRECTIONS[data.duty].hint
	var rows:Array=box.get_meta("duty_rows")
	for i in rows.size():
		var who:Dictionary=data.crew[i]
		var status:String="地表出勤" if ui.model.is_away(i) else str(who.task)
		if ui.model.is_away(i) and ui.route.is_sandbox():
			var member:Dictionary=ui.route.Field.member(ui.route,i)
			if member.has("phase"):status=ui.Field.member_activity(ui,member)
		elif who.has("care"):status=ui.model.Medical.describe(ui.model,i)
		elif who.job=="attend":status+=" · "+("前往照护" if not who.path.is_empty() else "医护 Lv.%d"%ui.model.Medical.skill(who,i))
		elif who.hp<=0:status="等待救治"
		elif not ui.model.is_away(i) and who.job!="":
			status+=(" · 赶路" if not who.path.is_empty() else " · %d%%"%roundi(100*float(who.progress)))
		rows[i].text=status
