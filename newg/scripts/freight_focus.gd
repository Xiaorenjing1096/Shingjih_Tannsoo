extends RefCounted
## Non-modal guidance uses the voyage footer, the actual controls, and the chart's own label positions.

const Activity = preload("res://scripts/dev_activity.gd")
const Freight = preload("res://scripts/freight_contracts.gd")
const META := &"freight_guidance_anchor"
var extra:=Rect2()
var scope:Control
var anchors:Array[Control]=[]
var cache_scope:=0
var cache_child:=0
var last_shown:=""
var gutter_x:=0.0
var floating:Control
var windows:Array=[]

func update(coach) -> void:
	var host=coach.host
	var ui=host.voyage
	var route=ui.route
	var e:Dictionary=route.data
	var stage:String=route.freight_coach_stage()
	extra=Rect2()
	if stage=="off" or e.dest!="" or not is_instance_valid(ui.sidebar):return
	floating=host.desk.top_window() if is_instance_valid(host.desk) else null
	windows=host.desk.windows.values() if floating else []
	scope=floating if floating else ui.sidebar
	var panel_id:=str(scope.get_meta("panel_id",""))
	if floating and panel_id not in ["manifest","cargo"]:return
	collect(scope)
	gutter_x=(floating.get_global_rect().position.x-3 if floating else ui.panel_scroll.get_global_rect().position.x-6)
	if ui.terminal!=null and not floating:
		ui.terminal.guide(self,coach,stage)
	elif stage=="handoff":
		if e.port==e.get("freight_handoff_port","wreck") and not e.landed:
			point(coach,"handoff","首批已签收，下一程由你选",anchor(META,"progress"))
	elif e.freight.is_empty():
		var take:=anchor(META,"accept") if not floating else anchor(&"freight_action","accept_bulk")
		point(coach,"accept","在船上接收委托信号" if route.is_ship_start() else "在母港接取运单",take)
	elif e.freight.sector==e.sector:
		order(coach,ui,panel_id)
	if coach.freight_step=="":return
	var key:="%d/%s/%s"%[route.get_instance_id(),stage,coach.freight_step]
	if last_shown!=key:
		last_shown=key
		Activity.event("freight.guide_shown",{"stage":stage,"step":coach.freight_step})

func order(coach,ui,panel_id:String) -> void:
	var route=ui.route
	var e:Dictionary=route.data
	if panel_id=="manifest":
		var choices:=anchor(META,"choices")
		if point(coach,"crew","查看出勤人数，决定是否等候",anchor(META,"crew")):
			extra=visible_rect(choices)
		elif point(coach,"batch","比较本批货量，决定续采或封装",anchor(META,"batch")):
			extra=visible_rect(choices)
		return
	if panel_id=="cargo":
		if point(coach,"deliver","在交货港签收本批",anchor(&"freight_action","deliver_bulk")):return
		var load_button:=anchor(&"freight_action","load_bulk")
		if load_button and not load_button.disabled:point(coach,"batch","核对本批数量，封装后可交货",load_button)
		return
	if e.landed:
		if ui.tab!="surface":return
		var local_site:=Freight.pickup_site(route)
		if local_site=="" or ui.site_selection!=local_site:return
		if e.recalling:
			chart_step(coach,ui,"field","全队返艇，材料随队归舰","landing")
		elif e.mission.goals.any(func(goal):return goal.site==local_site and goal.job=="gather") or e.team.any(func(person):return person.target==local_site and person.job=="gather"):
			chart_step(coach,ui,"field","小队正在前往或采集"+str(route.sites()[local_site].name),local_site)
		return
	if ui.tab=="map" and (ui.yard_destination!="" or ui.port_selection!=e.port):
		var dest:String=ui.yard_destination if ui.yard_destination!="" else ui.port_selection
		var site:=Freight.source_site(route,dest,e.freight.material)
		if site=="" and (dest!=route.freight_destination() or int(e.freight.aboard)==0):return
		var name:String=route.ports()[dest].name
		var tip:="交货港 · "+name if site=="" else name+" · "+str(route.planet_info(dest).sites[site].name)
		if point(coach,"sail",tip,anchor(&"sail_course",dest)):
			extra=chart_rect(ui,dest)
		else:chart_step(coach,ui,"sail",tip,dest)
		return
	if point(coach,"deliver","核对数量，签收本批货物",anchor(META,"deliver")):return
	var sources:=anchor(META,"sources")
	if sources:
		var options:=0
		for option in sources.get_children():
			if option is Button and option.visible:options+=1
		var tip:="比较产地和油耗，任选航线" if options>1 else "查看产地和航线油耗"
		if options>0 and point(coach,"source",tip,sources):return
	var pack:=anchor(&"freight_step","load_bulk")
	if pack:
		if point(coach,"batch","核对船存，决定采集或封装",anchor(META,"batch")):
			extra=visible_rect(pack)
		return
	var gather:=anchor(META,"gather")
	if gather:
		if ui.model.Medical.patients(ui.model.data).size()>0 and point(coach,"crew","查看可出勤人数，可缩编或等候",ui.labels.get("crew_readiness")):
			if not gather.disabled:extra=visible_rect(gather)
		else:point(coach,"gather","派队前往"+str(route.sites()[Freight.pickup_site(route)].name),gather)
		return
	point(coach,"source","查看交货航线",anchor(&"freight_step","course_"+str(route.freight_destination())))

