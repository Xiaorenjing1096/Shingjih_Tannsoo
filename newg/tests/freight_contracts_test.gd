extends "res://tests/planet_survey_test.gd"

const Ship = preload("res://scripts/voyage_sim.gd")
const Prologue = preload("res://scripts/sim.gd")
const Freight = preload("res://scripts/freight_contracts.gd")

func _initialize() -> void:
	var deck=Ship.new()
	deck.from_prologue(Prologue.new())
	var original:=Freight.capacity(deck.data)
	check(original==12,"standard freight lashings plus the working cargo room")
	var starter:Dictionary=deck.data.duplicate(true)
	for x in [20,23]:
		if not check(deck.command("install",{"module":"rack","x":x,"y":8,"index":0}),"order a rack for the spare room"):break
		check(Freight.capacity(deck.data)==original,"unfinished equipment earns no slots")
		for tick in 800:
			deck.step(0.1)
			if not deck.item_at(x,8).has("site"):break
	check(Freight.capacity(deck.data)==20,"commissioning a second two-rack bay adds eight slots")
	var ordinary:=run_order(starter)
	var extended:=run_order(deck.data)
	check(ordinary==3 and extended==2,"same route and order needs three deliveries or two after refit")
	var bay:Dictionary=deck.room_at(20,8)
	for x in [20,23]:
		if not check(deck.command("install",{"module":"rack","x":x,"y":6,"index":0}),"add racks to the new bay"):break
		for tick in 800:
			deck.step(0.1)
			if not deck.item_at(x,6).has("site"):break
	var tight:=Freight.capacity(deck.data)
	check(tight==original+int(bay.area),"additional racks limited by usable deck area")
	check(deck.command("hull",{"x":24,"y":6}) and Freight.capacity(deck.data)==tight+1,"physical hull extension creates one more freight slot")
	targeted_mission()
	sector_and_legacy()
	print("Bulk freight: %d checks, %d failures"%[checks,errors])
	quit(1 if errors else 0)

func run_order(layout:Dictionary) -> int:
	start(3188)
	var bays:Array=layout.rooms.filter(func(room):return room.type=="cargo")
	for room in bays:ship.rooms.append(room.duplicate(true))
	for rack in layout.modules:
		if rack.id=="rack":ship.modules.append(rack.duplicate(true))
	if not check(act("accept_bulk") and not act("accept_bulk") and not act("load_bulk"),"optional contract signed once at a real port"):return 0
	if not check(jump("moon") and land(0) and walk("ridge") and act("gather"),"collect contract ore on the surface"):return 0
	check(not act("load_bulk"),"samples cannot be sealed on the surface")
	if not check(act("return_ship") and ship.materials.ore>0,"lander's manifest enters stock first"):return 0
	ship.materials.ore=Freight.ORDER_SIZE # Same prepared raw-material stock for both layouts.
	var payout:int=ship.parts
	var count:=0
	check(route.freight_coach_stage()=="first","first shipment is coached")
	while not route.data.freight.is_empty() and count<9:
		var before:int=ship.materials.ore
		if not check(act("load_bulk") and not act("load_bulk"),"seal a batch once at its source"):return 0
		var batch:int=route.data.freight.aboard
		check(batch==mini(before,Freight.capacity(ship)) and ship.materials.ore==before-batch,"real materials debit matches physical bay capacity")
		if not check(act("jump",{"to":"planet"}) and reload() and route.data.freight.aboard==batch and not act("deliver_bulk") and route.step(20,ship),"sealed freight and order survive in-flight save"):return 0
		if not check(jump("wreck"),"reach the designated delivery port"):return 0
		if count==0:
			var wallet:int=ship.parts
			ship.parts=Workshop.CAP
			check(not act("deliver_bulk") and route.freight_coach_stage()=="first","a refused receipt does not dismiss the lesson")
			ship.parts=wallet
		if not check(act("deliver_bulk") and not act("deliver_bulk"),"partial handoff and duplicate click"):return 0
		count+=1
		if count==1 and not route.data.freight.is_empty():
			check(reload() and route.freight_coach_stage()=="handoff","first partial receipt survives reload as a quiet handoff")
			check(not act("jump",{"to":"wreck"}) and route.freight_coach_stage()=="handoff","an invalid departure keeps the handoff")
			var previous:Dictionary=route.data.duplicate(true)
			previous.erase("freight_coach")
			var migrated=Route.new()
			check(migrated.restore(previous) and migrated.freight_coach_stage()=="off","older captains with a receipt skip introductory guidance")
		elif count>1:
			check(route.freight_coach_stage()=="off","later receipts do not repeat the handoff")
		if route.data.freight.is_empty():break
		check(route.data.freight.delivered==Freight.ORDER_SIZE-ship.materials.ore and route.data.freight.aboard==0,"delivery progress persists")
		if not check(jump("dock") and act("refuel") and jump("moon"),"plan the next pickup through a refuel stop"):return 0
		check(reload() and route.freight_coach_stage()=="off","later travel remains independent after save and load")
	check(ship.parts==payout+Freight.ORDER_SIZE+Freight.COMPLETION_BONUS and ship.materials.ore==0,"reward paid per unit plus completion exactly once")
	if not check(reload() and jump("dock") and not act("accept_bulk") and route.data.operations.bulk_completed,"local contract remains paid on return"):return 0
	return count

