extends Control

const Activity = preload("res://scripts/dev_activity.gd")

const Sim = preload("res://scripts/sim.gd")
const Board = preload("res://scripts/ship_board.gd")
const Stars = preload("res://scripts/stars.gd")
const Audio = preload("res://scripts/audio.gd")
const Glyph = preload("res://scripts/glyph.gd")
const ModuleButton = preload("res://scripts/module_button.gd")
const VoyageUI = preload("res://scripts/voyage_ui.gd")
const TutorialFocus = preload("res://scripts/tutorial_focus.gd")
const FloatingPanels = preload("res://scripts/floating_panels.gd")
const Construction = preload("res://scripts/construction_rules.gd")
const OpeningStory = preload("res://scripts/opening_story.gd")

const PAPER := Color("#e8ede2")
const DIM := Color("#a2b4ae")
const MUTED := Color("#829897")
const MINT := Color("#8bdec5")
const GOLD := Color("#f2c16d")
const RED := Color("#fc9583")
const LINE := Color("#365053")
const SURFACE := Color("#18262d")
const DARK := Color("#101b22")
const TARGETS := ["bridge","bunks","life","med","galley","power","cargo","spare"]
const MODULE_ORDER := ["reactor","battery","oxygen","recycler","kitchen","table","medbed","cabinet","nav","console","bed","rack"]
const CREW_COLORS := [Color("#e9ad73"),Color("#8ed1bb"),Color("#a7bfe9")]
const STAGES := ["苏醒","通电","呼吸","吃饭","引擎","起飞"]
const BUS_NAMES := {"life":"生命维持","hab":"生活设施","drive":"引擎推进"}
const Duties = preload("res://scripts/ship_duties.gd")

var sim = Sim.new()
var sound = Audio.new()
var sky = Stars.new()
var page: Control
var board
var mode := "menu"
var old_mode := "menu"
var room := ""
var module_id := ""
var removing := false
var module_page := 0
var overlay: PanelContainer
var desk
var refs: Dictionary = {}
var actions_box: VBoxContainer
var action_stamp := ""
var palette_row: HBoxContainer
var palette_buttons: Dictionary = {}
var crew_titles: Array = []
var crew_tasks: Array = []
var speed_buttons: Array = []
var engine_font: Font
var mono_font: Font
var refresh_timer := 0.0
var save_timer := 0.0
var last_stage := 0
var flash_message := ""
var flash_seconds := 0.0
var config := ConfigFile.new()
var fullscreen := false
var launch_time := 0.0
var completion_shot: Image
var voyage
var coach
var opening_story

func _ready() -> void:
	Activity.start(trace_view)
	voyage=VoyageUI.new(self)
	get_tree().auto_accept_quit = false
	config.load("user://settings.cfg")
	fullscreen = config.get_value("screen","fullscreen",false)
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans CJK SC", "Noto Sans SC", "Droid Sans Fallback", "sans-serif"])
	engine_font = font
	if ResourceLoader.exists("res://art/interface.ttf"):
		engine_font = load("res://art/interface.ttf")
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["Consolas","DejaVu Sans Mono","monospace"])
	mono_font = mono
	theme = Theme.new()
	theme.default_font = engine_font
	theme.default_font_size = 16
	add_child(sky)
	sky.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(sound)
	sound.enabled = config.get_value("audio","enabled",true)
	sound.music = config.get_value("audio","music",true)
	if OS.get_name() != "Android":
		get_window().min_size = Vector2i(896,504)
		if fullscreen: get_window().mode = Window.MODE_FULLSCREEN
	get_viewport().size_changed.connect(apply_ui_scale)
	apply_ui_scale()
	sim.reset()
	show_menu()
	coach=TutorialFocus.new()
	coach.host=self
	add_child(coach)

func _exit_tree() -> void:
	Activity.close()

func trace_view() -> Dictionary:
	var view := {"screen":mode}
	if is_instance_valid(overlay):
		view.panel = overlay.get_meta("dialog_title", "")
	if mode == "voyage" and voyage != null:
		var flight:Dictionary = voyage.route.data
		view.merge({"tab":voyage.tab, "seed":flight.get("seed", 0), "sector":flight.get("sector", ""), "port":flight.get("port", ""), "destination":flight.get("dest", ""), "landed":flight.get("landed", false)})
		if voyage.route.is_sandbox():view.freight_guide=voyage.route.freight_coach_stage()
		if voyage.route.free_enabled():
			view["navigation"]={"mode":flight.nav.mode,"target":flight.nav.target,"position":flight.nav.pos.duplicate(),
				"ship_time":flight.ship_time,"fuel":voyage.model.data.fuel}
			view["calendar"]={"seconds":voyage.model.data.get("calendar_seconds",0.0),
				"time_started":voyage.model.data.get("time_started",true),
				"paused":voyage.model.data.paused,"speed":voyage.model.data.speed}
		if not flight.get("flight_plan",[]).is_empty():view["course"]=flight.flight_plan
		match str(voyage.tab):
			"map":view.selection = voyage.port_selection
			"surface":view.selection = voyage.site_selection
			"deck":view.tool = voyage.tool
		if voyage.route.trace_landing_action > 0:
			view.sortie_action = voyage.route.trace_landing_action
		if voyage.route.trace_salvage_action > 0:
			view.salvage_action = voyage.route.trace_salvage_action
		if voyage.route.trace_flight_action > 0:
			view.jump_action = voyage.route.trace_flight_action
	elif mode == "play":
		view.merge({"stage":sim.state.get("stage", 0), "room":room, "module":module_id})
	return view

func tutorial_switch(parent:Control) -> void:
	var enabled:=bool(config.get_value("tutorial","visual",true))
	var control:=button(parent,"高亮引导 ✓" if enabled else "高亮引导",toggle_tutorial_focus,"teal" if enabled else "ghost",35)
	control.set_meta("focus_switch",true)
	control.add_to_group("tutorial_focus_switches")
	control.tooltip_text="显示或收起教程高亮（H）"

func toggle_tutorial_focus() -> void:
	var enabled:=not bool(config.get_value("tutorial","visual",true))
	config.set_value("tutorial","visual",enabled);save_settings()
	for control in get_tree().get_nodes_in_group("tutorial_focus_switches"):
		control.text="高亮引导 ✓" if enabled else "高亮引导"
		button_skin(control,"teal" if enabled else "ghost")
	if mode=="voyage":voyage.refresh_side(true)
	if coach:coach.update_focus()

