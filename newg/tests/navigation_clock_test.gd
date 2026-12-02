extends "res://tests/first_voyage_ui_test.gd"

const VoyageUI = preload("res://scripts/voyage_ui.gd")
const Medical = preload("res://scripts/ship_medical.gd")
const ARCHIVE := "res://../qa/fixtures/0.15.0/signal-prepaid.json"

func simulation(speed: int):
	var snapshot: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path(ARCHIVE).simplify_path()))
	var ui = VoyageUI.new(null)
	if not expect(ui.model.restore(snapshot.voyage),"fitted ship restored"): return null
	ui.route.start(ui.model.data,"free_sandbox",3188)
	ui.model.data.speed = speed
	ui.model.data.clock_phase = 0.0
	ui.model.data.crew[2].hp = 40
	ui.model.data.crew[0].hunger = 27.5
	Medical.admit(ui.model.data,2)
	if not expect(ui.route.act("nav_auto",{"target":"planet"},ui.model.data),"automatic navigation accepted"): return null
	return ui

func compare_speeds() -> bool:
	var slow = simulation(1)
	var fast = simulation(3)
	if slow == null or fast == null: return false
	for tick in 90: slow.advance_free_clock(1.0/60.0)
	for tick in 30: fast.advance_free_clock(1.0/60.0)
	var a: Dictionary = slow.model.data
	var b: Dictionary = fast.model.data
	if not expect(is_equal_approx(slow.route.data.ship_time,1.5) and is_equal_approx(a.elapsed,b.elapsed),"1x and 3x share 1.5 seconds of ship and orbital time"): return false
	if not expect(slow.route.nav_position().distance_to(fast.route.nav_position())<0.00001 and is_equal_approx(a.fuel,b.fuel) and slow.route.data.nav.distance>0,"same travelled position and fuel"): return false
	if not expect(a.food==b.food and a.food_consumed==1 and b.food_consumed==1 and is_equal_approx(a.crew[2].care.remaining,b.crew[2].care.remaining),"meal and medical clocks match"): return false
	var pos: Vector2 = slow.route.nav_position()
	var medical: float = a.crew[2].care.remaining
	a.paused=true
	slow.advance_free_clock(30.0)
	if not expect(pos==slow.route.nav_position() and slow.route.data.ship_time==fast.route.data.ship_time and medical==a.crew[2].care.remaining,"pause freezes flight, treatment and the contract timer together"): return false
	a.paused=false
	slow.advance_free_clock(0.012)
	var loaded=VoyageUI.new(null)
	if not expect(loaded.model.restore(JSON.parse_string(JSON.stringify(a))) and loaded.route.restore(JSON.parse_string(JSON.stringify(slow.route.data))),"mid-tick snapshot restores"):return false
	for tick in 7:
		slow.advance_free_clock(0.053)
		loaded.advance_free_clock(0.053)
	return expect(loaded.route.nav_position().distance_to(slow.route.nav_position())<0.0001 and is_equal_approx(loaded.model.data.clock_phase,a.clock_phase) and is_equal_approx(loaded.model.data.environment_phase,a.environment_phase),"sub-tick and environmental phase survive reload")

func play() -> void:
	if not compare_speeds():return
	var profile := OS.get_environment("STAR_DRIFTER_QA_PROFILE").replace("\\","/").trim_suffix("/")
	if not expect(not profile.is_empty() and OS.get_user_data_dir().replace("\\","/").begins_with(profile+"/"),"isolated user settings"):return
	var old := ProjectSettings.globalize_path(ARCHIVE).simplify_path()
	if not expect(FileAccess.get_sha256(old)=="88bc33c844ae837951ec510968702b4e9e49658679426bc98054fd5324762693" and DirAccess.copy_absolute(old,OS.get_user_data_dir().path_join("sandbox.json"))==OK,"copy authentic prepaid save"):return
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	await frames(3)
	if not await press("继续沙盒"):return
	voyage=game.voyage
	if not expect(not voyage.route.free_enabled() and voyage.route.data.dest=="planet" and voyage.model.data.fuel==20,"continue retains the prepaid 0.15 flight"):return
	for frame in 23: voyage.advance(0.25)
	if not expect(voyage.route.data.port=="planet" and voyage.model.data.fuel==20 and voyage.route.data.freight.destination=="planet","arrival does not charge a second fare"):return
	if not expect(voyage.store(),"save the arrival"):return
	game.show_menu()
	await frames(3)
	if not await press("继续沙盒"):return
	voyage=game.voyage
	if not expect(voyage.route.act("land",{"auto_team":true,"objective":"freight"},voyage.model.data) and voyage.route.data.landed,"old contract can still deploy at its original destination"):return
	print("PASS common navigation clock and 0.15 prepaid migration | ",checks," assertions")
	quit()
