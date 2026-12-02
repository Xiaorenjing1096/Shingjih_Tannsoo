extends "res://tests/planet_survey_test.gd"

const TEAM := [{"index":0,"role":"gather"},{"index":1,"role":"support"},{"index":2,"role":"survey"}]

func _initialize() -> void:
	test_jobs()
	test_incident(true)
	test_incident(false)
	test_single_recovery()
	test_migration()
	print("Landing teams: %d checks, %d failures" % [checks,errors])
	quit(1 if errors else 0)

func dispatch(team:Array) -> bool:return act("land",{"team":team})

func event_site() -> bool:return walk("spring") and walk("signal")

func test_jobs() -> void:
	start(3188)
	if not check(jump("moon"),"approach mine"):return
	var power:float=ship.power
	check(not dispatch([]) and not dispatch([TEAM[0],TEAM[0]]) and not dispatch([TEAM[0],{"index":1,"role":"gather"}]),"require distinct workers and duties")
	check(not dispatch([{"index":3,"role":"gather"}]) and not dispatch([{"index":1.5,"role":"survey"}]) and not dispatch([{"index":2,"role":"pilot"}]),"reject malformed crew and jobs")
	ship.crew[2].job="build"
	check(not dispatch(TEAM) and ship.power==power and not route.data.landed and ship.away_team.is_empty(),"last worker unavailable rejects whole launch before payment")
	ship.crew[2].job=""
	if not check(dispatch(TEAM) and ship.away_team==[0,1,2] and ship.power==power-2,"launch entire team for one shuttle charge"):return
	check(not dispatch(TEAM) and ship.power==power-2,"duplicate launch cannot spend a second charge")
	if not check(walk("ridge") and act("survey") and route.data.cargo.ore==6,"assigned navigator obtains 5 samples plus survey advantage"):return
	if not check(act("gather") and route.data.cargo.ore==12,"assigned engineer gathers four ore plus two"):return
	check(ship.materials.ore==0,"shipyard stock unchanged on surface")
	if not reload():return
	ship.away_team=[];ship.away_crew=-1
	route.sync_team(ship)
	check(ship.away_team==[0,1,2] and ship.away_crew==0 and int(route.data.team[2].index)==2 and route.data.team[2].role=="survey","rebuild entire away roster from saved expedition")
	ship.materials.ore=Workshop.CAP-2
	check(not act("return_ship") and route.data.team.size()==3 and route.data.cargo.ore==12 and ship.away_team.size()==3,"overflow leaves team and cargo untouched")
	check(act("discard_excess") and act("return_ship") and ship.materials.ore==Workshop.CAP and route.data.last_haul.ore==2 and route.data.last_team.size()==3,"one combined manifest for disembarking team")
	check(not act("return_ship") and ship.materials.ore==Workshop.CAP and ship.away_team.is_empty(),"double return cannot duplicate ore")
	if not check(dispatch([{"index":2,"role":"gather"},{"index":0,"role":"survey"}]) and walk("ridge") and act("gather"),"swap tasks on second sortie"):return
	check(route.data.cargo.ore==4,"changing gatherer changes the actual harvest")

func test_incident(protect:bool) -> void:
	start(3188)
	if not check(jump("moon") and dispatch(TEAM) and event_site(),"reach risk event"):return
	var actor:=2
	var event:Dictionary=route.surface_event()
	check(event.actor==actor and not event.supported and route.surface_actions(ship).any(func(a):return a.id=="support_event"),"risk and action available before committing")
	if protect:
		if not check(act("support_event") and not act("support_event"),"one support action per event"):return
		if not reload():return
		check(route.data.event_support==1 and route.surface_event().reward==event.reward+1,"doctor's safety line and reward survive reload")
	var reward:int=route.surface_event().reward
	var material:String=event.material
	if not check(act("surface_event",{"choice":"salvage"}) and ship.materials[material]==0 and route.data.cargo[material]==reward,"salvage credited to shuttle once"):return
	check(not act("surface_event",{"choice":"salvage"}) and not act("support_event"),"resolved event cannot be repeated")
	if protect:
		check(ship.crew[actor].hp==96 and route.data.team[2].status=="ready","doctor shields navigator against severe injury")
	else:
		check(ship.crew[actor].hp==76 and route.data.team[2].status=="injured","unprotected operator hurt and requires evacuation")
		if not reload():return
		check(not walk("spring") and route.data.cargo[material]==reward and ship.away_team.size()==3,"wounded member never abandoned and cargo stays aboard lander")
		route.data.charge=0
		check(route.data.team[1].phase in ["rescuing","treating"],"doctor automatically responds even on flat battery")
		check(not act("rescue_member",{"index":0}) and not act("rescue_member",{"index":4}),"only real casualty can be rescued")
		route.step(30,ship)
		if not check(ship.crew[actor].hp==84 and int(route.data.team[2].rescuer)==1,"healthy doctor escorts and administers first aid"):return
		check(not act("rescue_member",{"index":2}) and ship.crew[actor].hp==84,"cannot heal twice")
		if not reload():return
	if not check(act("return_ship") and ship.away_team.is_empty() and route.data.team.is_empty(),"everyone and samples arrive together"):return
	check(ship.materials[material]==reward and route.data.last_haul[material]==reward and route.data.last_team.size()==3,"manifest contains everyone and complete reward")
	check(route.data.last_team[2].status==("ready" if protect else "escorted"),"manifest records rescue")
	if not reload():return
	check(not act("return_ship") and ship.materials[material]==reward,"return report survives loading without transferring again")

func test_single_recovery() -> void:
	start(3188)
	if not check(jump("moon") and land(0) and event_site(),"solo landing"):return
	check(not act("support_event"),"solo operator cannot supply own buddy support")
	if not check(act("surface_event",{"choice":"salvage"}),"risky solo salvage"):return
	route.data.charge=0
	check(act("return_ship") and route.data.last_team[0].rescuer==-1 and route.data.last_team[0].status=="escorted","solo shuttle winch prevents stranding")

func test_migration() -> void:
	start(3188)
	if not check(jump("moon") and land(1) and walk("ridge"),"old save setup"):return
	var old:Dictionary=route.data.duplicate(true)
	for field in ["team","last_team","event_support"]:old.erase(field)
	route=Route.new()
	if not check(route.restore(JSON.parse_string(JSON.stringify(old))),"load v0.7 single explorer save"):return
	route.sync_team(ship)
	check(ship.away_team==[1] and route.data.team[0].role=="support" and route.data.site=="ridge","keep old explorer and location")
	check(act("gather") and act("return_ship") and ship.materials.ore==4,"old sortie can finish and return exactly once")
	var invalid:Dictionary=old.duplicate(true)
	invalid.team=[]
	check(not Route.new().restore(invalid),"reject landed ship without party")
	invalid.team=[{"index":1,"role":"gather","status":"injured"},{"index":1,"role":"support","status":"ready"}]
	check(not Route.new().restore(invalid),"reject duplicate saved members")
