extends "res://tests/planet_survey_test.gd"

const Freight = preload("res://scripts/freight_contracts.gd")

func _initialize() -> void:
	optional_signal()
	signal_to_handoff()
	expired_cargo()
	supply_return()
	sector_destinations()
	older_consignment()
	print("Single ship and signal freight: %d checks, %d failures"%[checks,errors])
	quit(1 if errors else 0)

func ship_start(seed_value:int) -> void:
	var file:=ProjectSettings.globalize_path("res://../qa/fixtures/0.14.0/pristine-start.json")
	var fitted:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(file))
	ship=fitted.voyage
	route=Route.new()
	route.start(ship,"ship_sandbox",seed_value)

func optional_signal() -> void:
	for seed_value in [1,3188,21101997,2147483646]:
		ship_start(seed_value)
		var estimate:=route.cost("origin","planet")+route.cost("planet","origin")
		var offer:Dictionary=route.freight_summary(ship)
		check(route.is_ship_start() and route.data.port=="origin" and route.data.yards.is_empty() and not route.yard_access(),"single ship in open space")
		check(route.can_refit() and not act("build_yard") and not act("unlock_yard"),"ship refits work independently of station services")
		check(estimate==20 and estimate<=ship.fuel and offer.destination=="planet" and offer.destination_name=="紫砂星" and offer.material=="silica" and offer.remaining_time==1200.0,"first signal identifies a reachable delivery and deadline")
		check(jump("planet") and route.data.freight.is_empty() and act("accept_bulk"),"ignore signal at first, then sign from another orbit")
		check(jump("origin") and ship.fuel==10 and reload() and route.freight_destination()=="planet","return to saved open-space coordinates for the quoted fuel")

func signal_to_handoff() -> void:
	ship_start(3188)
	if not check(act("accept_bulk") and not act("accept_bulk") and jump("planet"),"accept without a station and fly once"):return
	var wallet:int=ship.parts
	if not check(act("land",{"auto_team":true,"objective":"freight"}),"send a team to the signal material"):return
	for tick in 2800:
		route.step(0.1,ship)
		if not route.data.landed:break
	if not check(not route.data.landed and ship.materials.silica>=1,"team mines silica and brings it to the ship"):return
	var staged:int=min(2,ship.materials.silica)
	var spare:int=ship.materials.silica-staged
	ship.materials.silica=staged
	check(act("load_bulk") and reload() and route.freight_summary(ship).aboard==staged,"a sealed partial signal batch survives save and reload")
	check(act("deliver_bulk") and not act("deliver_bulk") and ship.parts==wallet+staged*2,"planet buoy signs only the cargo actually on board")
	check(route.freight_coach_stage()=="handoff" and reload() and route.freight_coach_stage()=="handoff","guidance hands over at the actual receiving point")
	ship.materials.silica=spare
	for outing in 4:
		if ship.materials.silica>=6-staged:break
		if not check(act("land",{"auto_team":true,"objective":"freight"}),"repeat the stock gathering"):return
		for tick in 2800:
			route.step(0.1,ship)
			if not route.data.landed:break
	check(act("load_bulk") and act("deliver_bulk") and ship.parts==wallet+12 and route.data.freight.is_empty(),"finish six materials, twelve parts exactly")
	check(act("accept_bulk") and route.freight_destination()=="wreck" and route.freight_size()==32 and route.freight_source_label()!="紫砂星补给浮标","next signal has a separate issuer, destination and cargo size")
	check(jump("origin") and route.freight_coach_stage()=="off","first-batch highlight disappears after departure")

func expired_cargo() -> void:
	ship_start(3188)
	if not check(act("accept_bulk") and jump("planet"),"start timed shipment"):return
	ship.materials.silica=4
	check(act("load_bulk"),"seal existing stock")
	var before:float=route.freight_summary(ship).remaining_time
	ship.paused=true
	route.step(9000,ship)
	check(before==route.freight_summary(ship).remaining_time,"paused clock never expires the order")
	ship.paused=false
	ship.materials.silica=Workshop.CAP-1
	route.step(1201,ship)
	check(ship.materials.silica==Workshop.CAP and route.data.freight.aboard==3 and not act("deliver_bulk") and not act("reclaim_bulk"),"expiry clears only cargo with a free stock slot")
	check(reload() and route.freight_summary(ship).expired,"expired overflow is a valid recoverable save")
	ship.materials.silica-=3
	check(act("reclaim_bulk") and not act("reclaim_bulk") and ship.materials.silica==Workshop.CAP and route.freight_size()==32,"reclaim once, then receive normal cargo offers")

func supply_return() -> void:
	ship_start(3188)
	if not check(jump("planet") and jump("origin") and jump("moon"),"captain may consume starting fuel on a round trip and another heading"):return
	if not check(ship.fuel==2 and route.needs_tow(ship) and route.port_actions(ship).any(func(a):return a.id=="tow" and a.enabled),"stranded ship sees an actionable tow at its own orbit"):return
	if not check(act("tow") and route.data.port=="dock" and not route.needs_tow(ship),"safe tow returns to the local unmanned supply buoy"):return
	check(act("refuel") and ship.fuel==100 and jump("origin") and not route.needs_tow(ship),"replenish and resume sailing without a yard or payment")
	for module in ship.modules:
		if module.id=="nav":module.broken=true
	check(route.needs_tow(ship),"disabled navigation can request assistance even with fuel")

func sector_destinations() -> void:
	ship_start(3188)
	check(act("accept_bulk") and jump("dock") and act("refuel") and jump("wreck") and jump("relay") and gate("east"),"travel to another sector while holding a signal")
	check(route.freight_summary(ship).sector=="0,0" and route.freight_destination_name()=="紫砂星" and not act("deliver_bulk"),"the original receiver never becomes a same-ID planet in a second sector")
	check(reload() and route.freight_destination_name()=="紫砂星","signed coordinates and receiving body survive a remote save")
	route.step(1500,ship)
	check(route.data.charts["0,0"].operations.signal_closed and not route.data.operations.has("signal_closed"),"deadline belongs to the issuer's sector while away")
	check(gate("west") and route.freight_size()==32 and route.freight_destination()=="wreck","expired signal is not reissued upon return")
	start(3188)
	var harbour:String=route.ports().dock.name
	var depot:String=route.ports().wreck.name
	check(act("accept_bulk") and jump("wreck") and jump("relay") and gate("east") and reload(),"old bulk cargo also travels across sectors")
	check(route.freight_source_label()==harbour and route.freight_destination_name()==depot,"original charter names retained on remote maps")

func older_consignment() -> void:
	var file:=ProjectSettings.globalize_path("res://../qa/fixtures/0.14.0/care-and-sealed-cargo.json")
	var saved:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(file))
	ship=saved.voyage.duplicate(true)
	route=Route.new()
	if not check(route.restore(saved.expedition) and not route.is_ship_start(),"0.14 sample uses original rules"):return
	check(route.freight_size()==32 and route.freight_destination()=="wreck" and not route.can_refit(),"preserve old goal and dock access")
	var old_parts:int=ship.parts
	check(jump("planet") and jump("wreck") and act("deliver_bulk") and ship.parts==old_parts+9 and route.data.freight.delivered==9,"old ship signs the nine sealed units at its original destination")
