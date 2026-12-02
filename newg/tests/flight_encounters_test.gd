extends SceneTree

const Contacts = preload("res://scripts/flight_encounters.gd")
const SEED := 3188
const SECTOR := "0,0"
const START := Vector2(14,9.5)
const PLANET := Vector2(21,10.5)
const CRATE := "0,0/cache"
const CLOUD := "0,0/storm"
var checks := 0
var failures := 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ",message)

func vessel(count: int) -> Dictionary:
	var ship := {"parts":12,"power":30.0,"modules":[],"rooms":[{"powered":true,"modules":[]}],"hauls":{}}
	for i in count:
		ship.modules.append({"uid":i+1,"id":"nav","broken":false})
		ship.rooms[0].modules.append(i+1)
	return ship

func scan(nav: Dictionary, ship: Dictionary, a: Vector2, b: Vector2) -> Array[String]:
	return Contacts.scan(nav,SEED,SECTOR,START,PLANET,a,b,ship)

func act(nav: Dictionary, ship: Dictionary, point: Vector2, id: String, action: String) -> bool:
	return Contacts.resolve(nav,SEED,SECTOR,START,PLANET,point,ship,id,action).ok

func reload(nav: Dictionary) -> Dictionary:
	return JSON.parse_string(JSON.stringify(nav))

func detection_and_equipment() -> void:
	var first := Contacts.layout(SEED,SECTOR,START,PLANET)
	check(first == Contacts.layout(SEED,SECTOR,START,PLANET),"same seed and sector have stable coordinates")
	check(first != Contacts.layout(1000,SECTOR,START,PLANET),"other seeds change the route encounter layout")
	var one := vessel(1)
	var two := vessel(2)
	var small := Contacts.sensor_range(one)
	var large := Contacts.sensor_range(two)
	check(large > small,"operating a second navigation station extends scanner range")
	two.modules[1].broken = true
	check(is_equal_approx(Contacts.sensor_range(two),small),"damaged scanner grants no range")
	two.modules[1].broken = false
	two.modules[1].site = {}
	check(is_equal_approx(Contacts.sensor_range(two),small),"unfinished scanner grants no range")
	two.modules[1].erase("site")
	two.hauls["2"] = {"leg":"carry"}
	check(is_equal_approx(Contacts.sensor_range(two),small),"carried scanner grants no range")
	two.hauls.clear()
	two.rooms[0].powered = false
	check(Contacts.sensor_range(two) < small,"an unpowered deck does not extend scanner range")
	two.rooms[0].powered = true
	var point: Vector2 = first.cache - Vector2(0.0,(large+small)*0.5)
	var a := {"encounters":{}}
	var b := {"encounters":{}}
	check(Contacts.visible(a,SEED,SECTOR,START,PLANET,point,two).is_empty() and a.encounters.is_empty(),"rendering the chart cannot reveal a signal")
	scan(a,one,point,point)
	scan(b,two,point,point)
	check(not a.encounters.has(CRATE) and b.encounters.get(CRATE) == "seen","two stations detect the identical target sooner")
	check(scan(b,two,point,point).is_empty(),"remaining inside sensor range never repeats the discovery")
	check(Contacts.valid(reload(b).encounters),"detected signal survives a JSON round trip")
	check(not Contacts.valid({"0,00/cache":"seen"}) and not Contacts.valid({CLOUD:"recovered"}) and not Contacts.valid({"0,0/ghost":"seen"}),"corrupt positions, outcomes and contact kinds are rejected")

