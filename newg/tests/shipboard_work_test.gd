extends SceneTree

const Sim = preload("res://scripts/sim.gd")
const Ship = preload("res://scripts/voyage_sim.gd")
const Work = preload("res://scripts/ship_work_orders.gd")
const Team = preload("res://scripts/landing_team.gd")
const Medical = preload("res://scripts/ship_medical.gd")
const Trace = preload("res://scripts/dev_activity.gd")
const Route = preload("res://scripts/expedition.gd")

var failures:=0
var checks:=0

func expect(ok:bool,label:String) -> void:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAIL ",label)

func charter():
	var sim=Sim.new()
	for it in sim.state.cabins.life.items:it.broken=false
	for m in [["power","reactor",0,1],["life","oxygen",4,0],["galley","kitchen",3,1],["bridge","nav",3,0],["med","cabinet",3,1]]:
		sim.state.cabins[m[0]].items.append({"id":m[1],"x":m[2],"y":m[3],"broken":false,"installing":false})
	sim.state.fuel=100;sim.state.parts=20;sim.state.food=12;sim.state.power=94
	var ship=Ship.new()
	ship.from_prologue(sim)
	Work.start(ship.data)
	ship.data.yard_access=false
	return ship

func copied(ship):
	var loaded=Ship.new()
	expect(loaded.restore(JSON.parse_string(JSON.stringify(ship.data))),"serialized ongoing ship loads")
	return loaded

func logged_event(session:String,event:String,id:String) -> Dictionary:
	var records:=FileAccess.get_file_as_string(Trace.DIRECTORY.path_join(session+".jsonl"))
	for line in records.split("\n",false):
		var row:Dictionary=JSON.parse_string(line)
		if row.event==event and row.data.get("order")==id:return row
	return {}

