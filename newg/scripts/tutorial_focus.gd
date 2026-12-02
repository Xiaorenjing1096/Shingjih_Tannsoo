extends Control
## The coach draws in viewport coordinates and leaves input with the real game controls.

const GOLD := Color("#ffd68b")
const PANEL := Color("#17272ff7")
const FreightCoach = preload("res://scripts/freight_focus.gd")
var host
var target:=Rect2()
var caption:=""
var chapter:=""
var waiting:=false
var cooldown:=0.0
var reveal_id:=0
var freight:=FreightCoach.new()
var freight_step:=""

func _ready() -> void:
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	focus_mode=Control.FOCUS_NONE
	z_index=18
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _process(delta:float) -> void:
	cooldown-=delta
	if cooldown>0:return
	cooldown=0.09
	update_focus()

func update_focus() -> void:
	target=Rect2();caption="";waiting=false
	freight_step=""
	if host.config.get_value("tutorial","visual",true):
		if host.mode=="play" and host.sim.state.status=="running":
			# The rescue panel takes precedence over ordinary lessons.
			if host.sim.state.crew.any(func(c):return c.hp<=0):
				if not is_instance_valid(host.overlay):
					chapter="紧急救援"
					control(host.refs.get("rescue"),"打开求救信号，安排救援")
			else:
				chapter="舱内教学  ·  "+str(host.STAGES[host.sim.state.stage])
				prologue()
		elif host.mode=="voyage" and host.voyage.route.data.get("tutorial_enabled",false):
			var lesson:Dictionary=host.voyage.route.guidance()
			if not lesson.complete:
				chapter="船坞教学   %d / %d" % [int(lesson.done)+1,lesson.total]
				shipyard(lesson.next)
		elif host.mode=="voyage" and host.voyage.route.is_sandbox() and host.voyage.model.data.get("time_started",true) and not host.blocking_dialog():
			freight.update(self)
	freight.update_footer(self)
	queue_redraw()

func highlight(rect:Rect2,instruction:String,passive:bool=false) -> void:
	if rect.size.x<4 or rect.size.y<4:return
	target=rect.grow(3).intersection(Rect2(Vector2.ZERO,size).grow(-2))
	caption=instruction;waiting=passive

func control(node:Variant,instruction:String,passive:bool=false) -> bool:
	if not is_instance_valid(node) or not node.is_visible_in_tree():return false
	var rect:Rect2=node.get_global_rect()
	var parent=node.get_parent()
	while parent is Control:
		if parent is ScrollContainer:
			if not parent.get_global_rect().encloses(rect) and reveal_id!=node.get_instance_id():
				parent.ensure_control_visible(node)
				reveal_id=node.get_instance_id()
			rect=node.get_global_rect().intersection(parent.get_global_rect())
		parent=parent.get_parent()
	highlight(rect,instruction,passive)
	return target.has_area()

func button(root:Node,prefix:String,tip:String) -> bool:
	for b in root.find_children("*","Button",true,false):
		if b.is_visible_in_tree() and not b.disabled and b.text.begins_with(prefix):return control(b,tip)
	return false

func job_button(key:String,tip:String) -> bool:
	for b in host.actions_box.get_children():
		if b is Button and b.get_meta("job_id","")==key and not b.disabled:return control(b,tip)
	return false

func prologue() -> void:
	var s:Dictionary=host.sim.state
	var action:String=s.get("guide_action","")
	var location:String=s.get("target_room","")
	if not is_instance_valid(host.board) or location=="":return
	if is_instance_valid(host.overlay):
		# The guidance follows the current operation.
		var title:String=host.overlay.get_meta("dialog_title","")
		if title=="全船配电盘" and (action=="bus" or action in ["test_engine","warmup","pump","meal","cook"]):
			for slider in host.overlay.find_children("*","HSlider",true,false):
				var key:String=slider.get_meta("bus_id","")
				if not s.online.get(key,true) and slider.value<100:
					control(slider,"向右调高"+str(host.BUS_NAMES[key])+"供电")
					return
			button(host.overlay,"回到甲板","回到甲板查看设备和负载")
		elif action=="remove" and title.begins_with("拆除"):
			button(host.overlay,"确认拆除","确认后可回收部署零件")
		return
	if host.room!=location:
		if host.room=="":highlight(host.board.tutorial_rect(location),"点击"+host.room_name(location)+"，进入舱室")
		else:control(host.refs.target,"转到"+host.room_name(location))
		return
	if action.begins_with("install/"):
		module_step(action.trim_prefix("install/"),location)
		return
	if action=="oxygen":
		control(host.refs.oxygen,"保持供氧，观察全船氧气",true);return
	if action=="bus":
		button(host.page,"调节三条供电总线","打开配电盘，检查供电");return
	for c in s.crew:
		if c.job==action:
			control(host.refs.work,c.name+"正在"+str(c.task),true);return
	if action=="remove":
		if not host.removing:control(host.refs.demolish,"切换拆除，回收闲置设备")
		else:
			for item in s.cabins[location].items:
				if item.id=="bed":
					highlight(host.board.tutorial_rect(location,Vector2i(item.x,item.y),Vector2i(1,2)),"点选一张闲置床，确认回收");break
		return
	if action=="patch" and int(s.parts)<1:action="seal"
	if action=="parts" and int(s.parts)<2:action="salvage"
	if job_button(action,"点击「"+str(host.sim.JOBS.get(action,["关闭舱门隔离" if action=="seal" else "执行指令"])[0])+"」"):return
	if job_button("unseal","先开启舱门，让船员通行"):return
	if action in ["test_engine","warmup","pump","meal","cook"]:
		if button(host.page,"调节三条供电总线","检查这项工作需要的供电"):return

