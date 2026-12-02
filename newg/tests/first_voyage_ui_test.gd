extends SceneTree
## Run with tools/check-first-voyage.ps1. Every game action goes through the UI.

var game
var voyage
var taps:=0
var checks:=0

func _initialize() -> void:call_deferred("play")

func frames(count:int) -> void:
	for n in count:await process_frame

func expect(ok:bool,description:String) -> bool:
	checks+=1
	if not ok:
		printerr("FAIL ",description)
		quit(1)
	return ok

func settle(predicate:Callable) -> bool:
	for n in 3000:
		if predicate.call():return true
		await process_frame
	return expect(false,"timed out waiting for simulation")

func tap(point:Vector2) -> void:
	var motion:=InputEventMouseMotion.new()
	motion.position=point;motion.global_position=point
	root.push_input(motion,true)
	await frames(1)
	for down in [true,false]:
		var event:=InputEventMouseButton.new()
		event.button_index=MOUSE_BUTTON_LEFT;event.position=point;event.global_position=point;event.pressed=down
		root.push_input(event,true);await frames(2)
	taps+=1

func press(prefix:String,meta:String="",value:Variant=null) -> bool:
	var scope:Node=game.overlay if is_instance_valid(game.overlay) and game.overlay.is_visible_in_tree() else game.page
	for button in scope.find_children("*","Button",true,false):
		if button.disabled or not button.is_visible_in_tree() or button.is_queued_for_deletion():continue
		if meta!="":
			if not button.has_meta(meta) or button.get_meta(meta)!=value:continue
		elif not button.text.begins_with(prefix):continue
		var parent:Node=button.get_parent()
		while parent:
			if parent is ScrollContainer:parent.ensure_control_visible(button)
			parent=parent.get_parent()
		await frames(2)
		if not is_instance_valid(button):return expect(false,"control disappeared while opening: "+prefix+" "+meta)
		await tap(button.get_global_rect().get_center())
		return true
	return expect(false,"missing available button: "+prefix+" "+meta+" "+str(value))

func refit_button() -> bool:return await press("","refit_action","field_pack")

# Keep the old charter, route and controls under regression through the real Continue entry.
func continue_014(seed_value:int=3188) -> bool:
	var profile:=OS.get_environment("STAR_DRIFTER_QA_PROFILE").replace("\\","/").trim_suffix("/")
	if not expect(seed_value==3188 and not profile.is_empty() and OS.get_user_data_dir().begins_with(profile+"/"),"isolated legacy seed 3188"):return false
	var source:=ProjectSettings.globalize_path("res://").path_join("../qa/fixtures/0.14.0/pristine-start.json").simplify_path()
	if not expect(DirAccess.copy_absolute(source,OS.get_user_data_dir().path_join("sandbox.json"))==OK,"copy archived 0.14.0 opening"):return false
	game.show_menu()
	await frames(4)
	if not await press("继续沙盒"):return false
	voyage=game.voyage
	return true

func begin_seeded_sandbox(seed_value:int) -> bool:
	var isolated:=OS.get_environment("STAR_DRIFTER_QA_PROFILE").replace(char(92),"/").trim_suffix("/")
	if isolated=="" or not OS.get_user_data_dir().replace(char(92),"/").begins_with(isolated+"/"):
		printerr("Use the isolated first-voyage runner.");quit(2);return false
	root.size=Vector2i(1280,720)
	game=load("res://main.tscn").instantiate();root.add_child(game);await frames(5)
	game.sound.enabled=false;game.sound.music=false
	return await continue_014(seed_value)

func play() -> void:
	if not await begin_seeded_sandbox(3188):return
	var deck_bounds:Rect2=voyage.board.get_global_rect()
	if not await press("","panel_shortcut","crew"):return
	if not expect(not game.blocking_dialog() and voyage.board.get_global_rect()==deck_bounds,"opening a floating task panel preserves deck size"):return
	if not await press("","ship_duty","engineering"):return
	if not expect(voyage.model.data.duty=="engineering","engineering focus requested by the captain"):return
	if not await press("关闭") or not await press("挑选远航改装"):return
	if not await refit_button() or not await refit_button():return
	if not expect(voyage.port_selection=="moon" and voyage.route.data.port=="dock","tracked iron source with no fuel spent"):return
	# Preview a non-neighbour, then return to the objective through the HUD.
	await tap(voyage.chart.get_global_transform_with_canvas()*voyage.chart.plot("relay"))
	if not expect(voyage.chart.course.size()>2 and voyage.chart.course.back()=="relay","off-route destination displays intervening stops"):return
	if not await press("","refit_board",true) or not await refit_button():return
	if not await press("跃迁至") or not await settle(func():return voyage.route.data.dest==""):return
	if not await press("派遣登陆队") or not await press("","launch_goal","gather"):return
	var party_size:int=voyage.route.data.team.size()
	var charge:int=voyage.route.field_capacity()
	if not expect(party_size>=2 and voyage.route.data.mission.active,"gather objective automatically forms and dispatches a party"):return
	if not await press("菜单") or not await press("保存并返回标题") or not await press("继续沙盒"):return
	voyage=game.voyage
	if not expect(voyage.route.data.mission.active and voyage.model.data.duty=="engineering","landing mission and ship priorities restored mid-trip"):return
	if not await settle(func():return voyage.route.data.cargo.ore>=4):return
	var ore:int=voyage.route.data.cargo.ore
	if not expect(voyage.model.data.materials.ore==0,"samples wait on the lander"):return
	if not await settle(func():return not voyage.route.data.landed):return
	if not expect(int(voyage.model.data.materials.ore)==ore,"mission completion recalls the team and settles cargo once"):return
	if not await press("标记返坞航线") or not await press("跃迁至") or not await settle(func():return voyage.route.data.dest==""):return
	if not await press("校准公共船坞") or not await press("停靠星际船坞"):return
	if not await press("","refit_board",true) or not await refit_button():return
	if not expect(voyage.route.data.refits.installed.has("field_pack") and int(voyage.model.data.materials.ore)==ore-4,"displayed price charged for installed equipment"):return
	if not await press("关闭") or not await press("菜单") or not await press("保存并返回标题") or not await press("继续沙盒"):return
	voyage=game.voyage
	if not await press("在星图标记勘探卫星") or not await press("跃迁至") or not await settle(func():return voyage.route.data.dest==""):return
	if not await press("派遣登陆队") or not await press("","launch_goal","standby"):return
	if not expect(voyage.route.data.team.size()==party_size and voyage.route.data.charge==charge+2 and int(voyage.model.data.materials.ore)==ore-4,"same team gains two usable battery units after reload"):return
	print("PASS first voyage | seed 3188 | ",taps," pointer actions | ",checks," assertions | ore ",ore," -> ",ore-4," | ",party_size," crew | lander ",charge," -> ",charge+2)
	quit()
