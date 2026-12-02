extends "res://tests/first_voyage_ui_test.gd"
## Use the shared isolated runner with -All. Exercise real HUD, mouse and touch events.

func page_button(prefix:String) -> bool:
	for button in game.page.find_children("*","Button",true,false):
		if button.is_visible_in_tree() and not button.disabled and button.text.begins_with(prefix):
			await tap(button.get_global_rect().get_center())
			return true
	return expect(false,"missing HUD action "+prefix)

func key(code:int) -> void:
	for down in [true,false]:
		var event:=InputEventKey.new()
		event.keycode=code
		event.pressed=down
		root.push_input(event,true)
		await frames(2)

func grip(w:Control) -> Vector2:
	for c in w.find_children("*","Control",true,false):
		if c.has_meta("panel_grip"):return c.get_global_rect().get_center()
	return Vector2.ZERO

func drag(start:Vector2,finish:Vector2,touch:bool) -> void:
	for phase in 3:
		var event:InputEvent
		if touch:
			if phase==1:
				event=InputEventScreenDrag.new()
			else:
				event=InputEventScreenTouch.new()
				event.pressed=phase==0
			event.index=1
		else:
			if phase==1:
				event=InputEventMouseMotion.new()
				event.button_mask=MOUSE_BUTTON_MASK_LEFT
			else:
				event=InputEventMouseButton.new()
				event.button_index=MOUSE_BUTTON_LEFT
				event.pressed=phase==0
			event.global_position=start if phase==0 else finish
		event.position=start if phase==0 else finish
		root.push_input(event,true)
		await frames(2)

func play() -> void:
	var profile:=OS.get_environment("STAR_DRIFTER_QA_PROFILE").replace(char(92),"/").trim_suffix("/")
	if profile=="" or not OS.get_user_data_dir().replace(char(92),"/").begins_with(profile+"/"):
		printerr("Use the isolated regression runner.");quit(2);return
	root.size=Vector2i(1280,720)
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	game.sound.enabled=false
	game.sound.music=false
	await frames(4)
	game.config.set_value("deck_console","open",true)
	game.config.set_value("deck_console","docked",["cargo","log"])
	game.config.set_value("deck_console","open_docks",["log"])
	game.config.set_value("deck_console","positions",{"log":Vector2(0.22,0.32)})
	if not await continue_014():return
	voyage=game.voyage
	var scale_before:float=voyage.board.zoom
	var rect_before:Rect2=voyage.board.get_global_rect()
	if not expect(game.desk.windows.is_empty() and not game.page.find_child("DeskHandle",true,false),"clean HUD with old dock settings"):return
	if not await page_button("航行日志"):return
	var window:PanelContainer=game.desk.windows.get("log")
	if not expect(is_instance_valid(window) and not game.blocking_dialog(),"direct nonmodal tool"):return
	var position_before:=window.position
	var elapsed:float=voyage.model.data.elapsed
	await frames(30)
	if not expect(voyage.model.data.elapsed>elapsed and game.desk.positions.log==Vector2(0.22,0.32),"old floating position and live simulation"):return
	await key(KEY_F2)
	if not expect(rect_before==voyage.board.get_global_rect() and is_equal_approx(scale_before,voyage.board.zoom),"F2 and tool leave deck view unchanged"):return
	await drag(grip(window),Vector2(40,700),false)
	if not expect(window.position.distance_to(position_before)>30 and game.desk.layer.get_global_rect().encloses(window.get_global_rect()),"mouse drag clamps the whole panel"):return
	var after_mouse:=window.position
	await drag(grip(window),grip(window)+Vector2(90,-85),true)
	if not expect(window.position.distance_to(after_mouse)>35,"touch title drag moves window"):return
	var last_position:=window.position
	if not await page_button("星区航图"):return
	if not expect(voyage.tab=="map" and game.desk.windows.get("log")==window and window.position.distance_to(last_position)<3,"manual tab change retains floating view"):return
	if not await page_button("材料货舱"):return
	if not expect(game.overlay==game.desk.windows.get("cargo") and game.desk.windows.size()==2,"two panels coexist"):return
	await key(KEY_ESCAPE)
	if not expect(game.overlay==window and game.desk.windows.size()==1,"escape closes only the front panel"):return
	if not await press("关闭") or not await page_button("航行日志"):return
	window=game.desk.windows.log
	if not expect(window.position.distance_to(last_position)<3,"reopening remembers drag position"):return
	root.size=Vector2i(896,504)
	await frames(8)
	if not expect(game.desk.layer.get_global_rect().encloses(window.get_global_rect()),"window remains reachable after shrinking the screen"):return
	root.size=Vector2i(1280,720)
	await frames(8)
	if not await page_button("菜单") or not await press("保存并返回标题") or not await press("继续沙盒"):return
	if not expect(game.desk.windows.is_empty(),"save reload releases old panel lifetimes"):return
	voyage=game.voyage
	await tap(voyage.chart.get_global_transform_with_canvas()*voyage.chart.plot("moon"))
	if not await press("跃迁至"):return
	# Open at the exact arrival notification, before the regular HUD sees the new port.
	voyage.route.bulletin.connect(func(_line):voyage.landing_dialog(),CONNECT_ONE_SHOT)
	if not await settle(func():return voyage.route.data.dest==""):return
	await frames(20)
	if not expect(game.overlay!=null and game.desk.windows.get("landing")==game.overlay,"a newly opened arrival panel survives the next HUD refresh"):return
	print("PASS floating panels | ",checks," assertions | legacy, mouse, touch, viewport, tabs, save/reload, arrival")
	quit()
