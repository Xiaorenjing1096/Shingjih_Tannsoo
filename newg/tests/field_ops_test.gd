extends "res://tests/planet_survey_test.gd"

const TEAM=[{"index":0,"role":"gather"},{"index":1,"role":"support"},{"index":2,"role":"survey"}]

func _initialize() -> void:
	distributed_work()
	correct_one_order()
	field_rescue()
	protected_event()
	cargo_and_recall()
	compatibility()
	print("Field operations: %d checks, %d failures"%[checks,errors])
	quit(1 if errors else 0)

func deploy(team:Array=TEAM) -> bool:
	start(3188)
	return check(jump("moon") and route.act("land",{"team":team},ship),"dispatch field team")

func order(i:int,site:String,job:String) -> bool:
	return route.act("field_order",{"index":i,"to":site,"job":job},ship)

func who(i:int) -> Dictionary:return route.Field.member(route,i)

func until(fn:Callable) -> bool:
	for n in 1000:
		if fn.call():return true
		route.step(0.05,ship)
	return false

func distributed_work() -> void:
	if not deploy():return
	var home:Vector2=route.field_position(0)
	check(route.field_capacity()==12 and route.data.charge==12,"battery sized for independent expeditions")
	if not check(order(0,"ridge","gather") and order(2,"spring","survey"),"two independent orders"):return
	var energy:int=route.data.charge
	check(not order(1,"ridge","gather") and route.data.charge==energy,"one work order per site and action")
	check(route.data.cargo==Survey.empty_cargo(),"work output withheld until completion")
	route.step(0.5,ship)
	check(route.field_position(0)!=home and route.field_position(2)!=home and route.field_position(1)==home,"separate rendered positions in transit")
	var a:Vector2=route.field_position(0)
	var b:Vector2=route.field_position(2)
	ship.paused=true;route.step(30,ship)
	check(route.field_position(0)==a and route.field_position(2)==b,"pause freezes both workers")
	ship.paused=false
	if not reload():return
	check(route.field_position(0).is_equal_approx(a) and route.field_position(2).is_equal_approx(b),"restore both positions without jumping")
	if not check(until(func():return who(0).phase=="working" and who(2).phase=="working"),"visible concurrent work at two sites"):return
	check(who(0).site=="ridge" and who(2).site=="spring" and Survey.amount(route.data.cargo)==0,"work assigned to physically present people")
	var progress:float=who(0).progress
	if not reload():return
	check(is_equal_approx(progress,who(0).progress),"mid-work save retains exact progress")
	ship.speed=3
	check(until(func():return who(0).phase=="idle" and who(2).phase=="idle"),"both jobs finish at accelerated time")
	var gathered:=Survey.amount(route.data.cargo)
	check(route.data.cargo.ore==6 and gathered>6 and route.data.trip_sites.has("ridge") and route.data.surveyed.has("spring"),"skills credited once at separate sites")
	check(not order(1,"spring","survey") and not order(0,"ridge","gather"),"completed jobs cannot be repeated")
	check(route.act("return_ship",{},ship) and route.data.landed and Survey.amount(ship.materials)==0,"recall does not teleport or settle in flight")
	if not reload():return
	check(until(func():return not route.data.landed) and Survey.amount(ship.materials)==gathered and route.data.last_team.size()==3,"all members arrive before stock credited")
	check(not route.act("return_ship",{},ship) and Survey.amount(ship.materials)==gathered,"one manifest only")

