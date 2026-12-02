extends SceneTree
## Run with --headless --script res://tests/playthrough.gd and an isolated APPDATA.
## Set STAR_DRIFTER_QA_PROFILE to the same temporary profile to allow writing saves.

const ShipSimulation = preload("res://scripts/sim.gd")
var sim = ShipSimulation.new()
var failure := ""

func _initialize() -> void:
	var profile := OS.get_environment("STAR_DRIFTER_QA_PROFILE").replace("\\", "/").trim_suffix("/")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/"):
		printerr("Use an isolated temporary game profile before running the playthrough.")
		quit(2)
		return
	if not playthrough():
		printerr("FAIL ", failure, " | stage=", sim.state.stage, " | ", sim.state.message)
		printerr("Objective: ", sim.state.brief, " | crew=", sim.state.crew)
		quit(1)
		return
	print("PASS full playthrough | stages 0–5 | elapsed %.1fs | fuel %.0f%% | grade %s" % [
		sim.state.elapsed, sim.state.fuel, sim.state.grade])
	quit(0)

func check(condition: bool, description: String) -> bool:
	if not condition and failure.is_empty():
		failure = description
	return condition

func until(done: Callable, description: String, seconds := 150) -> bool:
	for tick in range(seconds * 4):
		if done.call():
			return true
		if sim.state.status != "running":
			break
		sim.step(0.25)
	return check(done.call(), description)

func issue(action: String, payload: Dictionary = {}) -> bool:
	return check(sim.command(action, payload), "%s %s" % [action, payload])

func job(room: String, id: String) -> bool:
	if not issue("work", {"room": room, "job": id}):
		return false
	return until(func(): return not sim.state.crew.any(func(c):return c.job==id), "timed out during " + id)

func install(room: String, module: String, x: int, y: int) -> bool:
	if not issue("place", {"room": room, "module": module, "x": x, "y": y}):
		return false
	return until(func(): return sim.state.cabins[room].items.any(func(it):return it.id==module and not it.installing), "install " + module)

func check_stage(expected: int) -> bool:
	return check(sim.state.stage == expected, "expected stage %d" % expected)

func playthrough() -> bool:
	sim.reset()
	if not check(sim.rooms.size() == 8 and sim.modules.size() == 12, "ship data"):
		return false
	if not check(sim.room_info("bunks").recipe == "bunks" and sim.room_info("cargo").recipe == "cargo", "duplicate module recipes"):
		return false
	if not check(sim.can_place("power", "reactor", 6, 2) != "" and sim.can_place("power", "reactor", 2, 0) != "", "grid boundaries and door"):
		return false
	if not issue("inspect", {"room": "power"}) or not check_stage(1):
		return false
	var unattended = ShipSimulation.new()
	if not check(unattended.load_game(), "automatic stage checkpoint"):
		return false
	for tick in range(10000):
		if unattended.state.status != "running":
			break
		unattended.step(0.25)
	if not check(unattended.state.status == "lost", "unattended ship eventually fails"):
		return false
	if not check(unattended.retry_stage() and unattended.state.status == "running" and unattended.state.stage == 1, "retry failed stage from checkpoint"):
		return false
	if not issue("pause") or not issue("place", {"room": "power", "module": "reactor", "x": 0, "y": 1}):
		return false
	var elapsed: float = sim.state.elapsed
	sim.step(5.0)
	if not check(sim.state.elapsed == elapsed and sim.state.crew[0].job == "install", "plan while paused"):
		return false
	if not check(sim.save_game(), "persist paused order"):
		return false
	var restored = ShipSimulation.new()
	if not check(restored.load_game(), "save/load pending order"):
		return false
	sim = restored
	if not check(sim.state.paused and sim.state.crew[0].job == "install" and sim.state.parts == 2, "restore exact paused state"):
		return false
	if not issue("pause") or not until(func(): return sim.room_info("power").recipe == "power", "reactor installation"):
		return false
	if not job("power", "start") or not job("power", "breaker") or not check_stage(2):
		return false
	if not job("cargo", "salvage") or not install("life", "oxygen", 4, 0) or not job("life", "repair_water"):
		return false
	if not until(func(): return sim.state.cabins.cargo.leak, "meteor breach"):
		return false
	if not check(sim.save_game(), "persist the active breach"):
		return false
	var branch = ShipSimulation.new()
	if not check(branch.load_game(), "branch save"):
		return false
	if not check(branch.command("door", {"room": "cargo"}) and not branch.state.cabins.cargo.door and not branch.state.cabins.cargo.leak, "isolation stops the breach"):
		return false
	if not job("cargo", "patch") or not until(func(): return sim.state.stage == 3, "recover oxygen"):
		return false
	if not install("galley", "kitchen", 3, 1) or not job("galley", "cook") or not job("galley", "meal"):
		return false
	if not check_stage(4) or not job("cargo", "salvage") or not job("power", "diagnose"):
		return false
	if not job("cargo", "parts") or not job("power", "repair_engine") or not job("power", "test_engine") or not job("power", "vent"):
		return false
	if not install("bridge", "nav", 3, 0) or not job("bridge", "calibrate") or not job("power", "warmup"):
		return false
	if not check_stage(5) or not job("cargo", "fuel_can") or not check(sim.state.fuel == 40, "fuel can supplies 40%"):
		return false
	if not job("cargo", "repair_pump") or not job("cargo", "pump") or not check(sim.state.fuel == 100, "main tank fills remaining 60%"):
		return false
	if not job("bridge", "ignite"):
		return false
	return check(sim.state.status == "won", "ignition and settlement")
