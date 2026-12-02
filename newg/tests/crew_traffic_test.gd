extends SceneTree

const Prologue=preload("res://scripts/sim.gd")
const Voyage=preload("res://scripts/voyage_sim.gd")
const Traffic=preload("res://scripts/crew_traffic.gd")
const Deck=preload("res://scripts/voyage_board.gd")
const StoryDeck=preload("res://scripts/ship_board.gd")
var checks:=0
var failures:=0

func _initialize() -> void:
	call_deferred("run")

func expect(value:bool,description:String) -> void:
	checks+=1
	if not value:
		printerr("FAIL ",description)
		failures+=1

func crew(x:int,y:int,path:Array=[]) -> Dictionary:
	return {"x":x,"y":y,"hp":100,"path":path}

func routing() -> void:
	var cells:=Rect2i(0,0,8,3)
	var can_cross:=func(_a:Vector2i,b:Vector2i):return cells.has_point(b)
	var rows:=[crew(0,1),crew(2,1,[[3,1],[4,1]]),crew(7,1)]
	var route:Variant=Traffic.route(rows,0,{Vector2i(6,1):true},can_cross,false)
	expect(route!=null and route.back()==[6,1],"reach exact free destination")
	expect(not route.has([2,1]) and not route.has([3,1]) and not route.has([4,1]),"wide aisle avoids occupied, imminent and reserved cells")
	route=Traffic.route(rows,0,{Vector2i(4,1):true,Vector2i(6,1):true},can_cross,false)
	expect(route.back()==[6,1],"different assistant work station")
	route=Traffic.route(rows,0,{Vector2i(4,1):true},can_cross,false,-1,true)
	expect(route.back()!=[4,1],"explicit shared move uses a neighbouring available cell")
	route=Traffic.route(rows,0,{Vector2i(4,1):true},can_cross,false,1)
	expect(route.back()==[4,1] and route.size()==4,"landed crew does not reserve deck positions")
	var only:=func(_a:Vector2i,b:Vector2i):return b.y==1 and b.x>=0 and b.x<8
	route=Traffic.route(rows,0,{Vector2i(7,1):true},only,false)
	expect(route.back()==[7,1],"one-cell workstation remains usable")
	expect(Traffic.route(rows,0,{Vector2i(17,1):true},only,false)==null,"unreachable target remains unreachable")
	rows=[crew(3,1,[[4,1],[5,1],[6,1]]),crew(4,1,[[3,1],[2,1],[1,1]])]
	var narrow:=Traffic.prepare_step(rows,only,false)
	expect(narrow[0]>0 and narrow[0]<0.7 and narrow[0]==narrow[1],"opposing walkers both slow in a single-lane hall")
	var wide:=Traffic.prepare_step(rows,can_cross,false)
	expect(wide[0]==1 and wide[1]==1,"parallel lane allows ordinary walking speed")
	expect(rows[1].path[0][1]!=1 and rows[1].path.back()==[1,1],"yielding walker physically sidesteps and retains order")
	rows=[crew(3,1,[[4,1]]),crew(4,1,[[5,1]])]
	var following:=Traffic.prepare_step(rows,only,false)
	expect(following[0]==1 and following[1]==1,"unrelated travel is not slowed")

func chapter() -> void:
	var sim=Prologue.new()
	sim.state.crew[0].wx=12;sim.state.crew[0].wy=3
	sim.state.crew[1].wx=13;sim.state.crew[1].wy=3
	sim.state.crew[2].wx=24;sim.state.crew[2].wy=3
	for c in sim.state.crew:sim._position(c)
	expect(sim._assign(0,"move",{"room":"hall","x":18,"y":0}),"assign outbound chapter walk")
	expect(sim._assign(1,"move",{"room":"hall","x":8,"y":0}),"assign inbound chapter walk")
	sim.step(0.1)
	expect(is_equal_approx(sim.state.crew[0].wx,12+0.2*Traffic.PASS_SPEED) and is_equal_approx(sim.state.crew[1].wx,13-0.2*Traffic.PASS_SPEED),"chapter reduces both actual step distances")
	for n in 60:sim.step(0.1)
	expect(sim.state.crew[0].wx==18 and sim.state.crew[1].wx==8 and sim.state.crew[0].job=="" and sim.state.crew[1].job=="","passing cannot deadlock chapter objectives")
	for c in sim.state.crew:
		c.wx=10;c.wy=3;sim._position(c)
	var board=StoryDeck.new()
	root.add_child(board);board.size=Vector2(800,400);board.set_view(sim)
	board._update_crew(1.0)
	var picked:Array=[]
	board.room_pressed.connect(func(id):picked.append(id))
	var room_center:Vector2=board._room_rect(0).get_center()
	board._crew_pos[0]=room_center+Vector2(0,4)
	board._activate(board._screen(room_center),false)
	expect(picked==[board.IDS[0]],"a crew sprite over a cabin leaves its task entry clickable")
	board.free()

