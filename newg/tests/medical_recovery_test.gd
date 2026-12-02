extends SceneTree

const Voyage = preload("res://scripts/voyage_sim.gd")
const Prologue = preload("res://scripts/sim.gd")
const Expedition = preload("res://scripts/expedition.gd")
const Medical = preload("res://scripts/ship_medical.gd")

var checks := 0
var errors := 0

func expect(ok: bool, message: String) -> bool:
	checks += 1
	if not ok:
		errors += 1
		printerr("FAIL ", message)
	return ok

func fitted(with_ward: bool = true):
	var chapter = Prologue.new()
	var gear := [["power","reactor",0,1],["life","oxygen",4,0],["bridge","nav",3,0]]
	if with_ward:
		gear.append(["med","cabinet",3,1])
	for row in gear:
		chapter.state.cabins[row[0]].items.append({"id":row[1], "x":row[2], "y":row[3], "broken":false, "installing":false})
	chapter.state.fuel = 100
	chapter.state.power = 90
	var model = Voyage.new()
	model.from_prologue(chapter)
	return model

func recovery_seconds(ward: bool, level: int) -> float:
	var model = fitted(ward)
	# Identical initial positions isolate the room and skill from walking time.
	var person: Dictionary = model.data.crew[2]
	person.x = 21
	person.y = 1
	person.hp = 40
	model.data.crew[1].x = 21
	model.data.crew[1].y = 0
	model.data.crew[1].medical_skill = level
	Medical.admit(model.data, 2)
	var initial: float = person.care.remaining
	var attended := false
	var specialized := false
	while person.has("care") and model.data.elapsed < 120:
		model.step(0.1)
		if person.has("care"):
			var conditions := Medical.conditions(model, 2)
			attended = attended or conditions.clinician >= 0
			specialized = specialized or conditions.ward
	expect(person.hp == 100 and not person.has("care"), "clearance with ward %s / medical skill %d" % [ward, level])
	expect(attended == (level > 0) and specialized == ward, "staff physically attends a powered bed or provides first aid")
	expect(model.data.elapsed <= initial + 0.11, "no room or available medic is required for safe recovery")
	return model.data.elapsed

func return_to_work() -> void:
	var model = fitted()
	var route = Expedition.new()
	route.start(model.data, "sandbox", 3188)
	if not expect(route.act("jump", {"to":"moon"}, model.data) and route.step(20, model.data), "arrive at survey body"):
		return
	if not expect(route.act("land", {"auto_team":true}, model.data) and route.act("mission_goal", {"to":"signal","job":"salvage"}, model.data), "team takes risky recovery objective"):
		return
	var injured := -1
	for tick in 1000:
		route.step(0.1, model.data)
		for member in route.data.team:
			if member.status == "escorted":
				injured = int(member.index)
		if injured >= 0: break
	if not expect(injured >= 0 and Medical.patients(model.data).is_empty(), "companion rescue completes before the onboard admission"):
		return
	var old_field: Dictionary = JSON.parse_string(JSON.stringify(route.data))
	for member in old_field.team: member.erase("field_wound")
	route = Expedition.new()
	if not expect(route.restore(old_field), "older field save can resume with the rescued crew on the lander"):
		return
	if not expect(route.act("return_ship", {}, model.data), "all crew recall"):
		return
	for tick in 1000:
		route.step(0.1, model.data)
		if not route.data.landed: break
	var patient: Dictionary = model.data.crew[injured]
	if not expect(patient.has("care") and route.data.last_team[injured].status == "escorted" and model.data.away_team.is_empty(), "successful docking admits the rescued patient once"):
		return
	expect(not route.act("return_ship", {}, model.data) and model.data.medical_sequence == 1, "repeat docking does not duplicate admission")
	expect(not route.act("land", {"index":injured}, model.data) and not model.command("move", {"index":injured, "x":2, "y":4}), "individual orders cannot bypass medical clearance")
	expect(route.Team.auto_prepare(model.data).team.size() == 2, "healthy crew can form a reduced team immediately")
	var snapshot: Dictionary = JSON.parse_string(JSON.stringify(model.data))
	var returned: Dictionary = JSON.parse_string(JSON.stringify(route.data))
	var waiting = Voyage.new()
	if not expect(waiting.restore(snapshot), "admission survives JSON reload"): return
	waiting.data.paused = true
	waiting.data.speed = 2
	var amount: float = waiting.data.crew[injured].care.remaining
	waiting.step(1.0)
	expect(waiting.data.crew[injured].care.remaining == amount, "paused ship freezes recovery")
	if not expect(waiting.command("medical_wait") and not waiting.data.paused and waiting.data.speed == 3, "wait runs the real ship clock"): return
	waiting.step(1.0)
	amount = waiting.data.crew[injured].care.remaining
	var next = Voyage.new()
	if not expect(next.restore(JSON.parse_string(JSON.stringify(waiting.data))) and is_equal_approx(next.data.crew[injured].care.remaining, amount), "save retains remaining treatment and wait clock"): return
	for tick in 600:
		next.step(0.1)
		if not next.data.crew[injured].has("care"): break
	expect(not next.data.has("medical_wait") and next.data.speed == 2 and next.data.paused, "first discharge restores prior speed and pause")
	expect(route.Team.auto_prepare(next.data).team.size() == 3 and route.act("land", {"auto_team":true}, next.data), "recovered crew can all launch again")
	var reduced_route = Expedition.new()
	# The other branch starts from the same successful return, before choosing to wait.
	if not expect(reduced_route.restore(returned), "reload the same destination for reduced dispatch"):return
	model.command("medical_wait")
	if not expect(reduced_route.act("land", {"auto_team":true}, model.data), "launch without waiting for the patient"): return
	expect(model.data.away_team.size() == 2 and injured not in model.data.away_team and not model.data.has("medical_wait"), "short dispatch records actual healthy team and ends wait")
	for tick in 900:
		model.step(0.1)
		if not patient.has("care"): break
	expect(not patient.has("care") and model.data.away_team.size() == 2, "patient recovers aboard while companions are on the surface")

