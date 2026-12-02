extends "res://tests/planet_survey_test.gd"

func _initialize() -> void:
	direct_return()
	replot_and_resume()
	survey_two_directions()
	paused_clocks()
	low_fuel_recovery()
	visit_another_system()
	old_prepaid()
	print("Free navigation: %d checks, %d failures"%[checks,errors])
	quit(1 if errors else 0)

func begin() -> void:
	var fixture:=ProjectSettings.globalize_path("res://../qa/fixtures/0.14.0/pristine-start.json")
	var old:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(fixture))
	ship=old.voyage
	route=Route.new()
	route.start(ship,"free_sandbox",3188)

func fly() -> void:
	for frame in 800:
		route.step_game_time(0.05,ship)
		if route.data.dest=="":break

func direct_return() -> void:
	begin()
	var place:Vector2=route.nav_position()
	var first_id:=str(route.nav_body_id("planet"))
	var first:Vector2=route.nav_position_of_at("planet",0)
	var later:Vector2=route.nav_position_of_at("planet",80)
	check(place==route.nav_position_of("origin") and first.distance_to(later)>0.1,"moving planet and attached origin")
	var twin=Route.new()
	twin.start(ship.duplicate(true),"free_sandbox",3188)
	check(twin.nav_position_of_at("planet",80)==later and twin.nav_body_id("planet")==first_id,"reproducible ephemeris and stable body ID")
	var before:Dictionary=route.data.duplicate(true)
	var q:Dictionary=route.nav_plan("planet",ship)
	check(q.reason=="" and q.distance>0 and q.return_to=="origin" and q.margin>0,"visible and affordable round trip")
	for i in 3:
		route.nav_plan("@1,3",ship);route.nav_known(Vector2i(3,4));route.flight_contacts(ship)
	check(route.data==before,"chart projections never reveal fog or change time")
	var starting:float=ship.fuel
	check(act("nav_auto",{"target":"planet"}) and ship.fuel==starting,"course acceptance does not prepay")
	route.step_game_time(q.seconds,ship)
	check(route.data.port=="planet" and route.data.nav.anchor=="planet" and route.data.nav.auto_target=="","planet intercept unlocks local services")
	check(absf(starting-ship.fuel-q.outbound)<0.001,"quoted outbound equals settled distance")
	var back:Dictionary=route.nav_plan("origin",ship)
	check(absf(back.outbound-q.return_cost)<0.001,"immediate return agrees with published estimate")
	check(act("nav_auto",{"target":"origin"}),"return by autopilot")
	fly()
	check(route.data.port=="origin" and absf(ship.fuel-q.margin)<0.001,"charged the actual two legs")
	check(route.data.nav.encounters.has("0,0/cache") and route.data.nav.encounters.has("0,0/storm"),"actual travel discovers contacts")
	check(reload() and route.nav_position()==place and route.nav_body_id("planet")==first_id,"completed route restores")

func replot_and_resume() -> void:
	begin()
	check(act("nav_auto",{"target":"planet"}),"depart on automatic heading")
	route.step_game_time(1.2,ship)
	var leg_start:Vector2=route.nav_position()
	var stock:float=ship.fuel
	check(act("nav_manual",{"target":"@14,15"}) and route.data.nav.auto_target=="planet" and route.nav_position()==leg_start and stock==ship.fuel,"take the helm mid-leg without resetting traveled distance or charging")
	route.step_game_time(1.5,ship)
	var turn:Vector2=route.nav_position()
	var seen:Dictionary=route.data.nav.explored.duplicate(true)
	var paid:float=ship.fuel
	if not reload():return
	check(route.data.nav.mode=="manual" and route.nav_position().distance_to(turn)<0.0001 and seen==route.data.nav.explored and absf(paid-ship.fuel)<0.00001,"manual heading, explored cells and fuel survive JSON")
	check(act("nav_hold") and ship.fuel==paid and not act("land",{"auto_team":true}),"deep-space hold cannot land at last planet")
	check(act("nav_resume") and route.data.nav.target=="planet","resume previous automatic destination")
	fly()
	check(route.data.port=="planet" and route.data.nav.distance>leg_start.distance_to(route.nav_position()),"diversion persists in odometer")
	check(absf(30.0-ship.fuel-route.data.nav.fuel_spent)<0.0001,"lifetime consumption equals net fuel charged")
	check(act("land",{"auto_team":true,"objective":"gather"}) and not act("nav_manual",{"target":"@0,0"}),"planetary sortie prevents navigation")
	check(reload() and route.data.landed and route.data.nav.anchor=="planet","landed roster and planet anchor survive")