func responses() -> void:
	var ship := vessel(1)
	var nav := {"encounters":{}}
	var p := Contacts.layout(SEED,SECTOR,START,PLANET)
	check(not act(nav,ship,p.cache,CRATE,"investigate"),"cannot collect an undiscovered target by id")
	scan(nav,ship,p.cache,p.cache)
	var distance := Vector2(0.0,Contacts.PICKUP_RANGE + 0.1)
	check(not act(nav,ship,p.cache + distance,CRATE,"investigate"),"out of reach, no cargo received")
	ship.parts = Contacts.Workshop.CAP - 1
	check(not act(nav,ship,p.cache,CRATE,"investigate") and nav.encounters[CRATE] == "seen","full inventory retains cargo for a later visit")
	ship.parts = 12
	check(act(nav,ship,p.cache,CRATE,"investigate") and ship.parts == 16,"nearby cargo yields four real parts")
	nav = reload(nav)
	check(not act(nav,ship,p.cache,CRATE,"investigate") and ship.parts == 16,"resolved salvage cannot be claimed twice after reload")
	var warn_pos: Vector2 = p.storm + Vector2(0,1.7)
	scan(nav,ship,warn_pos,warn_pos)
	check(nav.encounters[CLOUD] == "seen","storm warning is available outside the damaging core")
	var early := {"encounters":{}}
	var radio_contact: Vector2 = p.storm + Vector2(0,3.9)
	scan(early,ship,radio_contact,radio_contact)
	check(early.encounters.get(CLOUD) == "seen" and ship.power == 30,"the radio warning gives the pilot several cells to react")
	ship.power = 1
	check(not act(nav,ship,warn_pos,CLOUD,"shield") and ship.power == 1,"insufficient power rejects shielding")
	ship.power = 30
	check(act(nav,ship,warn_pos,CLOUD,"shield") and ship.power == 28,"shield command consumes the displayed charge")
	nav = reload(nav)
	scan(nav,ship,warn_pos,p.storm)
	check(ship.power == 28 and nav.encounters[CLOUD] == "shielded" and not act(nav,ship,p.storm,CLOUD,"shield"),"shield survives a reload and an actual crossing")
	check(Contacts.visible(nav,SEED,"1,0",START,PLANET,PLANET,ship).is_empty(),"old-sector records do not reveal the neighbouring sector")
	var neighbour := Contacts.layout(SEED,"1,0",START,PLANET)
	Contacts.scan(nav,SEED,"1,0",START,PLANET,neighbour.cache,neighbour.cache,ship)
	check(nav.encounters[CRATE] == "recovered" and nav.encounters["1,0/cache"] == "seen","same kinds in different sectors are independent")

func crossing_and_detour() -> void:
	for steps in [27,81]:
		var ship := vessel(1)
		var nav := {"encounters":{}}
		var previous := START
		var warned := -1
		var crossed := -1
		for tick in range(1,steps+1):
			var point := START.lerp(PLANET,float(tick)/steps)
			scan(nav,ship,previous,point)
			if warned == -1 and nav.encounters.get(CLOUD) == "seen": warned = tick
			if crossed == -1 and nav.encounters.get(CLOUD) == "crossed": crossed = tick
			previous = point
		check(warned > 0 and crossed > warned and ship.power == 22,"route gives advance warning and charges one impact at both step rates")
		nav = reload(nav)
		scan(nav,ship,PLANET,START)
		check(ship.parts == 12 and ship.power == 22,"skipping salvage and returning through a settled storm has no further charge")
	var ship := vessel(1)
	var nav := {"encounters":{}}
	var storm: Vector2 = Contacts.layout(SEED,SECTOR,START,PLANET).storm
	var edge := storm + Vector2(0,1.5)
	scan(nav,ship,edge,edge)
	scan(nav,ship,edge,storm+Vector2(0,6))
	check(nav.encounters[CLOUD] == "avoided" and ship.power == 30,"changing heading and passing outside the core resolves without damage")
	scan(nav,ship,storm+Vector2(0,6),storm)
	check(ship.power == 30,"a storm that has drifted away cannot charge another impact")

func live_first_flight() -> void:
	var file := ProjectSettings.globalize_path("res://../qa/fixtures/0.14.0/pristine-start.json")
	var ship: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file)).voyage
	var route = preload("res://scripts/expedition.gd").new()
	route.start(ship,"free_sandbox",SEED)
	check(route.act("nav_auto",{"target":"planet"},ship),"captain plots the actual initial planetary route")
	for step in 180:
		route.step_game_time(0.1,ship)
		if route.data.nav.encounters.get(CLOUD) == "seen": break
	var action_available := false
	for row in route.flight_contacts(ship):
		if row.id == CLOUD: action_available = row.can_act
	check(action_available and route.data.dest == "planet","captain can act on an approaching hazard before the first arrival")
	var battery: float = ship.power
	check(route.act("flight_encounter",{"id":CLOUD,"choice":"shield"},ship) and is_equal_approx(ship.power,battery-2),"expedition charges power and keeps the chosen course")
	var stored := reload(route.data)
	var replacement = preload("res://scripts/expedition.gd").new()
	check(replacement.restore(stored),"active flight and settled hazard are valid on reload")
	for step in 180:
		replacement.step_game_time(0.1,ship)
		if replacement.data.dest == "": break
	check(replacement.data.port == "planet" and replacement.data.nav.encounters[CLOUD] == "shielded" and is_equal_approx(ship.power,battery-2),"restored ship reaches the planet without repeating the storm debit")

func _initialize() -> void:
	detection_and_equipment()
	responses()
	crossing_and_detour()
	live_first_flight()
	print("Flight contacts: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)
