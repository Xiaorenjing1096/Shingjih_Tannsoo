extends SceneTree
## In-memory journeys through shipyard commissioning, chart generation and save migration.

const Prologue = preload("res://scripts/sim.gd")
const Ship = preload("res://scripts/voyage_sim.gd")
const Expedition = preload("res://scripts/expedition.gd")

var ship = Ship.new()
var route = Expedition.new()
var checks := 0
var errors := 0

func _initialize() -> void:
	if setup("sandbox") and run_shipyard_lesson():
		explore_frontier()
	if setup("tutorial"):
		transfer_and_migrate()
	if setup("sandbox"):
		independent_launch()
	if setup("sandbox"):
		sail_planned_route()
	world_generation()
	if errors:
		quit(1)
	else:
		print("PASS sandbox navigation and shipyards (",checks," checks)")
		quit()

func check(value:bool,label:String) -> bool:
	checks+=1
	if not value:
		errors+=1
		printerr("FAIL ",label," | ",route.message," | ",ship.data.get("message",""))
	return value

func setup(mode:String) -> bool:
	ship=Ship.new()
	var starter=Prologue.new()
	starter.state.cabins.power.items.append({"id":"reactor","x":0,"y":1,"broken":false})
	if not check(ship.from_prologue(starter),"outfit test vessel"):return false
	ship.data.parts=48
	ship.data.food=20
	# Start with a commissioned navigation console, as on the normal sandbox vessel.
	if not check(ship.command("install",{"module":"nav","x":3,"y":0}),"outfit navigation"):return false
	ship.step(25.0)
	route=Expedition.new()
	route.start(ship.data,mode,4907)
	return check(act("refuel"),"departure supplies")

func act(id:String,args:Dictionary={}) -> bool:
	var ok:bool=route.act(id,args,ship.data)
	if ok and route.is_sandbox() and id in ["walk","survey","return_ship"]:route.step(60,ship.data)
	return ok

func jump(port:String) -> bool:
	if not check(act("jump",{"to":port}),"jump to "+port):return false
	return check(route.step(20.0,ship.data) and route.data.port==port,"arrive at "+port)

func warp(dir:String) -> bool:
	if not check(act("sector_jump",{"direction":dir}),"enter gate "+dir):return false
	return check(route.step(20.0,ship.data),"finish gate transit")

func sail_planned_route() -> void:
	var stops:=["wreck","relay"]
	var first:int=route.cost("dock","wreck")
	var total:int=route.course_cost(stops)
	check(total>first and first>0,"connected two-leg course")
	var plan:={"stops":stops}
	var fuel:float=ship.data.fuel
	check(not act("sail_course",{"stops":["wreck","dock"]}) and ship.data.fuel==fuel,"reject a loop before charging fuel")
	ship.data.fuel=total-1
	check(not act("sail_course",plan) and route.data.dest=="" and ship.data.fuel==total-1,"insufficient through fuel leaves ship docked")
	ship.data.fuel=fuel
	if not check(act("sail_course",plan),"confirm two-leg course"):return
	check(ship.data.fuel==fuel-first and route.data.flight_plan==stops,"first leg alone charged")
	if not reload():return
	check(route.step(20,ship.data) and route.data.port=="wreck" and route.data.dest=="relay","resume continues past intermediate port")
	check(ship.data.fuel==fuel-total and route.data.jumps==2,"each leg charged once across reload")
	check(route.step(20,ship.data) and route.data.port=="relay" and route.data.flight_plan.is_empty(),"rest at chosen destination")
	if not check(act("sail_course",{"stops":["wreck","dock"]}) and act("stop_course"),"captain requests next-stop layover"):return
	var paid:float=ship.data.fuel
	if not reload():return
	check(route.step(20,ship.data) and route.data.port=="wreck" and route.data.dest=="" and ship.data.fuel==paid,"cancellation preserves only the paid leg")
	var old_slot:Dictionary=route.data.duplicate(true)
	old_slot.erase("flight_plan")
	check(route.restore(old_slot) and route.data.flight_plan.is_empty(),"old save has no automatic flight order")
	if not check(act("sail_course",{"stops":["dock","moon"]}),"new course can be set after stopping"):return
	ship.data.power=0
	paid=ship.data.fuel
	check(route.step(20,ship.data) and route.data.port=="dock" and route.data.dest=="" and route.data.flight_plan.is_empty(),"drive failure stops at actual intermediate port")
	check(ship.data.fuel==paid and "电量" in route.message,"blocked continuation explains cause and never charges the next leg")