func sandbox() -> void:
	var ship=Voyage.new()
	ship.from_prologue(Prologue.new())
	expect(ship.command("hull",{"x":-10,"y":4,"w":10,"h":1}),"fixture adds a real single-width deck extension")
	ship.data.crew[0].x=-6;ship.data.crew[0].y=4
	ship.data.crew[1].x=-5;ship.data.crew[1].y=4
	expect(ship.command("move",{"index":0,"x":-2,"y":4}),"send first sandbox crewmate")
	expect(ship.command("move",{"index":1,"x":-9,"y":4}),"send returning sandbox crewmate")
	ship.step(0.1)
	expect(is_equal_approx(ship.data.crew[0].x,-6+0.2*Traffic.PASS_SPEED) and is_equal_approx(ship.data.crew[1].x,-5-0.2*Traffic.PASS_SPEED),"sandbox reduces both actual step distances")
	var resumed=Voyage.new()
	expect(resumed.restore(JSON.parse_string(JSON.stringify(ship.data))),"restore traffic mid-pass with ordinary save data")
	resumed.data.paused=true
	var before:float=resumed.data.crew[0].x
	resumed.step(1)
	expect(resumed.data.crew[0].x==before,"pause freezes passage")
	resumed.data.paused=false
	var arrived:=[false,false]
	for n in 60:
		resumed.step(0.1)
		for i in 2:
			var walker:Dictionary=resumed.data.crew[i]
			if walker.job!="walk" and walker.x==[-2,-9][i] and walker.y==4:arrived[i]=true
	expect(arrived==[true,true],"both reach their original destinations after reload, before the next duty")
	for c in resumed.data.crew:c.x=-2;c.y=4
	var board=Deck.new()
	root.add_child(board);board.size=Vector2(850,430);board.set_view(resumed);board.fit_deck()
	var spots:Array[Vector2]=board._crew_feet()
	var picked:Array=[]
	board.cell_action.connect(func(cell,_edge,_alt):picked.append(cell))
	for i in 3:
		for j in range(i):
			expect(spots[i].distance_to(spots[j])>=7,"three crew remain visually distinguishable")
		board._act(board._screen(spots[i]-Vector2(0,4)),false)
	expect(picked.size()==3 and picked.all(func(cell):return cell is Vector2i),"occupied deck cells still accept layout inspection")
	resumed.data.away_crew=2
	var duo:Array[Vector2]=board._crew_feet()
	expect(duo[0].distance_to(duo[1])>=10,"two crewmates share one cell with only light overlap")
	expect(Traffic.hit(duo,duo[2]-Vector2(0,4),1.0,2)==-1,"absent explorer cannot receive deck clicks")
	resumed.data.away_team=[2,0]
	var team_ship=Voyage.new()
	expect(team_ship.restore(JSON.parse_string(JSON.stringify(resumed.data))),"restore two absent crewmates")
	var vitality:float=team_ship.data.crew[0].hunger
	team_ship.step(1.0)
	expect(team_ship.data.crew_demand==1 and team_ship.data.crew[0].hunger==vitality,"only the remaining crewmate consumes ship supplies")
	expect(not team_ship.command("move",{"index":0,"x":-3,"y":4}) and not team_ship.command("salvage",{"index":2}),"both expedition members unavailable for ship work")
	var shared:Array[Vector2]=[Vector2(10,10),Vector2(10,10),Vector2(10,10)]
	var visible_feet:=Traffic.display_positions(shared,team_ship.away_members())
	expect(visible_feet[1]==shared[1] and Traffic.hit(visible_feet,shared[1]-Vector2(0,4),8,team_ship.away_members())==1,"only the remaining crewmate affects spacing and receives the click")
	team_ship.data.away_team=[0,1,2]
	team_ship.step(0.5)
	expect(team_ship.data.crew_demand==0 and not team_ship.builder_issue("rack",1).is_empty(),"all three may leave without on-board work or demand")
	board.free()

func run() -> void:
	routing();chapter();sandbox()
	print("Crew traffic: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)
