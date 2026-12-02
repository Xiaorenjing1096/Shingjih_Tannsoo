extends "res://tests/planet_survey_test.gd"

func _initialize() -> void:
	material_to_upgrade()
	sector_and_legacy()
	print("Ship refits: %d checks, %d failures"%[checks,errors])
	quit(1 if errors else 0)

func project(id:String) -> Dictionary:
	for row in route.refit_offers(ship):
		if row.id==id:return row
	return {}

func track(id:String) -> bool:return route.act("track_refit",{"id":id},ship)
func install(id:String) -> bool:return route.act("install_refit",{"id":id},ship)

func material_to_upgrade() -> void:
	start(3188)
	var pack:=project("field_pack")
	var valve:=project("fuel_valve")
	check(pack.port=="moon" and pack.material=="ore" and pack.need==4 and pack.step=="source","reachable first satellite")
	check(valve.material=="silica" and valve.source_body==route.ports()[valve.port].name,"alternate material and real planet name")
	check(not pack.tracked and not valve.tracked and not track("unknown"),"free flight until a valid selection")
	check(track("fuel_valve") and track("field_pack") and route.data.refits.active=="field_pack","switch the plan without a deposit")
	if not check(jump(pack.port) and land(0),"launch at source"):return
	if not check(route.act("field_order",{"index":0,"to":pack.site,"job":"gather"},ship),"dispatch actual ground worker"):return
	for n in 300:
		route.step(0.1,ship)
		if route.data.team[0].phase=="idle":break
	pack=project("field_pack")
	var haul:int=pack.aboard
	check(pack.have==0 and haul>=pack.need and pack.step=="return" and not pack.can_deliver,"samples aboard can prompt recall but cannot pay")
	if not check(not install("field_pack") and reload(),"no ground payment; in-mission save preserved"):return
	check(project("field_pack").aboard==haul and project("field_pack").tracked,"hold and tracked plan restored")
	if not check(act("return_ship") and jump("dock"),"all crew and ore make it back to port"):return
	check(project("field_pack").step=="return" and not install("field_pack") and ship.materials.ore==haul,"orbit is not an equipped yard")
	if not check(act("unlock_yard") and act("dock_yard"),"dock at the commissioned yard"):return
	check(project("field_pack").can_deliver and project("field_pack").step=="install","real workshop can install")
	check(not install("fuel_valve") and ship.materials.ore==haul,"cannot deliver an untracked project")
	if not check(install("field_pack") and ship.materials.ore==haul-4,"deduct exactly the quoted ore"):return
	if not check(reload(),"save long-term ship upgrade"):return
	check(project("field_pack").completed and project("field_pack").step=="done" and not track("field_pack") and not install("field_pack"),"save and retry do not grant two installations")
	check(track("fuel_valve") and not install("fuel_valve") and ship.materials.silica==0,"missing crystals do not debit ship")
	ship.materials.silica=7
	var original:int=route.cost("dock","moon")
	check(install("fuel_valve") and ship.materials.silica==3,"stock already collected can be used")
	var discounted:int=route.cost("dock","moon")
	check(discounted==maxi(4,original-2),"drive upgrade modifies the displayed edge price")
	var before:float=ship.fuel
	if not check(jump("moon") and ship.fuel==before-discounted,"normal flight actually pays the new fee"):return
	if not check(land(0) and route.data.charge==8,"real launch issues the extra battery"):return
	check(route.cost("landing","ridge",route.trails())==1,"drive upgrade does not discount walking")
	route.data.surveyed.signal_effect="condenser"
	check(route.field_capacity(3)==16,"condenser, three crew and battery rack stack")
	route.data.operations.mapped=true
	check(route.cost("dock","moon")==maxi(4,original-5),"local survey stacks with drive upgrade down to route floor")

func sector_and_legacy() -> void:
	start(4195)
	for seed_value in [1,2,3,4,78,109,3188]:
		start(seed_value)
		for row in route.refit_offers(ship):
			check(route.planet_info(row.port).deposits[row.site].material==row.material,"suggested deposit matches actual geology")
	var old:Dictionary=route.data.duplicate(true)
	old.erase("refits")
	if not check(route.restore(old) and route.data.refits.active=="" and route.data.refits.installed.is_empty(),"old sandbox gains empty refit log"):return
	if not check(track("fuel_valve") and jump("wreck") and jump("relay") and gate("east"),"carry a plan into a new sector"):return
	var remote:=project("fuel_valve")
	check(remote.tracked and remote.source_sector=="1,0" and remote.source_body==route.ports()[remote.port].name,"plan and cost persist; prospecting source is local")
	if not check(act("build_yard") and act("dock_yard"),"remote owned yard commissioned"):return
	ship.materials.silica=4
	if not check(install("fuel_valve") and gate("west") and reload(),"finish away from home and return"):return
	check(project("fuel_valve").completed and not install("fuel_valve"),"upgrade lives on ship across sectors and saves")
	var tampered:Dictionary=route.data.duplicate(true)
	tampered.refits.active="fuel_valve"
	check(not Route.new().restore(tampered),"reject a completed plan simultaneously tracked")
	tampered.refits={"installed":{"fuel_valve":1},"active":""}
	check(not Route.new().restore(tampered),"invalid installation record rejected")
	route.start(ship,"tutorial",123)
	check(route.refit_offers(ship).is_empty() and not track("fuel_valve") and not install("fuel_valve"),"shipyard tutorial remains distinct")
