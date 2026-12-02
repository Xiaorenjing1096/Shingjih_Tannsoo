extends SceneTree

const Sim = preload("res://scripts/sim.gd")
const Rescue = preload("res://scripts/tutorial_rescue.gd")
var checks:=0
var errors:=0

func check(ok:bool,why:String) -> void:
	checks+=1
	if not ok:errors+=1;printerr("FAIL ",why)

func _initialize() -> void:call_deferred("run")

func run() -> void:
	var profile:=OS.get_environment("STAR_DRIFTER_QA_PROFILE").replace("\\","/").trim_suffix("/")
	if profile=="" or not OS.get_user_data_dir().begins_with(profile+"/"):
		printerr("Use an isolated save profile.");quit(2);return
	var sim=Sim.new()
	sim.command("inspect",{"room":"power"})
	# A missing bed must not make a fainted doctor impossible to recover.
	sim.state.cabins.med.items.clear();sim._layout_changed()
	sim._damage(1,105)
	var offer:=Rescue.plan(sim,1)
	check(offer.mode=="crew" and offer.rescuer!=1,"conscious crewmate can treat the doctor without a bed")
	check(sim.command("rescue",{"patient":1}),"one action dispatches the rescuer")
	check(not sim.command("rescue",{"patient":1}),"second dispatch cannot duplicate treatment")
	for tick in 170:
		sim.step(0.1)
		if sim.state.crew[offer.rescuer].work>1:break
	var progress:float=sim.state.crew[offer.rescuer].work
	check(progress>0 and sim.state.crew[1].hp==0,"treatment starts after reaching the patient")
	check(sim.save_game(),"active rescue saved")
	var loaded=Sim.new()
	check(loaded.load_game(),"active rescue restored")
	check(Rescue.plan(loaded,1).mode=="active" and is_equal_approx(progress,loaded.state.crew[offer.rescuer].work),"selected patient, responder and progress retained")
	for tick in 300:
		loaded.step(0.1)
		if loaded.state.crew[1].hp>0:break
	check(loaded.state.crew[1].hp>=40 and loaded.state.crew[1].reserve_air>0 and not loaded.state.crew[1].fainted,"victim can resume work with temporary reserve oxygen")
	check(loaded.command("move",{"index":1,"room":"med","x":0,"y":1}),"revived doctor accepts a normal order")
	check(not loaded.command("rescue",{"patient":1}),"healthy person cannot farm emergency aid")
	# An isolated casualty cannot be reached by a walking crewmate.
	sim=Sim.new()
	var victim:Dictionary=sim.state.crew[0]
	var p:Vector2i=sim._global_cell("cargo",1,1)
	victim.wx=p.x;victim.wy=p.y;sim._position(victim)
	sim.state.cabins.cargo.door=false;sim._layout_changed();sim._damage(0,120)
	check(Rescue.plan(sim,0).mode=="pod","unreachable cabin offers recovery rail")
	check(sim.command("rescue",{"patient":0}) and victim.room=="hall" and victim.hp>0,"recovery rail transfers and revives casualty")
	check(not sim.state.cabins.cargo.door,"airlock rescue preserves isolation")
	sim=Sim.new()
	sim.command("inspect",{"room":"power"})
	for i in 3:sim._damage(i,110)
	check(Rescue.plan(sim,0).mode=="retry","all-down situation offers chapter recovery")
	sim._story()
	check(sim.state.status=="lost" and sim.state.message.contains("全员倒地"),"failure explains why nobody can respond")
	check(sim.retry_stage() and sim.state.stage==1 and sim.downed_crew().is_empty(),"checkpoint restores the same stage with a living crew")
	for i in 3:sim._damage(i,110)
	sim._story();sim._checkpoint=sim.state.duplicate(true)
	check(sim.retry_stage() and sim.state.status=="running" and sim.downed_crew().is_empty(),"legacy failed snapshot can be used to recover a chapter")
	var game=load("res://main.tscn").instantiate()
	root.add_child(game);await process_frame
	game.sound.enabled=false;game.sound.music=false
	game.new_game()
	game.sim._damage(1,120)
	await process_frame;await process_frame
	check(is_instance_valid(game.overlay),"first down automatically brings up emergency panel")
	var elapsed:float=game.sim.state.elapsed
	game._process(1.0)
	check(game.sim.state.elapsed==elapsed,"emergency panel pauses simulation")
	game.close_overlay();game._process(0.0)
	check(not is_instance_valid(game.overlay) and not game.pending_rescue(),"closing alert does not repeatedly interrupt the player")
	game.show_rescue()
	var sent:=false
	for b in game.overlay.find_children("*","Button",true,false):
		if b.get_meta("rescue_patient",-1)==1:
			sent=true;b.pressed.emit();break
	check(sent and not is_instance_valid(game.overlay) and Rescue.plan(game.sim,1).mode=="active","button dispatches and resumes in one click")
	game.persist()
	var resumed=Sim.new()
	check(resumed.load_game() and resumed.state.crew[1].get("rescue_seen",false) and Rescue.plan(resumed,1).mode=="active","saved alert does not reopen on an active dispatch")
	var responder:int=Rescue.plan(game.sim,1).rescuer
	game.sim._interrupt(responder)
	check(game.pending_rescue(),"interrupted treatment reopens the patient's alert")
	game.show_rescue();game.close_overlay()
	game.sim._damage(responder,120)
	check(game.pending_rescue(),"a different casualty produces a fresh alert")
	game.queue_free();await process_frame
	print("Tutorial rescue: ",checks," checks, ",errors," failures")
	quit(1 if errors else 0)
