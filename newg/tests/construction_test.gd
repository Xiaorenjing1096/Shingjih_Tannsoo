extends SceneTree

const Sim = preload("res://scripts/sim.gd")
const Ship = preload("res://scripts/voyage_sim.gd")
const Expedition = preload("res://scripts/expedition.gd")
const Rules = preload("res://scripts/construction_rules.gd")
var failures:=0
var checks:=0

func expect(ok:bool,description:String) -> void:
	checks+=1
	if not ok:
		failures+=1;printerr("FAIL ",description)

func _initialize() -> void:
	var sim=Sim.new()
	var ship=Ship.new()
	# Isolate the construction bill from the separate automatic repair bill.
	sim.state.cabins.life.items[0].broken=false
	ship.from_prologue(sim)
	var route=Expedition.new()
	route.start(ship.data)
	ship.data.materials={"ore":100,"ice":100,"silica":100,"fiber":100}
	var x:=0
	var request:={"module":"reactor","x":x,"y":6,"index":1}
	expect(Rules.level(ship.data.crew[0],0)==3 and Rules.level(ship.data.crew[1],1)==1,"professional starting skills")
	var funds:int=ship.data.parts
	expect(not ship.command("install",request) and ship.data.parts==funds,"unqualified worker cannot start or charge")
	var before:Dictionary=ship.data.crew[1].duplicate(true)
	expect(not sim.command("place",{"room":"power","module":"reactor","x":0,"y":0,"index":1}) and sim.state.parts==4,"tutorial uses same skill gate")
	sim.state.stage=1
	sim.state.parts=sim.modules.reactor.cost
	expect(sim.command("place",{"room":"power","module":"reactor","x":0,"y":1,"index":0}),"tutorial engineer starts reactor")
	for tick in 160:
		sim.step(0.25)
		if sim.state.crew[0].work>0:break
	var fraction:float=sim.state.crew[0].progress
	sim._interrupt(0)
	sim._set_goal()
	expect(sim.state.objective.begins_with("继续安装") and sim.state.target_room=="power" and sim.state.parts<sim.modules.reactor.cost,"interrupted prepaid tutorial work takes precedence over gathering")
	expect(not sim.command("work",{"room":"power","job":"finish_0_1","index":1}) and sim.command("work",{"room":"power","job":"finish_0_1","index":0}) and is_equal_approx(sim.state.crew[0].progress,fraction),"reassignment enforces skill and keeps paid progress")
	expect(sim.command("cancel_build",{"room":"power","x":0,"y":1}) and sim.state.parts==sim.modules.reactor.cost and sim.state.resume_jobs.is_empty(),"tutorial cancel refunds and clears reservation")
	expect(Rules.seconds("rack",1)>Rules.seconds("rack",3),"higher skill shortens effective time")
	request={"module":"nav","x":3,"y":0,"index":0}
	expect(ship.command("install",request),"commission navigation")
	var site:Dictionary=ship.item_at(3,0)
	expect(site.has("site") and site.site.work==0 and ship.data.parts==funds-2,"site reserves footprint and pays once")
	expect(not ship.data.crew[0].path.is_empty(),"builder must physically approach")
	ship.step(0.25)
	expect(site.site.work==0,"travel does not enable commissioning")
	expect(not route.act("leave_yard",{},ship.data) and not route.act("jump",{"to":"wreck"},ship.data),"work blocks undocking and jumping")
	expect(not ship.command("move_module",{"uid":site.uid,"x":0,"y":0}) and not ship.command("remove",{"uid":site.uid}),"work site cannot be moved or dismantled")
	expect(not ship.import_blueprint(ship.export_blueprint()),"no instant blueprint bypass during build")
	var room:Dictionary=ship.room_at(3,0)
	expect(not room.modules.has(site.uid),"pending nav not usable as station")
	for tick in 180:
		ship.step(0.1)
		if site.site.work>0:break
	expect(site.site.work>0 and site.site.work<site.site.seconds,"starts on arrival without completing")
	ship.command("pause")
	var work:float=site.site.work
	ship.step(12);expect(site.site.work==work,"paused work stays fixed")
	var snapshot:Dictionary=JSON.parse_string(JSON.stringify(ship.data))
	var loaded=Ship.new()
	expect(loaded.restore(snapshot),"load active job from serialized data")
	loaded.command("pause");loaded.command("speed",{"value":3})
	loaded.step(0.25)
	expect(is_equal_approx(loaded.item_at(3,0).site.work,work+0.75),"reload and speed advance remaining work at game rate")
	loaded.step(12)
	expect(not loaded.item_at(3,0).has("site") and loaded.room_at(3,0).modules.has(site.uid),"completed module becomes functional")
	expect(loaded.data.crew[0].build_xp==7 and loaded.data.parts==funds-2,"award once, no second payment on load")
	ship.command("pause")
	expect(ship.command("cancel_build",{"uid":site.uid}) and ship.data.parts==funds and ship.item_at(3,0).is_empty(),"mid-build cancellation restores parts")
	expect(ship.data.crew[0].job=="" and not ship.command("cancel_build",{"uid":site.uid}),"no orphan work or duplicate refund")
	ship.data.materials.ore=3
	request={"module":"rack","x":3,"y":0,"index":1}
	var before_rack_parts:int=ship.data.parts
	expect(ship.command("install",request),"novice receives basic construction")
	var rack:Dictionary=ship.item_at(3,0)
	expect(ship.data.materials.ore==2 and ship.data.parts==before_rack_parts-1 and ship.command("cancel_build",{"uid":rack.uid}) and ship.data.materials.ore==3 and ship.data.parts==before_rack_parts,"assembly parts and original material are returned")
	ship.data.materials.ore=50
	for i in 3:
		for cell in ship.data.cells:
			var p:Vector2i=ship._coord(cell)
			request.x=p.x;request.y=p.y
			if ship.preview("install",request)=="":break
		expect(ship.command("install",request),"queue beginner work "+str(i)+" "+str(ship.data.message))
		ship.step(30)
	expect(Rules.level(ship.data.crew[1],1)==2 and ship.data.crew[1].build_xp>Rules.xp(before,1),"successful basic jobs raise level")
	var altered:Dictionary=JSON.parse_string(loaded.export_blueprint())
	var occupied:Dictionary=loaded.item_at(3,0)
	altered.modules.append({"id":"reactor","x":0,"y":6,"rot":0})
	loaded.data.selected=1
	loaded.data.away_team=[0]
	var quote:Dictionary=loaded.preview_blueprint(JSON.stringify(altered))
	expect(quote.ok and str(quote.build_issue)!="" and not loaded.import_blueprint(JSON.stringify(altered)),"blueprint additions wait for a qualified installer aboard")
	loaded.data.away_team=[]
	expect(loaded.import_blueprint(JSON.stringify(altered)) and loaded.item_at(0,6).has("site") and not loaded.item_at(3,0).has("site") and occupied.uid==loaded.item_at(3,0).uid,"new blueprint equipment scheduled, existing equipment preserved")
	expect(int(loaded.item_at(0,6).site.builder)==0,"qualified engineer receives blueprint while a novice is selected")
	print("Construction regression: ",checks," checks, ",failures," failures")
	quit(1 if failures else 0)
