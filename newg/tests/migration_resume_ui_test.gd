extends "res://tests/first_voyage_ui_test.gd"
## An isolated user slot exercises the same load, save, backup and main-menu entry as an old installation.

const MANIFEST := "res://../qa/fixtures/0.14.0/manifest.json"
var evidence:Array=[]

func play() -> void:
	var profile:=OS.get_environment("STAR_DRIFTER_QA_PROFILE").replace("\\","/").trim_suffix("/")
	if not expect(not profile.is_empty() and OS.get_user_data_dir().replace("\\","/").begins_with(profile+"/"),"a separate QA profile is required"):return
	if not expect(not FileAccess.file_exists("user://sandbox.json") and not FileAccess.file_exists("user://sandbox.json.bak"),"use an empty isolated test slot"):return
	var manifest_path:=ProjectSettings.globalize_path(MANIFEST).simplify_path()
	var manifest:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	root.size=Vector2i(1280,720)
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	# Drive the normal game clock explicitly, so the resumed frame can be compared before any elapsed time.
	game.set_process(false)
	await frames(3)
	for entry in manifest.fixtures:
		if not await exercise_fixture(entry,manifest_path.get_base_dir()):return
	var result_path:="user://migration-results.json"
	var report:=FileAccess.open(result_path,FileAccess.WRITE)
	if not expect(report!=null,"write migration evidence"):return
	report.store_string(JSON.stringify({"fixtures":evidence,"checks":checks,"pointer_clicks":taps},"  "))
	report.close()
	print("PASS 0.14 menu migrations | %d/6 fixtures | %d manifest and gameplay checks | %d pointer actions | %s"%[evidence.size(),checks,taps,ProjectSettings.globalize_path(result_path)])
	quit()

func continue_from_title() -> bool:
	game.show_menu()
	await frames(4)
	if not await press("继续沙盒"):return false
	voyage=game.voyage
	return expect(game.mode=="voyage" and not voyage.route.is_ship_start(),"continue opens the archived expedition rules")

func pointer(document:Variant,path:String) -> Variant:
	var cursor:Variant=document
	for key in path.trim_prefix("/").split("/"):
		if cursor is Array:cursor=cursor[int(key)]
		elif cursor is Dictionary and cursor.has(key):cursor=cursor[key]
		else:return null
	return cursor

func same(left:Variant,right:Variant) -> bool:
	if left is float or left is int:
		return (right is int or right is float) and is_equal_approx(float(left),float(right))
	if left is Array:
		if not right is Array or left.size()!=right.size():return false
		for i in left.size():
			if not same(left[i],right[i]):return false
		return true
	if left is Dictionary:
		if not right is Dictionary or left.size()!=right.size():return false
		for key in left:
			if not right.has(key) or not same(left[key],right[key]):return false
		return true
	return left==right

func snapshot() -> Dictionary:
	var s:Dictionary=voyage.model.data
	var r:Dictionary=voyage.route.data
	var patients:Array=[]
	for c in s.crew:patients.append({"name":c.name,"care":c.get("care",{}),"xp":c.get("build_xp",0)})
	var buildings:Array=[]
	for m in s.modules:buildings.append({"id":m.id,"uid":m.uid,"site":m.get("site",{})})
	return {"sector":r.sector,"port":r.port,"dest":r.dest,"flight":r.flight,"jumps":r.jumps,"landed":r.landed,"crew":patients,
		"team":r.team,"last_team":r.last_team,"cargo":r.cargo,"last_haul":r.last_haul,"sealed":r.freight,"guide":r.freight_coach,
		"operations":r.operations,"modules":buildings,"materials":s.materials,"parts":s.parts,"fuel":s.fuel}.duplicate(true)

