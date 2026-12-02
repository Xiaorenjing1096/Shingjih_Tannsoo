extends SceneTree
## Standalone so the same pointer sequence can be replayed against the embedded Windows package.

var game
var voyage
var checks := 0
var clicks := 0
var shots := ""

func _initialize() -> void:
	call_deferred("play")

func frames(count: int) -> void:
	for frame in count: await process_frame

func expect(condition: bool, description: String) -> bool:
	checks += 1
	if not condition:
		printerr("FAIL ", description)
		quit(1)
	return condition

func control(key: String, value: Variant = null, prefix := "") -> Button:
	for b: Button in game.find_children("*", "Button", true, false):
		if not b.is_visible_in_tree() or b.is_queued_for_deletion(): continue
		if key != "" and (not b.has_meta(key) or (value != null and b.get_meta(key) != value)): continue
		if prefix != "" and not b.text.begins_with(prefix): continue
		return b
	return null

func move(point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion, true)
	await frames(3)

func click(key: String, value: Variant = null, prefix := "") -> bool:
	var b:Button=null
	for attempt in 3:
		b=control(key,value,prefix)
		if b!=null and not b.disabled:break
		await frames(1)
	if not expect(b != null and not b.disabled, "available control %s %s %s after %d checks" % [key,value,prefix,checks]): return false
	var parent: Node = b.get_parent()
	while parent:
		if parent is ScrollContainer: parent.ensure_control_visible(b)
		parent = parent.get_parent()
	await frames(2)
	if not is_instance_valid(b):
		b=control(key,value,prefix)
		if not expect(b!=null and not b.disabled,"control remained available %s"%key):return false
	var point := b.get_global_rect().get_center()
	await tap(point)
	return true

func pause_click(tag: String) -> bool:
	var b := control("terminal_pause")
	if b == null:
		printerr("PAUSE CONTROL MISSING: ",tag)
		return false
	if b.disabled:
		printerr("PAUSE CONTROL DISABLED: ",tag)
		return false
	await tap(b.get_global_rect().get_center())
	return true

func tap(point: Vector2) -> void:
	await move(point)
	for down in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.position = point
		mouse.global_position = point
		mouse.pressed = down
		root.push_input(mouse, true)
		await frames(3)
	clicks += 1

func finish_opening() -> bool:
	if not expect(game.mode == "story" and game.opening_story != null,"new game opens the story primer"): return false
	for page in 3:
		await capture("00-story-%d"%[page+1])
		if not await click("opening_continue"): return false
	if not expect(game.mode == "voyage" and game.opening_story == null,"story hands control to the ship"): return false
	await frames(8)
	await capture("00-preflight")
	return true

func prepare_blank_systems() -> bool:
	var model=voyage.model
	if not expect(model.data.cells.is_empty() and model.data.modules.is_empty() and model.module_stock_count("bed")==3,"new endless ship starts with an empty hull and three stocked beds"): return false
	if not expect(int(model.data.parts)==120,"assembly grant funds a small starter ship"): return false
	if not expect(model.command("hull",{"x":0,"y":0,"w":12,"h":8}),"first deck can begin on an empty grid: "+str(model.data.message)): return false
	for spot in [[1,0],[3,0],[5,0]]:
		if not expect(model.command("install",{"module":"bed","x":spot[0],"y":spot[1],"rot":0}),"stocked bed placed: "+str(model.data.message)): return false
	for spec in [[6,"reactor",0,4],[8,"battery",2,4],[8,"oxygen",4,4],[8,"kitchen",7,4],[9,"rack",11,4],[10,"nav",9,1],[11,"console",0,2]]:
		if not expect(model.command("install",{"module":spec[1],"x":spec[2],"y":spec[3],"rot":0}),"starter device %s placed: %s"%[spec[1],model.data.message]): return false
	if not expect(model.module_stock_count("bed")==0,"three beds consumed their stock rather than extra parts"): return false
	voyage.store()
	voyage.terminal.refresh(true)
	voyage.terminal.readouts()
	await frames(5)
	return true

func capture(label: String) -> void:
	if shots == "": return
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	expect(image != null and image.save_png(shots.path_join(label + ".png")) == OK,"write rendered " + label)

func drag_to(source: Button, target: Button) -> void:
	var start := source.get_global_rect().get_center()
	var finish := target.get_global_rect().get_center()
	await move(start)
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.position = start
	mouse.pressed = true
	root.push_input(mouse,true)
	await frames(30)
	var previous := start
	for index in range(1,9):
		var step := start.lerp(finish,index / 8.0)
		var motion := InputEventMouseMotion.new()
		motion.position = step
		motion.global_position = step
		motion.relative = step - previous
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(motion,true)
		previous = step
		await frames(1)
	mouse.position = finish
	mouse.global_position = finish
	mouse.pressed = false
	root.push_input(mouse,true)
	await frames(6)

