extends SceneTree
## Isolate APPDATA and point STAR_DRIFTER_QA_PROFILE at that directory.
## Optional -- --legacy=DIR reads v0.3 running/save.json and won/save.json.

const Prologue = preload("res://scripts/sim.gd")
const Voyage = preload("res://scripts/voyage_sim.gd")
const Expedition = preload("res://scripts/expedition.gd")

var old = Prologue.new()
var ship = Voyage.new()
var nav = Expedition.new()
var problem := ""
var checks := 0

func _initialize() -> void:
	var profile := OS.get_environment("STAR_DRIFTER_QA_PROFILE").replace("\\", "/").trim_suffix("/")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/"):
		printerr("Use a temporary test profile for saves.")
		quit(2)
		return
	var legacy := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--legacy="):
			legacy = arg.trim_prefix("--legacy=")
	if not prepare_prologue(legacy) or not handover() or not construction() or not navigation():
		printerr("FAIL ", problem, " | ship: ", ship.data.get("message", ""))
		quit(1)
		return
	print("PASS voyage regression (", checks, " checks)")
	quit()

func test(condition: bool, label: String) -> bool:
	checks += 1
	if not condition and problem.is_empty():
		problem = label
	return condition

func prepare_prologue(legacy: String) -> bool:
	if legacy.is_empty():
		old.state.status = "won"
		old.state.stage = 5
		old.state.cabins.power.items.append({"id":"reactor","x":0,"y":1,"broken":false,"installing":false})
		old.state.cabins.bridge.items.append({"id":"nav","x":3,"y":0,"broken":false,"installing":false})
		return true
	for status in ["running", "won"]:
		var fixture := legacy.path_join(status).path_join("save.json")
		var file := FileAccess.open(fixture, FileAccess.READ)
		if not test(file != null, "read " + fixture): return false
		var expected: Dictionary = JSON.parse_string(file.get_as_text())
		file.close()
		var destination := ProjectSettings.globalize_path("user://save.json")
		if not test(DirAccess.copy_absolute(fixture, destination) == OK, "install v0.3 save fixture"): return false
		var checkpoint := legacy.path_join(status).path_join("checkpoint.json")
		if FileAccess.file_exists(checkpoint):
			DirAccess.copy_absolute(checkpoint, ProjectSettings.globalize_path("user://checkpoint.json"))
		old = Prologue.new()
		if not test(old.load_game(), "read real v0.3 " + status + " save"): return false
		if not test(old.state.status == status and old.state.stage == expected.stage and old.state.elapsed == expected.elapsed, "restore old stage without restarting"): return false
		if not test(not old.state.has("voyage") and old.state.parts == expected.parts and old.state.cabins == expected.cabins, "preserve pre-voyage stores and cabin contents"): return false
	return true

func handover() -> bool:
	ship.from_prologue(old)
	for key in ["parts", "power", "food", "oxygen", "fuel"]:
		if not test(is_equal_approx(ship.data.inherited[key], old.state[key]), "inherit " + key): return false
	if not test(ship.data.parts == old.state.parts + ship.data.departure_grant, "explicit departure supplies"): return false
	var item_count := 0
	for room in old.state.cabins:
		var origin = ship.data.origins[room]
		for item in old.state.cabins[room].items:
			item_count += 1
			var x := int(origin[0] if origin is Array else origin.x) + int(item.x)
			var y := int(origin[1] if origin is Array else origin.y) + int(item.y)
			var migrated: Dictionary = ship.item_at(x, y)
			if not test(migrated.get("id") == item.id and migrated.get("broken") == item.broken, "migrate " + item.id): return false
	if not test(ship.data.modules.size() == item_count, "no lost or duplicate modules"): return false
	for i in old.state.crew.size():
		for key in ["name", "hp", "hunger", "energy"]:
			if not test(ship.data.crew[i][key] == old.state.crew[i][key], "crew handover " + key): return false
	return true

func find_site(action: String, options: Dictionary = {}) -> Dictionary:
	var area: Rect2i = ship.bounds().grow(1)
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var payload := options.merged({"x": x, "y": y})
			if ship.preview(action, payload) == "": return payload
	return {}

func perform(action: String, payload: Dictionary = {}) -> bool:
	return test(ship.command(action, payload), "action " + action + " " + str(payload))

func geometry() -> Dictionary:
	return {"cells":ship.data.cells.duplicate(true), "doors":ship.data.doors.duplicate(true), "modules":ship.data.modules.duplicate(true), "parts":ship.data.parts}