func _initialize() -> void:
	Trace.start(Callable())
	var first_session:=Trace.session
	var ship=charter()
	expect(ship.work_orders().size()==2 and ship.work_order("low-fuel").required==2,"two distinct emergencies and staffing")
	var reduced_air:float=ship.data.air_output
	expect(not ship.command("dispatch_work",{"id":"low-fuel","crew":[0]}),"incomplete team rejected")
	expect(not ship.command("dispatch_work",{"id":"low-fuel","crew":[0,0]}),"no duplicate worker")
	expect(ship.command("dispatch_work",{"id":"low-fuel","crew":[0,1]}),"dispatch two named workers")
	expect(ship.work_order("low-fuel").state=="walking" and ship.data.reserve_fuel==25,"crew travel before transfer")
	expect(not ship.command("move",{"index":0,"x":0,"y":0}) and Team.auto_prepare(ship.data).team.size()==1,"occupied crew cannot be reassigned to deck or surface")
	expect(not ship.command("dispatch_work",{"id":"oxygen-filter","crew":[0]}),"cross-order duplicate worker rejected")
	expect(ship.command("dispatch_work",{"id":"oxygen-filter"}),"remaining worker automatically assigned")
	expect(Team.auto_prepare(ship.data).has("error"),"no idle workers for landing")
	var movement:Vector2=Vector2(ship.data.crew[0].x,ship.data.crew[0].y)
	for t in 250:
		ship.step(0.1)
		if ship.work_order("low-fuel").remaining<17.0:break
	expect(movement.distance_to(Vector2(ship.data.crew[0].x,ship.data.crew[0].y))>0.2,"workers physically moved")
	var remaining:float=ship.work_order("low-fuel").remaining
	expect(remaining<17.0 and remaining>0,"in-progress fuel order")
	ship.command("pause")
	ship.step(10)
	expect(ship.work_order("low-fuel").remaining==remaining,"paused clock preserves work")
	var loaded=copied(ship)
	expect(loaded.work_order("low-fuel").remaining==remaining,"in-flight work progress restored")
	Trace.close()
	Trace.start(Callable())
	var second_session:=Trace.session
	loaded.command("pause")
	loaded.command("speed",{"value":3})
	loaded.step(0.25)
	expect(is_equal_approx(loaded.work_order("low-fuel").remaining,remaining-0.75),"accelerated clock advances shared work only once")
	loaded.step(25)
	expect(loaded.data.fuel==55 and loaded.data.reserve_fuel==0,"exactly one fuel transfer")
	expect(not loaded.data.filter_dirty and loaded.data.spare_filters==0 and loaded.work_orders().is_empty(),"one filter used and alert markers disappear")
	expect(loaded.data.air_output>reduced_air*2,"repaired plant actually produces more oxygen")
	expect(Team.auto_prepare(loaded.data).team.size()==3,"all three can redeploy")
	var dispatched:=logged_event(first_session,"work.assigned","low-fuel")
	var resolved:=logged_event(second_session,"work.completed","low-fuel")
	if not dispatched.is_empty() and not resolved.is_empty():
		expect(first_session!=second_session and dispatched.data.instance_id==resolved.data.instance_id and resolved.action==0 and dispatched.action>0,"trace survives restart without borrowing previous action numbers")
		expect(resolved.data.before.fuel==30 and resolved.data.after.fuel==55 and resolved.data.before.reserve_fuel==25 and resolved.data.after.reserve_fuel==0,"structured source and destination fuel amounts")
	else:expect(false,"fuel dispatch and resolution log entries exist")
	var filter_event:=logged_event(second_session,"work.completed","oxygen-filter")
	expect(not filter_event.is_empty() and filter_event.data.before.spare_filters==1 and filter_event.data.after.spare_filters==0 and filter_event.data.after.air_output>filter_event.data.before.air_output,"structured filter and throughput changes")
	var settled=copied(loaded)
	settled.step(1)
	expect(settled.data.fuel==55 and settled.data.spare_filters==0,"no repeated settlement after reload")
	settled.data.fuel=21
	expect(settled.work_order("low-fuel").blocked.contains("备用舱已空") and not settled.command("dispatch_work",{"id":"low-fuel"}),"later low fuel persists with empty reserves")
	settled.data.filter_dirty=true
	expect(settled.work_order("oxygen-filter").blocked.contains("缺少备用滤芯") and not settled.command("make_filter"),"missing consumable reports concrete recipe")
	settled.data.materials.fiber=1
	expect(settled.command("make_filter") and settled.data.spare_filters==1 and settled.data.materials.fiber==0,"spare filter can actually be made")
	expect(settled.command("dispatch_work",{"id":"oxygen-filter"}) and not filter_event.is_empty() and settled.data.work_orders["oxygen-filter"].instance_id!=filter_event.data.instance_id,"repeat of same anomaly gets a fresh trace identity")
	Trace.close()
	# Closing every compartment door leaves crew in the public corridor without a path.
	ship=charter()
	for k in ship.data.doors:ship.data.doors[k]=false
	for i in 3:ship.data.crew[i].x=3+i;ship.data.crew[i].y=4
	expect(not ship.command("dispatch_work",{"id":"low-fuel"}) and ship.work_order("low-fuel").assigned.is_empty() and ship.work_order("low-fuel").blocked.contains("打开舱门"),"unreachable work shows a route remedy and does not reserve anyone")
	# Station changes while workers are walking must leave a saveable, unassigned work order.
	ship=charter()
	expect(ship.command("dispatch_work",{"id":"oxygen-filter","crew":[0]}),"dispatch worker before isolating room")
	var life_door:String="15,3"
	expect(ship.command("toggle_door",{"x":15,"y":3}) and not ship.data.doors[life_door],"close life support room after dispatch")
	expect(ship.work_order("oxygen-filter").assigned.is_empty() and copied(ship).work_order("oxygen-filter").state=="open","isolated job clears immediately and can be saved")
	# Layout operations can finish during a voyage. A haul reserves its destination and original UID.
	ship=charter()
	expect(ship.can_refit_here() and ship.command("hull",{"x":-1,"y":4}),"shipboard expansion without a shipyard")
	expect(ship.command("undo"),"undo opens without a shipyard")
	var rack:Dictionary=ship.item_at(13,8)
	var uid:int=rack.uid
	expect(ship.command("move_module",{"uid":uid,"x":21,"y":6}),"reserve equipment relocation")
	expect(int(ship.item_at(13,8).uid)==uid and ship.item_at(21,6).is_empty(),"physical module remains at its source during work")
	expect(not ship.command("install",{"module":"rack","x":21,"y":6}) and not ship.import_blueprint(ship.export_blueprint()),"pending footprint and blueprint protected")
	expect(ship.command("cancel_move",{"uid":uid}) and ship.data.hauls.is_empty() and int(ship.item_at(13,8).uid)==uid,"cancel haul releases resources")
	expect(ship.command("move_module",{"uid":uid,"x":21,"y":6}),"reschedule haul")
	for i in 200:
		ship.step(0.1)
		if ship.data.hauls[str(uid)].leg=="carry":break
	expect(ship.data.hauls[str(uid)].leg=="carry","carrier reached original equipment")
	var mover=copied(ship)
	mover.step(45)
	expect(mover.data.hauls.is_empty() and mover.item_at(13,8).is_empty() and int(mover.item_at(21,6).get("uid",-1))==uid,"restore then finish move once")
	var returning=copied(mover)
	expect(returning.command("undo") and not returning.data.hauls.is_empty() and int(returning.item_at(21,6).get("uid",-1))==uid,"undo uses an actual return haul")
	returning=copied(returning)
	returning.step(40)
	expect(int(returning.item_at(13,8).get("uid",-1))==uid and returning.data.history.is_empty(),"return haul survives reload and consumes one undo record")
	expect(mover.command("install",{"module":"rack","x":13,"y":8}),"shipboard construction begins without dock")
	mover.step(35)
	expect(mover.item_at(13,8).get("id")=="rack" and not mover.item_at(13,8).has("site"),"shipboard builder completed without dock")
	var plan:String=mover.export_blueprint()
	var funds:int=mover.data.parts
	expect(mover.preview_blueprint(plan).ok and mover.import_blueprint(plan) and int(mover.data.parts)==funds,"own blueprint can be applied aboard without duplicate costs")
	expect(not mover.import_blueprint("[]") and mover.data.parts==funds,"invalid blueprint cannot consume stores")
	ship=charter()
	var imported:Dictionary=JSON.parse_string(ship.export_blueprint())
	imported.modules.append({"id":"rack","x":21,"y":6,"rot":0})
	for tile in imported.cells:
		if tile[2]=="door":tile[3]=false
	funds=ship.data.parts
	var quote:Dictionary=ship.preview_blueprint(JSON.stringify(imported))
	expect(quote.ok and quote.build_issue.contains("舱门") and not ship.import_blueprint(JSON.stringify(imported)) and ship.data.parts==funds,"blueprint checks its proposed closed doors before taking payment")
	for tile in imported.cells:
		if tile[2]=="door":tile[3]=true
	expect(ship.import_blueprint(JSON.stringify(imported)) and ship.item_at(21,6).has("site") and ship.data.parts==funds-1,"reachable blueprint addition charges and starts one site")
	ship=copied(ship)
	ship.step(45)
	expect(ship.item_at(21,6).get("id")=="rack" and not ship.item_at(21,6).has("site") and ship.data.parts==funds-1,"assigned blueprint builder reaches and commissions the module after reload")
	ship=charter()
	ship.data.parts=0
	ship.data.materials.ore=2
	expect(ship.set_build_payment("materials") and ship.command("hull",{"x":-1,"y":4}) and ship.data.materials.ore==1,"use collected ore to expand regardless of empty parts store")
	ship=copied(ship)
	expect(ship.data.build_payment=="materials" and ship.command("undo") and ship.data.materials.ore==2 and not ship.command("undo"),"reloaded raw expansion refunds only once")
	var rack_task:={"module":"rack","x":21,"y":6}
	expect(ship.command("install",rack_task) and ship.data.materials.ore==1,"pay raw material for equipment site")
	var site_id:int=ship.item_at(21,6).uid
	ship=copied(ship)
	expect(ship.command("cancel_build",{"uid":site_id}) and ship.data.materials.ore==2 and not ship.command("cancel_build",{"uid":site_id}) and ship.data.materials.ore==2,"cancel reloaded site refunds once")
	ship.data.materials.ore=0
	expect(not ship.command("install",rack_task) and ship.data.message.contains("铁矿 1") and ship.item_at(21,6).is_empty(),"shortage gives material amount without placing a site")
	ship=charter()
	var route=Route.new()
	route.start(ship.data,"ship_sandbox",3188)
	ship.data.crew[0].x=21;ship.data.crew[0].y=7
	expect(ship.command("install",{"module":"rack","x":21,"y":6,"index":0}) and route.depart("planet",ship.data),"depart normally while a shipboard site is active")
	ship.step(1)
	route.step(1,ship.data)
	expect(route.data.flight>0 and ship.item_at(21,6).site.work>0 and ship.command("hull",{"x":-1,"y":4}),"construction advances and hull can be expanded in flight")
	var traveler=copied(ship)
	var resumed_route=Route.new()
	expect(resumed_route.restore(JSON.parse_string(JSON.stringify(route.data))) and resumed_route.data.flight==route.data.flight and traveler.data.fuel==ship.data.fuel,"restore the active flight and an unfinished site together")
	traveler.step(10);resumed_route.step(10,traveler.data)
	expect(resumed_route.data.port=="planet" and traveler.item_at(21,6).get("id")=="rack" and not traveler.item_at(21,6).has("site") and traveler.data.fuel==ship.data.fuel,"finish journey and installation without paying twice")
	ship=charter()
	for k in ship.data.doors:ship.data.doors[k]=false
	for i in 3:ship.data.crew[i].x=3+i;ship.data.crew[i].y=4
	expect(not ship.command("move_module",{"uid":ship.item_at(13,8).uid,"x":21,"y":6}) and ship.data.hauls.is_empty() and not ship.item_at(13,8).is_empty(),"no path releases haul and source equipment")
	# Medical bed is unavailable throughout the move, and a cook can finish before starting a queued site.
	ship=charter()
	var bed:Dictionary=ship.item_at(20,0)
	var med_qty:int=ship.data.modules.filter(func(m):return m.id=="medbed").size()
	expect(bed.get("id")=="medbed" and ship.command("move_module",{"uid":bed.uid,"x":20,"y":6}),"move medical bed to spare room")
	var patient:=0 if int(ship.data.hauls[str(int(bed.uid))].builder)!=0 else 2
	Medical.admit(ship.data,patient,true)
	Medical.assign(ship)
	expect(int(ship.data.crew[patient].target.get("uid",-1))!=int(bed.uid),"patient receives basic care instead of reserving a moving bed")
	var med_load=copied(ship)
	med_load.step(45)
	expect(med_load.item_at(20,0).is_empty() and int(med_load.item_at(20,6).get("uid",-1))==int(bed.uid) and med_load.data.modules.filter(func(m):return m.id=="medbed").size()==med_qty,"old bed footprint freed and UID and count conserved")
	ship=charter()
	ship.data.food=0
	ship.step(0.5)
	expect(ship.data.crew[1].job=="cook","chef started cooking")
	expect(Team.auto_prepare(ship.data).team.size()==2,"a working cook cannot be diverted to the surface")
	expect(ship.command("install",{"module":"rack","x":21,"y":6,"index":1}) and ship.data.crew[1].job=="cook","assigned future site does not interrupt cooking")
	expect(Team.prepare({"index":1},ship.data).has("error"),"booked builder cannot land")
	ship.step(75)
	expect(ship.data.food_produced>=2 and ship.item_at(21,6).get("id")=="rack" and not ship.item_at(21,6).has("site"),"chef finished cooking before installation")
	var old=Ship.new()
	old.from_prologue(Sim.new());old.data.yard_access=false
	expect(old.work_orders().is_empty() and not old.command("hull",{"x":-1,"y":4}),"legacy mode retains original permission and absence of new work")
	print("Shipboard work: %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)
