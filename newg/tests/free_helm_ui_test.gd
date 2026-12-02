extends "res://tests/ship_terminal_ui_test.gd"
## Compare two public-menu starts with identical seeds, cargo and crew.

var routes: Array = []

func launch() -> bool:
	if not await click("",null,"无尽探索"):return false
	var seed_box: LineEdit = game.overlay.find_children("*","LineEdit",true,false)[0]
	seed_box.text = "3188"
	if not await click("",null,"启航探索"):return false
	if not await finish_opening():return false
	voyage=game.voyage
	await frames(6)
	if not expect(voyage.model.command("hull",{"x":0,"y":0,"w":10,"h":7}),"empty first deck built for route regression"):return false
	for x in [1,3,5]:
		if not expect(voyage.model.command("install",{"module":"bed","x":x,"y":0,"rot":0}),"stocked bed placed for route regression"):return false
	for spec in [["reactor",1,3],["battery",3,3],["nav",6,2],["console",8,2]]:
		if not expect(voyage.model.command("install",{"module":spec[0],"x":spec[1],"y":spec[2],"rot":0}),"route system %s installed"%spec[0]):return false
	voyage.model.mark_setup("refit_seen")
	voyage.terminal.refresh(true);voyage.terminal.readouts()
	if not await click("preflight_start"):return false
	if not expect(voyage.route.free_enabled(),"fresh start enters the moving, partially surveyed system"):return false
	if not await click("",null,"暂停") or not await click("terminal_shortcut","tasks"):return false
	if not await click("freight_action","accept_bulk") or not await click("",null,"标记交货点"):return false
	return expect(voyage.tab=="map" and voyage.port_selection=="planet","contract points to the live planet")

func chart_pick(token:String) -> void:
	await tap(voyage.chart.get_global_transform_with_canvas()*voyage.chart.plot(token))

func until(check:Callable,message:String) -> bool:
	for n in 3500:
		if check.call():return true
		await process_frame
	return expect(false,message)

