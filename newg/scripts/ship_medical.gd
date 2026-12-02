extends RefCounted
## Only docking admits a casualty. Treatment uses ship time and keeps running
## while the rest of the team is on the surface.

const Activity = preload("res://scripts/dev_activity.gd")
const Duties = preload("res://scripts/ship_duties.gd")

static func skill(member: Dictionary, index: int) -> int:
	return int(member.get("medical_skill", 2 if index == 1 else 0))

static func patients(ship: Dictionary) -> Array[int]:
	var roster: Array[int] = []
	for index in ship.crew.size():
		if ship.crew[index].has("care"):
			roster.append(index)
	return roster

static func admit(ship: Dictionary, index: int, minor: bool = false) -> void:
	var person: Dictionary = ship.crew[index]
	if person.has("care"):
		return
	Duties.clear_order(person)
	var missing := clampf(100.0 - float(person.hp), 0.0, 100.0)
	var work := 6.0 + 0.35 * missing if minor else 20.0 + 0.6 * missing
	var case_id := "%d-%d" % [index, int(ship.get("medical_sequence", 0)) + 1]
	ship.medical_sequence = int(ship.get("medical_sequence", 0)) + 1
	person.care = {"case_id":case_id, "remaining":work, "required":work, "admitted_at":float(ship.get("elapsed", 0))}
	person.job = "recover"
	person.task = "返舰治疗"
	Activity.event("medical.admitted", {"crew":index, "case_id":case_id, "hp":person.hp, "required":work, "minor":minor})

static func valid_patient(person: Dictionary) -> bool:
	if not person.has("care"):
		return person.job != "recover"
	var care: Variant = person.care
	if not care is Dictionary or typeof(care.get("case_id")) != TYPE_STRING or care.case_id.is_empty():
		return false
	for key in ["remaining", "required"]:
		if typeof(care.get(key)) not in [TYPE_FLOAT, TYPE_INT] or not is_finite(float(care[key])):
			return false
	if care.has("admitted_at") and (typeof(care.admitted_at) not in [TYPE_FLOAT, TYPE_INT] or not is_finite(float(care.admitted_at)) or care.admitted_at < 0):
		return false
	return person.job == "recover" and care.remaining > 0 and care.remaining <= care.required and care.required <= 80

static func bed_room(model, person: Dictionary) -> Dictionary:
	var bed_index: int = model._module_index(int(person.target.get("uid", -1)), model.data.modules)
	if bed_index < 0:
		return {}
	var bed: Dictionary = model.data.modules[bed_index]
	if model.data.get("hauls", {}).has(str(int(bed.uid))):
		return {}
	var room: Dictionary = model.room_at(int(bed.x), int(bed.y))
	if bed.id == "medbed" and not bed.broken and not bed.has("site") and room.get("type") == "med" and room.get("powered", false):
		return room
	return {}

static func _choose_bed(model, index: int) -> void:
	var patient: Dictionary = model.data.crew[index]
	if not bed_room(model, patient).is_empty():
		return
	patient.target = {}
	patient.path = []
	var shortest: Variant = null
	for room in model.data.rooms:
		if room.type != "med" or not room.powered:
			continue
		for uid in room.modules:
			var bed: Dictionary = model.data.modules[model._module_index(int(uid), model.data.modules)]
			if bed.id != "medbed" or bed.broken or model.data.get("hauls", {}).has(str(int(uid))):
				continue
			if model.data.crew.any(func(c): return c.has("care") and int(c.target.get("uid", -1)) == int(uid)):
				continue
			var path: Variant = model._path(index, model._perimeter(bed))
			if path != null and (shortest == null or path.size() < shortest.size()):
				shortest = path
				patient.target = {"uid":int(uid)}
	if shortest != null:
		patient.path = shortest

static func _beside(model, helper: Dictionary, patient: Dictionary) -> bool:
	var location := Vector2i(roundi(patient.x), roundi(patient.y))
	var here := Vector2i(roundi(helper.x), roundi(helper.y))
	return here == location or (here.distance_squared_to(location) == 1 and model._crew_step_allowed(here, location))