func module_step(id:String,location:String) -> void:
	var s:Dictionary=host.sim.state
	var spec:Dictionary=host.sim.modules[id]
	var label:String=spec.name
	for item in s.cabins[location].items:
		if item.id!=id or not item.installing:continue
		var rect:Rect2=host.board.tutorial_rect(location,Vector2i(item.x,item.y),Vector2i(spec.w,spec.h))
		if job_button("finish_%d_%d" % [int(item.x),int(item.y)],"点击继续安装，沿用已投入的材料"):return
		highlight(rect,"船员正在安装"+label,true);return
	var choice=host.palette_buttons.get(id)
	if is_instance_valid(choice) and choice.disabled:
		control(host.refs.toggle_tray,"查看工程队的在岗情况");return
	if host.module_id!=id:
		if not control(choice,"选择"+label+"的图标"):control(host.refs.catalog,"翻页找到"+label)
		return
	var recommended:Dictionary={"reactor":Vector2i(0,1),"oxygen":Vector2i(3,0),"kitchen":Vector2i(3,1),"nav":Vector2i(3,0)}
	var cell:Vector2i=recommended.get(id,Vector2i.ZERO)
	if host.sim.can_place(location,id,cell.x,cell.y)!="":
		cell=Vector2i(-1,-1)
		var layout:Dictionary=host.sim._room_defs[location]
		for y in int(layout.h):
			for x in int(layout.w):
				if host.sim.can_place(location,id,x,y)=="":
					cell=Vector2i(x,y);break
			if cell.x>=0:break
	if cell.x>=0:
		# The board expects the upper-left anchor, even for a multi-cell machine.
		highlight(host.board.tutorial_rect(location,cell),"点亮框中的格子，安排安装"+label)

