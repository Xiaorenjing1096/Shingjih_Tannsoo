extends SceneTree
## Exercise the optional spring encounter using the normal expedition actions.
## This regression runs entirely in memory and never writes a player save.

const Prologue = preload("res://scripts/sim.gd")
const Voyage = preload("res://scripts/voyage_sim.gd")
const Expedition = preload("res://scripts/expedition.gd")

var ship = Voyage.new()
var expedition = Expedition.new()
var checks := 0
var failed := false

func _initialize() -> void:
	if arrive_at_spring():
		var before: Dictionary = expedition.data.duplicate(true)
		before.erase("contact")
		var ship_before: Dictionary = ship.data.duplicate(true)
		if restore_pair(before,ship_before):
			test(expedition.data.has("contact"), "old expedition save receives contact defaults")
			exercise_encounter()
		if restore_pair(before,ship_before):
			exercise_other_order()
		if restore_pair(before,ship_before):
			finish_without_contact()
	if failed: quit(1)
	else:
		print("PASS optional contact regression (",checks," checks)")
		quit()

func test(ok: bool, reason: String) -> bool:
	checks += 1
	if not ok:
		failed = true
		printerr("FAIL ",reason," | ",expedition.message)
	return ok

func act(action: String, args: Dictionary = {}) -> bool:
	return expedition.act(action,args,ship.data)

func ask(topic: String) -> bool:
	return act("contact", {"topic": topic})

func stores() -> Array:
	return [int(ship.data.food),int(ship.data.parts),int(expedition.data.charge)]

func jump(to: String) -> bool:
	if not test(act("jump",{"to":to}),"jump to "+to): return false
	expedition.step(15.0,ship.data)
	return test(expedition.data.port==to,"arrive at "+to)

func arrive_at_spring() -> bool:
	var starter=Prologue.new()
	starter.state.cabins.power.items.append({"id":"reactor","x":0,"y":1,"broken":false})
	if not test(ship.from_prologue(starter),"build ship"): return false
	expedition.start(ship.data)
	if not test(act("refuel"),"receive departure fuel"): return false
	if not test(ship.command("install",{"module":"nav","x":3,"y":0}),"install navigation"): return false
	ship.step(25.0)
	if not test(ship.command("hull",{"x":-1,"y":0,"w":1,"h":6}),"prepare six deck tiles"): return false
	if not test(not ask("greet"),"reject contact aboard ship"): return false
	if not jump("wreck") or not test(act("claim"),"pick up relay coil") or not jump("planet"): return false
	if not test(act("land",{"index":2}),"land on planet"): return false
	if not test(not ask("greet"),"reject contact away from spring"): return false
	return test(act("walk",{"to":"spring"}),"reach the spring")

func restore_pair(saved: Dictionary, vessel: Dictionary) -> bool:
	ship=Voyage.new()
	expedition=Expedition.new()
	var restored: Variant=JSON.parse_string(JSON.stringify(saved))
	return test(ship.restore(JSON.parse_string(JSON.stringify(vessel))),"restore ship") and test(expedition.restore(restored),"restore expedition")

func exercise_encounter() -> void:
	var old:=stores()
	test(not ask("trade") and stores()==old,"greeting required before trade")
	test(not act("walk",{"to":"ridge"}) and stores()==old,"shortcut is hidden before route advice")
	if not test(ask("greet") and stores()==old,"greeting has no material side effects"): return
	test(ask("route") and stores()==old,"route advice has no material side effects")
	var charge_before:int=expedition.data.charge
	test(act("walk",{"to":"ridge"}) and act("walk",{"to":"spring"}) and expedition.data.charge==charge_before-2,"advice opens the actual two-way trail")
	ship.data.food=2
	var low:=stores()
	test(not ask("trade") and stores()==low,"insufficient food is atomic")
	ship.data.food=3
	var p:int=ship.data.parts
	var charge:int=expedition.data.charge
	if not test(ask("trade") and stores()==[0,p+8,charge],"trade exactly three food for eight parts"): return
	old=stores()
	test(not ask("trade") and stores()==old,"reject immediate repeat trade")
	var paid:Dictionary=expedition.data.duplicate(true)
	var vessel:Dictionary=ship.data.duplicate(true)
	if not restore_pair(paid,vessel): return
	test(act("walk",{"to":"ridge"}) and act("walk",{"to":"spring"}),"learned trail survives save and restore")
	ship.data.food=3
	old=stores()
	test(not ask("trade") and stores()==old,"trade remains exhausted after loading with sufficient food")
	ship.data.parts=1
	low=stores()
	test(not ask("assist") and stores()==low,"insufficient pump parts are atomic")
	ship.data.parts=2
	if not test(ask("assist") and stores()==[9,0,6],"repair independently costs two parts and yields six food plus full charge"): return
	ship.data.parts=6
	old=stores()
	test(not ask("assist") and stores()==old,"repair cannot repeat with enough parts")
	test(act("return_ship"),"return after contact")
	old=stores()
	test(not ask("route") and stores()==old,"no remote contact after returning")
	if not test(act("land",{"index":0}) and act("walk",{"to":"spring"}),"revisit with another explorer"): return
	old=stores()
	test(not ask("assist") and not ask("trade") and stores()==old,"one-time rewards shared between crew members")

func exercise_other_order() -> void:
	if not test(ask("greet"),"meet local contact on fresh branch"): return
	var food:int=ship.data.food
	var parts:int=ship.data.parts
	if not test(ask("assist") and stores()==[food+6,parts-2,6],"can repair first"): return
	test(ask("trade") and stores()==[food+3,parts+6,6],"can trade after helping, with exact total payout")

func finish_without_contact() -> void:
	if not test(act("walk",{"to":"vein"}) and act("survey") and expedition.data.crystal,"collect crystal without any dialogue"): return
	if not test(act("return_ship"),"return without meeting the contact") or not jump("relay"): return
	test(act("activate") and expedition.data.beacon,"complete relay mission without contact")