func targeted_mission() -> void:
	var found:=false
	for seed_value in range(1,40):
		start(seed_value)
		if not act("accept_bulk") or not jump("moon") or not jump("planet"):continue
		var site:=Freight.pickup_site(route)
		if site=="" or site in route.Mission.launch_sites(route,"gather",ship):continue
		if not check(act("land",{"auto_team":true,"objective":"freight"}),"launch specific order beside normal exploration"):return
		check(route.data.mission.goals==[{"site":site,"job":"gather"}],"order targets its actual outlying deposit")
		for tick in 1500:
			route.step(0.1,ship)
			if not route.data.landed:break
		check(not route.data.landed and ship.materials.ore>0 and Survey.amount(ship.materials)==ship.materials.ore,"gather requested ore and automatically return")
		found=true
		break
	check(found,"different planet geology exercises a site skipped by general gathering")

func sector_and_legacy() -> void:
	start(3188)
	var legacy:Dictionary=route.data.duplicate(true)
	legacy.erase("freight")
	legacy.erase("freight_coach")
	check(route.restore(legacy) and route.data.freight.is_empty() and route.freight_coach_stage()=="first","old save without freight history can learn its first order")
	var veteran:Dictionary=legacy.duplicate(true)
	veteran.charts["1,0"]=route._local_record()
	veteran.charts["1,0"].operations.bulk_completed=true
	var migrated=Route.new()
	check(migrated.restore(veteran) and migrated.freight_coach_stage()=="off","archived receipt from another sector is remembered")
	var malformed:Dictionary=legacy.duplicate(true)
	malformed["freight_coach"]="unknown"
	check(not migrated.restore(malformed),"invalid coach state rejected")
	if not check(act("accept_bulk") and jump("moon"),"begin regional contract"):return
	ship.materials.ore=9
	if not check(act("load_bulk") and route.data.freight.aboard==4 and jump("planet") and jump("relay") and gate("east"),"basic deck works without a cargo room"):return
	check(not act("deliver_bulk") and route.data.freight.aboard==4 and reload(),"regional consignment travels with ship across the gate")
	if not check(gate("west") and jump("wreck") and act("deliver_bulk"),"pay only in signing sector"):return
	var invalid:Dictionary=route.data.duplicate(true)
	invalid.freight.delivered=Freight.ORDER_SIZE
	check(not Route.new().restore(invalid),"reject active but fully paid freight")
	invalid=route.data.duplicate(true)
	invalid.operations.bulk_completed=true
	check(not Route.new().restore(invalid),"reject a second active consignment for a settled sector")
	route.start(ship,"tutorial",3188)
	check(not act("accept_bulk"),"sandbox order absent from the chapter")