func exercise_fixture(entry:Dictionary,fixture_dir:String) -> bool:
	var fixture_id:String=entry.id
	var original:=fixture_dir.path_join(entry.file)
	var slot:=OS.get_user_data_dir().path_join(entry.slot)
	if not expect(FileAccess.get_sha256(original)==entry.sha256 and DirAccess.copy_absolute(original,slot)==OK,"unchanged input copied: "+fixture_id):return false
	if not await continue_from_title():return false
	var runtime:={"version":game.sim.state.version,"expedition":voyage.route.data,"voyage":voyage.model.data}
	for key in entry.checks:
		if not expect(same(pointer(runtime,key),entry.checks[key]),"%s preserved %s"%[fixture_id,key]):return false
	if not continue_fixture(fixture_id):return false
	var settled:=snapshot()
	for cycle in 2:
		if not expect(voyage.store(),"persist "+fixture_id):return false
		if not await continue_from_title():return false
		if not expect(same(snapshot(),settled),"%s survives reload %d with no duplicate settlement"%[fixture_id,cycle+1]):return false
	var archive:=OS.get_user_data_dir().path_join("migration-"+fixture_id)
	if not expect(DirAccess.make_dir_recursive_absolute(archive)==OK,"create result directory"):return false
	# Keep both save generations and leave the next fixture with a completely empty slot.
	for suffix in ["",".bak"]:
		if FileAccess.file_exists(slot+suffix):
			if not expect(DirAccess.rename_absolute(slot+suffix,archive.path_join(str(entry.slot)+suffix))==OK,"archive working copy"):return false
	evidence.append({"id":fixture_id,"input_sha256":entry.sha256,"input_fields":entry.checks,"post_reload":settled,"reloaded":2,
		"save_sha256":FileAccess.get_sha256(archive.path_join(entry.slot))})
	print("PASS archived slot ",fixture_id," | ",entry.checks.size()," original fields | two reloads")
	return true

func advance_until(ready:Callable) -> bool:
	for frame in 2400:
		if ready.call():return true
		voyage.advance(0.1)
	return expect(false,"simulation failed to reach the expected state")

func fly(to:String) -> bool:
	voyage.route_action("jump",{"to":to})
	return expect(voyage.route.data.dest==to,"depart to "+to) and advance_until(func():return voyage.route.data.port==to and voyage.route.data.dest=="")

func continue_fixture(fixture_id:String) -> bool:
	var r:Dictionary=voyage.route.data
	var s:Dictionary=voyage.model.data
	match fixture_id:
		"pristine-start":
			voyage.route_action("accept_bulk")
			return expect(r.freight.get("material")=="ore" and voyage.route.freight_destination()=="wreck" and voyage.route.freight_size()==32,"sign an old first contract at the original harbour")
		"freight-complete":
			voyage.route_action("deliver_bulk")
			if not fly("dock"):return false
			voyage.route_action("accept_bulk")
			return expect(r.operations.bulk_completed and r.freight.is_empty() and r.freight_coach=="off" and s.materials.ore==1 and s.parts==60,"completed contract stays closed at both the destination and signing port")
		"flight-prepaid":
			if not advance_until(func():return r.port=="moon" and r.dest==""):return false
			return expect(r.jumps==1 and r.visited.has("moon") and s.fuel==93 and r.freight.aboard==2 and s.materials.ore==3,"complete the prepaid leg with separate sealed and loose stock")
		"surface-escort":
			if not advance_until(func():return not r.landed):return false
			return expect(s.away_team.is_empty() and r.last_team[2].rescuer==1 and s.crew[2].has("care") and s.crew[2].care.case_id=="2-1" and s.materials.ore==9 and r.cargo.ore==0,"once-only unloading and admission after the existing escort reaches the boat")
		"care-and-sealed-cargo":
			if not expect(voyage.route.Team.auto_prepare(s).get("team",[]).size()==2,"two deployable crew while the rescued crewmate is in care"):return false
			if not fly("planet") or not fly("wreck"):return false
			var parts:int=s.parts
			voyage.route_action("deliver_bulk")
			voyage.route_action("deliver_bulk")
			if not expect(r.freight.delivered==9 and r.freight.aboard==0 and s.materials.ore==0 and s.parts==parts+9,"only the first signed receipt credits nine parts"):return false
			if not advance_until(func():return not s.crew[2].has("care")):return false
			return expect(voyage.route.Team.auto_prepare(s).get("team",[]).size()==3,"the same recovering crewmate returns to the dispatch pool")
		"active-construction":
			if not expect(voyage.apply_model("pause") and not s.paused,"explicitly resume the paid construction"):return false
			if not advance_until(func():return not voyage.model.item_at(2,0).has("site")):return false
			return expect(voyage.model.item_at(2,0).uid==15 and 15 in voyage.model.room_at(2,0).modules and s.parts==15 and s.crew[0].build_xp==7,"one finished cargo rack, one XP increment and no second charge")
	return expect(false,"unknown fixture "+fixture_id)
