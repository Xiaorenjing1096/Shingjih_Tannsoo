extends SceneTree
## Flight-to-landing regressions, including field upgrades and cargo in an in-flight save.

const Route = preload("res://scripts/expedition.gd")
const Survey = preload("res://scripts/planet_survey.gd")
const Workshop = preload("res://scripts/dock_workshop.gd")
var route = Route.new()
var ship:Dictionary
var checks:=0
var errors:=0

func _initialize() -> void:
	check_miner()
	check_events()
	check_save_compatibility()
	if not errors:print("PASS planetary surveys, field events and return cargo (",checks," checks)")
	quit(1 if errors else 0)

func check(ok:bool,reason:String) -> bool:
	checks+=1
	if not ok:
		errors+=1
		printerr("FAIL ",reason," | ",route.message)
	return ok

func start(seed_value:int) -> void:
	ship={"cells":{"0,0":"floor"},"fuel":100.0,"power":100.0,"parts":100,"food":20,"oxygen":100,"selected":0,
		"rooms":[{"powered":true,"modules":[1,2],"oxygen":100}],"modules":[{"id":"nav","uid":1,"broken":false},{"id":"console","uid":2,"broken":false}],
		"crew":[{"name":"玛拉","hp":100},{"name":"老周","hp":100},{"name":"伊莎","hp":100}],"away_crew":-1,"materials":Survey.empty_cargo()}
	route=Route.new()
	route.start(ship,"sandbox",seed_value)

func act(id:String,args:Dictionary={}) -> bool:
	if not route.act(id,args,ship):return false
	if route.is_sandbox() and route.data.landed and id in ["walk","survey","gather","support_event","surface_event","rescue_member","return_ship"]:
		# These tests check the outcome. The field simulation suite samples each phase.
		for tick in 600:
			route.step(0.1,ship)
			if id=="return_ship":
				if not route.data.landed:break
			elif not route.data.team.any(func(m):return m.phase in ["walking","working"]):break
	return true
func land(ix:int) -> bool:return act("land",{"index":ix})
func walk(id:String) -> bool:return act("walk",{"to":id})
func jump(to:String) -> bool:return act("jump",{"to":to}) and route.step(20,ship)
func gate(dir:String) -> bool:return act("sector_jump",{"direction":dir}) and route.step(20,ship)
func reload() -> bool:
	var snapshot:Variant=JSON.parse_string(JSON.stringify(route.data))
	ship=JSON.parse_string(JSON.stringify(ship))
	var resumed=Route.new()
	if not check(resumed.restore(snapshot),"restore expedition JSON"):return false
	route=resumed
	return true

func check_miner() -> void:
	start(4195)
	var moon:Dictionary=route.planet_info("moon").duplicate(true)
	var twin=Route.new()
	twin.start(ship.duplicate(true),"sandbox",4195)
	check(twin.planet_info("moon")==moon and twin.planet_info("planet")==route.planet_info("planet"),"reproducible deposits, event, terrain and paths")
	check(moon.pattern!=route.planet_info("planet").pattern and route.cost("dock","moon")>0,"distinct landable body on first direct route")
	var stock:Dictionary=ship.materials.duplicate()
	if not check(jump("moon") and route.port_actions(ship).any(func(a):return a.id=="land"),"clickable moon landing"):return
	ship.crew[0].job="salvage"
	var power:int=ship.power
	check(not land(0) and not land(8) and ship.power==power,"cannot launch busy or absent crew")
	ship.crew[0].job=""
	if not check(land(0) and ship.away_crew==0 and ship.power==power-2,"charge and dispatch selected engineer"):return
	if not check(walk("ridge") and act("survey") and route.data.cargo.ore==7 and act("gather") and route.data.cargo.ore==13,"9 base iron plus engineer bonuses"):return
	check(not act("survey") and not act("gather") and stock==ship.materials,"no repeat and nothing credited before docking")
	if not reload():return
	check(route.data.site=="ridge" and route.data.cargo.ore==13 and not act("gather"),"restore actual carried ore and spent opportunity")
	if not check(act("return_ship") and ship.materials.ore==13 and route.data.last_haul.ore==13 and route.data.cargo.ore==0 and ship.away_crew==-1,"transfer entire cargo once"):return
	check(not act("return_ship") and ship.materials.ore==13,"duplicate landing callback cannot duplicate goods")
	if not check(land(1) and walk("ridge") and not act("survey") and act("gather") and route.data.cargo.ore==4,"renewable seam with another sortie, engineer bonus varies by role"):return
	ship.materials.ore=Workshop.CAP-2
	check(not act("return_ship") and route.data.cargo.ore==4 and ship.materials.ore==Workshop.CAP-2,"full ship inventory never loses or wraps recovered goods")
	check(act("discard_excess") and route.data.cargo.ore==2 and act("return_ship") and ship.materials.ore==Workshop.CAP,"recover from oversize delivery with explicit partial offload")
	if not check(jump("planet") and route.data.surveyed.is_empty() and land(1) and walk("spring") and act("survey") and act("return_ship"),"unique survey state for second planet"):return
	if not check(act("tow") and act("refuel") and jump("wreck") and jump("relay") and gate("north") and gate("south"),"round-trip across star charts"):return
	if not check(act("tow") and act("refuel") and jump("moon"),"revisit origin moon"):return
	check(route.data.surveyed.has("ridge") and not route.data.surveyed.has("spring") and route.planet_info("moon")==moon,"local logs survive switching planets and sectors")