func field_rescue() -> void:
	if not deploy():return
	if not check(order(0,"spring","walk") and order(2,"signal","salvage"),"separate incident operator and local responder"):return
	if not check(until(func():return who(2).phase=="injured"),"risky field job causes injury at event"):return
	check(who(0).phase=="rescuing" and who(0).patient==2 and who(1).phase=="idle","nearby engineer responds before distant doctor")
	check(not order(0,"signal","cancel") and not order(2,"signal","cancel"),"ordinary cancellation cannot interrupt a rescue or strand a patient")
	var casualty:Vector2=route.field_position(2)
	check(route.field_position(0).distance_to(casualty)>0.05,"start at distinct positions")
	route.data.charge=0
	if not reload():return
	check(until(func():return who(0).phase=="treating") and route.field_position(0).is_equal_approx(casualty),"rescuer reaches and treats on site at zero battery")
	if not reload():return
	check(who(0).phase=="treating" and who(0).patient==2 and who(2).phase=="injured","restore unfinished treatment before applying aid")
	check(until(func():return who(0).phase=="carrying"),"carrying begins after first aid")
	route.step(0.5,ship)
	var carried:Vector2=route.field_position(2)
	check(carried.distance_to(casualty)>0.005 and route.field_position(0).is_equal_approx(carried),"patient physically travels with rescuer")
	if not reload():return
	check(route.field_position(0).is_equal_approx(carried) and route.field_position(2).is_equal_approx(carried),"mid-escort save restores both")
	check(route.act("return_ship",{},ship) and ship.away_team.size()==3,"recall cannot abandon moving stretcher")
	if not check(until(func():return not route.data.landed),"rescue mission returns"):return
	check(route.data.last_team[2].status=="escorted" and route.data.last_team[2].rescuer==0 and ship.crew[2].hp==79,"manifest identifies injured surveyor and actual rescuer")
	if not deploy([TEAM[2]]):return
	if not check(order(2,"signal","salvage") and until(func():return who(2).phase=="injured"),"solo incident"):return
	var field:Vector2=route.field_position(2)
	route.data.charge=0
	check(route.act("rescue_member",{"index":2},ship) and who(2).phase=="winch","emergency winch dispatched")
	route.step(0.5,ship)
	check(route.field_position(2)!=field and who(2).status=="injured","winch returns over time")
	check(until(func():return who(2).phase=="aboard") and who(2).rescuer==-1,"solo recovery finishes without battery")

func protected_event() -> void:
	if not deploy():return
	if not check(order(1,"signal","support"),"send support worker to event"):return
	check(not order(2,"signal","salvage") and not order(0,"signal","support"),"block conflicting event work until rope is secure")
	if not reload():return
	check(until(func():return who(1).phase=="working") and route.data.event_support==-1,"rope setup begins after arrival")
	if not reload():return
	check(until(func():return route.data.event_support==1) and not order(1,"signal","salvage"),"rope persists and requires a second operator")
	if not reload():return
	if not check(order(2,"signal","salvage"),"second operator can reserve protected recovery"):return
	check(not order(0,"signal","map"),"single event cannot be claimed twice")
	if not reload():return
	check(until(func():return who(2).phase=="idle") and who(2).status=="ready" and ship.crew[2].hp==96,"saved protection reduces damage without incapacitating worker")

func cargo_and_recall() -> void:
	if not deploy():return
	route.data.cargo.ore=12
	check(order(0,"ridge","gather") and Survey.amount(who(0).load)==4,"partial hold limits reservation")
	var paid:int=route.data.charge
	check(not order(1,"spring","survey") and route.data.charge==paid,"pending load cannot overbook or debit battery")
	route.step(0.45,ship)
	var start_pos:Vector2=route.field_position(0)
	check(route.act("return_ship",{},ship) and route.field_position(0).is_equal_approx(start_pos),"turn around continuously in middle of trail")
	check(who(0).load.is_empty() and route.data.charge==paid+2 and route.data.cargo.ore==12,"cancelled work refunds unspent work energy and releases payload")
	check(until(func():return not route.data.landed) and ship.materials.ore==12,"discard unfinished work only")
	if not deploy():return
	route.data.cargo.ore=6;ship.materials.ore=Workshop.CAP-2
	check(not route.act("return_ship",{},ship) and route.data.cargo.ore==6,"reject overflowing recall without changing cargo")
	check(route.act("discard_excess",{},ship) and route.act("return_ship",{},ship) and until(func():return not route.data.landed) and ship.materials.ore==Workshop.CAP,"can return after unloading excess")