func play() -> void:
	var profile := OS.get_environment("STAR_DRIFTER_QA_PROFILE").replace("\\","/").trim_suffix("/")
	if not expect(profile != "" and OS.get_user_data_dir().replace("\\","/").begins_with(profile + "/"), "isolated profile required"): return
	if not expect(not FileAccess.file_exists("user://sandbox.json"), "start without an existing sandbox"): return
	shots = OS.get_environment("STAR_DRIFTER_HUD_SHOTS")
	root.size = Vector2i(896,504) if OS.get_environment("STAR_DRIFTER_HUD_SMALL") == "1" else Vector2i(1280,720)
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await frames(8)
	game.sound.enabled = false
	game.sound.music = false
	if not await click("", null, "无尽探索"): return
	var seed_input: LineEdit = game.overlay.find_children("*","LineEdit",true,false)[0]
	seed_input.text = "3188"
	if not await click("", null, "启航探索"): return
	if not await finish_opening(): return
	voyage = game.voyage
	await frames(10)
	if not expect(voyage.route.data.port == "origin" and voyage.model.data.shipboard_work, "new game begins aboard its own ship"): return
	if not expect(not voyage.model.data.time_started and voyage.model.data.paused and voyage.terminal.page == "prepare","time waits for the captain to inspect and expand the ship"): return
	if not await prepare_blank_systems(): return
	for id in ["parts","fuel","power","oxygen","food"]:
		if not expect(control("terminal_resource",id) != null,"footer " + id): return
	for id in ["tasks","crew","cargo"]:
		if not expect(control("terminal_shortcut",id) != null,"shortcut " + id): return
	if not await click("terminal_resource","oxygen"): return
	if not expect(voyage.terminal.resource_key == "oxygen" and voyage.terminal.tip_label.text.contains("供氧"),"resource display opens current oxygen production and consumption"): return
	if not await click("terminal_resource","oxygen"): return
	var pin := control("deck_issue","low-fuel")
	if not expect(pin != null and control("deck_issue","oxygen-filter") != null,"two problems on the physical deck"): return
	await move(pin.get_global_rect().get_center())
	var tip := control("deck_issue_action","low-fuel")
	if not expect(tip != null, "hover opens an actionable local description"): return
	await capture("01-deck-hover")
	if not await click("deck_issue_action","low-fuel"): return
	if not expect(voyage.terminal.page == "issue" and voyage.terminal.issue_id == "low-fuel","tooltip opens the matching order"): return
	var dispatch := control("issue_dispatch")
	if not expect(dispatch != null and dispatch.disabled,"understaffed assignment explains why it is unavailable"): return
	if not await click("issue_auto"): return
	if not expect(voyage.terminal.chosen.size() == 2, "automatic selection forms a two-person team"): return
	await capture("02-dispatch")
	if not await click("issue_dispatch"): return
	var order: Dictionary = voyage.model.work_order("low-fuel")
	if not expect(order.assigned.size() == 2 and order.state in ["walking","working"],"real work order started"): return
	if not expect(not voyage.model.data.time_started and voyage.model.work_order("low-fuel").remaining == order.remaining,"work stays frozen before first sail"): return
	if not await click("terminal_feature","refit"): return
	if not expect(voyage.model.can_refit_here() and voyage.terminal.page == "refit","shipboard construction library reachable at origin"): return
	await capture("03-shipyard")
	if not await click("terminal_build","hull"): return
	var expansion := Vector2i(12,0)
	if not expect(expansion.x != -999,"connected affordable expansion cell"): return
	var old_area: int = voyage.model.data.cells.size()
	await tap(voyage.board.get_global_transform_with_canvas() * voyage.board._screen((Vector2(expansion) + Vector2(0.5,0.5)) * voyage.board.CELL))
	if not expect(voyage.model.data.cells.size() == old_area + 1 and voyage.model.data.setup.deck_built,"physical deck expanded from construction palette: "+str(voyage.model.data.message)+" at "+str(expansion)): return
	if not await click("preflight_start"): return
	if not expect(voyage.model.data.time_started and not voyage.model.data.paused,"completed preparation starts the clock"): return
	if not expect(voyage.terminal.calendar_label.text.begins_with("世代3000年"),"top-right calendar displays year month day and time"): return
	await capture("03b-clock-running")
	if not await pause_click("after-start"): return
	var remaining: float = voyage.model.work_order("low-fuel").remaining
	await frames(37)
	if not expect(voyage.model.data.paused and is_equal_approx(remaining, voyage.model.work_order("low-fuel").remaining),"pause freezes work"): return
	if not await click("",null,"菜单") or not await click("",null,"保存并返回标题") or not await click("",null,"继续沙盒"): return
	voyage = game.voyage
	await frames(8)
	if not expect(voyage.model.work_order("low-fuel").assigned.size() == 2 and voyage.model.data.reserve_fuel == 25 and voyage.model.data.time_started,"resumed team, reserve and running calendar"): return
	if voyage.model.data.paused:
		voyage.model.data.paused=false
		voyage.terminal.readouts()
	for frame in 1800:
		voyage.model.step_game_time(1.0/60.0)
		if voyage.model.work_order("low-fuel").state == "done": break
	await frames(20)
	var transfer:Dictionary=voyage.model.work_order("low-fuel")
	if not expect(transfer.state == "done" and voyage.model.data.reserve_fuel == 0 and voyage.model.data.fuel > 50, "team completed one real reserve transfer: %s %.1fs paused=%s started=%s elapsed=%.1f jobs %s"%[transfer.state,float(transfer.get("remaining",0.0)),voyage.model.data.paused,voyage.model.data.time_started,float(voyage.model.data.elapsed),str(voyage.model.data.crew.map(func(c):return [c.name,c.job,c.task,roundi(c.x),roundi(c.y),c.path.size()]))]): return
	voyage.show_tab("deck")
	await frames(4)
	if is_instance_valid(voyage.board) and is_instance_valid(voyage.board._issues):voyage.board._issues.sync_orders()
	voyage.terminal.refresh(true)
	voyage.update_readouts()
	if not await pause_click("before-oxygen-filter"): return
	if not await click("terminal_shortcut","tasks") or not await click("issue_open","oxygen-filter"): return
	if not expect(voyage.terminal.issue_id == "oxygen-filter","ship duties and markers open the same order"): return
	var worker := -1
	for candidate in voyage.model.work_order("oxygen-filter").crew:
		if candidate.available: worker = int(candidate.index);break
	if not expect(worker >= 0,"returned crew available for a manual assignment"): return
	if not await click("issue_crew",worker) or not await click("issue_dispatch"): return
	if not expect(voyage.model.work_order("oxygen-filter").assigned == [worker],"manual selection reaches the simulation"): return
	if not await pause_click("before-map"): return
	if not await click("terminal_close") or not await click("terminal_menu") or not await click("terminal_feature","plan"): return
	if not expect(voyage.tab == "map" and voyage.terminal.page == "plan", "directory reaches route planning"): return
	if not await pause_click("before-route"): return
	if not await click("terminal_shortcut","tasks") or not await click("freight_action","accept_bulk"): return
	var accepted: Dictionary = voyage.route.data.get("freight",{})
	if not expect(accepted.get("material","") == "silica","accept actual signal contract while in open space: "+str(voyage.route.message)): return
	if not await click("",null,"标记交货点"): return
	if not expect(voyage.port_selection == "planet", "signal locates the receiver on the star map"): return
	if not await click("terminal_feature","plan"): return
	await capture("04-navigation")
	var route_plan:Dictionary=voyage.route.nav_plan("planet",voyage.model.data)
	if not expect(route_plan.reason=="","signal route plan available: "+str(route_plan.reason)): return
	if not await click("sail_course","planet"): return
	if not await pause_click("after-route"): return
	if voyage.model.data.speed == 1 and not await click("",null,"1×"): return
	for frame in 1800:
		if voyage.route.data.dest == "": break
		await process_frame
	if not expect(voyage.route.data.port == "planet","arrived at signal planet"): return
	if not await click("",null,"派遣登陆队") or not await click("launch_goal","freight"): return
	if not expect(voyage.tab == "surface" and voyage.route.data.team.size() >= 1,"freight objective deploys actual team"): return
	for frame in 5400:
		if not voyage.route.data.landed: break
		await process_frame
	await frames(15)
	if not expect(not voyage.route.data.landed and voyage.model.data.materials.silica > 0,"automatic recall delivers silica into the ship"): return
	if is_instance_valid(game.overlay) and game.overlay.is_visible_in_tree():
		var dismiss: Button
		for b: Button in game.overlay.find_children("*","Button",true,false):
			if b.text.begins_with("关闭"): dismiss = b;break
		if dismiss: await tap(dismiss.get_global_rect().get_center())
	if not await click("terminal_shortcut","tasks") or not await click("freight_action","load_bulk"): return
	var packed: int = voyage.route.data.freight.aboard
	var parts_before: int = voyage.model.data.parts
	if not await click("freight_action","deliver_bulk"): return
	if not expect(packed > 0 and voyage.model.data.parts == parts_before + 2 * packed,"receiver signs once and pays actual batch"): return
	await capture("05-delivery")
	if not expect(not voyage.model.data.filter_dirty and voyage.model.data.spare_filters == 0,"filter repair completed while captain managed the voyage"): return
	await drag_to(control("terminal_feature","log"),control("terminal_shortcut","cargo"))
	if not expect(control("terminal_shortcut","log") != null and control("terminal_shortcut","cargo") == null,"dragging a directory item replaces a shortcut"): return
	var saved_calendar: float = float(voyage.model.data.calendar_seconds)
	if not await click("",null,"菜单") or not await click("",null,"保存并返回标题") or not await click("",null,"继续沙盒"): return
	await frames(8)
	if not expect(voyage.model.data.time_started and float(voyage.model.data.calendar_seconds) >= saved_calendar,"running calendar survives save and reload"): return
	print("PASS ship terminal | ", root.size, " | ", clicks," mouse clicks | ",checks," checks | packaged version ",ProjectSettings.get_setting("application/config/version"))
	quit()