func apply_ui_scale() -> void:
	var value: float = config.get_value("screen","scale",1.0)
	# Keep the same usable control layout at every scale, including a phone in landscape.
	var physical := get_window().size
	if mode=="voyage" and voyage!=null and voyage.terminal!=null:
		# The terminal reflows its drawer and footer at a native 896 × 504.
		# Canvas stretch would otherwise reduce the text a second time.
		var stretch:=minf(float(physical.x)/1280.0,float(physical.y)/720.0)
		var readable:=clampf(value/minf(1.0,maxf(stretch,0.55)),0.8,1.65)
		if not is_equal_approx(get_window().content_scale_factor,readable):get_window().content_scale_factor=readable
		return
	var cap := minf(float(physical.x)/1050.0,float(physical.y)/600.0)
	get_window().content_scale_factor = minf(value, maxf(0.75,cap))

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		if mode == "play" and sim.state.get("status","") == "running": persist()
		if mode == "voyage" and voyage!=null: voyage.store()
	if what == NOTIFICATION_WM_CLOSE_REQUEST and is_inside_tree():
		get_tree().quit()
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_inside_tree():
		back()

func persist() -> void:
	sim.state["view_room"] = room
	sim.save_game()

func _process(delta: float) -> void:
	if mode=="voyage":
		voyage.advance(delta)
		return
	if mode=="launch":
		launch_time+=delta
		sky.warp=minf(1.0,launch_time/2.8)
		if is_instance_valid(board):
			var t:=minf(launch_time/4.6,1.0)
			board.position=Vector2((size.x-board.size.x)*0.5 - size.x*0.97*pow(t,3), (refs.flight.size.y-board.size.y)*0.48)
		if launch_time>=4.9: show_ending()
		return
	if mode != "play": return
	if pending_rescue():
		show_rescue()
		return
	if not blocking_dialog():
		sim.step(minf(delta,0.25))
		save_timer += delta
		if save_timer > 25.0:
			save_timer = 0
			if sim.state.status == "running": persist()
	var stage := int(sim.state.stage)
	if stage != last_stage:
		last_stage = stage
		sound.event("stage")
		flash_seconds = 0
		persist()
	if sim.state.status != "running":
		if sim.state.status=="won": show_launch()
		else: show_ending()
		return
	flash_seconds -= delta
	refresh_timer -= delta
	if refresh_timer < 0:
		refresh_timer = 0.15
		refresh_play()

func _input(e:InputEvent) -> void:
	if Activity.file == null or not e is InputEventMouseButton or not e.pressed or e.button_index != MOUSE_BUTTON_LEFT:
		return
	var button:Control = get_viewport().gui_get_hovered_control()
	while button != null and not button is Button:
		button = button.get_parent_control()
	if button is Button and button.disabled and button.get_global_rect().has_point(e.position):
		Activity.begin("ui.button", button_trace(button))
		Activity.finish("ui.button", {"ok":false, "disabled":true, "reason":button.tooltip_text})

func _unhandled_key_input(e: InputEvent) -> void:
	if not (e is InputEventKey) or not e.pressed or e.echo: return
	if e.keycode not in [KEY_ESCAPE, KEY_H, KEY_SPACE, KEY_1, KEY_2, KEY_3, KEY_M, KEY_R, KEY_Z]: return
	Activity.begin("ui.shortcut", {"key":OS.get_keycode_string(e.keycode), "ctrl":e.ctrl_pressed})
	var handled := apply_shortcut(e.keycode)
	Activity.finish("ui.shortcut", {"handled":handled})
	if handled: get_viewport().set_input_as_handled()

func apply_shortcut(key:int) -> bool:
	if key == KEY_ESCAPE:
		back()
	elif key==KEY_H and not blocking_dialog() and (mode=="play" or mode=="voyage"):
		toggle_tutorial_focus()
	elif mode=="voyage" and not blocking_dialog():
		return voyage.keyboard(key)
	elif mode == "play" and not blocking_dialog():
		match key:
			KEY_SPACE: issue("pause")
			KEY_1,KEY_2,KEY_3: issue("speed",{"value":key-KEY_1+1})
			KEY_M: view_room("")
			_: return false
	else: return false
	return true

func back() -> void:
	if is_instance_valid(overlay):
		close_overlay()
	elif mode=="story" and opening_story!=null:
		if not opening_story.back():
			opening_story=null
			show_menu()
	elif mode=="voyage":voyage.back()
	elif mode == "play":
		if module_id != "" or removing: select_module("")
		elif room != "": view_room("")
		else: show_pause_menu()
	elif mode == "ending": show_menu()
	elif mode == "launch": show_ending()

func style(bg: Color, border: Color=Color.TRANSPARENT, radius:int=5, x:int=0, y:int=0) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(1 if border.a > 0 else 0)
	box.set_corner_radius_all(radius)
	box.content_margin_left = x
	box.content_margin_right = x
	box.content_margin_top = y
	box.content_margin_bottom = y
	return box

func panel(parent: Control, bg: Color=SURFACE, border: Color=LINE, x:int=14,y:int=12) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel",style(bg,border,6,x,y))
	parent.add_child(p)
	return p