# Sidebars rebuild their children together. Scrolling and dragging reuse this small set.
func collect(root:Control) -> void:
	var last:=root.get_child(-1).get_instance_id() if root.get_child_count() else 0
	if cache_scope==root.get_instance_id() and cache_child==last:return
	cache_scope=root.get_instance_id();cache_child=last
	anchors.clear()
	for node in root.find_children("*","Control",true,false):
		if node.has_meta(META) or node.has_meta("sail_course") or node.has_meta("freight_action") or node.has_meta("freight_step"):
			anchors.append(node)

func anchor(tag:StringName,value:String) -> Control:
	for node in anchors:
		if is_instance_valid(node) and node.is_visible_in_tree() and node.get_meta(tag,"")==value:
			return node
	return null

func visible_rect(node:Control,local:=Rect2()) -> Rect2:
	if not is_instance_valid(node) or not node.is_visible_in_tree() or node.is_queued_for_deletion():return Rect2()
	var rect:Rect2=node.get_global_rect() if not local.has_area() else node.get_global_transform()*local
	rect=rect.intersection(node.get_viewport_rect())
	var ancestor:Node=node
	while ancestor is Control:
		if ancestor.clip_contents:rect=rect.intersection(ancestor.get_global_rect())
		ancestor=ancestor.get_parent()
	if rect.size.x<8 or rect.size.y<8:return Rect2()
	for window in windows:
		if not is_instance_valid(window) or not window.is_visible_in_tree() or window.is_ancestor_of(node):continue
		if is_instance_valid(floating) and floating.is_ancestor_of(node) and window.get_index()<floating.get_index():continue
		if rect.intersects(window.get_global_rect()):return Rect2()
	return rect

func point(coach,step:String,tip:String,node:Control) -> bool:
	if not is_instance_valid(node) or not node.is_visible_in_tree():return false
	if node is BaseButton and node.disabled:return false
	var rect:=visible_rect(node)
	if not rect.has_area():
		var parent:=node.get_parent()
		while parent is Control:
			if parent is ScrollContainer and parent.get_v_scroll_bar().is_visible_in_tree():
				var viewport:Rect2=parent.get_global_rect()
				var original:=node.get_global_rect()
				if not viewport.intersects(original):
					rect=visible_rect(parent.get_v_scroll_bar())
					tip="向下滚动 · "+tip if original.position.y>=viewport.end.y else "向上滚动 · "+tip
				break
			parent=parent.get_parent()
	return mark(coach,step,tip,rect)

func chart_rect(ui,id:String) -> Rect2:
	var chart=ui.chart
	if not is_instance_valid(chart):return Rect2()
	var local:Rect2=chart.label_rect(id) if ui.tab=="surface" else chart.node_label_rect(id)
	return visible_rect(chart,local)

func chart_step(coach,ui,step:String,tip:String,id:String) -> void:
	if mark(coach,step,tip,chart_rect(ui,id)):
		gutter_x=ui.chart.get_global_rect().position.x-4

func mark(coach,step:String,tip:String,rect:Rect2) -> bool:
	if not rect.has_area():return false
	coach.target=rect.grow(1).intersection(Rect2(Vector2.ZERO,coach.size))
	coach.caption=tip
	coach.freight_step=step
	return true

func update_footer(coach) -> void:
	if coach.host.mode!="voyage":return
	var label:Label=coach.host.voyage.labels.get("log_heading")
	if not is_instance_valid(label):return
	var terminal=coach.host.voyage.terminal
	if terminal!=null and is_instance_valid(terminal.guide_badge):
		terminal.guide_badge.visible=coach.freight_step!=""
	var shown:String="航行记录" if coach.freight_step=="" else "首单 · "+coach.caption
	if label.text!=shown:
		label.text=shown
		label.tooltip_text=shown if coach.freight_step!="" else ""

func draw(coach) -> void:
	var passive:bool=coach.freight_step=="handoff"
	var gold:Color=coach.GOLD
	coach.focus_frame(coach.target,Color(gold,0.6 if passive else 0.95),1.0 if passive else 2.0)
	if passive:return
	if extra.has_area():coach.focus_frame(extra,Color(gold,0.7),1.5)
	var footer:Label=coach.host.voyage.labels.get("log_heading")
	if not visible_rect(footer).has_area():return
	var end:Vector2=footer.get_global_rect().get_center()
	var baseline:float=footer.get_parent_control().get_global_rect().position.y-4
	var start:=Vector2(coach.target.position.x,coach.target.get_center().y)
	var points:=PackedVector2Array([start,Vector2(gutter_x,start.y),Vector2(gutter_x,baseline),Vector2(end.x,baseline),Vector2(end.x,footer.global_position.y-1)])
	# Keep the chart clear around a site marker; the label and edge cue remain visible.
	if coach.host.voyage.terminal==null and start.x<coach.host.voyage.panel_scroll.global_position.x-16 and not is_instance_valid(floating):
		points=PackedVector2Array([start,start-Vector2(9,0)])
	coach.draw_polyline(points,Color(gold,0.67),1.25,true)
	coach.draw_circle(start,2.0,gold)