func shipyard(step:String) -> void:
	var v=host.voyage
	var e:Dictionary=v.route.data
	if step=="owned" and (v.route.has_yard() or (e.sector=="0,0" and e.port=="dock")):step="leave"
	var panel:Node=host.overlay if host.blocking_dialog() else null
	if panel==null and is_instance_valid(host.desk):
		var tools:={"unlock":"yard","dock":"yard","owned":"yard","hull":"structure","decor":"decor","blueprint":"blueprint","import":"blueprint"}
		var tool:Control=host.desk.windows.get(tools.get(step,""))
		if is_instance_valid(tool) and tool.is_visible_in_tree():panel=tool
	var root:Node=panel if panel else host.page
	match step:
		"unlock","dock","owned":
			if button(root,"校准公共船坞","校准停泊机械臂"):return
			if button(root,"停靠星际船坞","停靠后即可改造甲板"):return
			if step=="owned" and button(root,"建造自有船坞","在这条轨道建造自己的船坞"):return
			if step=="owned" and button(root,"回收线圈","先回收本站零件"):return
			if panel:return
			if v.tab=="map" and v.port_selection!=e.port:
				map_pin(v,e.port,"选中当前轨道，查看本地服务");return
			if not button(root,"船坞服务","打开本站的船坞服务"):button(root,"星区航图","打开星图查看可用设施")
		"hull","decor":
			var hull:=step=="hull"
			if panel:
				if hull:button(root,"铺甲板","选择铺设甲板")
				else:button(root,"安装"+str(v.model.DECORATIONS[v.decor_id]),"确认款式，再点外缘挂点")
				return
			root=host.page
			if v.tab!="deck":
				button(root,"自由甲板","回到甲板继续施工");return
			if not v.route.yard_access():
				button(root,"船坞服务","先停靠船坞再施工");return
			if v.tool==("hull" if hull else "decorate"):
				var at:Rect2=v.board.tutorial_mount(not hull)
				if at.has_area():highlight(at,"点击这里接一格新甲板" if hull else "点击亮框，将外饰固定在船缘")
				else:button(root,"全览","全览船体，找到可施工的外缘")
			else:button(root,"结构施工" if hull else "船体外饰","打开结构工具" if hull else "选择一种外饰")
		"blueprint","import":
			if not panel:
				if not button(root,"船体蓝图","打开船体蓝图库"):button(root,"自由甲板","回到甲板查看蓝图")
			elif step=="blueprint":
				if not button(root,"存入蓝图库","保存这艘船的布局"):button(root,"保存当前船体","建立当前船体的蓝图")
			else:
				if button(root,"在船坞应用此布局","确认应用预览中的布局"):return
				for b in root.find_children("*","Button",true,false):
					if b.has_meta("saved_plan") and control(b,"选择保存的布局，核对材料"):return
				button(root,"内置示例","选择一张蓝图预览")
		"leave":
			if e.dest!="" or panel:return
			if v.route.yard_access():
				button(root,"离坞","解除锁臂，准备试航")
			elif v.tab!="map":button(root,"星区航图","打开星图选择航线")
			elif not button(root,"跃迁至","出发试航，抵达后建造船坞"):
				for link in v.route.links():
					if e.port in link.slice(0,2):
						var next:String=link[1] if link[0]==e.port else link[0]
						if v.route.travel_reason(next,v.model.data)=="":
							map_pin(v,next,"选中相邻站点，查看跃迁费用");break

func map_pin(v,id:String,tip:String) -> void:
	if is_instance_valid(v.chart) and v.route.ports().has(id):
		highlight(Rect2(v.chart.global_position+v.chart.plot(id)-Vector2(22,22),Vector2(44,44)),tip)

func _draw() -> void:
	if not target.has_area() or caption=="":return
	if freight_step!="":
		freight.draw(self)
		return
	var shade:=Color(0.018,0.034,0.046,0.20 if waiting else 0.54)
	var p:=target.position;var end:=target.end
	for zone in [Rect2(0,0,size.x,p.y),Rect2(0,end.y,size.x,size.y-end.y),Rect2(0,p.y,p.x,target.size.y),Rect2(end.x,p.y,size.x-end.x,target.size.y)]:
		if zone.has_area():draw_rect(zone,shade)
	focus_frame(target,GOLD,3)
	var font:=get_theme_default_font()
	var width:=clampf(font.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x+30,180,minf(440,size.x-32))
	var dims:=Vector2(width,59)
	var center:=target.get_center()
	var directions:=[Vector2.UP,Vector2.DOWN,Vector2.RIGHT,Vector2.LEFT]
	for side in directions:
		var spot:Vector2=center+side*(target.size*0.5+Vector2(23,23)+dims*0.5)-dims*0.5
		var card:=Rect2(spot.clamp(Vector2(8,8),size-dims-Vector2(8,8)).round(),dims)
		if card.grow(5).intersects(target):continue
		var start:Vector2=center+side*target.size*0.5
		var finish:=Vector2(clampf(start.x,card.position.x,card.end.x),clampf(start.y,card.position.y,card.end.y))
		draw_line(start,finish,GOLD,1.5,true);draw_circle(start,2.5,GOLD)
		draw_rect(card,PANEL);draw_rect(card,GOLD.darkened(0.32),false,1)
		draw_string(font,card.position+Vector2(13,21),chapter,HORIZONTAL_ALIGNMENT_LEFT,width-26,13,GOLD)
		draw_string(font,card.position+Vector2(13,46),caption,HORIZONTAL_ALIGNMENT_LEFT,width-26,16,Color("#eef5e9"))
		return

func focus_frame(rect:Rect2,color:Color,weight:float) -> void:
	draw_rect(rect,color,false,1)
	var corner:=minf(12,minf(rect.size.x,rect.size.y)*0.3)
	for dir in [Vector2(-1,-1),Vector2(1,-1),Vector2(-1,1),Vector2(1,1)]:
		var at:Vector2=rect.get_center()+dir*rect.size*0.5
		draw_line(at,at-Vector2(dir.x*corner,0),color,weight)
		draw_line(at,at-Vector2(0,dir.y*corner),color,weight)