func light_injury() -> void:
	var model = fitted()
	var route = Expedition.new()
	route.start(model.data, "sandbox", 3188)
	route.act("jump", {"to":"moon"}, model.data)
	route.step(20, model.data)
	if not expect(route.act("land", {"auto_team":true}, model.data) and route.act("mission_goal", {"to":"signal","job":"protected"}, model.data), "paired crew carry out protected salvage"): return
	for tick in 1000:
		route.step(0.1, model.data)
		if route.data.surveyed.has("signal_choice"): break
	var patient := -1
	for m in route.data.team:
		if m.get("field_wound", false) and m.status == "ready": patient = int(m.index)
	if not expect(patient >= 0 and not model.data.crew[patient].has("care"), "minor field injury remains mobile before returning"): return
	route.act("return_ship", {}, model.data)
	for tick in 1000:
		route.step(0.1, model.data)
		if not route.data.landed: break
	expect(model.data.crew[patient].has("care") and model.data.crew[patient].care.required < 12, "minor casualty receives a shorter course at dock")
	var returned: Dictionary = JSON.parse_string(JSON.stringify(model.data))
	returned.crew[patient].care.remaining = -1
	expect(not Voyage.new().restore(returned), "corrupt medical progress is rejected")
	model.data.speed = 2
	model.command("medical_wait")
	expect(model.command("medical_wait") and model.data.speed == 2 and not model.data.has("medical_wait"), "cancelling wait keeps treatment and restores the clock")

func changing_ward() -> void:
	var model = fitted()
	var indexed := 2
	var person: Dictionary = model.data.crew[indexed]
	person.x=21; person.y=1; person.hp=20
	model.data.crew[1].medical_skill=0
	Medical.admit(model.data, indexed)
	model.step(0.6)
	expect(Medical.conditions(model,indexed).ward, "patient receives room bonus at the bed")
	var bed: Dictionary = {}
	for item in model.data.modules:
		if item.id=="medbed": bed=item
	bed.broken=true
	model._rebuild(model._air_map())
	model._refresh_power()
	var remaining: float = person.care.remaining
	model.step(1.0)
	expect(not Medical.conditions(model,indexed).ward and is_equal_approx(remaining-person.care.remaining,1.0), "loss of the bed changes rate immediately without restarting recovery")
	bed.broken=false
	model._rebuild(model._air_map())
	model._refresh_power()
	model.step(1.0)
	expect(Medical.conditions(model,indexed).ward and person.care.remaining<remaining-2.0, "working facility resumes its bonus on the same patient")

func _initialize() -> void:
	var baseline := recovery_seconds(false, 0)
	var ward := recovery_seconds(true, 0)
	var medic := recovery_seconds(true, 2)
	expect(baseline > ward + 2 and ward > medic + 2, "room and medical skill each reduce actual time to next deployment")
	print("40 HP recovery (ship seconds) | basic %.1f | ward %.1f | ward and doctor Lv.2 %.1f" % [baseline, ward, medic])
	return_to_work()
	light_injury()
	changing_ward()
	print("Medical recovery: %d checks, %d failures" % [checks, errors])
	quit(1 if errors else 0)