func reload() -> bool:
	var restored=Expedition.new()
	var vessel=Ship.new()
	if not check(vessel.restore(JSON.parse_string(JSON.stringify(ship.data))),"load ship JSON"):return false
	if not check(restored.restore(JSON.parse_string(JSON.stringify(route.data))),"load star chart JSON"):return false
	ship=vessel
	route=restored
	route.sync_yard(ship.data)
	return true

func run_shipyard_lesson() -> bool:
	check(not ship.data.yard_access and not route.data.tutorial_enabled,"sandbox starts free to explore with yard closed")
	check(not act("activate") and not act("dock_yard"),"no campaign or free docking at startup")
	check(not ship.command("hull",{"x":-1,"y":4}),"construction refused in space")
	var funds:int=ship.data.parts
	if not check(act("tutorial_toggle") and act("unlock_yard") and ship.data.parts==funds-4 and not route.yard_access(),"public calibration uses actual parts"):return false
	check(not act("unlock_yard") and route.guidance().next=="dock","commission cannot be farmed")
	if not check(act("dock_yard") and ship.data.yard_access and route.guidance().next=="hull","actual dock permits editing"):return false
	if not check(ship.command("hull",{"x":-1,"y":4}),"lay outward deck"):return false
	route.record_edit("hull")
	if not check(ship.command("decorate",{"x":-1,"y":4,"edge":"w","id":"antenna","color":"amber"}),"mount exterior fitting"):return false
	route.record_edit("decorate")
	var design:String=ship.export_blueprint("试航船")
	if not check(not design.is_empty(),"export lesson blueprint"):return false
	route.record_edit("blueprint_export")
	if not check(route.guidance().next=="import" and ship.import_blueprint(design),"apply exported design on live vessel"):return false
	route.record_edit("blueprint_import")
	if not check(act("leave_yard") and not ship.data.yard_access and route.guidance().next=="leave","leave yard and wait for actual trial jump"):return false
	check(not ship.import_blueprint(design),"import refused after undocking")
	if not jump("wreck"):return false
	funds=ship.data.parts
	var fuel:float=ship.data.fuel
	if not check(act("build_yard") and ship.data.parts==funds-12 and ship.data.fuel==fuel-4,"outpost debits full price"):return false
	check(route.guidance().complete and route.guidance().done==8,"tutorial finishes after commissioning player's outpost")
	check(not act("build_yard") and not act("unlock_yard"),"cannot double-build or double-debit")
	if not check(act("dock_yard") and reload() and route.yard_access() and ship.data.yard_access,"restore docked outpost"):return false
	if not check(act("claim") and not act("claim"),"single supply cache per sector"):return false
	return true

func explore_frontier() -> void:
	var origin:String=route.sector_name()
	if not jump("relay"):return
	check(not ship.data.yard_access,"normal jump releases docking clamps")
	check(route.port_actions(ship.data).filter(func(a):return a.id=="sector_jump").size()==4,"four independent bearings")
	var fuel:float=ship.data.fuel
	if not check(act("sector_jump",{"direction":"east"}) and ship.data.fuel==fuel-16,"fuel charged when entering gate"):return
	check(not act("build_yard") and route.port_actions(ship.data).is_empty(),"construction closed in transit")
	if not reload():return
	if not check(ship.data.fuel==fuel-16 and route.data.sector_to=="1,0" and route.step(20,ship.data),"resume paid transit"):return
	var neighbor:String=route.sector_name()
	check(route.data.sectors_seen==2 and route.data.sector=="1,0" and neighbor!=origin,"new sector explored independently")
	check(route.data.claimed.is_empty() and not route.has_yard(),"new sector local discoveries start fresh")
	if not check(act("build_yard") and act("station_refuel"),"build supply outpost in another sector"):return
	if not warp("west"):return
	check(route.data.claimed.get("wreck") and route.data.yards.get("wreck")=="owned" and route.sector_name()==origin,"return to persistent wreck and yard")
	if not warp("east"):return
	if not check(route.has_yard() and act("dock_yard") and route.sector_name()==neighbor and route.data.sectors_seen==2,"revisit distant player construction"):return
	if not check(act("station_refuel") and act("tow") and act("refuel"),"remote station and local rescue"):return
	if not jump("grove"):return
	var food:int=ship.data.food
	check(act("load_freight") and ship.data.food==food-2 and not act("load_freight"),"provision freight once per region")
	if not jump("planet") or not jump("wreck"):return
	var parts:int=ship.data.parts
	check(act("deliver_freight") and ship.data.parts==parts+9 and not act("deliver_freight"),"settle one contracted delivery")
	if not check(act("tow") and act("refuel"),"restore expedition range"):return
	if not jump("grove") or not jump("planet"):return
	check(act("land",{"index":1}) and act("walk",{"to":"spring"}) and act("survey") and act("return_ship"),"generated planet surface expedition")
	if not jump("anomaly"):return
	var old_cost:int=route.cost("anomaly","planet")
	check(act("map_signal") and route.cost("anomaly","planet")==maxi(4,old_cost-3) and not act("recover_signal"),"exclusive persistent charting choice changes fuel cost")
	if not check(act("tow") and act("home_tow") and route.data.sector=="0,0" and route.data.port=="dock","rescue back to founding station without fuel or nav requirement"):return
	check(route.data.charts["1,0"].surveyed.get("spring") and route.data.charts["1,0"].operations.get("delivered"),"sparse log preserves distant expeditions and deliveries")
	check(reload() and route.data.sectors_seen==2 and route.data.guide.owned,"round-trip and tutorial progress saved")