func visit(detour:bool) -> bool:
	if not await launch():return false
	var route=voyage.route
	var ship:Dictionary=voyage.model.data
	var origin:Vector2=route.nav_position()
	var estimate:Dictionary=route.nav_plan("planet",ship)
	var starting_fuel:float=ship.fuel
	var initial_fog:int=route.data.nav.explored[route.data.sector].size()
	if not expect(estimate.reason=="" and estimate.outbound>0 and estimate.return_cost>0,"live round trip quote is feasible"):return false
	if not detour:await capture("01-direct-plan")
	if not await click("sail_course","planet"):return false
	if not expect(route.data.nav.mode=="auto" and ship.fuel==starting_fuel,"plotting an automatic course while paused does not charge for distance"):return false
	if not await click("",null,"继续"):return false
	if not detour:
		if not await until(func():
			var recovery:=control("nav_contact_action","0,0/cache")
			return recovery!=null and not recovery.disabled,"reachable salvage shows an enabled recovery action"):return false
		if not await click("",null,"暂停"):return false
		var spare_before:int=ship.parts
		if not await click("nav_contact_action","0,0/cache"):return false
		if not expect(ship.parts==spare_before+4 and route.data.nav.encounters["0,0/cache"]=="recovered","investigate the detected cache through the live panel"):return false
		if not await click("",null,"继续"):return false
		if not await until(func():
			var shield:=control("nav_contact_action","0,0/storm")
			return shield!=null and not shield.disabled,"received storm warning before entering its core"):return false
		if not await click("",null,"暂停"):return false
		var charge:float=ship.power
		if not await click("nav_contact_action","0,0/storm"):return false
		if not expect(is_equal_approx(charge-ship.power,2.0) and route.data.nav.encounters["0,0/storm"]=="shielded","energize shielding from the active warning"):return false
		if not await click("",null,"继续"):return false
	else:
		if not await until(func():return route.data.nav.distance>=0.50,"start leaving original position"):return false
		if not await click("",null,"暂停"):return false
		var lateral:Vector2=origin.direction_to(route.nav_position_of("planet")).orthogonal()
		var turned:=false
		var token:=""
		for offset in [5,6,4,-5,-6]:
			var across:=Vector2i((route.nav_position()+lateral*float(offset)).round()).clamp(Vector2i.ZERO,Vector2i(31,19))
			token="@%d,%d"%[across.x,across.y]
			await chart_pick(token)
			if voyage.port_selection==token:
				turned=true
				break
		if not expect(turned,"empty uncharted grid accepts a new bearing"):return false
		if not await click("nav_control","manual"):return false
		if not expect(route.data.nav.mode=="manual" and route.data.nav.target==token and route.data.nav.auto_target=="planet","override keeps original automatic plan"):return false
		await capture("02-manual-turn")
		if not await click("",null,"继续") or not await click("",null,"我的飞船") or not await click("terminal_shortcut","crew"):return false
		var seen_from_deck:float=route.data.nav.distance
		if not await until(func():return float(route.data.nav.distance)>seen_from_deck+2.2,"navigation continues while managing the crew"):return false
		if not await click("",null,"暂停"):return false
		var halfway:Vector2=route.nav_position()
		var balance:float=ship.fuel
		var known:Dictionary=route.data.nav.explored.duplicate(true)
		if not expect(known[route.data.sector].size()>initial_fog,"travelling opens new cells"):return false
		if not await click("",null,"菜单") or not await click("",null,"保存并返回标题") or not await click("",null,"继续沙盒"):return false
		voyage=game.voyage
		await frames(8)
		route=voyage.route
		ship=voyage.model.data
		if not expect(route.data.nav.mode=="manual" and route.data.nav.target==token and route.data.nav.auto_target=="planet" and route.nav_position().distance_to(halfway)<0.001 and is_equal_approx(ship.fuel,balance) and route.data.nav.explored==known,"restore manual heading, position, tank and surveyed cells"):return false
		voyage.show_tab("map")
		await frames(4)
		voyage.terminal.open("plan")
		await frames(4)
		if not expect(route.data.nav.explored==known,"opening chart leaves fog intact"):return false
		await capture("03-restored-helm")
		var file:=ProjectSettings.globalize_path("user://sandbox.json")
		if not expect(DirAccess.copy_absolute(file,OS.get_user_data_dir().path_join("mid-course.json"))==OK,"save a reproducible mid-flight fixture"):return false
		if not await click("nav_control","resume"):return false
		if not expect(route.data.nav.mode=="auto" and route.data.nav.target=="planet" and is_equal_approx(ship.fuel,balance),"return to auto without paying twice"):return false
		if not await click("",null,"继续"):return false
	if not await until(func():return route.data.dest=="" and route.data.port=="planet","reach the same planet"):return false
	if not await click("",null,"暂停"):return false
	var used:float=starting_fuel-ship.fuel
	var outward_distance:float=route.data.nav.distance
	var outward_fog:Dictionary=route.data.nav.explored[route.data.sector].duplicate()
	if not expect(is_equal_approx(used,route.data.nav.fuel_spent),"distance meter and tank agree at destination"):return false
	if not expect(control("","", "派遣登陆队")!=null,"lander's planetary operation available after physical arrival"):return false
	if not detour and not expect(absf(used-float(estimate.outbound))<0.1,"direct trip matches its predicted fare"):return false
	await capture("05-detour-arrival" if detour else "04-direct-arrival")
	await chart_pick("origin")
	if not expect(voyage.port_selection=="origin","select home for the return flight"):return false
	var inbound:Dictionary=route.nav_plan("origin",ship)
	var tank:float=ship.fuel
	if not await click("sail_course","origin") or not await click("",null,"继续"):return false
	if not await until(func():return route.data.dest=="" and route.data.port=="origin","complete the round trip"):return false
	if not expect(absf(tank-ship.fuel-float(inbound.outbound))<0.1,"return estimate and tank agree"):return false
	routes.append({"route":"detour" if detour else "direct","outward_estimate":estimate.outbound,"outward_distance":outward_distance,"outward_used":used,"return_used":tank-ship.fuel,"round_trip_estimate":float(estimate.outbound)+float(estimate.return_cost),"round_trip_used":starting_fuel-ship.fuel,"revealed_outbound":outward_fog.keys(),"encounters":route.data.nav.encounters.duplicate()})
	return true

func play() -> void:
	var isolated:=OS.get_environment("STAR_DRIFTER_QA_PROFILE").replace("\\","/").trim_suffix("/")
	if not expect(not isolated.is_empty() and OS.get_user_data_dir().replace("\\","/").begins_with(isolated+"/") and not FileAccess.file_exists("user://sandbox.json"),"isolated blank slot"):return
	shots=OS.get_environment("STAR_DRIFTER_HUD_SHOTS")
	root.size=Vector2i(896,504) if OS.get_environment("STAR_DRIFTER_HUD_SMALL")=="1" else Vector2i(1280,720)
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	await frames(8)
	game.sound.enabled=false
	game.sound.music=false
	if not await visit(false):return
	if not await click("",null,"菜单") or not await click("",null,"保存并返回标题"):return
	if not await visit(true):return
	var direct:Dictionary=routes[0]
	var detour:Dictionary=routes[1]
	if not expect(detour.outward_used>direct.outward_used+0.1 and detour.revealed_outbound.any(func(cell):return cell not in direct.revealed_outbound),"a different bearing uses more fuel and charts different space"):return
	var result:=FileAccess.open("user://compared-routes.json",FileAccess.WRITE)
	result.store_string(JSON.stringify({"seed":3188,"routes":routes,"clicks":clicks,"checks":checks},"  "))
	result.close()
	print("PASS free helm | ",root.size," | ",clicks," pointer clicks | ",checks," checks | round trip fuel ",direct.round_trip_used," / ",detour.round_trip_used)
	quit()
