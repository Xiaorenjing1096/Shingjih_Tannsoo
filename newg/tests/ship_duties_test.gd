extends SceneTree

const Chapter=preload("res://scripts/sim.gd")
const Ship=preload("res://scripts/voyage_sim.gd")
const Duties=preload("res://scripts/ship_duties.gd")
const Rules=preload("res://scripts/construction_rules.gd")
var tests:=0
var failures:=0

func expect(value:bool,label:String) -> void:
	tests+=1
	if not value:
		failures+=1
		printerr("FAIL ",label)

func make_ship():
	var chapter=Chapter.new()
	chapter.state.cabins.life.items[0].broken=false
	chapter.state.cabins.power.items.append(chapter._item("reactor",0,1))
	chapter.state.cabins.galley.items.append(chapter._item("kitchen",3,1))
	var ship=Ship.new()
	ship.from_prologue(chapter)
	return ship

func voyage() -> void:
	var ship=make_ship()
	var deck:Dictionary=ship.data
	expect(deck.duty=="balanced" and not ship.command("duty",{"id":"oops"}),"unknown directive preserves initial watch")
	deck.food=7
	deck.parts=11
	ship.step(1)
	expect(deck.crew.all(func(c):return c.job==""),"balanced watch stops when stocks already exceed targets")
	expect(ship.command("duty",{"id":"logistics"}),"choose logistics through ship command")
	expect(deck.crew[1].job=="cook" and Duties.can_mobilize(deck,1),"chef handles the powered galley and may be recalled for landing")
	var archive:Dictionary=JSON.parse_string(JSON.stringify(deck))
	var loaded=Ship.new()
	expect(loaded.restore(archive) and loaded.data.duty=="logistics" and Duties.is_routine(loaded.data.crew[1]),"save retains duty and interruptible galley work")
	var stores:=int(deck.food)
	Duties.release_routine(deck,1)
	expect(deck.crew[1].job=="" and deck.crew[1].path.is_empty() and deck.food==stores,"recalling a routine worker releases the station without free goods")
	deck.away_team=[1]
	deck.away_crew=1
	var hp:float=deck.crew[1].hp
	ship.step(4)
	expect(deck.crew[1].job=="" and deck.crew[1].hp==hp and not Duties.can_mobilize(deck,1),"offship specialist is never redispatched")
	expect(deck.crew.any(func(c):return c.job=="cook"),"an available crewmate takes over a specialist's routine")
	deck.away_team=[]
	deck.away_crew=-1

	var build=make_ship()
	var d:Dictionary=build.data
	d.parts=8
	d.modules[0].broken=true
	expect(build.command("duty",{"id":"maintenance"}) and d.crew[0].job=="repair","priority repair gives the engineer the broken equipment")
	var untouched:Dictionary=d.crew[0].duplicate(true)
	expect(build.preview("install",{"module":"nav","x":3,"y":0})=="" and d.crew[0]==untouched,"preview does not interrupt the engineer")
	d.selected=1
	expect(build.command("install",{"module":"nav","x":3,"y":0}),"construction borrows the qualified engineer from routine repairs")
	var site:Dictionary=build.item_at(3,0)
	expect(site.site.builder==0 and site.site.seconds==Rules.seconds("nav",3) and d.parts==6,"site keeps real builder skill, duration and cost")
	expect(not Duties.can_mobilize(d,0) and d.crew[0].job=="build","a physically assigned installation remains reserved")
	Duties.release_routine(d,0)
	expect(d.crew[0].job=="build" and build.best_builder("nav")==-1,"neither recall nor a second collective job steals the installer")
	d.crew[2].hp=0
	expect(build.best_builder("rack")==1 and not Duties.can_mobilize(d,2),"skip injured staff and use an available novice for eligible equipment")
	expect(build.command("cancel_build",{"uid":site.uid}) and d.parts==8,"cancellation returns precisely the site charge")

	var supply=make_ship()
	supply.data.parts=14
	supply.data.food=10
	expect(supply.command("duty",{"id":"engineering"}) and supply.data.crew[2].job=="salvage","engineering watch sends an available hauler for parts")
	for tick in 200:supply.step(0.25)
	var filled:int=supply.data.parts
	expect(filled>=16 and filled<=19 and supply.data.crew[2].job=="","real storage rises when the crew finish and the quota stops further work")
	for tick in 80:supply.step(0.25)
	expect(supply.data.parts==filled,"an already met quota produces no more stock")
	var legacy:Dictionary=JSON.parse_string(JSON.stringify(supply.data))
	legacy.erase("duty")
	for c in legacy.crew:c.erase("routine")
	expect(loaded.restore(legacy) and loaded.data.duty=="balanced","older voyages migrate to balanced watch")
	expect(loaded.command("salvage",{"index":0}) and not Duties.can_mobilize(loaded.data,0),"legacy personal work is not marked interruptible")
	legacy.duty="missing"
	expect(not loaded.restore(legacy),"malformed policy is rejected")

func tutorial() -> void:
	var chapter=Chapter.new()
	chapter.state.stage=1
	chapter.state.selected=1
	expect(chapter.best_builder("reactor")==0 and chapter.can_place("power","reactor",0,1)=="","chapter placement preview ignores selected novice")
	expect(chapter.command("place",{"room":"power","x":0,"y":1,"module":"reactor"}) and chapter.state.crew[0].job=="install","placing from the cabin automatically assigns a qualified installer")
	expect(chapter.best_builder("reactor")==-1 and chapter.best_builder("bed")==2,"active construction excludes its specialist from new work")
	expect(chapter.command("work",{"room":"cargo","job":"salvage"}) and chapter.state.crew[2].job=="salvage","a cabin task preserves ongoing construction and selects the hauler")
	expect(chapter.command("remove",{"room":"bunks","x":0,"y":0}) and chapter.state.crew[1].job=="remove","the remaining crewmate can take an ordinary demolition request")
	var slots:Dictionary=JSON.parse_string(JSON.stringify(chapter.state))
	slots.erase("duty")
	expect(chapter._valid_save(slots),"old chapter data with real jobs remains valid")
	chapter._restore(slots)
	expect(chapter.state.duty=="balanced" and chapter.state.crew[0].job=="install","load preserves assigned chapter work")
	chapter=Chapter.new()
	chapter.state.stage=2
	expect(chapter.command("duty",{"id":"maintenance"}),"set chapter maintenance priority")
	chapter.step(0.55)
	expect(chapter.state.crew[0].job=="repair_water" and chapter.state.parts==3,"crew starts actual chapter repair and reserves the part once")
	chapter.step(0.55)
	expect(chapter.state.parts==3,"a pending automatic repair is not ordered twice")

func _initialize() -> void:
	voyage()
	tutorial()
	print("Ship duties: %d checks, %d failures"%[tests,failures])
	quit(1 if failures else 0)