func transfer_and_migrate() -> void:
	check(route.data.tutorial_enabled and route.ports()==Expedition.PORTS and not route.yard_access(),"explicit tutorial retains authored chart, requires commissioning")
	if not check(act("claim") and act("unlock_yard") and act("dock_yard"),"tutorial shipyard is playable immediately"):return
	var old:Dictionary=route.data.duplicate(true)
	for key in ["sector","sector_to","seed","mode","charts","sectors_seen","origin_story","yards","operations","tutorial_enabled","guide","docked","contact"]:
		old.erase(key)
	var migration=Expedition.new()
	check(migration.restore(old) and migration.yard_access() and migration.data.claimed.dock and not migration.data.contact.met,"upgrade actual v0.4 schema with local progress retained")
	var cells:Dictionary=ship.data.cells.duplicate()
	if not check(route.to_sandbox(ship.data) and not route.data.tutorial_enabled and route.data.claimed.dock and ship.data.cells==cells,"carry player and shipyard into sandbox"):return
	if not jump("wreck") or not jump("relay") or not warp("north"):return
	check(route.data.sector=="0,-1" and not route.data.beacon,"chapter conversion can explore immediately without beacon")
	if not check(act("build_yard") and act("station_refuel") and reload(),"commission and persist distant station after chapter conversion"):return
	if not warp("south") or not warp("north"):return
	check(route.data.yards.get("relay")=="owned" and act("dock_yard") and ship.data.yard_access,"revisit and use distant station from converted chapter")

func independent_launch() -> void:
	ship.data.parts=2
	check(not act("unlock_yard") and ship.data.parts==2,"short public calibration funds are never spent")
	if not jump("wreck"):return
	var fuel:float=ship.data.fuel
	check(not act("build_yard") and ship.data.parts==2 and ship.data.fuel==fuel,"insufficient construction costs are atomic")
	if not jump("relay") or not warp("south"):return
	check(route.data.guide.is_empty() and not route.data.beacon and not route.data.tutorial_enabled,"a new captain can jump sectors with no shipyard or tutorial")
	if not check(act("tow") and act("refuel"),"prepare to reach signal"):return
	if not jump("grove") or not jump("planet") or not jump("anomaly"):return
	var food:int=ship.data.food
	ship.data.food=1
	check(not act("recover_signal") and not route.data.operations.has("encounter"),"failed salvage preserves both signal choices")
	ship.data.food=food
	check(act("recover_signal") and ship.data.parts>2 and not act("map_signal") and not act("recover_signal"),"consume one salvage window for real goods")

func world_generation() -> void:
	var original=Expedition.new()
	var twin=Expedition.new()
	original.start(ship.data,"sandbox",4182)
	twin.start(ship.data,"sandbox",4182)
	check(original.ports()==twin.ports() and original.links()==twin.links() and original.sites()==twin.sites(),"seed reproduces chart, prices and terrain")
	var climates:Dictionary={}
	var networks:Dictionary={}
	var trails:Dictionary={}
	for seed_value in range(1,65):
		twin.start(ship.data,"sandbox",seed_value)
		climates[twin.sector_summary()]=true
		var branches:Array=twin.links().slice(6).map(func(edge):return [edge[0],edge[1]])
		networks[JSON.stringify(branches)]=true
		trails[JSON.stringify(twin.trails())]=true
	check(climates.size()==4 and networks.size()>=3 and trails.size()>=4,"different economies, surface trails and route networks across seeds")
