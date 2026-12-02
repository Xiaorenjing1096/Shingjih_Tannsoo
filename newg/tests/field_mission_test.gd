extends "res://tests/planet_survey_test.gd"

func _initialize() -> void:
	regional_survey()
	focused_gather()
	change_plan()
	event_and_recovery()
	protected_event()
	legacy_orders()
	deployment_edges()
	print("Field missions: %d checks, %d failures"%[checks,errors])
	quit(1 if errors else 0)

func deploy(direction:String) -> bool:
	return check(route.act("land",{"auto_team":true,"objective":direction},ship),"automatic team dispatch: "+direction)

func until(condition:Callable) -> bool:
	for i in 1400:
		if condition.call():return true
		route.step(0.05,ship)
	return false

func goal(site:String,job:String) -> bool:
	return route.act("mission_goal",{"to":site,"job":job},ship)

func regional_survey() -> void:
	start(3188)
	if not check(jump("moon"),"arrive at survey planet") or not deploy("survey"):return
	var goals:Array=route.data.mission.goals.duplicate(true)
	if not check(goals.size()==2 and goals[0].site!=goals[1].site,"two real, distinct survey sites in the brief"):return
	check(ship.away_team==[0,1,2] and route.data.team.filter(func(p):return p.phase=="walking").size()==2,"automatic simultaneous assignments")
	route.step(0.3,ship)
	var at:Vector2=route.field_position(0)
	var charge:int=route.data.charge
	var before:int=Survey.amount(ship.materials)
	if not reload():return
	check(route.data.mission.goals==goals and route.data.charge==charge and route.field_position(0).is_equal_approx(at),"save restores objective, paths and prepaid cost")
	if not check(until(func():return route.data.recalling),"mission returns automatically at completion"):return
	check(Survey.amount(ship.materials)==before and route.data.surveyed.has(goals[0].site) and route.data.surveyed.has(goals[1].site),"samples still on lander while team returning")
	if not reload():return
	check(until(func():return not route.data.landed) and Survey.amount(route.data.last_haul)>0 and ship.materials.keys().all(func(k):return int(ship.materials[k])==int(route.data.last_haul[k])),"automatic return credits exactly once")
	check(not route.act("return_ship",{},ship),"return callback cannot pay twice")

func focused_gather() -> void:
	start(3188)
	if not check(route.act("track_refit",{"id":"field_pack"},ship) and jump("moon"),"track a mineral before launch") or not deploy("gather"):return
	check(route.data.mission.goals==[{"site":"ridge","job":"gather"}] and route.Field.member(route,0).job=="gather","mechanic gathers the tracked ore without clearing unrelated sites")
	check(until(func():return not route.data.landed) and ship.materials.ore==6 and Survey.amount(ship.materials)==6,"refit haul returned")

func change_plan() -> void:
	start(3188)
	if not jump("moon") or not deploy("standby"):return
	check(goal("ridge","gather") and goal("spring","survey"),"captain can add independent site objectives")
	var paid:int=route.data.charge
	check(not goal("ridge","gather") and route.data.charge==paid,"duplicate target cannot reserve charge twice")
	route.step(0.2,ship)
	check(route.act("mission_stop",{},ship) and not route.data.mission.active and route.data.charge>paid,"stopping work releases outstanding samples and energy")
	if not reload():return
	check(until(func():return route.data.team.all(func(p):return p.phase=="idle")) and Survey.amount(route.data.cargo)==0,"no abandoned orders yield materials")
	check(goal("ridge","gather") and until(func():return not route.data.mission.active),"change direction without selecting a person")
	check(route.data.landed and not route.data.recalling and route.data.cargo.ore==6,"stay ashore when requested")
	check(route.act("return_ship",{},ship) and until(func():return not route.data.landed),"captain can recall standby team")

func event_and_recovery() -> void:
	start(3188)
	if not jump("moon") or not deploy("standby"):return
	check(route.act("mission_return",{},ship) and goal("signal","salvage"),"risky mission with automatic return")
	check(until(func():return route.data.team.any(func(p):return p.phase in ["rescuing","treating","carrying"])),"injury dispatches a rescuer without touching a crew portrait")
	if not reload():return
	check(until(func():return not route.data.landed) and route.data.last_team.any(func(p):return p.status=="escorted" and p.rescuer>=0),"automatic return waits for stretcher and item receipt")
	start(3188)
	ship.crew[0].hp=0;ship.crew[1].hp=0
	if not jump("moon") or not deploy("standby"):return
	check(route.data.team.size()==1 and not goal("signal","protected"),"only available worker goes ashore; cannot promise team protection")
	check(goal("signal","salvage") and until(func():return route.data.team[0].phase=="aboard") and route.data.team[0].rescuer==-1,"lone casualty automatically winsched to lander")

func protected_event() -> void:
	start(3188)
	if not jump("moon") or not deploy("standby"):return
	var estimate:Dictionary=route.Mission.protected_plan(route)
	if not check(estimate.error=="" and goal("signal","protected"),"one objective schedules protection and recovery"):return
	check(route.Field.member(route,1).job=="support","doctor prepares protection first")
	if not check(until(func():return route.data.event_support==1),"protective line physically in place") or not reload():return
	check(until(func():return route.data.surveyed.has("signal_choice")) and route.data.surveyed.signal_choice=="salvage","second worker claims samples after line is set")
	check(route.data.team.all(func(p):return p.status=="ready") and ship.crew[2].hp==96,"protection changes actual injuries")

func legacy_orders() -> void:
	start(3188)
	if not jump("moon") or not land(0):return
	check(route.act("field_order",{"index":0,"to":"ridge","job":"gather"},ship),"legacy personal order in flight")
	route.step(0.3,ship);route.data.erase("mission")
	if not reload():return
	check(not route.data.mission.active and until(func():return route.data.cargo.ore==6),"v0.10 jobs finish without duplication or forced relaunch")
	check(goal("ridge","survey") and until(func():return route.data.surveyed.has("ridge")),"old crew accepts team objectives")

func deployment_edges() -> void:
	start(3188)
	if not jump("moon"):return
	var before:float=ship.power
	for p in ship.crew:p.hp=0
	check(not route.act("land",{"auto_team":true,"objective":"gather"},ship) and ship.power==before and not route.data.landed,"no staff rejected before charging ship")
	for p in ship.crew:p.hp=100
	ship.power=0
	ship.crew[0].merge({"job":"repair","path":[[1,0]],"routine":true})
	check(not route.act("land",{"auto_team":true,"objective":"survey"},ship) and ship.away_team.is_empty(),"no power rejected without marking crew away")
	check(ship.crew[0].job=="repair" and not ship.crew[0].path.is_empty(),"failed launch retains onboard duty")
	ship.power=100
	ship.crew[2].job="rest"
	if not deploy("standby"):return
	check(ship.crew[0].job=="" and ship.away_team==[0,1] and ship.crew[2].job=="rest","landing releases routine workers and preserves protected ship work")
	route.data.charge=2
	check(not goal("signal","protected") and route.data.charge==2 and not route.data.mission.active,"insufficient charge for combined operation cannot strand the support worker")
	route.data.charge=0
	check(not goal("ridge","survey") and not route.data.mission.active and not route.data.recalling,"impossible orders at rest cannot spuriously recall the team")
	var bad:Dictionary=route.data.duplicate(true)
	bad.mission={"goals":[{"site":"invalid","job":"survey"}],"return_after":true,"active":true,"report":""}
	check(not Route.new().restore(bad),"reject malformed objective in saved voyage")