func construction() -> bool:
	var before := geometry()
	if not test(not ship.command("hull", {"x":9000,"y":9000}) and geometry() == before, "reject detached/out-of-bounds construction atomically"): return false
	var mixed := {"cells":[[-1,0],[-10,-10]]}
	if not test(not ship.command("hull", mixed) and geometry() == before, "no partial cost or floor when a batch has a disconnected island"): return false
	var rooms_before: int = ship.data.rooms.size()
	var bulkhead := {"x":5, "y":1}
	if not perform("erase",bulkhead) or not test(ship.data.rooms.size() < rooms_before, "removing a bulkhead joins original cabins"): return false
	if not perform("wall",bulkhead) or not test(ship.data.rooms.size() == rooms_before, "partition splits cabins and recomputes recipes"): return false
	if not perform("undo") or not perform("undo") or not test(geometry() == before, "undo both changes preserves supplies"): return false
	for action in ["hull", "wall", "door"]:
		var site := find_site(action)
		if not test(not site.is_empty(), "has valid site for " + action): return false
		if not perform(action, site) or not test(geometry() != before, "applied " + action): return false
		if action == "door":
			var door_key := "%d,%d" % [site.x,site.y]
			var formerly_open: bool = ship.data.doors[door_key]
			if not perform("toggle_door", site) or not test(bool(ship.data.doors[door_key]) != formerly_open, "door controls connectivity"): return false
			if not perform("toggle_door", site): return false
		for attempt in 4:
			if geometry() == before: break
			if not perform("undo"): return false
		if not test(geometry() == before, "undo " + action + " restores geometry and budget"): return false
	var bed := find_site("install", {"module":"bed","rot":0})
	if not test(not bed.is_empty(), "find room to furnish") or not perform("install", bed): return false
	ship.step(25.0)
	var item: Dictionary = ship.item_at(bed.x, bed.y)
	var uid = item.uid
	var to := find_site("move_module", {"uid":uid, "rot":1})
	if not test(not to.is_empty(), "find moved and rotated placement") or not perform("move_module", to): return false
	var moved: Dictionary = ship.item_at(to.x,to.y)
	if not test(moved.uid == uid and int(moved.w) == 2 and int(moved.h) == 1, "move keeps identity and rotates rectangular footprint"): return false
	var rotated := false
	for machine in ship.data.modules:
		if int(machine.w) == int(machine.h) or ship.preview("rotate", {"uid":machine.uid}) != "": continue
		var previous_w: int = machine.w
		var previous_h: int = machine.h
		if not perform("rotate", {"uid":machine.uid}): return false
		var turned: Dictionary = ship.item_at(machine.x,machine.y)
		if not test(turned.w == previous_h and turned.h == previous_w, "rotate rectangular footprint in place"): return false
		if not perform("undo"): return false
		rotated = true
		break
	if not test(rotated, "ship has a rectangular module with rotation clearance"): return false
	if not perform("remove", {"uid":uid}): return false
	if not test(ship.item_at(to.x,to.y).is_empty(), "dismantling frees occupied space"): return false
	if not perform("undo") or not test(ship.item_at(to.x,to.y).get("uid") == uid, "undo recovers removed module"): return false
	var reloaded = Voyage.new()
	var json_data = JSON.parse_string(JSON.stringify(ship.data))
	if not test(reloaded.restore(json_data), "voyage JSON round trip"): return false
	if not test(reloaded.item_at(to.x,to.y).get("uid") == uid and reloaded.data.parts == ship.data.parts, "saved layout and stores"): return false
	ship = reloaded
	var path_found := false
	for cell in ship.data.cells:
		if ship.data.cells[cell] != "floor": continue
		var coords: PackedStringArray = cell.split(",")
		var x := int(coords[0]); var y := int(coords[1])
		var path: Array = ship.path_to(2,x,y)
		if path.size() < 2 or path.size() > 6: continue
		if not perform("move", {"index":2,"x":x,"y":y}): return false
		for t in range(80):
			ship.step(0.25)
			if ship.data.crew[2].job != "walk": break
		if not test(Vector2(ship.data.crew[2].x,ship.data.crew[2].y).is_equal_approx(Vector2(x,y)), "crew follows rebuilt passageway"): return false
		path_found = true
		break
	if not test(path_found, "find reachable test destination"): return false
	return true