func compatibility() -> void:
	if not deploy():return
	var legacy:Dictionary=route.data.duplicate(true)
	legacy.erase("recalling");legacy.site="ridge"
	for person in legacy.team:
		for key in ["site","target","phase","path","edge","job","progress","patient","load","work_cost"]:person.erase(key)
	legacy.team[1].status="escorted";legacy.team[1].rescuer=0
	var v=Route.new()
	check(v.restore(legacy) and v.data.team[1].site=="landing" and v.data.team[0].site=="ridge","v0.8 party migrates at its saved site while rescued member stays aboard")
	legacy.team[2].status="injured"
	check(v.restore(legacy) and v.data.team[0].phase=="rescuing" and v.data.team[0].patient==2,"legacy casualty automatically receives a companion after loading")
	var bad:Dictionary=route.data.duplicate(true)
	bad.team[0].path=["unknown"]
	check(not Route.new().restore(bad),"reject malformed movement record")
	var tutorial=Route.new()
	tutorial.start(ship,"tutorial",3212)
	tutorial.data.port="planet"
	if not check(tutorial.act("land",{"index":0},ship) and tutorial.to_sandbox(ship),"convert tutorial while away"):return
	check(tutorial.data.team[0].phase=="idle" and tutorial.field_position(0)==tutorial.Field.point(tutorial,"landing"),"converted party can immediately accept physical orders")

func correct_one_order() -> void:
	if not deploy():return
	var start_charge:int=route.data.charge
	var ridge_fare:int=route.cost("landing","ridge",route.trails())
	var card:Dictionary=route.field_actions(0,"ridge",ship).filter(func(a):return a.args.get("job")=="gather")[0]
	check(card.balance=={"power":"−%d"%(ridge_fare+2),"ore":"+6"},"card shows the same total fare and expected cargo as the bill")
	if not check(order(0,"signal","walk") and reload(),"save a separately billed walk"):return
	check(order(0,"signal","cancel") and int(route.data.charge)==start_charge,"immediate cancel returns all unstarted route energy")
	check(not order(0,"signal","cancel") and int(route.data.charge)==start_charge,"no repeat refunds")
	if not check(order(0,"signal","salvage") and order(2,"spring","survey"),"parallel orders reserved"):return
	route.step(0.4,ship)
	var position:Vector2=route.field_position(0)
	var other_edge:float=who(2).edge
	var other_load:Dictionary=who(2).load.duplicate()
	var first:String=who(0).path[0]
	var first_fare:int=route.cost("landing",first,route.trails())
	var peer_fare:int=route.cost("landing","spring",route.trails())+1
	if not check(order(0,"signal","cancel") and not route.data.recalling,"stop just one walking operator"):return
	check(who(0).phase=="stopping" and route.field_position(0).is_equal_approx(position),"operator turns around without teleporting")
	check(who(0).load.is_empty() and who(0).work_cost==0 and int(route.data.charge)==start_charge-first_fare-peer_fare,"unstarted segments and work refunded; entered trail paid")
	check(who(2).phase=="walking" and who(2).edge==other_edge and who(2).load==other_load,"teammate retains reserved specimens and route")
	if not check(reload() and route.field_position(0).is_equal_approx(position),"resume cancelled operator between landmarks"):return
	check(until(func():return who(0).phase=="idle") and who(0).site=="landing","turnaround ends at nearest waypoint")
	if not check(order(0,"ridge","gather") and until(func():return who(0).phase=="working"),"new work accepted"):return
	var paid:int=route.data.charge
	check(order(0,"ridge","cancel") and who(0).phase=="idle" and route.data.charge==paid+2,"on-site cancellation keeps worker at the deposit and refunds work")
	check(not route.data.trip_sites.has("ridge") and not route.data.surveyed.has("signal_choice"),"cancelled work cannot mint cargo or consume event")
	if not deploy():return
	check(route.act("walk",{"to":"ridge"},ship),"legacy shared-fare party walking")
	for i in 3:check(order(i,"ridge","cancel"),"cancel one legacy party walker")
	check(route.data.charge==start_charge-ridge_fare,"shared party fare never refunded multiple times")