static func _assign_helper(model, index: int, roster: Array[int]) -> void:
	var helper: Dictionary = model.data.crew[index]
	if model.is_away(index) or helper.has("care") or skill(helper, index) <= 0:
		return
	if helper.job == "attend":
		var target := int(helper.target.get("patient", -1))
		if target in roster:
			var patient: Dictionary = model.data.crew[target]
			if patient.path.is_empty() and (not helper.path.is_empty() or _beside(model, helper, patient)):
				return
		Duties.clear_order(helper)
	if not Duties.can_mobilize(model.data, index):
		return
	for target in roster:
		var patient: Dictionary = model.data.crew[target]
		if not patient.path.is_empty():
			continue
		if model.data.crew.any(func(c): return c.job == "attend" and int(c.target.get("patient", -1)) == target):
			continue
		var at := Vector2i(roundi(patient.x), roundi(patient.y))
		var positions: Dictionary = {}
		for direction: Vector2i in model.DIRECTIONS:
			var next := at + direction
			if model._crew_step_allowed(at, next):
				positions[model._key(next.x, next.y)] = true
		var path: Variant = model._path(index, positions)
		if path == null:
			continue
		model._order(index, "attend", {"patient":target}, path, 0.0)
		helper.task = "照护" + str(patient.name)
		helper.routine = true
		return

static func assign(model) -> void:
	var roster := patients(model.data)
	if roster.is_empty():
		return
	for index in roster:
		_choose_bed(model, index)
	for index in model.data.crew.size():
		_assign_helper(model, index, roster)

static func conditions(model, index: int) -> Dictionary:
	var person: Dictionary = model.data.crew[index]
	var room := bed_room(model, person) if person.path.is_empty() else {}
	var rate := 1.0 + 0.5 * float(room.get("factor", 0.0))
	var clinician := -1
	for i in model.data.crew.size():
		var helper: Dictionary = model.data.crew[i]
		if helper.job == "attend" and int(helper.target.get("patient", -1)) == index and helper.path.is_empty() and _beside(model, helper, person):
			clinician = i
			rate *= 1.0 + 0.25 * skill(helper, i)
			break
	return {"rate":rate, "ward":not room.is_empty(), "clinician":clinician}

static func describe(model, index: int) -> String:
	var person: Dictionary = model.data.crew[index]
	if not person.has("care"):
		return "已康复 · 可出勤"
	var care: Dictionary = person.care
	var state := conditions(model, index)
	var source := "医疗室" if state.ward else ("前往医疗室" if not person.path.is_empty() else "基础护理")
	if state.clinician >= 0:
		var helper: Dictionary = model.data.crew[state.clinician]
		source += " · %s医护 Lv.%d" % [helper.name, skill(helper, state.clinician)]
	return "%s · 约 %d 秒舰时可出勤" % [source, ceili(float(care.remaining) / float(state.rate))]

static func tick(model, index: int, dt: float) -> void:
	var person: Dictionary = model.data.crew[index]
	var care: Dictionary = person.care
	var state := conditions(model, index)
	var remaining := float(care.remaining)
	var work := minf(remaining, dt * float(state.rate))
	person.hp = lerpf(float(person.hp), 100.0, work / remaining)
	care.remaining = remaining - work
	person.progress = 1.0 - float(care.remaining) / float(care.required)
	if care.remaining > 0.0001:
		return
	var elapsed := float(model.data.elapsed) - float(care.get("admitted_at", model.data.elapsed))
	Activity.event("medical.cleared", {"crew":index, "case_id":care.case_id, "ward":state.ward, "clinician":state.clinician, "ship_seconds":elapsed})
	person.erase("care")
	person.hp = 100.0
	Duties.clear_order(person)
	for helper in model.data.crew:
		if helper.job == "attend" and int(helper.target.get("patient", -1)) == index:
			Duties.clear_order(helper)
	stop_wait(model.data, "cleared")
	model._notice("%s已康复，可再次出勤。" % person.name)

static func stop_wait(ship: Dictionary, reason: String) -> void:
	if not ship.has("medical_wait"):
		return
	ship.speed = ship.medical_wait.speed
	ship.paused = ship.medical_wait.paused
	ship.erase("medical_wait")
	Activity.event("medical.wait_ended", {"reason":reason})

static func toggle_wait(model) -> bool:
	var ship: Dictionary = model.data
	if ship.has("medical_wait"):
		stop_wait(ship, "cancelled")
		model._notice("已结束等候，恢复原来的舰时。")
		return true
	var roster := patients(ship)
	if roster.is_empty():
		return model._reject("船上没有等候康复的伤员。")
	if not model.away_members().is_empty():
		return model._reject("登陆队正在出勤，船上治疗会继续。")
	ship.medical_wait = {"speed":ship.speed, "paused":ship.paused}
	ship.speed = 3
	ship.paused = false
	Activity.event("medical.wait", {"patients":roster})
	model._notice("正在以 3 倍舰时等候，首位伤员康复时恢复原速。")
	return true