func navigation() -> bool:
	nav.start(ship.data)
	if not test(nav.data.port == "dock" and nav.data.baseline == ship.data.cells.size(), "charted departure baseline"): return false
	if not test(not nav.act("jump", {"to":"planet"}, ship.data), "must travel along mapped links"): return false
	if not action("refuel") or not claim_once(): return false
	if not test(not nav.act("commission", {}, ship.data), "new hull space required for commission"): return false
	for i in 6:
		var tile := find_site("hull")
		if not test(not tile.is_empty(), "extension tile %d" % i) or not perform("hull", tile): return false
	if not test(nav.extra(ship.data) == 6, "six net new cells count toward mission"): return false
	if not action("commission"): return false
	if not test(not nav.act("commission", {}, ship.data), "commission cannot be paid twice"): return false
	if not jump("grove") or not claim_once(): return false
	if not jump("dock") or not action("refuel") or not jump("wreck") or not claim_once(): return false
	if not test(nav.data.coil, "receive wreck relay coil"): return false
	if not jump("relay") or not test(not nav.act("activate", {}, ship.data), "crystal required at relay"): return false
	if not jump("planet") or not action("land", {"index":0}): return false
	ship.step(0.25)
	if not test(ship.data.away_crew == 0 and ship.data.crew_demand == 2 and not ship.command("salvage", {"index":0}), "landing party leaves only two crew available aboard"): return false
	if not test(not nav.act("jump", {"to":"relay"}, ship.data) and nav.data.landed, "flight waits for landing crew"): return false
	if not test(not nav.act("walk", {"to":"vein"}, ship.data), "terrain graph rejects cross-map walk"): return false
	if not test(not nav.act("contact", {"topic":"greet"},ship.data), "keeper only at the spring camp"): return false
	if not action("walk", {"to":"spring"}) or not test(not nav.act("walk",{"to":"ridge"},ship.data), "hidden route starts locked"): return false
	if not test(not nav.act("contact",{"topic":"trade"},ship.data), "meet the keeper before trading"): return false
	if not action("contact",{"topic":"greet"}) or not action("contact",{"topic":"route"}):return false
	var pre_trade := [ship.data.food,ship.data.parts]
	if not action("contact",{"topic":"trade"}):return false
	if not test(ship.data.food == pre_trade[0]-3 and ship.data.parts == pre_trade[1]+8, "keeper exchanges quoted goods"):return false
	if not test(not nav.act("contact",{"topic":"trade"},ship.data), "prevent duplicate keeper exchange"):return false
	if not action("contact",{"topic":"assist"}) or not test(nav.data.contact.aided and nav.data.charge == 6, "repair spring pump recharges expedition"):return false
	if not action("walk", {"to":"ridge"}) or not action("survey") or not action("walk", {"to":"vein"}): return false
	if not action("survey") or not test(nav.data.crystal and nav.data.charge == 1, "crystal recovered and ground battery spent"): return false
	var loot: int = ship.data.parts
	if not test(not nav.act("survey", {}, ship.data) and ship.data.parts == loot, "cannot duplicate survey loot"): return false
	if not round_trip() or not test(nav.data.landed and nav.data.site == "vein" and nav.data.crystal, "resume exact landing party site"): return false
	if not test(nav.data.contact.traded and nav.data.contact.map and nav.data.contact.aided, "keeper remembers past help after reload"):return false
	if not action("return_ship") or not test(ship.data.away_crew == -1, "landing party rejoins crew") or not jump("relay") or not action("activate"): return false
	var reward: int = ship.data.parts
	if not test(nav.data.beacon and not nav.act("activate", {}, ship.data) and ship.data.parts == reward, "single activation reward"): return false
	if not action("tow") or not action("refuel") or not jump("wreck"): return false
	return test(nav.data.beacon and not nav.act("claim", {}, ship.data), "postmission freely travels; past rewards stay spent")

func action(id: String, payload: Dictionary = {}) -> bool:
	return test(nav.act(id, payload, ship.data), "expedition " + id + " " + nav.message)

func claim_once() -> bool:
	if not action("claim"): return false
	var amounts := [ship.data.parts,ship.data.food,ship.data.fuel]
	return test(not nav.act("claim", {}, ship.data) and amounts == [ship.data.parts,ship.data.food,ship.data.fuel], "one supply cache per port")

func round_trip() -> bool:
	old.state.voyage = ship.data.duplicate(true)
	old.state.expedition = nav.data.duplicate(true)
	if not test(old.save_game(), "persist voyage + expedition in campaign slot"): return false
	var restored = Prologue.new()
	if not test(restored.load_game(), "load parent slot containing voyage"): return false
	var rebuilt = Voyage.new()
	var chart = Expedition.new()
	if not test(rebuilt.restore(restored.state.voyage) and chart.restore(restored.state.expedition), "restore both chapter models"): return false
	old = restored
	ship = rebuilt
	nav = chart
	return true

func jump(port: String) -> bool:
	var initial: float = ship.data.fuel
	var price: int = nav.cost(nav.data.port, port)
	if not action("jump", {"to":port}) or not test(ship.data.fuel == initial - price, "debit route fuel once"): return false
	if not test(not nav.act("jump", {"to":port}, ship.data) and ship.data.fuel == initial-price, "reject duplicate jump while in transit"): return false
	if nav.data.jumps == 1:
		if not perform("pause"): return false
		var remaining: float = nav.data.flight
		nav.step(30,ship.data)
		if not test(nav.data.flight == remaining, "pause suspends transit") or not round_trip(): return false
		if not test(nav.data.dest == port and ship.data.fuel == initial-price, "restore paid in-flight route") or not perform("pause"): return false
	nav.step(30,ship.data)
	return test(nav.data.port == port and nav.data.dest == "" and nav.data.visited.get(port,false), "arrive at " + port)