func check_events() -> void:
	var covered:Dictionary={}
	for s in range(1,75):
		start(s)
		var body:="moon" if covered.is_empty() else "planet"
		var effect:String=route.planet_info(body).event.effect
		if covered.has(effect):continue
		covered[effect]=true
		if body=="planet" and not check(jump("moon"),"use moon-to-planet corridor"):return
		if not check(jump(body) and land(2) and walk("spring") and walk("signal"),"find "+effect+" site"):return
		var pending:Dictionary=route.data.duplicate(true)
		var vessel:Dictionary=ship.duplicate(true)
		var event:Dictionary=route.surface_event()
		check(not event.resolved and route.surface_actions(ship).filter(func(a):return a.id=="surface_event").size()==2,"preview two mutually exclusive costs and results")
		var original:int=ship.materials[event.material]
		if not check(act("surface_event",{"choice":"salvage"}) and route.data.cargo[event.material]==event.reward and ship.materials[event.material]==original,"salvage staged with navigator bonus"):return
		if not reload():return
		check(route.surface_event().resolved and not act("surface_event",{"choice":"map"}) and act("return_ship"),"salvage choice survives reload")
		check(ship.materials[event.material]==original+event.reward,"event cargo settles on return")
		ship=vessel
		route=Route.new()
		if not check(route.restore(pending),"restore same pre-choice decision"):return
		if not check(act("surface_event",{"choice":"map"}) and route.data.surveyed.signal_effect==effect and not act("surface_event",{"choice":"salvage"}),"permanent "+effect+" alternative"):return
		if not reload():return
		if not check(act("return_ship") and act("tow") and act("refuel"),"depart upgraded site"):return
		if body=="planet" and not check(jump("moon"),"approach upgraded primary via moon"):return
		if not check(jump(body) and land(2),"revisit saved fieldwork"):return
		match effect:
			"rig":
				check(walk("ridge") and act("gather") and route.data.cargo.ore==int(route.planet_info(body).deposits.ridge.gather)+2,"working rig increases next trip's iron rate")
			"condenser":check(route.data.charge==8,"ice station provisions future sorties")
			"trail":check(walk("signal") and route.data.charge==5 and not act("surface_event",{"choice":"map"}),"new one-cell trail remains open without fresh event rewards")
			"garden":check(walk("spring") and act("gather") and route.data.cargo.fiber==2 and route.data.cargo.ice>0,"garden yields additional distinct material on each fresh trip")
		if covered.size()==4:break
	check(covered.size()==4,"all four ecological fieldwork outcomes exercised")

func check_save_compatibility() -> void:
	start(1934)
	if not check(jump("moon") and jump("planet") and land(0) and walk("ridge"),"reach main planet"):return
	var old:Dictionary=route.data.duplicate(true)
	for key in ["cargo","last_haul","trip_sites"]:old.erase(key)
	old.surveyed={"ridge":true}
	old.operations.erase("bodies")
	var restored=Route.new()
	check(restored.restore(JSON.parse_string(JSON.stringify(old))) and restored.data.cargo==Survey.empty_cargo() and restored.data.landed,"v0.5 mid-sortie retains its crew and current site")
	check(not restored.act("survey",{},ship) and restored.act("gather",{},ship),"old consumed site remains spent and supports renewable extraction")
	old.cargo={"ore":17,"ice":0,"silica":0,"fiber":0}
	check(not Route.new().restore(old),"reject cargo exceeding hold capacity")