func stack(parent: Control, gap:int=8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation",gap)
	parent.add_child(v)
	return v

func row(parent: Control, gap:int=8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation",gap)
	parent.add_child(h)
	return h

func expand(n: Control, vertical: bool=false) -> void:
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if vertical: n.size_flags_vertical = Control.SIZE_EXPAND_FILL

func spring(parent:Control, vertical:bool=false) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if vertical: c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	else: c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(c)
	return c

func label(parent:Control, value:String, pt:int=16, color:Color=PAPER, mono:bool=false) -> Label:
	var l := Label.new()
	l.text = value
	l.add_theme_font_size_override("font_size",pt)
	l.add_theme_color_override("font_color",color)
	if mono: l.add_theme_font_override("font",mono_font)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l

func paragraph(parent:Control, value:String, pt:int=16, color:Color=DIM) -> Label:
	var l := label(parent,value,pt,color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_constant_override("line_spacing",3)
	expand(l)
	return l

func icon(parent:Control, kind:String, s:int, color:Color, who:int=-1) -> Control:
	var g := Glyph.new()
	g.kind = kind
	g.ink = color
	g.portrait = who
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	g.custom_minimum_size = Vector2(s,s)
	g.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	parent.add_child(g)
	return g

func button_skin(b: Button, type:String, active:bool=false) -> void:
	var bg := Color("#26373c")
	var border := Color("#43595b")
	var fg := PAPER
	if type=="gold": bg = GOLD; border = GOLD; fg = DARK
	elif type=="teal" or active: bg = Color("#193d3b"); border = Color("#5aa997"); fg = MINT
	elif type=="ghost": bg=Color("#142126"); border=Color("#31474a"); fg=DIM
	elif type=="danger": bg=Color("#472c2d"); border=Color("#95584e"); fg=RED
	b.add_theme_stylebox_override("normal",style(bg,border,4,12,4))
	b.add_theme_stylebox_override("hover",style(bg.lightened(0.10),fg.darkened(0.23),4,12,4))
	b.add_theme_stylebox_override("pressed",style(bg.darkened(0.20),fg,4,12,4))
	b.add_theme_stylebox_override("disabled",style(Color("#19262b"),Color("#2e4042"),4,12,4))
	b.add_theme_stylebox_override("focus",StyleBoxEmpty.new())
	b.add_theme_color_override("font_color",fg)
	b.add_theme_color_override("font_hover_color",fg)
	b.add_theme_color_override("font_pressed_color",fg)
	b.add_theme_color_override("font_disabled_color",MUTED.darkened(0.24))
	b.add_theme_font_size_override("font_size",16)
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

func button(parent:Control,t:String,fn:Callable,type:String="normal",height:int=40) -> Button:
	var b := Button.new()
	b.text=t
	b.custom_minimum_size.y = height
	button_skin(b,type)
	b.pressed.connect(func(): activate_button(b, fn))
	parent.add_child(b)
	return b

func button_trace(b:Button) -> Dictionary:
	var details:={"label":"saved_blueprint" if b.has_meta("saved_plan") else b.text}
	for key in ["freight_step","manifest_action","freight_action","sail_course","stop_course","launch_goal","field_action","medical_wait","wait_for_crew"]:
		if b.has_meta(key):
			details["control"]=key
			details["value"]=b.get_meta(key)
			break
	return details

func activate_button(b:Button, fn:Callable) -> void:
	if Activity.file!=null:Activity.begin("ui.button", button_trace(b))
	sound.event("tap")
	fn.call()
	Activity.finish("ui.button")

func divider(parent:Control) -> void:
	var l := ColorRect.new()
	l.color=LINE
	l.custom_minimum_size.y=1
	l.mouse_filter=Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)

func reset_page(next:String) -> VBoxContainer:
	if mode=="voyage" and next=="voyage" and is_instance_valid(desk):
		if blocking_dialog():close_overlay()
		desk.get_parent().remove_child(desk)
	elif is_instance_valid(desk):
		desk.shutdown()
		desk=null
		close_overlay()
	else:
		close_overlay()
	if is_instance_valid(page):
		page.hide()
		page.queue_free()
	page = MarginContainer.new()
	add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left","right"]: page.add_theme_constant_override("margin_"+side,28)
	for side in ["top","bottom"]: page.add_theme_constant_override("margin_"+side,13)
	mode=next
	apply_ui_scale()
	sky.warp=0.0
	sky.menu = next != "play"
	refs.clear(); crew_titles.clear(); crew_tasks.clear()
	palette_buttons.clear(); speed_buttons.clear(); action_stamp=""
	board=null; actions_box=null; palette_row=null
	if next=="play":
		desk=FloatingPanels.new()
		add_child(desk)
		desk.setup_prologue(self)
	return stack(page,10)

func brand(parent:Control) -> void:
	icon(parent,"star",25,GOLD)
	label(parent,"STAR DRIFTER",19,PAPER,true)

func header(parent: Control, context:String) -> HBoxContainer:
	var h := row(parent,12)
	brand(h)
	label(h,"/",18,MUTED,true)
	label(h,context,16,DIM)
	return h

func build_board(parent:Control,preview:bool) -> void:
	board = Board.new()
	expand(board,true)
	parent.add_child(board)
	board.set_view(sim,"" if preview else room,"" if preview else module_id,preview)
	board.set_selection(-1)
	if not preview:
		board.room_pressed.connect(func(r:String): Activity.interact("ui.room", {"room":r}, view_room.bind(r)))
		board.cell_pressed.connect(func(r:String,c:Vector2i,secondary:bool):
			Activity.interact("ui.cell", {"room":r, "x":c.x, "y":c.y, "secondary":secondary}, on_cell.bind(r,c,secondary)))
		board.module_dropped.connect(func(r:String,c:Vector2i,m:String):
			Activity.interact("ui.drop_module", {"room":r, "x":c.x, "y":c.y, "module":m}, place_at.bind(r,c,m)))

func show_menu() -> void:
	opening_story=null
	var base := reset_page("menu")
	var h := header(base,"飞船管理终端")
	spring(h)
	button(h,"设置",show_settings,"ghost",38)
	divider(base)
	spring(base,true)
	var body := row(base,30)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.size_flags_stretch_ratio = 6
	var intro := stack(body,13)
	intro.custom_minimum_size.x = 343
	intro.size_flags_stretch_ratio = 0.76
	expand(intro,true)
	spring(intro,true)
	var chapter := row(intro,10)
	var marker := ColorRect.new()
	marker.color=GOLD; marker.custom_minimum_size=Vector2(30,2); marker.size_flags_vertical=Control.SIZE_SHRINK_CENTER
	chapter.add_child(marker)
	label(chapter,"自由建造   /   无尽探索",16,GOLD)
	label(intro,"星际探索",67,PAPER)
	label(intro,"S T A R   D R I F T E R",17,MINT,true)
	paragraph(intro,"从一艘飞船开始，接收远方的委托信号。指挥船员登陆采集，带同伴和物资归舰，扩建船体再出航。",18,DIM)
	var keys := row(intro,10)
	var start := button(keys,"无尽探索   ›",request_sandbox,"gold",49)
	start.custom_minimum_size.x=150
	var cont := button(keys,"继续沙盒",func():continue_game(true),"normal",49)
	cont.disabled = not sim.has_slot(true)
	var chapters:=button(intro,"教学章节   ·   苏醒与船坞改造",chapter_menu,"teal",43)
	chapters.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN
	spring(intro,true)
	var dock := panel(body,Color("#101d25ce"),Color("#385353"),16,14)
	expand(dock,true); dock.size_flags_stretch_ratio = 1.35
	var inner := stack(dock,6)
	var title_bar := row(inner,9)
	icon(title_bar,"target",18,MINT); label(title_bar,"甲板遥测",17,PAPER)
	spring(title_bar); icon(title_bar,"signal",17,MINT); label(title_bar,"信号在线",13,MINT)
	divider(inner)
	build_board(inner,true)
	divider(inner)
	var info := row(inner,12)
	label(info,"甲板 01",15,PAPER); spring(info); label(info,"8 个舱室     /     3 名船员",14,DIM)
	spring(base,true)
	divider(base)
	var foot := row(base,12)
	icon(foot,"clock",17,MUTED); label(foot,"种子星区    /    舰内建造    /    船体蓝图",14,DIM)
	spring(foot); label(foot,"单人模拟    /    独立航程存档",14,MUTED)

func chapter_menu() -> void:
	var box:=dialog("教学章节")
	paragraph(box,"第一章学习设定舰务、规划设备和组织维修。第二章到港解锁船坞，练习扩建甲板、安装外饰、交换蓝图和自建船坞。")
	var cont:=button(box,"继续教学航程",func():continue_game(false),"teal")
	cont.disabled=not sim.has_slot(false)
	button(box,"第一章   ·   修好飞船",request_new_game,"gold")
	button(box,"第二章   ·   船坞与航行",func():confirm_chapter(true))

func request_new_game() -> void:
	confirm_chapter(false)

func confirm_chapter(dock_lesson:bool) -> void:
	if sim.has_slot(false):
		var box:=dialog("重新开始教学")
		paragraph(box,"当前教学存档将被替换。无尽探索使用独立存档。")
		button(box,"开始这一章",func():begin_chapter(dock_lesson),"gold")
	else:begin_chapter(dock_lesson)

func begin_chapter(dock_lesson:bool) -> void:
	show_opening_story(func(): begin_chapter_now(dock_lesson))

func begin_chapter_now(dock_lesson:bool) -> void:
	sim.set_save_slot(false)
	if dock_lesson:voyage.begin(true,0,true)
	else:new_game()

func request_sandbox() -> void:
	var box:=dialog("无尽探索")
	paragraph(box,"可接收浮标委托，也可在星际航图点选天体或空格自由启航。相同种子会生成相同的星系。")
	var seed_input:=LineEdit.new()
	seed_input.placeholder_text="星图种子（留空随机）"
	seed_input.max_length=40
	box.add_child(seed_input)
	if sim.has_slot(true):paragraph(box,"出发将替换现有沙盒存档。教学进度单独保存。",15,GOLD)
	button(box,"启航探索",func():
		var raw:=seed_input.text.strip_edges()
		var value:=raw.to_int() if raw.is_valid_int() else int(raw.hash())
		var chosen_seed:=0 if raw.is_empty() else maxi(1,absi(value))
		close_overlay()
		show_opening_story(func(): start_voyage(true,chosen_seed)),"gold")

func show_opening_story(finished:Callable) -> void:
	opening_story=OpeningStory.new(self,func():
		opening_story=null
		finished.call())
	opening_story.open()

func new_game() -> void:
	sim.reset()
	room=""; module_id=""; removing=false; module_page=0
	last_stage=0; flash_seconds=0; save_timer=0
	persist()
	show_play()
	sound.event("enter")

func continue_game(sandbox:bool=false) -> void:
	sim.set_save_slot(sandbox)
	if not sim.load_game():
		var box := dialog("无法读取航程")
		paragraph(box,"存档数据无法还原。可以返回并开始新的航程。")
		button(box,"返回",close_overlay)
		return
	if sim.state.has("voyage"):
		if voyage.resume(sim.state.voyage,sim.state.get("expedition",{})):return
		var previous:=bool(sim.load_backup_game())
		if previous and sim.state.has("voyage") and voyage.resume(sim.state.voyage,sim.state.get("expedition",{})):
			voyage.note("已从上一份航行备份恢复。");return
		if not previous or sim.state.has("voyage"):
			var box:=dialog("无法读取自由甲板")
			paragraph(box,"这份航行记录无法还原。你可以返回标题选择其他开局。")
			button(box,"返回标题",show_menu);return
	room = str(sim.state.get("view_room",""))
	if room not in TARGETS: room=""
	module_id=""; removing=false; last_stage=int(sim.state.stage); flash_seconds=0
	show_play()
	if sim.state.status != "running": show_ending()

func start_voyage(sandbox:bool=false,seed_value:int=0) -> void:
	if not sandbox and sim.state.status!="won":return
	if sandbox:sim.set_save_slot(true)
	sim.state.erase("voyage_tab")
	voyage.begin(sandbox,seed_value,false,sandbox)
	sound.event("enter")

func show_play() -> void:
	var base := reset_page("play")
	var top := header(base,"飞行控制")
	spring(top)
	tutorial_switch(top)
	var time := label(top,"00:00",19,MINT,true)
	refs.time = time
	refs.pause = button(top,"暂停",func(): issue("pause"),"normal",38)
	for i in range(1,4):
		var b := button(top,"%d×" % i,func(): issue("speed",{"value":i}),"ghost",38)
		speed_buttons.append(b)
	button(top,"菜单",show_pause_menu,"ghost",38)
	divider(base)
	var gauges := row(base,8)
	for stat in [["oxygen","氧气",MINT],["power","电力",GOLD],["food","食物",Color("#eba974")],["parts","零件",Color("#aec9cf")],["fuel","燃料",Color("#b9abe1")]]:
		var p := panel(gauges,DARK,LINE,10,5)
		expand(p)
		var gauge_stack:=stack(p,2)
		var h := row(gauge_stack,8)
		icon(h,stat[0],20,stat[2]); label(h,stat[1],15,DIM)
		spring(h); refs[stat[0]]=label(h,"—",19,PAPER,true)
		var meter:=ProgressBar.new()
		meter.show_percentage=false
		meter.custom_minimum_size.y=3
		meter.mouse_filter=Control.MOUSE_FILTER_IGNORE
		meter.add_theme_stylebox_override("background",style(Color("#26363c"),Color.TRANSPARENT,0))
		meter.add_theme_stylebox_override("fill",style(stat[2],Color.TRANSPARENT,0))
		gauge_stack.add_child(meter); refs["meter_"+str(stat[0])]=meter
	var mid := row(base,12)
	expand(mid,true)
	var left := panel(mid,Color("#0e1b23c8"),LINE,12,9)
	expand(left,true)
	var map_stack := stack(left,4)
	var bar := row(map_stack,8)
	icon(bar,"map",20,MINT)
	refs.map_title=label(bar,"全船甲板",18)
	spring(bar)
	refs.map_toggle=button(bar,"返回全船",func(): view_room(""),"ghost",34)
	divider(map_stack)
	build_board(map_stack,false)
	refs.board_hint = label(map_stack,"",14,DIM)
	refs.board_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var right := panel(mid,SURFACE,LINE,13,11)
	right.custom_minimum_size.x=296
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(sc)
	var sidebar := stack(sc,7)
	expand(sidebar)
	var goal_head := row(sidebar,8)
	icon(goal_head,"target",19,GOLD); label(goal_head,"当前目标",15,GOLD)
	spring(goal_head); refs.stage=label(goal_head,"",13,MUTED,true)
	refs.goal=paragraph(sidebar,"",20,PAPER)
	refs.brief=paragraph(sidebar,"",14,DIM)
	refs.target=button(sidebar,"定位目标舱室",goto_target,"teal",37)
	divider(sidebar)
	refs.section=label(sidebar,"舰载记录",16,MINT)
	refs.room_data=paragraph(sidebar,"",15,DIM)
	refs.work=paragraph(sidebar,"",14,GOLD)
	actions_box=stack(sidebar,5)
	var deck := row(base,8)
	refs.tray_title=label(deck,"船员动态",16,MINT)
	spring(deck)
	refs.toggle_tray=button(deck,"舰务任务",show_crew,"ghost",35)
	refs.catalog=button(deck,"更多模块   ›",next_palette,"ghost",35)
	refs.demolish=button(deck,"拆除模块",toggle_remove,"ghost",35)
	var tray_root := Control.new()
	tray_root.custom_minimum_size.y=60
	refs.tray_root=tray_root
	base.add_child(tray_root)
	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation",8)
	tray_root.add_child(cards)
	cards.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	refs.cards=cards
	for i in 3:
		var card := panel(cards,DARK,LINE,10,3); expand(card)
		card.mouse_filter=Control.MOUSE_FILTER_IGNORE
		var content := row(card,10)
		content.mouse_filter=Control.MOUSE_FILTER_IGNORE
		icon(content,"",43,CREW_COLORS[i],i)
		var txt:=stack(content,0); expand(txt); txt.mouse_filter=Control.MOUSE_FILTER_IGNORE
		crew_titles.append(label(txt,"",16,PAPER)); crew_tasks.append(label(txt,"",13,DIM))
	palette_row=HBoxContainer.new(); palette_row.add_theme_constant_override("separation",6)
	tray_root.add_child(palette_row); palette_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var logline := row(base,8)
	refs.speaker=label(logline,"老 K",15,GOLD)
	refs.log=label(logline,"",15,DIM); expand(refs.log)
	refs.log.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	refs.rescue=button(logline,"船员求救",show_rescue,"danger",32)
	button(logline,"航行日志",show_log,"ghost",32)
	update_tray()
	refresh_play()

func clock_text(seconds:float) -> String:
	return "%02d:%02d" % [int(seconds)/60,int(seconds)%60]

func room_name(id:String) -> String:
	for r in sim.rooms:
		if r.id == id: return r.name
	return "全船甲板"

func refresh_play() -> void:
	if mode != "play" or refs.is_empty(): return
	var s: Dictionary = sim.state
	refs.time.text=clock_text(s.elapsed)
	for key in ["oxygen","power","food","parts","fuel"]:
		var quantity:=roundi(float(s.get(key,0)))
		refs[key].text=str(quantity)+("%" if key in ["oxygen","power","fuel"] else "")
		var limit:float=12 if key=="food" else (10 if key=="parts" else 100)
		refs["meter_"+key].value=100.0*quantity/limit
		var warn:bool=(key=="oxygen" and quantity<40) or (key=="power" and quantity<20) or (key=="food" and quantity==0)
		refs[key].add_theme_color_override("font_color",RED if warn else PAPER)
	refs.pause.text="继续" if s.paused else "暂停"
	var down:Array=sim.downed_crew()
	refs.rescue.visible=not down.is_empty()
	refs.rescue.text="船员求救  ·  %d 人"%down.size()
	for i in speed_buttons.size():
		var b:Button=speed_buttons[i]
		if not b.has_meta("active") or b.get_meta("active")!=(i+1==int(s.speed)):
			b.set_meta("active",i+1==int(s.speed));button_skin(b,"teal" if i+1==int(s.speed) else "ghost")
	var stage:=clampi(int(s.stage),0,5)
	refs.stage.text="S%d / 05" % stage
	refs.goal.text=str(s.get("objective",STAGES[stage]))
	refs.brief.text=str(s.get("brief",""))
	var target:=str(s.get("target_room",""))
	refs.target.visible=target in TARGETS and target!=room
	if refs.target.visible: refs.target.text="前往"+room_name(target)+"   ›"
	refs.map_title.text=room_name(room)
	refs.map_toggle.visible=room!=""
	var line:=flash_message if flash_seconds>0 else str(s.get("message",""))
	refs.speaker.text="老 K" if line.begins_with("老 K") else ("操作" if flash_seconds>0 else "记录")
	refs.log.text=line.trim_prefix("老 K · ")
	for i in mini(3,s.crew.size()):
		var who:Dictionary=s.crew[i]
		crew_titles[i].text="%s  ·  %s" % [who.name,who.role]
		crew_tasks[i].text=task_description(who)
		if who.get("hp",100)<=0: crew_tasks[i].text="倒地 · 需要救治"
	refs.work.visible=false
	if room.is_empty():
		refs.section.text="舰务方向  ·  "+str(Duties.DIRECTIONS[s.duty].name)
		refs.room_data.text=Duties.DIRECTIONS[s.duty].chapter_hint
		refs.board_hint.text="选择目标舱室安排工作，船员会自行到岗。"
	else:
		var data:Dictionary=sim.room_info(room)
		var cabin:Dictionary=s.cabins[room]
		refs.section.text="%s  ·  %s" % [data.name,"通电" if data.powered else "待供电"]
		var details: String = "舱氧 %d%%    配方纯度 %d%%" % [roundi(cabin.oxygen),roundi(data.purity)]
		if not str(data.get("missing","")).is_empty(): details+="\n"+str(data.missing)
		elif not str(data.get("bonus","")).is_empty(): details+="\n"+str(data.bonus)
		refs.room_data.text=details
		var work_lines:=PackedStringArray()
		for person_work in s.crew:
			if person_work.job!="" and person_work.get("dest",{}).get("room","")==room:
				work_lines.append(str(person_work.name)+" · "+task_description(person_work))
		refs.work.text="\n".join(work_lines)
		refs.work.visible=not work_lines.is_empty()
		if removing: refs.board_hint.text="拆除模式  ·  点要拆除的设备，再确认回收"
		elif module_id!="": refs.board_hint.text="部署"+str(sim.modules[module_id].name)+"  ·  在网格中点选左上角落位"
		else: refs.board_hint.text="选择舱室任务，或在下方选择模块并放置工地。"
	if is_instance_valid(desk):
		var window:Control=desk.windows.get("crew")
		if is_instance_valid(window):
			for field in window.find_children("*","Label",true,false):
				if field.has_meta("crew_status_index"):
					field.text=task_description(s.crew[int(field.get_meta("crew_status_index"))])
	if not room.is_empty():refresh_palette_availability()
	refresh_actions()

func task_description(who:Dictionary) -> String:
	if str(who.get("job",""))=="": return "待命" if str(who.task)=="" else str(who.task)
	return "%s   %d%%" % [who.task,roundi(float(who.get("progress",0))*100)]

func refresh_actions() -> void:
	var items:Array=[] if room=="" else sim.actions_for(room)
	var stamp:=room+JSON.stringify(items)
	if room!="": stamp+=str(sim.state.cabins[room].door)
	if stamp==action_stamp: return
	action_stamp=stamp
	for n in actions_box.get_children():
		n.hide()
		n.queue_free()
	if room=="":
		button(actions_box,"设置全舰工作方向",show_crew,"ghost",37)
		button(actions_box,"打开全船配电盘",show_power,"ghost",37)
		return
	for item in items:
		var job:=str(item.id)
		var b:=button(actions_box,str(item.label),func(): dispatch(job),"teal" if item.get("enabled",true) else "ghost",38)
		b.set_meta("job_id",job)
		b.disabled=not item.get("enabled",true)
		b.tooltip_text=str(item.get("hint",""))
		if b.disabled and not b.tooltip_text.is_empty():
			paragraph(actions_box,b.tooltip_text,13,MUTED)
	if room=="power": button(actions_box,"调节三条供电总线",show_power,"ghost",36)
	var other:=row(actions_box,5)
	expand(button(other,"舱门控制",door_dialog,"ghost",35))
	expand(button(other,"舰务任务",show_crew,"ghost",35))

func update_tray() -> void:
	if mode!="play": return
	var building:=room!=""
	refs.tray_root.custom_minimum_size.y=80 if building else 60
	refs.tray_title.text="模块部署" if building else "船员动态"
	refs.cards.visible=not building; palette_row.visible=building
	refs.toggle_tray.visible=true
	refs.toggle_tray.text="舰务任务"
	refs.catalog.visible=building; refs.demolish.visible=building
	if not building: return
	refs.catalog.text="模块 %d/2    ›" % (module_page+1)
	refs.demolish.text="取消拆除" if removing else "拆除模块"
	button_skin(refs.demolish,"danger" if removing else "ghost")
	for n in palette_row.get_children():
		n.hide()
		n.queue_free()
	palette_buttons.clear()
	for index in range(module_page*6,module_page*6+6):
		var id:String=MODULE_ORDER[index]
		var entry:Dictionary=sim.modules[id]
		var b:=ModuleButton.new()
		b.module_id=id; b.module_name=str(entry.name)
		button_skin(b,"teal" if id==module_id else "normal")
		b.setup(id,str(entry.name),80,id==module_id)
		b.footprint="%d×%d · Lv%d"%[entry.w,entry.h,Construction.required(id)]
		b.cost={"parts":entry.cost}
		expand(b); palette_row.add_child(b); palette_buttons[id]=b
		b.pressed.connect(func(): Activity.interact("ui.select_module", {"module":id}, select_module.bind("" if id==module_id else id)))

	refresh_palette_availability()

func refresh_palette_availability() -> void:
	for id in palette_buttons:
		var card=palette_buttons[id]
		var builder:int=sim.best_builder(id)
		card.disabled=builder<0
		if builder<0:card.tooltip_text="目前没有可接单的合格施工员"
		else:
			var level:=Construction.level(sim.state.crew[builder],builder)
			card.tooltip_text="需建造 Lv%d · 工程队施工 %.1f 秒"%[Construction.required(id),Construction.seconds(id,level)]

func next_palette() -> void:
	module_page=1-module_page; update_tray()

func toggle_remove() -> void:
	removing=not removing; module_id=""
	board.set_view(sim,room,module_id,false)
	update_tray(); refresh_play()

func select_module(id:String) -> void:
	removing=false; module_id=id
	board.set_view(sim,room,module_id,false)
	sound.event("tap")
	update_tray(); refresh_play()

func view_room(id:String) -> void:
	if blocking_dialog(): return
	if id!="" and id not in TARGETS: return
	room=id; removing=false; module_id=""
	if room!="": sim.command("inspect",{"room":room})
	module_page=1 if room in ["bridge","med","bunks","cargo"] else 0
	board.set_view(sim,room,"",false)
	action_stamp="!"
	sound.event("enter")
	update_tray(); refresh_play()

func goto_target() -> void:
	var id:=str(sim.state.get("target_room",""))
	if id in TARGETS: view_room(id)

func issue(action:String,payload:Dictionary={}) -> bool:
	var ok:bool=sim.command(action,payload)
	if not ok:
		flash(str(sim.state.get("message","当前无法执行该指令")))
		sound.event("error")
	else: flash_seconds=0
	refresh_play()
	return ok

func flash(msg:String) -> void:
	Activity.event("ui.feedback", {"message":msg})
	flash_message=msg
	flash_seconds=4.0

func place_at(id:String,cell:Vector2i,mod_id:String) -> void:
	var reason:String=sim.can_place(id,mod_id,cell.x,cell.y)
	if reason!="":
		flash(reason); sound.event("error"); refresh_play(); return
	if issue("place",{"room":id,"module":mod_id,"x":cell.x,"y":cell.y}):
		select_module(""); sound.event("build")

func on_cell(id:String,cell:Vector2i,secondary:bool) -> void:
	if removing:
		confirm_remove(id,cell); return
	if module_id!="" and not secondary:
		place_at(id,cell,module_id); return
	var found:Dictionary={}
	for it in sim.state.cabins[id].items:
		var mod:Dictionary=sim.modules[it.id]
		if Rect2i(int(it.x),int(it.y),int(mod.w),int(mod.h)).has_point(cell):
			found=it; break
	if not found.is_empty() and not secondary:
		module_dialog(id,cell,found)


func dispatch(job:String) -> void:
	var success:=issue("work",{"room":room,"job":job})
	if success: sound.event("build")

func module_dialog(id:String,cell:Vector2i,it:Dictionary) -> void:
	var m:Dictionary=sim.modules[it.id]
	var box:=dialog(str(m.name))
	paragraph(box,"%s  ·  占用 %d × %d 格  ·  %s" % [room_name(id),m.w,m.h,"施工中" if it.installing else ("故障" if it.get("broken",false) else "已部署")])
	if it.installing:
		var job:="finish_%d_%d"%[int(it.x),int(it.y)]
		for action in sim.actions_for(id):
			if action.id==job and action.get("enabled",true):
				button(box,"继续安装"+str(m.name),func():close_overlay();dispatch(job),"teal")
				break
		button(box,"取消施工，退回用料",func():close_overlay();issue("cancel_build",{"room":id,"x":it.x,"y":it.y}),"ghost")
		return
	for action in sim.actions_for(id):
		var job:=str(action.id)
		if action.get("enabled",true): button(box,str(action.label),func(): close_overlay(); dispatch(job),"teal")
	button(box,"拆除并回收零件",func(): confirm_remove(id,cell),"ghost")

func confirm_remove(id:String,cell:Vector2i) -> void:
	for it in sim.state.cabins[id].items:
		var m:Dictionary=sim.modules[it.id]
		if Rect2i(int(it.x),int(it.y),int(m.w),int(m.h)).has_point(cell):
			var box:=dialog("拆除"+str(m.name))
			paragraph(box,"船员需要 10 秒拆除设备，完成后回收 %d 个零件。房间功能会随设备变化。" % ceili(float(m.cost)/2))
			button(box,"确认拆除",func(): close_overlay(); issue("remove",{"room":id,"x":cell.x,"y":cell.y}); select_module(""),"danger")
			return
	flash("这个位置没有可拆除的模块。"); refresh_play()

func door_dialog() -> void:
	var box:=dialog(room_name(room)+" · 舱门")
	var open:bool=sim.state.cabins[room].door
	paragraph(box,"舱门开启时，船员可以通行，氧气与走廊交换。关闭舱门可以隔离泄漏。")
	button(box,"关闭舱门" if open else "打开舱门",func(): close_overlay();issue("door",{"room":room}),"teal")

func dialog(title:String, width:int=460) -> VBoxContainer:
	if is_instance_valid(desk) and desk.accepts(title):
		if blocking_dialog():close_overlay()
		return desk.open_window(title,width)
	if blocking_dialog():close_overlay()
	overlay=PanelContainer.new()
	overlay.set_meta("dialog_title",title)
	overlay.z_index=12
	overlay.mouse_filter=Control.MOUSE_FILTER_STOP
	overlay.add_theme_stylebox_override("panel",style(Color("#061017de"),Color.TRANSPARENT,0))
	add_child(overlay); overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center:=CenterContainer.new()
	center.mouse_filter=Control.MOUSE_FILTER_STOP
	overlay.add_child(center)
	var box_panel:=panel(center,Color("#1b2b31"),Color("#55716b"),22,19)
	box_panel.custom_minimum_size.x=width
	var box:=stack(box_panel,11)
	var head:=row(box,8)
	icon(head,"star",18,GOLD)
	label(head,title,23,PAPER); spring(head)
	button(head,"关闭",close_overlay,"ghost",34)
	divider(box)
	return box

func blocking_dialog() -> bool:
	return is_instance_valid(overlay) and (not is_instance_valid(desk) or not desk.owns(overlay))

func dismiss_tool(id:String) -> void:
	if is_instance_valid(desk) and desk.windows.has(id):
		desk.close_window(desk.windows[id])
	else:close_overlay()

func close_overlay() -> void:
	if is_instance_valid(desk) and desk.owns(overlay):
		desk.close_window(overlay)
		return
	if is_instance_valid(overlay):
		overlay.hide()
		overlay.queue_free()
	overlay=desk.top_window() if is_instance_valid(desk) else null

func show_pause_menu() -> void:
	var box:=dialog("航程菜单")
	paragraph(box,"查看菜单期间，飞船模拟已暂停。",15)
	button(box,"回到甲板",close_overlay,"gold")
	if not sim.downed_crew().is_empty():button(box,"船员求救",show_rescue,"danger")
	button(box,"设置",show_settings)
	button(box,"本阶段重新开始",confirm_retry,"ghost")
	button(box,"保存并返回标题",func(): persist(); show_menu(),"ghost")

func confirm_retry() -> void:
	var box:=dialog("重新开始当前阶段")
	paragraph(box,"将恢复到本阶段开头。阶段开始后的指令和布局会被重置。")
	button(box,"恢复阶段进度",retry,"gold")

func retry() -> void:
	if sim.retry_stage():
		module_id=""; removing=false; room=""
		last_stage=int(sim.state.stage); flash_seconds=0
		show_play()
	else:
		var box:=dialog("无法恢复此阶段")
		paragraph(box,"还没有可读取的阶段记录。可以开始一段新的航程。")
		button(box,"开始新航程",new_game,"gold")

func pending_rescue() -> bool:
	if blocking_dialog() or sim.state.status!="running":return false
	for who in sim.state.crew:
		if who.hp<=0 and not who.get("rescue_seen",false):return true
	return false

func show_rescue() -> void:
	sim.Rescue.show(self)

func show_crew() -> void:
	var box:=dialog("舰务任务",552)
	var grid:=GridContainer.new()
	grid.columns=2
	grid.add_theme_constant_override("h_separation",8)
	grid.add_theme_constant_override("v_separation",6)
	box.add_child(grid)
	for key in Duties.DIRECTIONS:
		var direction:String=key
		var info:Dictionary=Duties.DIRECTIONS[key]
		var choice:=button(grid,info.name,func():
			issue("duty",{"id":direction})
			persist()
			show_crew(),"teal" if sim.state.duty==key else "ghost",37)
		expand(choice)
		choice.set_meta("ship_duty",key)
		choice.tooltip_text=info.chapter_hint
	paragraph(box,Duties.DIRECTIONS[sim.state.duty].chapter_hint,15,MINT)
	divider(box)
	for i in sim.state.crew.size():
		var person:Dictionary=sim.state.crew[i]
		var line:=row(box,8)
		icon(line,"",31,CREW_COLORS[i],i)
		label(line,str(person.name)+" · "+str(person.role),15,PAPER)
		spring(line)
		var status:=label(line,task_description(person),14,DIM)
		status.set_meta("crew_status_index",i)
	if not sim.downed_crew().is_empty():button(box,"组织应急救援",show_rescue,"gold")

func show_power() -> void:
	var box:=dialog("全船配电盘")
	paragraph(box,"拖动滑块调节线路供电。过载时优先保障生命维持，其次是生活设施，最后是推进。",15)
	for key in BUS_NAMES:
		var h:=row(box,8)
		var name_label:=label(h,BUS_NAMES[key],16,PAPER); name_label.custom_minimum_size.x=76
		var minus:=button(h,"−",func(): issue("bus",{"bus":key,"value":maxi(0,int(sim.state.buses[key])-10)}); show_power(),"ghost",36)
		minus.custom_minimum_size.x=36
		var slider:=HSlider.new()
		slider.set_meta("bus_id",key)
		slider.min_value=0; slider.max_value=100; slider.step=1
		slider.value=sim.state.buses[key]; expand(slider); slider.size_flags_vertical=Control.SIZE_SHRINK_CENTER
		h.add_child(slider)
		var value:=label(h,"%d%%" % int(slider.value),15,MINT,true); value.custom_minimum_size.x=42
		slider.value_changed.connect(func(v): issue("bus",{"bus":key,"value":roundi(v)}); value.text="%d%%" % roundi(v))
		button(h,"+",func(): issue("bus",{"bus":key,"value":mini(100,int(sim.state.buses[key])+10)}); show_power(),"ghost",36)
	button(box,"回到甲板",close_overlay,"teal")

func show_log() -> void:
	var box:=dialog("航行日志",570)
	var scroll:=ScrollContainer.new(); scroll.custom_minimum_size.y=252
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	var list:=stack(scroll,8); expand(list)
	var events:Array=sim.state.get("log",[]).duplicate()
	events.reverse()
	for entry in events: paragraph(list,str(entry),16,DIM)
	if events.is_empty(): paragraph(list,"船载终端已启动。")
	button(box,"返回甲板",close_overlay,"teal")

func show_settings() -> void:
	var box:=dialog("设置")
	var audio_row:=row(box,8)
	expand(label(audio_row,"游戏声音",17,PAPER))
	button(audio_row,"开启" if sound.enabled else "关闭",func():
		sound.enabled=not sound.enabled; config.set_value("audio","enabled",sound.enabled); save_settings(); show_settings(),"teal" if sound.enabled else "ghost")
	var music_row:=row(box,8)
	expand(label(music_row,"舱内音乐",17,PAPER))
	button(music_row,"开启" if sound.music else "关闭",func():
		sound.music=not sound.music; config.set_value("audio","music",sound.music); save_settings(); show_settings(),"teal" if sound.music else "ghost")
	if OS.get_name()!="Android":
		var screen:=row(box,8); expand(label(screen,"全屏显示",17,PAPER))
		button(screen,"开启" if fullscreen else "关闭",func():
			fullscreen=not fullscreen; get_window().mode=Window.MODE_FULLSCREEN if fullscreen else Window.MODE_WINDOWED
			config.set_value("screen","fullscreen",fullscreen); save_settings(); show_settings(),"teal" if fullscreen else "ghost")
	var scale_row:=row(box,7); expand(label(scale_row,"界面缩放",17,PAPER))
	for v in [0.8,1.0,1.2]:
		button(scale_row,"%.1f×" % v,func():
			config.set_value("screen","scale",v); save_settings(); apply_ui_scale(); show_settings(),"teal" if is_equal_approx(float(config.get_value("screen","scale",1.0)),v) else "ghost",36)
	divider(box)
	paragraph(box,"选择任务目标，让船员自行分工。在甲板选设备后点击格子安排施工。拖动标题栏移动面板，Esc 关闭当前窗口，空格暂停，1–3 调速。",14,DIM)

func save_settings() -> void:
	config.save("user://settings.cfg")

func show_launch() -> void:
	var base:=reset_page("launch")
	launch_time=0.0
	sky.menu=false
	sound.event("won")
	var top:=header(base,"启动主引擎"); spring(top); label(top,"推进总线已接通",16,MINT)
	divider(base)
	var flight:=Control.new(); expand(flight,true); flight.clip_contents=true; base.add_child(flight); refs.flight=flight
	board=Board.new(); flight.add_child(board)
	board.size=Vector2(minf(780.0,size.x*0.65),310)
	board.mouse_filter=Control.MOUSE_FILTER_IGNORE
	board.set_view(sim,"","",false)
	board.set_selection(-1)
	board.position=Vector2((size.x-board.size.x)*0.5,130)
	var line:=row(base,9)
	icon(line,"star",22,GOLD);label(line,"老 K",16,GOLD);label(line,"主引擎点火。船员就位，准备跃出碎石带。",17,PAPER)
	spring(line);button(line,"查看航程记录",show_ending,"ghost",40)

func show_ending() -> void:
	var won:bool=sim.state.status=="won"
	var base:=reset_page("ending")
	if not won: sound.event("lost")
	var h:=header(base,"航程记录"); spring(h); label(h,"序章  /  修好飞船",15,DIM)
	divider(base); spring(base,true)
	var center:=CenterContainer.new(); base.add_child(center)
	var card:=panel(center,Color("#15272df2"),MINT.darkened(0.35) if won else RED.darkened(0.45),30,22)
	card.custom_minimum_size.x=650
	var box:=stack(card,12)
	var heading:=row(box,10)
	icon(heading,"star" if won else "target",32,GOLD if won else RED)
	label(heading,"起飞成功" if won else "航程中断",42,PAPER)
	paragraph(box,"舷窗里的星光拉成一条线。老 K 报告，全员已脱离这片星域。" if won else str(sim.state.get("message","检查氧气和船员的生命状态，从阶段开头重新指挥。")),17,DIM)
	divider(box)
	var results:=row(box,8)
	var injuries:=int(sim.state.get("injuries",0))
	var rating:=str(sim.state.get("grade","—"))
	for fact in [["航程用时",clock_text(sim.state.elapsed)],["受伤次数",str(injuries)],["航程评级",rating if won else "—"]]:
		var cell:=panel(results,DARK,LINE,13,6); expand(cell)
		var v:=stack(cell,2); label(v,fact[0],14,DIM); label(v,fact[1],24,GOLD,true)
	var actions:=row(box,8)
	if won: expand(button(actions,"进入船坞教学   ›",func():start_voyage(false),"gold",44))
	else: expand(button(actions,"从本阶段重试",retry,"gold",44))
	expand(button(actions,"回到标题",show_menu,"ghost",44))
	if won:
		button(box,"保存航程纪念图",save_flight_image,"teal",39)
	spring(base,true); divider(base)

func save_flight_image() -> void:
	await RenderingServer.frame_post_draw
	completion_shot=get_viewport().get_texture().get_image()
	if completion_shot==null: return
	var picker:=FileDialog.new()
	picker.title="保存航程纪念图"
	picker.file_mode=FileDialog.FILE_MODE_SAVE_FILE
	picker.access=FileDialog.ACCESS_FILESYSTEM
	picker.use_native_dialog=true
	picker.filters=PackedStringArray(["*.png ; PNG 图片"])
	var photos:=OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)
	if DirAccess.dir_exists_absolute(photos): picker.current_dir=photos
	picker.current_file="StarDrifter-%s.png" % Time.get_date_string_from_system()
	add_child(picker)
	picker.file_selected.connect(func(path):
		var result:=completion_shot.save_png(path)
		picker.queue_free()
		var box:=dialog("航程纪念图")
		paragraph(box,"图片已保存。" if result==OK else "这个位置无法写入。请关闭后重新选择保存位置。"))
	picker.canceled.connect(func(): picker.queue_free())
	picker.popup_centered_ratio(0.75)