func survey_two_directions() -> void:
	begin()
	var initial:int=route.data.nav.explored["0,0"].size()
	check(act("nav_manual",{"target":"@20,9"}),"east course")
	fly()
	var east:Dictionary=route.data.nav.explored["0,0"].duplicate()
	check(route.data.port=="space" and route.data.nav.anchor=="" and route.nav_known(Vector2i(20,9)) and not route.nav_known(Vector2i(8,9)),"eastward reveals only nearby squares")
	begin()
	check(act("nav_manual",{"target":"@8,9"}),"west course")
	fly()
	check(route.nav_known(Vector2i(8,9)) and not route.nav_known(Vector2i(20,9)) and east!=route.data.nav.explored["0,0"] and initial<east.size(),"westward yields a different persistent map")
	check(not act("nav_auto",{"target":"@32,1"}) and not act("nav_manual",{"target":"@1.0,3"}),"reject malformed and out-of-chart selections")
	var broken:Dictionary=route.data.duplicate(true)
	broken.nav.pos=[-1,23]
	check(not Route.new().restore(broken),"reject invalid saved position")
	broken=route.data.duplicate(true);broken.nav.explored["0,0"]["123,456"]=true
	check(not Route.new().restore(broken),"reject impossible explored cells")

func paused_clocks() -> void:
	begin()
	act("nav_auto",{"target":"planet"})
	var start_state:Dictionary=route.data.duplicate(true)
	ship.paused=true
	var funds:float=ship.fuel
	route.step(20.0,ship)
	check(route.data==start_state and funds==ship.fuel,"paused sailing leaves time/route/fuel unchanged")
	ship.paused=false
	for i in 30:route.step(0.05,ship)
	var position:Vector2=route.nav_position()
	var fog:Dictionary=route.data.nav.explored.duplicate(true)
	var oil:float=ship.fuel
	begin();act("nav_auto",{"target":"planet"});ship.speed=3
	for i in 10:route.step(0.05,ship)
	check(position.distance_to(route.nav_position())<0.0001 and absf(oil-ship.fuel)<0.0001 and fog==route.data.nav.explored and absf(route.data.ship_time-1.5)<0.00001,"1x and 3x give identical navigation state per unit ship time")

func low_fuel_recovery() -> void:
	begin()
	ship.fuel=10
	var far:Dictionary=route.nav_plan("@29,19",ship)
	var risk:Dictionary=route.nav_plan("@20,9",ship)
	check(far.reason!="" and risk.reason=="" and risk.margin<0,"distinguish unavailable outbound and affordable but unsafe return")
	check(not act("nav_auto",{"target":"@29,19"}) and ship.fuel==10,"rejected route costs no fuel")
	check(act("nav_manual",{"target":"@20,9"}),"captain may take an affordable leg")
	ship.fuel=0.6
	route.step_game_time(2.0,ship)
	check(ship.fuel==0 and route.data.nav.mode=="idle" and route.data.port=="space" and route.needs_tow(ship),"fuel depleted in flight leaves recoverable real position")
	check(act("tow") and act("refuel") and route.data.nav.anchor=="dock" and ship.fuel==100,"tow reconnects with actual buoy and fuel")
	check(act("nav_auto",{"target":"planet"}),"can sail after rescue")
	fly()
	check(route.data.port=="planet","emergency recovery permits landing again")

func visit_another_system() -> void:
	begin()
	ship.fuel=100
	var here:=str(route.nav_body_id("planet"))
	check(act("nav_auto",{"target":"relay"}),"reach gate via physical flight")
	fly()
	check(route.data.port=="relay" and act("sector_jump",{"direction":"east"}),"gate still permits separate sector travel")
	check(not act("nav_manual",{"target":"@1,1"}) and reload(),"paid gate transit is immutable and saveable")
	var paid:float=ship.fuel
	route.step_game_time(8,ship)
	check(route.data.sector=="1,0" and route.data.nav.anchor=="relay" and route.nav_position()==route.nav_position_of("relay") and ship.fuel==paid,"enter next sector once with no double charge")
	check(route.nav_body_id("planet")!=here and route.data.nav.explored.has("0,0") and reload(),"local body ID and both maps preserved")
	check(act("sector_jump",{"direction":"west"}),"return gate")
	route.step_game_time(8,ship)
	check(route.data.sector=="0,0" and route.nav_body_id("planet")==here,"return retains original identity")

func old_prepaid() -> void:
	var location:=ProjectSettings.globalize_path("res://../qa/fixtures/0.14.0/flight-prepaid.json")
	var old:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(location))
	route=Route.new();ship=old.voyage
	check(route.restore(old.expedition) and not route.free_enabled(),"legacy in-flight save loads unchanged")
	var paid:float=ship.fuel
	var dest:String=route.data.dest
	route.step_game_time(route.data.flight,ship)
	check(route.data.port==dest and ship.fuel==paid,"already paid 0.14 lane arrives free of a second debit")
